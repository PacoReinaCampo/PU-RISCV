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
--              pu_riscv_ram_queue testbench                                  --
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
  use work.pu_riscv_ram_queue_procedures_pkg.all;

-- Exercise the queue memory without a processor or bus interface.
entity pu_riscv_ram_queue_testbench is
  generic (
    -- Active word width for the directed test.
    XLEN : positive := 32;
    -- Select the source-language port polarity and collision policy.
    RTL_VERILOG : natural range 0 to 1 := 0
  );
end entity pu_riscv_ram_queue_testbench;

-- The procedure package owns stimulus timing and the independent checker.
architecture test of pu_riscv_ram_queue_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the same public interface to either language in the selected RTL library.
  component pu_riscv_ram_queue is
    generic (
      -- Configure the storage capacity of the queue.
      DEPTH                  : integer := 8;
      DBITS                  : integer := 64;
      ALMOST_FULL_THRESHOLD  : integer := 4;
      ALMOST_EMPTY_THRESHOLD : integer := 0
    );
    port (
      -- Clock, reset and component signals used by the directed scenario.
      rst_ni         : in    std_logic;
      clk_i          : in    std_logic;
      clr_i          : in    std_logic;
      ena_i          : in    std_logic;
      we_i           : in    std_logic;
      d_i            : in    std_logic_vector(DBITS - 1 downto 0);
      re_i           : in    std_logic;
      q_o            : out   std_logic_vector(DBITS - 1 downto 0);
      empty_o        : out   std_logic;
      full_o         : out   std_logic;
      almost_empty_o : out   std_logic;
      almost_full_o  : out   std_logic
    );
  end component pu_riscv_ram_queue;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Ten-nanosecond clock with requests launched at falling edges.
  signal clk : std_logic := '0';

  -- Active-low reset asserted through the initial rising edge.
  signal rst_n : std_logic := '0';

  -- Synchronous control, transfer gate and requests.
  signal clear  : std_logic := '0';
  signal enable : std_logic := '0';
  signal push   : std_logic := '0';
  signal pop    : std_logic := '0';

  -- Payload and current queue head.
  signal payload : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal head    : std_logic_vector(XLEN - 1 downto 0);

  -- Occupancy indicators.
  signal empty        : std_logic;
  signal full         : std_logic;
  signal almost_empty : std_logic;
  signal almost_full  : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Reject an unsupported architectural width before issuing any requests.
  a_width : assert XLEN = 32 or XLEN = 64 report "Unsupported word width" severity failure;
  -- Drive a free-running clock.
  drive_clock : clk <= not clk after 5 ns;

  -- Only the requested memory is elaborated.
  u_dut : pu_riscv_ram_queue
    generic map (
      DEPTH                 => 4,
      DBITS                 => XLEN,
      ALMOST_FULL_THRESHOLD => 4
    )
    port map (
      clk_i          => clk,
      rst_ni         => rst_n,
      clr_i          => clear,
      ena_i          => enable,
      we_i           => push,
      re_i           => pop,
      d_i            => payload,
      q_o            => head,
      empty_o        => empty,
      full_o         => full,
      almost_empty_o => almost_empty,
      almost_full_o  => almost_full
    );

  -- Completion requires the full sequence and all response comparisons.
  p_test : process is
  begin
    exercise_queue(clk, rst_n, clear, enable, push, pop, payload, head, empty, full, almost_empty, almost_full);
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
