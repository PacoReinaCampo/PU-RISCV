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
--              VHDL types                                                    --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2020-2021 by the author(s)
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
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.pu_riscv_ram_queue_types_pkg.all;

-- Replay a deterministic set of queue requests and check each registered result.
entity pu_riscv_ram_queue_testbench is
  generic (
    -- Payload width for this run.
    XLEN : positive := 32;
    -- Select the source-language port polarity and collision policy.
    RTL_VERILOG : natural range 0 to 1 := 0
  );
end entity pu_riscv_ram_queue_testbench;

-- Drive the typed replay and compare registered responses.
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
  -- Requests change at falling edges and outputs settle after rising edges.
  signal clk      : std_logic                           := '0';
  signal rst_n    : std_logic                           := '0';
  signal data_in  : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal data_out : std_logic_vector(XLEN - 1 downto 0);

  -- FIFO control and occupancy indicators.
  signal enable : std_logic := '0';
  signal clear  : std_logic := '0';
  signal push   : std_logic := '0';
  signal pop    : std_logic := '0';
  signal empty  : std_logic;
  signal full   : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  drive_clock : clk <= not clk after 5 ns;
  -- Only the two architectural widths are supported.
  a_width : assert XLEN = 32 or XLEN = 64 report "Unsupported memory width" severity failure;

  -- Bound the test even if the driver or the monitor stops making progress.
  p_timeout : process is
  begin
    wait for 2 us;
    -- Time out an incomplete replay.
    a_watchdog : assert false report "Memory test timeout" severity failure;
    wait;
  end process p_timeout;

  -- Keep one physical slot reserved for simultaneous replacement.
  u_dut : pu_riscv_ram_queue
    generic map (
      DEPTH => 4,
      DBITS => XLEN
    )
    port map (
      clk_i          => clk,
      rst_ni         => rst_n,
      ena_i          => enable,
      clr_i          => clear,
      we_i           => push,
      re_i           => pop,
      d_i            => data_in,
      q_o            => data_out,
      empty_o        => empty,
      full_o         => full,
      almost_empty_o => open,
      almost_full_o  => open
    );

  -- Only this process owns the predictor and its coverage counters.
  p_replay : process is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Verification state owned by this scenario.
    variable model : fifo_state_t := ((others => (others => '0')), 0, 0, (others => 0));
    -- Current queue operation.
    variable action : action_t;
    -- Word offered during the current transfer.
    variable packet : word_t;
    -- Sample and transaction index from the output.
    variable observed : response_t;
  begin
    wait until rising_edge(clk);
    wait for 1 ns;
    -- Reset must establish an empty queue.
    a_reset : assert empty = '1' and full = '0' report "FIFO reset failed" severity failure;
    rst_n <= '1';
    for step in FIFO_REPLAY'range loop
      wait until falling_edge(clk);
      action  := FIFO_REPLAY(step);
      packet  := x"BD19284000000000" or std_logic_vector(to_unsigned(step, 64));
      data_in <= packet(XLEN - 1 downto 0);
      push    <= '0';
      pop     <= '0';
      clear   <= '0';
      enable  <= '1';
      case action is
        when NO_CHANGE =>
          null;
        when BLOCKED_PUSH =>
          enable <= '0';
          push   <= '1';
        when FLUSH =>
          clear       <= '1';
          model.count := 0;
          model.first := 0;
        when ENQUEUE | DEQUEUE | REPLACE_HEAD =>
          if action /= ENQUEUE then
            -- A model read requires an existing entry.
            a_nonempty : assert model.count > 0 report "Invalid replay pop" severity failure;
            pop         <= '1';
            model.first := (model.first + 1) mod 3;
            model.count := model.count - 1;
          end if;
          if action /= DEQUEUE then
            -- A model write requires an available slot.
            a_space : assert model.count < 3 report "Invalid replay push" severity failure;
            push                                             <= '1';
            model.storage((model.first + model.count) mod 3) := packet;
            model.count                                      := model.count + 1;
          end if;
      end case;
      wait until rising_edge(clk);
      wait for 1 ns;
      -- The empty flag tracks zero occupancy.
      a_empty : assert (model.count = 0 and empty = '1') or (model.count > 0 and empty = '0')
        report "Incorrect empty flag" severity failure;
      -- Three valid entries consume the usable capacity.
      a_full : assert (model.count = 3 and full = '1') or (model.count < 3 and full = '0')
        report "Incorrect full flag" severity failure;
      if model.count > 0 then
        observed                            := (step, (others => '0'));
        observed.payload(XLEN - 1 downto 0) := data_out;
        compare_response((step, model.storage(model.first)), observed, XLEN);
      end if;
      model.hits(action) := model.hits(action) + 1;
    end loop;
    for event in action_t loop
      -- Every required operation must have been exercised.
      a_coverage : assert model.hits(event) > 0 report "Missing FIFO action" severity failure;
    end loop;
    -- Check completion after the final transaction.
    a_drain : assert model.count = 0 report "FIFO did not drain" severity failure;
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_replay;

end architecture test;
