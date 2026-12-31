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
--              BackBone Bus Interface                                        --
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

-- Single-outstanding BackBone memory with a registered response.
entity peripheral_bfm_slave_generic_bb is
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
    -- BackBone request.
    req_valid : in    std_logic;
    req_ready : out   std_logic;
    req_write : in    std_logic;
    req_addr  : in    std_logic_vector(PLEN - 1 downto 0);
    req_wdata : in    std_logic_vector(XLEN - 1 downto 0);
    req_strb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    -- BackBone response.
    rsp_valid : out   std_logic;
    rsp_ready : in    std_logic;
    rsp_rdata : out   std_logic_vector(XLEN - 1 downto 0);
    rsp_error : out   std_logic
  );
end entity peripheral_bfm_slave_generic_bb;

-- Translate accepted BackBone memory cycles into byte-enabled word accesses.
architecture rtl of peripheral_bfm_slave_generic_bb is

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

  -- Allow one request from acceptance through response consumption.
  req_ready <= hreset_n and not rsp_valid;

  -- A stalled response retains its data and error status.
  p_response : process (hclk)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Decode the request before indexing the local storage.
    variable word_index : natural range 0 to MEMORY_DEPTH;
  begin
    if rising_edge(hclk) then
      if hreset_n = '0' then
        memory    <= (others => (others => '0'));
        rsp_valid <= '0';
        rsp_rdata <= (others => '0');
        rsp_error <= '0';
      elsif req_valid = '1' and req_ready = '1' then
        word_index := decode(req_addr);
        rsp_valid  <= '1';
        rsp_error  <= '0';
        rsp_rdata  <= (others => '0');
        if word_index = MEMORY_DEPTH then
          rsp_error <= '1';
        elsif req_write = '1' then
          for lane in 0 to LANES - 1 loop
            if req_strb(lane) = '1' then
              memory(word_index)(8 * lane + 7 downto 8 * lane) <= req_wdata(8 * lane + 7 downto 8 * lane);
            end if;
          end loop;
        else
          rsp_rdata <= memory(word_index);
        end if;
      elsif rsp_ready = '1' then
        rsp_valid <= '0';
      end if;
    end if;
  end process p_response;

end architecture rtl;
