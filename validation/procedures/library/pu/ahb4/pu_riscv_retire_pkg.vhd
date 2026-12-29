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
--              Instruction retirement package                                --
--              VHDL procedures / AHB4                                        --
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
  use std.textio.all;

-- Shared by the six PU bus fixtures. The column widths are independent of XLEN.
package peripheral_types_model_pkg is

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- One line represents either a retired instruction or a completed tohost write.
  type retire_t is record
    -- Sample cycle, program counter, instruction and terminal status.
    cycle  : positive;
    pc     : std_logic_vector(63 downto 0);
    instr  : std_logic_vector(31 downto 0);
    status : std_logic_vector(31 downto 0);
  end record;

  -- Both event kinds must occur before a test can pass.

  type event_t is (RETIREMENT, COMPLETION);

  -- Count each kind of record separately.

  type coverage_t is array (event_t) of natural;

  -- A single replay process owns the ordering and coverage state.

  type scoreboard_t is record
    -- Remember the last accepted timestamp and event counts.
    last_cycle : natural;
    hits       : coverage_t;
  end record;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Start at cycle zero with no observed events.
  constant EMPTY_SCOREBOARD : scoreboard_t := (0, (others => 0));

  -- The terminal record carries a successful status and no instruction.
  constant SUCCESS : retire_t := (1, (others => '0'), (others => '0'), x"00000001");

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Decode exactly four fields, rejecting any unknown or truncated digit.
  procedure read_retire (
    -- Source stream.
    file stream : text;
    -- Record decoded from this line.
    variable item : out retire_t
  );
  -- Compare observations against ordering, alignment and termination requirements.

  procedure observe (
    -- Accumulate ordering and coverage state.
    variable sb : inout scoreboard_t;
    -- Current processor event.
    constant ITEM : in retire_t
  );
  -- Check that all expected event classes have been covered at end of file.

  procedure check_complete (
    -- Final ordering and coverage state.
    constant SB : in scoreboard_t
  );

end package peripheral_types_model_pkg;

package body peripheral_types_model_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Whitespace is permitted between columns, never inside a number.
  function is_space (
    -- Current character in the trace line.
    c : character
  ) return boolean is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    return c = ' ' or c = ht or c = cr;
  end function is_space;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Check tokens before HREAD so nonbinary logic values cannot be accepted.
  procedure read_retire (
    -- Source stream.
    file stream : text;
    -- Record decoded from this line.
    variable item : out retire_t
  ) is

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- TextIO owns the input line until it has been consumed.
    variable row   : line;
    variable ok    : boolean;
    variable stamp : integer;
    -- The decimal timestamp is followed by fixed-width hexadecimal fields.
    variable field  : natural := 0;
    variable digits : natural := 0;

  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    readline(stream, row);

    for pos in row.all'range loop
      if is_space(row(pos)) then
        digits := 0;
      else
        if digits = 0 then
          field := field + 1;
        end if;
        digits := digits + 1;
        assert field <= 4 and
          ((row(pos) >= '0' and row(pos) <= '9') or
           (field > 1 and ((row(pos) >= 'a' and row(pos) <= 'f') or
                           (row(pos) >= 'A' and row(pos) <= 'F'))))
          report "Invalid retirement trace character or trailing field" severity failure;
        if pos = row.all'high or is_space(row(pos + 1)) then
          assert field = 1 or (field = 2 and digits = 16) or (field >= 3 and digits = 8)
            report "Incorrect retirement trace field width" severity failure;
        end if;
      end if;
    end loop;

    assert field = 4 report "Incomplete retirement trace record" severity failure;
    read(row, stamp, ok);
    assert ok and stamp > 0 report "Cycle must be positive" severity failure;
    item.cycle := stamp;
    hread(row, item.pc, ok);
    assert ok report "Malformed program counter" severity failure;
    hread(row, item.instr, ok);
    assert ok report "Malformed instruction" severity failure;
    hread(row, item.status, ok);
    assert ok report "Malformed tohost status" severity failure;
    deallocate(row);
  end procedure read_retire;

  -- Match the terminal event independently of the trace producer.

  procedure observe (
    -- Accumulate ordering and coverage state.
    variable sb : inout scoreboard_t;
    -- Current processor event.
    constant ITEM : in retire_t
  ) is

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The observed status selects a mutually exclusive coverage bin.
    variable kind : event_t;

  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert sb.hits(COMPLETION) = 0 report "Record after tohost" severity failure;
    assert ITEM.cycle > sb.last_cycle report "Nonmonotonic retirement cycle" severity failure;

    if ITEM.status = x"00000000" then
      kind := RETIREMENT;
      assert ITEM.pc(0) = '0' report "Misaligned retirement PC" severity failure;
    else
      kind := COMPLETION;
      assert ITEM.pc = SUCCESS.pc and ITEM.instr = SUCCESS.instr and ITEM.status = SUCCESS.status
        report "Invalid tohost completion" severity failure;
    end if;

    sb.hits(kind) := sb.hits(kind) + 1;
    sb.last_cycle := ITEM.cycle;
  end procedure observe;

  -- Reject empty traces, premature completion and truncation.

  procedure check_complete (
    -- Final ordering and coverage state.
    constant SB : in scoreboard_t
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert SB.hits(RETIREMENT) > 0 report "No retired instruction" severity failure;
    assert SB.hits(COMPLETION) = 1 report "Missing tohost completion" severity failure;
    report "Retired instructions " & natural'image(SB.hits(RETIREMENT)) &
           ", completion cycle " & natural'image(SB.last_cycle);
  end procedure check_complete;

end package body peripheral_types_model_pkg;
