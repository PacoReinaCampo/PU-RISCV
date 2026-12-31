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
--              AMBA4 APB Bus Interface                                       --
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

-- APB4 byte-addressed memory with one SETUP phase per access.
entity peripheral_bfm_slave_generic_apb4 is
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
    -- APB4 selection and control.
    psel    : in    std_logic;
    penable : in    std_logic;
    pwrite  : in    std_logic;
    pprot   : in    std_logic_vector(2 downto 0);
    -- APB4 address, write data and byte strobes.
    paddr  : in    std_logic_vector(PLEN - 1 downto 0);
    pwdata : in    std_logic_vector(XLEN - 1 downto 0);
    pstrb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    -- APB4 read data and response.
    prdata  : out   std_logic_vector(XLEN - 1 downto 0);
    pready  : out   std_logic;
    pslverr : out   std_logic
  );
end entity peripheral_bfm_slave_generic_apb4;

-- Gate RAM operations with the APB access phase and write strobes.
architecture rtl of peripheral_bfm_slave_generic_apb4 is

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

  -- Authorize one ACCESS after each selected SETUP cycle.
  signal setup_seen : std_logic;
  signal word_index : natural range 0 to MEMORY_DEPTH;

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

  -- PPROT carries no permissions in this unrestricted local RAM.
  word_index <= decode(paddr);
  pready     <= setup_seen and psel and penable;
  pslverr    <= pready when word_index = MEMORY_DEPTH else '0';
  prdata     <= memory(word_index) when pready = '1' and pwrite = '0' and
                  word_index < MEMORY_DEPTH else (others => '0');

  -- Commit exactly once on the selected ACCESS edge, including back-to-back writes.
  p_access : process (hclk, hreset_n)
  begin
    if hreset_n = '0' then
      setup_seen <= '0';
      memory     <= (others => (others => '0'));
    elsif rising_edge(hclk) then
      setup_seen <= psel and not penable;
      if pready = '1' and pwrite = '1' and word_index < MEMORY_DEPTH then
        for lane in 0 to LANES - 1 loop
          if pstrb(lane) = '1' then
            memory(word_index)(8 * lane + 7 downto 8 * lane) <= pwdata(8 * lane + 7 downto 8 * lane);
          end if;
        end loop;
      end if;
    end if;
  end process p_access;

end architecture rtl;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Legacy APB ports with an active-low reset and 32 word-addressed locations.
entity peripheral_design_apb4 is
  generic (
    -- Storage geometry and interface configuration.
    PADDR_SIZE : positive := 64;
    PDATA_SIZE : positive := 64
  );
  port (
    -- Clock, reset and bus signals.
    pclk    : in    std_logic;
    presetn : in    std_logic;
    -- APB4 selection and control.
    psel    : in    std_logic;
    penable : in    std_logic;
    pwrite  : in    std_logic;
    -- APB4 address, write data and byte strobes.
    paddr  : in    std_logic_vector(PADDR_SIZE - 1 downto 0);
    pwdata : in    std_logic_vector(PDATA_SIZE - 1 downto 0);
    pstrb  : in    std_logic_vector(1 downto 0);
    -- APB4 read data and response.
    prdata  : out   std_logic_vector(PDATA_SIZE - 1 downto 0);
    pready  : out   std_logic;
    pslverr : out   std_logic
  );
end entity peripheral_design_apb4;

-- Translate the legacy APB strobes and data width to the standalone APB target.
architecture rtl of peripheral_design_apb4 is

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- The original two-bit PSTRB port carries no byte mask on this 64-bit model.
  -- Preserve its full-word write semantics. Use peripheral_bfm_slave_generic_apb4 for byte writes.
  signal address : std_logic_vector(PADDR_SIZE + 2 downto 0);
  signal enables : std_logic_vector(PDATA_SIZE / 8 - 1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  address <= std_logic_vector(shift_left(resize(unsigned(paddr), address'length), 3))
             when PDATA_SIZE = 64 else std_logic_vector(shift_left(resize(unsigned(paddr), address'length), 2));
  enables <= (others => pwrite);

  -- Connect the compatibility ports to the local target.
  u_target : entity work.peripheral_bfm_slave_generic_apb4
    generic map (
      XLEN         => PDATA_SIZE,
      PLEN         => PADDR_SIZE + 3,
      MEMORY_DEPTH => 32
    )
    port map (
      hclk     => pclk,
      hreset_n => presetn,
      psel     => psel,
      penable  => penable,
      paddr    => address,
      pprot    => "000",
      pwrite   => pwrite,
      pstrb    => enables,
      pwdata   => pwdata,
      prdata   => prdata,
      pready   => pready,
      pslverr  => pslverr
    );

end architecture rtl;
