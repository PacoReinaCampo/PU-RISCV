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
--              Bus functional model for the slave                            --
--              AMBA4 AHB-Lite Bus Interface                                  --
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

-- Connect the native bus to its local generic memory model.
entity peripheral_bfm_slave_ahb4 is
  generic (
    -- Widths in bits and depth in words.
    XLEN         : positive := 64;
    PLEN         : positive := 64;
    MEMORY_DEPTH : positive := 256
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk     : in    std_logic;
    hreset_n : in    std_logic;
    -- AHB4 address and control.
    haddr  : in    std_logic_vector(PLEN - 1 downto 0);
    htrans : in    std_logic_vector(2 - 1 downto 0);
    hwrite : in    std_logic;
    hsize  : in    std_logic_vector(3 - 1 downto 0);
    hburst : in    std_logic_vector(3 - 1 downto 0);
    hready : out   std_logic;
    -- AHB4 write data.
    hwdata : in    std_logic_vector(XLEN - 1 downto 0);
    -- AHB4 read data and response.
    hrdata : out   std_logic_vector(XLEN - 1 downto 0);
    hresp  : out   std_logic
  );
end entity peripheral_bfm_slave_ahb4;

-- Connect the native bus to its local generic memory model.
architecture rtl of peripheral_bfm_slave_ahb4 is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- The implementation is bound when this target is elaborated.
  component peripheral_bfm_slave_generic_ahb4 is
    generic (
      -- Widths in bits and depth in words.
      XLEN         : positive := 64;
      PLEN         : positive := 64;
      MEMORY_DEPTH : positive := 256
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk     : in    std_logic;
      hreset_n : in    std_logic;
      -- AHB4 address and control.
      haddr  : in    std_logic_vector(PLEN - 1 downto 0);
      htrans : in    std_logic_vector(2 - 1 downto 0);
      hwrite : in    std_logic;
      hsize  : in    std_logic_vector(3 - 1 downto 0);
      hburst : in    std_logic_vector(3 - 1 downto 0);
      hready : out   std_logic;
      -- AHB4 write data.
      hwdata : in    std_logic_vector(XLEN - 1 downto 0);
      -- AHB4 read data and response.
      hrdata : out   std_logic_vector(XLEN - 1 downto 0);
      hresp  : out   std_logic
    );
  end component peripheral_bfm_slave_generic_ahb4;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Bind the storage model to the protocol signals.
  u_memory : peripheral_bfm_slave_generic_ahb4
    generic map (
      XLEN         => XLEN,
      PLEN         => PLEN,
      MEMORY_DEPTH => MEMORY_DEPTH
    )
    port map (
      hclk     => hclk,
      hreset_n => hreset_n,
      htrans   => htrans,
      hready   => hready,
      hresp    => hresp,
      haddr    => haddr,
      hwrite   => hwrite,
      hsize    => hsize,
      hburst   => hburst,
      hwdata   => hwdata,
      hrdata   => hrdata
    );

end architecture rtl;
