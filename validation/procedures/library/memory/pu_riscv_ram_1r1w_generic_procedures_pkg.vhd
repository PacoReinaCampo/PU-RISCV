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
--              pu riscv memory procedures pkg                                --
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
  use ieee.numeric_std.all;

-- Independent directed scenarios for the RAM and FIFO interfaces.
package pu_riscv_ram_1r1w_generic_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Check read latency, collisions, byte selection and address isolation.
  procedure exercise_ram (
    -- The single-port devices use active-low write and lane strobes.
    constant DUAL_PORT : in boolean;
    -- The dual-port wrapper forwards the bytes of a colliding write.
    constant BYPASS : in boolean;
    -- Reserve full-word forwarding for targets without byte-lane bypass.
    constant FULL_BYPASS : in boolean;
    -- Clock and reset used by this instance.
    signal clk   : in  std_logic;
    signal rst_n : out std_logic;
    -- Independent write and read addresses for the dual-port configuration.
    signal addr      : out std_logic_vector(2 downto 0);
    signal read_addr : out std_logic_vector(2 downto 0);
    -- Controls and input data sampled on the next rising edge.
    signal we  : out std_logic;
    signal be  : out std_logic_vector;
    signal din : out std_logic_vector;
    -- Registered memory response.
    signal dout : in std_logic_vector
  );

  -- Check ordering, occupancy, disabled transfers, replacement and flush.
  procedure exercise_queue (
    -- Clock and asynchronous reset.
    signal clk   : in  std_logic;
    signal rst_n : out std_logic;
    -- Transaction controls sampled on each rising edge.
    signal clear  : out std_logic;
    signal enable : out std_logic;
    signal push   : out std_logic;
    signal pop    : out std_logic;
    -- Word to enqueue and head of the queue.
    signal payload : out std_logic_vector;
    signal head    : in  std_logic_vector;
    -- Occupancy flags for the four-slot configuration.
    signal empty        : in std_logic;
    signal full         : in std_logic;
    signal almost_empty : in std_logic;
    signal almost_full  : in std_logic
  );
end package pu_riscv_ram_1r1w_generic_procedures_pkg;

package body pu_riscv_ram_1r1w_generic_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Sample after the synchronous storage and any forwarding mux settle.
  procedure monitor_edge (
    -- Clock for the active interface.
    signal clk : in std_logic
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    wait until rising_edge(clk) for 20 ns;
    -- Read data becomes valid after the rising edge.
    a_sample_edge : assert rising_edge(clk) report "Missing memory sampling edge" severity failure;
    wait for 1 ns;
  end procedure monitor_edge;

  -- Reject unknowns as well as binary mismatches.
  procedure check_word (
    -- Context for the first incorrect response.
    constant TEST_NAME : in string;
    -- Independently calculated reference word.
    constant EXPECTED : in std_logic_vector;
    -- Stable output pins of the selected memory.
    constant ACTUAL : in std_logic_vector
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    -- Reject unknown levels before comparing the data.
    a_payload : assert not is_x(ACTUAL) and ACTUAL = EXPECTED
      report TEST_NAME & " expected " & to_hstring(EXPECTED) & " observed " & to_hstring(ACTUAL)
      severity failure;
  end procedure check_word;

  -- Drive each request half a period before the active edge.
  procedure exercise_ram (
    -- The single-port devices use active-low write and lane strobes.
    constant DUAL_PORT : in boolean;
    -- The dual-port wrapper forwards the bytes of a colliding write.
    constant BYPASS : in boolean;
    -- Reserve full-word forwarding for targets without byte-lane bypass.
    constant FULL_BYPASS : in boolean;
    -- Clock and reset used by this instance.
    signal clk   : in  std_logic;
    signal rst_n : out std_logic;
    -- Independent write and read addresses for the dual-port configuration.
    signal addr      : out std_logic_vector(2 downto 0);
    signal read_addr : out std_logic_vector(2 downto 0);
    -- Controls and input data sampled on the next rising edge.
    signal we  : out std_logic;
    signal be  : out std_logic_vector;
    signal din : out std_logic_vector;
    -- Registered memory response.
    signal dout : in std_logic_vector
  ) is
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Addresses at the lower and upper bounds of the test RAM.
    constant LOW_ADDR  : std_logic_vector(2 downto 0) := "000";
    constant HIGH_ADDR : std_logic_vector(2 downto 0) := "111";

    ----------------------------------------------------------------------------
    -- Types
    ----------------------------------------------------------------------------
    -- Restrict the reference values to the active word and byte ranges.

    subtype word_t is std_logic_vector(dout'length - 1 downto 0);

    -- Each bit represents a byte lane in the selected word.

    subtype mask_t is std_logic_vector(dout'length / 8 - 1 downto 0);

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Local variables keep dynamically sized patterns stable across waits in XSim 2022.2.
    -- Patterns differ in every lane to expose misplaced or dropped enables.
    variable first_word : word_t := (others => '0');
    variable last_word  : word_t := (others => '1');
    variable all_bytes  : mask_t := (others => '1');
    variable no_bytes   : mask_t := (others => '0');
    -- Golden contents of address zero, initially written in full.
    variable reference : word_t := first_word;
    -- One selected byte lane per mask test.
    variable selected : mask_t;
    -- Number of responses checked, excluding uninitialized reads.
    variable checks : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Convert logical write intent to the physical control polarity.
    procedure drive_ram (
      -- Address of the target word.
      constant TARGET : in std_logic_vector(2 downto 0);
      -- Address of the word to read in parallel.
      constant SOURCE : in std_logic_vector(2 downto 0);
      -- High for a logical write request.
      constant WRITE_REQ : in std_logic;
      -- Logical byte enables before pin polarity conversion.
      constant MASK : in mask_t;
      -- Write data offered to the RAM.
      constant VALUE : in word_t
    ) is
    begin
      wait until falling_edge(clk) for 20 ns;
      -- Only the falling edge opens a stable request interval.
      a_drive_edge : assert falling_edge(clk) report "Missing RAM drive edge" severity failure;
      addr      <= TARGET;
      read_addr <= SOURCE;
      din       <= VALUE;
      if DUAL_PORT then
        we <= WRITE_REQ;
        be <= MASK;
      else
        we <= not WRITE_REQ;
        be <= not MASK;
      end if;
      monitor_edge(clk);
    end procedure drive_ram;

    -- Count only responses that have been compared against an explicit value.
    procedure expect_ram (
      -- Required word at this sampling edge.
      constant EXPECTED : in word_t
    ) is
    begin
      check_word("RAM response " & natural'image(checks + 1), EXPECTED, dout);
      checks := checks + 1;
    end procedure expect_ram;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    monitor_edge(clk);
    rst_n <= '1';
    drive_ram(LOW_ADDR, LOW_ADDR, '1', all_bytes, first_word);
    drive_ram(HIGH_ADDR, LOW_ADDR, '1', all_bytes, last_word);
    if DUAL_PORT then
      expect_ram(first_word);
    end if;
    drive_ram(HIGH_ADDR, HIGH_ADDR, '0', all_bytes, first_word);
    expect_ram(last_word);

    -- Walk each lane at a colliding address and verify the committed value.
    for lane in mask_t'range loop
      selected       := no_bytes;
      selected(lane) := '1';
      drive_ram(LOW_ADDR, LOW_ADDR, '1', selected, last_word);
      if not BYPASS then
        expect_ram(reference);
      end if;
      reference(8 * lane + 7 downto 8 * lane) := (others => '1');
      if FULL_BYPASS then
        expect_ram(last_word);
      elsif BYPASS then
        expect_ram(reference);
      end if;
      drive_ram(LOW_ADDR, LOW_ADDR, '0', all_bytes, first_word);
      expect_ram(reference);
    end loop;
    -- Separate the immediate collision result from stored data.
    drive_ram(LOW_ADDR, LOW_ADDR, '1', no_bytes, first_word);
    if FULL_BYPASS then
      expect_ram(first_word);
    else
      expect_ram(reference);
    end if;
    drive_ram(LOW_ADDR, LOW_ADDR, '0', all_bytes, first_word);
    expect_ram(reference);
    drive_ram(LOW_ADDR, LOW_ADDR, '1', all_bytes, first_word);
    if BYPASS then
      expect_ram(first_word);
    else
      expect_ram(reference);
    end if;
    drive_ram(LOW_ADDR, LOW_ADDR, '0', all_bytes, last_word);
    expect_ram(first_word);
    drive_ram(HIGH_ADDR, HIGH_ADDR, '0', all_bytes, first_word);
    expect_ram(last_word);
    -- Require every planned check before completion.
    a_complete : assert checks = 6 + 2 * mask_t'length + boolean'pos(DUAL_PORT)
      report "Incomplete RAM scenario" severity failure;
    report "PROCEDURES RAM responses " & natural'image(checks);
  end procedure exercise_ram;

  -- The fourth entry is reserved, leaving capacity for three data words.
  procedure exercise_queue (
    -- Clock and asynchronous reset.
    signal clk   : in  std_logic;
    signal rst_n : out std_logic;
    -- Transaction controls sampled on each rising edge.
    signal clear  : out std_logic;
    signal enable : out std_logic;
    signal push   : out std_logic;
    signal pop    : out std_logic;
    -- Word to enqueue and head of the queue.
    signal payload : out std_logic_vector;
    signal head    : in  std_logic_vector;
    -- Occupancy flags for the four-slot configuration.
    signal empty        : in std_logic;
    signal full         : in std_logic;
    signal almost_empty : in std_logic;
    signal almost_full  : in std_logic
  ) is
    ----------------------------------------------------------------------------
    -- Types
    ----------------------------------------------------------------------------
    -- Full-width payloads with distinguishable heads.

    subtype word_t is std_logic_vector(head'length - 1 downto 0);

    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- The four reference words distinguish FIFO ordering and clearing.
    constant FIRST_WORD  : word_t := (others => '1');
    constant SECOND_WORD : word_t := std_logic_vector(to_unsigned(1, word_t'length));
    constant THIRD_WORD  : word_t := std_logic_vector(to_unsigned(128, word_t'length));
    constant ZERO_WORD   : word_t := (others => '0');

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Check one response at reset and one after every driven request.
    variable checks : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Apply one operation to the FIFO without sampling during a delta cycle.
    procedure drive_queue (
      -- Synchronous flush takes priority over admission.
      constant FLUSH : in std_logic;
      -- Transfer gate for both ports.
      constant ACTIVE : in std_logic;
      -- Input and output requests.
      constant ENQUEUE : in std_logic;
      constant DEQUEUE : in std_logic;
      -- Word presented at the input.
      constant VALUE : in word_t
    ) is
    begin
      wait until falling_edge(clk) for 20 ns;
      -- Only the falling edge opens a stable request interval.
      a_drive_edge : assert falling_edge(clk) report "Missing FIFO drive edge" severity failure;
      clear   <= FLUSH;
      enable  <= ACTIVE;
      push    <= ENQUEUE;
      pop     <= DEQUEUE;
      payload <= VALUE;
      monitor_edge(clk);
    end procedure drive_queue;

    -- Compare occupancy with the directed sequence, independently of DUT flags.
    procedure expect_queue (
      -- Expected number of live words after this transfer.
      constant OCCUPANCY : in natural;
      -- Expected oldest word when the queue is nonempty.
      constant EXPECTED : in word_t
    ) is
    begin
      if OCCUPANCY = 0 then
        -- The last transfer empties the queue.
        a_drained : assert empty = '1' and almost_empty = '1' report "FIFO did not drain" severity failure;
      else
        -- A valid head must remain visible.
        a_head : assert empty = '0' and almost_empty = '0' report "Missing FIFO head" severity failure;
        check_word("FIFO response " & natural'image(checks + 1), EXPECTED, head);
      end if;
      if OCCUPANCY = 3 then
        -- The final slot asserts both high occupancy flags.
        a_saturated : assert full = '1' and almost_full = '1' report "Missing FIFO full indication" severity failure;
      else
        -- Remaining capacity keeps the full flag inactive.
        a_space : assert full = '0' and almost_full = '0' report "Premature FIFO full indication" severity failure;
      end if;
      checks := checks + 1;
    end procedure expect_queue;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    monitor_edge(clk);
    expect_queue(0, ZERO_WORD);
    rst_n <= '1';
    drive_queue('0', '0', '1', '0', THIRD_WORD);
    expect_queue(0, ZERO_WORD);
    drive_queue('0', '1', '1', '0', FIRST_WORD);
    expect_queue(1, FIRST_WORD);
    drive_queue('0', '1', '1', '0', SECOND_WORD);
    expect_queue(2, FIRST_WORD);
    drive_queue('0', '1', '1', '0', THIRD_WORD);
    expect_queue(3, FIRST_WORD);
    -- Reject overflow without displacing any queued word.
    drive_queue('0', '1', '1', '0', ZERO_WORD);
    expect_queue(3, FIRST_WORD);
    drive_queue('0', '0', '0', '1', ZERO_WORD);
    expect_queue(3, FIRST_WORD);
    drive_queue('0', '1', '0', '1', ZERO_WORD);
    expect_queue(2, SECOND_WORD);
    drive_queue('0', '1', '1', '1', FIRST_WORD);
    expect_queue(2, THIRD_WORD);
    drive_queue('0', '1', '0', '1', ZERO_WORD);
    expect_queue(1, FIRST_WORD);
    drive_queue('0', '1', '0', '1', ZERO_WORD);
    expect_queue(0, ZERO_WORD);
    -- A rejected empty pop must not cancel the simultaneous push.
    drive_queue('0', '1', '0', '1', ZERO_WORD);
    expect_queue(0, ZERO_WORD);
    drive_queue('0', '1', '1', '1', SECOND_WORD);
    expect_queue(1, SECOND_WORD);
    drive_queue('1', '0', '1', '0', THIRD_WORD);
    expect_queue(0, ZERO_WORD);
    -- Require every planned check before completion.
    a_complete : assert checks = 14 report "Incomplete FIFO scenario" severity failure;
    report "PROCEDURES FIFO responses " & natural'image(checks);
  end procedure exercise_queue;

end package body pu_riscv_ram_1r1w_generic_procedures_pkg;
