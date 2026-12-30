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
--              TileLink Bus Interface                                        --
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

-- TileLink UL memory for single-beat Get, PutFullData and PutPartialData.
entity peripheral_bfm_slave_tl is
  generic (
    -- Storage geometry and interface configuration.
    XLEN         : positive := 64;
    PLEN         : positive := 64;
    MEMORY_DEPTH : positive := 256;
    AXI_ID_WIDTH : positive := 10
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk     : in    std_logic;
    hreset_n : in    std_logic;
    -- TileLink request a.
    tl_a_valid   : in    std_logic;
    tl_a_ready   : out   std_logic;
    tl_a_opcode  : in    std_logic_vector(2 downto 0);
    tl_a_param   : in    std_logic_vector(2 downto 0);
    tl_a_size    : in    std_logic_vector(2 downto 0);
    tl_a_source  : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    tl_a_address : in    std_logic_vector(PLEN - 1 downto 0);
    tl_a_mask    : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    tl_a_data    : in    std_logic_vector(XLEN - 1 downto 0);
    tl_a_corrupt : in    std_logic;
    -- TileLink response d.
    tl_d_valid   : out   std_logic;
    tl_d_ready   : in    std_logic;
    tl_d_opcode  : out   std_logic_vector(2 downto 0);
    tl_d_param   : out   std_logic_vector(1 downto 0);
    tl_d_size    : out   std_logic_vector(2 downto 0);
    tl_d_source  : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    tl_d_sink    : out   std_logic;
    tl_d_denied  : out   std_logic;
    tl_d_data    : out   std_logic_vector(XLEN - 1 downto 0);
    tl_d_corrupt : out   std_logic
  );
end entity peripheral_bfm_slave_tl;

-- Keep the bus pins independent of the memory implementation.
architecture rtl of peripheral_bfm_slave_tl is
begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Bind the storage model to the protocol signals.
  u_memory : entity work.peripheral_bfm_slave_generic_tl
    generic map (
      XLEN         => XLEN,
      PLEN         => PLEN,
      MEMORY_DEPTH => MEMORY_DEPTH,
      AXI_ID_WIDTH => AXI_ID_WIDTH
    )
    port map (
      hclk         => hclk,
      hreset_n     => hreset_n,
      tl_a_valid   => tl_a_valid,
      tl_a_ready   => tl_a_ready,
      tl_a_opcode  => tl_a_opcode,
      tl_a_param   => tl_a_param,
      tl_a_size    => tl_a_size,
      tl_a_source  => tl_a_source,
      tl_a_address => tl_a_address,
      tl_a_mask    => tl_a_mask,
      tl_a_data    => tl_a_data,
      tl_a_corrupt => tl_a_corrupt,
      tl_d_valid   => tl_d_valid,
      tl_d_ready   => tl_d_ready,
      tl_d_opcode  => tl_d_opcode,
      tl_d_param   => tl_d_param,
      tl_d_size    => tl_d_size,
      tl_d_source  => tl_d_source,
      tl_d_sink    => tl_d_sink,
      tl_d_denied  => tl_d_denied,
      tl_d_data    => tl_d_data,
      tl_d_corrupt => tl_d_corrupt
    );

end architecture rtl;
