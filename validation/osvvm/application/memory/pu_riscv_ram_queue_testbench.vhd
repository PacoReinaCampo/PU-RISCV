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
--              OSVVM                                                         --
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

library osvvm;
  use osvvm.AlertLogPkg.all;
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;
  use osvvm.RandomPkg.all;
  use work.pu_riscv_ram_queue_osvvm_pkg.all;

-- Exercise the selected memory with reproducible word and mask patterns.
entity pu_riscv_ram_queue_testbench is
  generic (
    -- Payload width in bits.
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
  -- Observe settled values one nanosecond after each rising edge.
  signal clk : std_logic := '0';

  -- Active-low device reset.
  signal rst_n : std_logic := '0';

  -- Request data, driven on the falling edge.
  signal din : std_logic_vector(XLEN - 1 downto 0) := (others => '0');

  -- Registered data response.
  signal dout : std_logic_vector(XLEN - 1 downto 0);

  -- Synchronous queue controls.
  signal enable   : std_logic := '0';
  signal clear    : std_logic := '0';
  signal push_req : std_logic := '0';
  signal pop_req  : std_logic := '0';

  -- Empty, full, almost empty and almost full in descending significance.
  signal flags : std_logic_vector(3 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  drive_clock : clk <= not clk after 5 ns;
  -- Instantiate only the selected memory with the active data width.
  u_dut : pu_riscv_ram_queue
    generic map (
      DEPTH                 => 4,
      DBITS                 => XLEN,
      ALMOST_FULL_THRESHOLD => 4
    )
    port map (
      rst_ni         => rst_n,
      clk_i          => clk,
      ena_i          => enable,
      clr_i          => clear,
      we_i           => push_req,
      re_i           => pop_req,
      d_i            => din,
      q_o            => dout,
      empty_o        => flags(3),
      full_o         => flags(2),
      almost_empty_o => flags(1),
      almost_full_o  => flags(0)
    );

  -- The ordered response stream includes disabled requests and a simultaneous swap.
  p_scenario : process is
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Cleared entries must return zero data.
    constant ZERO_WORD : std_logic_vector(XLEN - 1 downto 0) := (others => '0');

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Independent expected data queue and operation coverage.
    variable model : monitor_t;
    -- Generate distinct payloads using a fixed seed.
    variable random_data : RandomPType;
    variable first       : std_logic_vector(XLEN - 1 downto 0);
    variable second      : std_logic_vector(XLEN - 1 downto 0);
    variable third       : std_logic_vector(XLEN - 1 downto 0);
    variable fourth      : std_logic_vector(XLEN - 1 downto 0);

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Control bits encode enable, clear, push and pop respectively.
    procedure step (
      -- Operation credited after checking the response.
      constant OP : in operation_t;
      -- Requested enable, clear, push and pop bits.
      constant CONTROL : in std_logic_vector(3 downto 0);
      -- Data offered at the FIFO input.
      constant INPUT_WORD : in std_logic_vector(XLEN - 1 downto 0);
      -- Predicted queue head.
      constant EXPECTED : in std_logic_vector(XLEN - 1 downto 0);
      -- Expected empty, full and watermark flags.
      constant STATUS : in std_logic_vector(3 downto 0)
    ) is
    begin
      predict(model, EXPECTED);
      wait until falling_edge(clk);
      enable   <= CONTROL(3);
      clear    <= CONTROL(2);
      push_req <= CONTROL(1);
      pop_req  <= CONTROL(0);
      din      <= INPUT_WORD;
      wait until rising_edge(clk);
      wait for 1 ns;
      AffirmIf(flags = STATUS, "FIFO status after " & operation_t'image(OP));
      observe(model, OP, dout);
    end procedure step;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    -- Only the two architectural widths have expected values.
    a_width : assert XLEN = 32 or XLEN = 64 report "Unsupported FIFO width" severity failure;
    initialize(model, RESET_STATE, FLUSH);
    random_data.InitSeed(24120);
    first  := random_data.RandSlv(XLEN);
    second := not first;
    third  := first xor std_logic_vector(to_unsigned(1, XLEN));
    fourth := not third;
    step(RESET_STATE, "0000", ZERO_WORD, ZERO_WORD, "1010");
    rst_n  <= '1';
    step(DISABLED, "0010", first, ZERO_WORD, "1010");
    step(ENQUEUE, "1010", first, first, "0000");
    step(ENQUEUE, "1010", second, first, "0000");
    step(SATURATED, "1010", third, first, "0101");
    step(DISABLED, "0001", ZERO_WORD, first, "0101");
    step(REPLACE_HEAD, "1011", fourth, second, "0101");
    step(DEQUEUE, "1001", ZERO_WORD, third, "0000");
    step(DEQUEUE, "1001", ZERO_WORD, fourth, "0000");
    step(DEQUEUE, "1001", ZERO_WORD, ZERO_WORD, "1010");
    step(ENQUEUE, "1011", third, third, "0000");
    step(FLUSH, "1110", first, ZERO_WORD, "1010");
    complete(model, 12, XLEN);
    wait;
  end process p_scenario;

  -- Bound the test even if a clock or transaction is lost.
  p_timeout : process is
  begin
    wait for 5 us;
    -- Bound the scenario if progress stops.
    a_timeout : assert false report "OSVVM memory timeout" severity failure;
    wait;
  end process p_timeout;

end architecture test;
