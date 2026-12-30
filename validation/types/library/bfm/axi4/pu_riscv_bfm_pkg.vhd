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
--              Bus functional model package                                  --
--              VHDL types / AXI4                                             --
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

-- One record represents a completed read observed by the bus fixture.
package pu_riscv_bfm_pkg is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- The expected result comes from the independently driven test pattern.

  type response_t is record
    -- Response timestamp, address, predicted data and sampled data.
    cycle    : positive;
    address  : std_logic_vector(63 downto 0);
    expected : std_logic_vector(63 downto 0);
    actual   : std_logic_vector(63 downto 0);
  end record;

  -- Keep expected patterns immutable while the monitor records completed reads.

  subtype word_t is std_logic_vector(63 downto 0);

  -- Index the four distinct test addresses and their patterns.

  subtype slot_t is natural range 0 to 3;

  -- Store one distinct word per selected slot.

  type pattern_array_t is array (slot_t) of word_t;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Unique word patterns distinguish both address and data errors.
  constant PATTERNS : pattern_array_t := (x"01234567DEADBEEF", x"89ABCDEF12345678", x"CAFE3401ABCDEF00", x"55AA9944AA5566BB");

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- One owner records and checks responses in accepted request order.

  type direction_t is (STORE_WORD, FETCH_WORD);

  -- Keep each completed read at its original slot index.

  type responses_t is array (slot_t) of response_t;

  -- Both the address and data must change during the test.

  type variation_t is (ADDRESS_CHANGE, DATA_CHANGE);

  -- Track variation in both address and data fields.

  type coverage_t is array (variation_t) of boolean;

  -- The first sample anchors the two independent coverage checks.

  type bfm_scoreboard_t is record
    -- Reference response, timing, sample count and coverage state.
    first      : response_t;
    last_cycle : natural;
    samples    : natural;
    covered    : coverage_t;
  end record;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Initialize the counters before any response has been accepted.
  constant EMPTY_BFM : bfm_scoreboard_t := ((1, (others => '0'), (others => '0'), (others => '0')), 0, 0, (others => false));

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Compare a single read and update ordering and coverage.
  procedure check_response (
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate observations and coverage for this replay.
    variable sb : inout bfm_scoreboard_t;
    -- Current event from the captured stream.
    constant ITEM : in response_t
  );
end package pu_riscv_bfm_pkg;

package body pu_riscv_bfm_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Record only fully matched responses.
  procedure check_response (
    -- Accumulate observations and coverage for this replay.
    variable sb : inout bfm_scoreboard_t;
    -- Current event from the captured stream.
    constant ITEM : in response_t
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert ITEM.cycle > sb.last_cycle report "Nonmonotonic BFM cycle" severity failure;
    assert ITEM.expected = ITEM.actual
      report "BFM read mismatch at address " & to_hstring(ITEM.address) &
             " expected " & to_hstring(ITEM.expected) & " received " & to_hstring(ITEM.actual)
      severity failure;
    if sb.samples = 0 then
      sb.first := ITEM;
    end if;
    sb.covered(ADDRESS_CHANGE) := sb.covered(ADDRESS_CHANGE) or ITEM.address /= sb.first.address;
    sb.covered(DATA_CHANGE)    := sb.covered(DATA_CHANGE) or ITEM.actual /= sb.first.actual;
    sb.last_cycle              := ITEM.cycle;
    sb.samples                 := sb.samples + 1;
  end procedure check_response;

end package body pu_riscv_bfm_pkg;
