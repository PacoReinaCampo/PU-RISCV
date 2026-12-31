--------------------------------------------------------------------------------
--                                            __ _      _     _               --
--                                           / _(_)    | |   | |              --
--                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              --
--               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              --
--              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              --
--               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              --
--                  | |                                                       --
--                  |_|                                                       --
--                                                                            --
--                                                                            --
--              MPSoC-RISCV CPU                                               --
--              Bus functional model for the generic slave                    --
--              WishBone B4 Bus Interface                                     --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2022-2025 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Wishbone Classic memory with registered termination.
entity peripheral_bfm_slave_generic_wb is
  generic (
    -- Storage geometry and interface configuration.
    XLEN         : positive := 64;
    PLEN         : positive := 64;
    MEMORY_DEPTH : positive := 256
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk     : in    std_logic;
    hreset_n : in    std_logic;
    -- WishBone control and address.
    wb_cyc_i : in    std_logic;
    wb_stb_i : in    std_logic;
    wb_we_i  : in    std_logic;
    wb_adr_i : in    std_logic_vector(PLEN - 1 downto 0);
    wb_sel_i : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    wb_cti_i : in    std_logic_vector(2 downto 0);
    wb_bte_i : in    std_logic_vector(1 downto 0);
    -- WishBone data.
    wb_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
    wb_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
    -- WishBone termination and flow control.
    wb_ack_o : out   std_logic;
    wb_err_o : out   std_logic;
    wb_rty_o : out   std_logic_vector(2 downto 0)
  );
end entity peripheral_bfm_slave_generic_wb;

-- Decode Wishbone accesses and apply the selected byte lanes to each write.
architecture rtl of peripheral_bfm_slave_generic_wb is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Storage is bounded independently of the physical address width.
  constant LANES : positive := XLEN / 8;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Derive the word width from the data port.

  subtype word_t is std_logic_vector(XLEN - 1 downto 0);

  -- Index memory by word after removing the byte offset.

  type memory_t is array (0 to MEMORY_DEPTH - 1) of word_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Store words locally and update only the selected byte lanes.
  signal memory : memory_t;

  -- Hold the response state through the terminating clock edge.
  signal pending  : std_logic;
  signal failed   : std_logic;
  signal selected : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Return a sentinel for invalid addresses before any integer conversion.
  function decode (
    -- Byte address of the transfer.
    address : std_logic_vector
  ) return natural is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Keep the offset in bytes until after the bounds check.
    variable byte_index : natural;
  begin
    if is_x(address) then
      return MEMORY_DEPTH;
    end if;
    if unsigned(address) >= MEMORY_DEPTH * LANES then
      return MEMORY_DEPTH;
    end if;
    byte_index := to_integer(unsigned(address));
    if byte_index mod LANES /= 0 then
      return MEMORY_DEPTH;
    end if;
    return byte_index / LANES;
  end function decode;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64
    report "Expected a 32-bit or 64-bit data bus" severity failure;

  -- Treat CTI and BTE as Classic cycle tags and never signal retry.
  selected <= hreset_n and wb_cyc_i and wb_stb_i;
  wb_ack_o <= selected and pending and not failed;
  wb_err_o <= selected and pending and failed;
  wb_rty_o <= (others => '0');

  -- Only a completed transfer can modify memory, even if the cycle aborts.
  p_cycle : process (hclk)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Decode the request before indexing the local storage.
    variable word_index : natural range 0 to MEMORY_DEPTH;
  begin
    if rising_edge(hclk) then
      if hreset_n = '0' then
        memory   <= (others => (others => '0'));
        wb_dat_o <= (others => '0');
        pending  <= '0';
        failed   <= '0';
      elsif pending = '1' then
        pending <= '0';
        if wb_ack_o = '1' and wb_we_i = '1' then
          for lane in 0 to LANES - 1 loop
            if wb_sel_i(lane) = '1' then
              memory(word_index)(8 * lane + 7 downto 8 * lane) <= wb_dat_i(8 * lane + 7 downto 8 * lane);
            end if;
          end loop;
        end if;
      elsif selected = '1' then
        word_index := decode(wb_adr_i);
        pending    <= '1';
        failed     <= '0';
        wb_dat_o   <= (others => '0');
        if word_index = MEMORY_DEPTH then
          failed <= '1';
        elsif wb_we_i = '0' then
          wb_dat_o <= memory(word_index);
        end if;
      end if;
    end if;
  end process p_cycle;

end architecture rtl;
