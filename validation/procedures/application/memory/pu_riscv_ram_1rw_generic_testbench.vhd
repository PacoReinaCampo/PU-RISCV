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
--              pu_riscv_ram_1rw_generic testbench                            --
--              VHDL procedures                                               --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2017-2018 by the author(s)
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
  use work.pu_riscv_ram_1rw_generic_procedures_pkg.all;

-- Exercise the 1rw_generic memory without a processor or bus interface.
entity pu_riscv_ram_1rw_generic_testbench is
  generic (
    -- Active word width for the directed test.
    XLEN : positive := 32;
    -- Select the source-language port polarity and collision policy.
    RTL_VERILOG : natural range 0 to 1 := 0
  );
end entity pu_riscv_ram_1rw_generic_testbench;

-- The procedure package owns stimulus timing and the independent checker.
architecture test of pu_riscv_ram_1rw_generic_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the same public interface to either language in the selected RTL library.
  component pu_riscv_ram_1rw_generic is
    generic (
      -- Set the number of bits in each memory address.
      ABITS : integer := 10;
      DBITS : integer := 32
    );
    port (
      -- Clock, reset and component signals used by the directed scenario.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;
      addr_i : in    std_logic_vector(ABITS - 1 downto 0);
      we_i   : in    std_logic;
      be_i   : in    std_logic_vector((DBITS + 7) / 8 - 1 downto 0);
      din_i  : in    std_logic_vector(DBITS - 1 downto 0);
      dout_o : out   std_logic_vector(DBITS - 1 downto 0)
    );
  end component pu_riscv_ram_1rw_generic;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Ten-nanosecond clock with requests launched at falling edges.
  signal clk : std_logic := '0';

  -- Active-low reset asserted through the initial rising edge.
  signal rst_n : std_logic := '0';

  -- The RAM contains eight words with separate address pins on dual-port devices.
  signal addr      : std_logic_vector(2 downto 0) := (others => '0');
  signal read_addr : std_logic_vector(2 downto 0) := (others => '0');

  -- Inactive write controls at reset.
  signal we : std_logic                               := '1';
  signal be : std_logic_vector(XLEN / 8 - 1 downto 0) := (others => '1');

  -- Write data and registered response.
  signal din  : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal dout : std_logic_vector(XLEN - 1 downto 0);

  -- Convert the active-low stimulus at the DUT boundary only.
  signal dut_we : std_logic;
  signal dut_be : std_logic_vector(XLEN / 8 - 1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  dut_we <= not we when RTL_VERILOG = 1 else we;
  dut_be <= not be when RTL_VERILOG = 1 else be;
  -- Reject an unsupported architectural width before issuing any requests.
  a_width : assert XLEN = 32 or XLEN = 64 report "Unsupported word width" severity failure;
  -- Drive a free-running clock.
  drive_clock : clk <= not clk after 5 ns;

  -- Only the requested memory is elaborated.
  u_dut : pu_riscv_ram_1rw_generic
    generic map (
      ABITS => 3,
      DBITS => XLEN
    )
    port map (
      clk_i  => clk,
      rst_ni => rst_n,
      addr_i => addr,
      we_i   => dut_we,
      be_i   => dut_be,
      din_i  => din,
      dout_o => dout
    );

  -- Completion requires the full sequence and all response comparisons.
  p_test : process is
  begin
    exercise_ram(false, false, false, clk, rst_n, addr, read_addr, we, be, din, dout);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_test;

  -- Bound the test independently of clock activity.
  p_timeout : process is
  begin
    wait for 1 us;
    -- Bound the scenario if progress stops.
    a_timeout : assert false report "Memory scenario timed out" severity failure;
    wait;
  end process p_timeout;

end architecture test;
