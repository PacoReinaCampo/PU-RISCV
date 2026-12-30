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
--              Bus interface - Model package                                 --
--              VHDL types / AHB4                                             --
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
  use work.peripheral_types_model_pkg.all;

-- Wrapper coverage combines processor retirements with accepted debug writes.
package pu_riscv_module_pkg is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Count commands observed at the wrapper boundary, not requests issued.

  type module_scoreboard_t is record
    -- Check processor events and accepted debug writes independently.
    cpu          : scoreboard_t;
    debug_writes : natural;
  end record;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Initialize the two independent observation paths.
  constant EMPTY_MODULE : module_scoreboard_t := (EMPTY_SCOREBOARD, 0);

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Consume exactly one positive decimal command count.
  procedure check_debug (
    file stream : text;
    -- Accumulate observations and coverage for this replay.
    variable sb : inout module_scoreboard_t
  );

  -- The wrapper must preserve the processor boot address.
  procedure check_module (
    -- Accumulate observations and coverage for this replay.
    variable sb : inout module_scoreboard_t;
    -- Current event from the captured stream.
    constant ITEM : in retire_t
  );
end package pu_riscv_module_pkg;

package body pu_riscv_module_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Reject empty, truncated, nondecimal and multi-line debug traces.
  procedure check_debug (
    file stream : text;
    -- Accumulate observations and coverage for this replay.
    variable sb : inout module_scoreboard_t
  ) is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The trace producer writes one unpadded decimal count.
    variable row    : line;
    variable ok     : boolean;
    variable writes : integer;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not endfile(stream) report "Missing debug count" severity failure;
    readline(stream, row);
    assert row.all'length > 0 report "Empty debug count" severity failure;
    for pos in row.all'range loop
      assert row(pos) >= '0' and row(pos) <= '9'
        report "Invalid decimal debug count" severity failure;
    end loop;
    read(row, writes, ok);
    assert ok and writes > 0 report "No accepted debug writes" severity failure;
    assert endfile(stream) report "Extra debug trace line" severity failure;
    deallocate(row);
    sb.debug_writes := writes;
  end procedure check_debug;

  -- Verify processor traffic independently of debug traffic.
  procedure check_module (
    -- Accumulate observations and coverage for this replay.
    variable sb : inout module_scoreboard_t;
    -- Current event from the captured stream.
    constant ITEM : in retire_t
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if sb.cpu.hits(RETIREMENT) = 0 then
      assert ITEM.status = x"00000000" and ITEM.pc = x"0000000080000000"
        report "Module did not retire at the boot PC" severity failure;
    end if;
    observe(sb.cpu, ITEM);
  end procedure check_module;

end package body pu_riscv_module_pkg;
