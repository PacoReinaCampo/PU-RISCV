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
--              VHDL procedures / Wishbone                                    --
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
  use work.peripheral_procedures_pkg.all;

-- Native procedures for the MODULE test.
package pu_riscv_module_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Read and validate all required observations.
  procedure check_module (
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Path to the ordered transaction capture.
    constant TRACE_PATH : in string;
    -- Path to the debug activity count.
    constant DEBUG_PATH : in string
  );
end package pu_riscv_module_procedures_pkg;

package body pu_riscv_module_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Validate the reset vector separately so the shared replay sees every record.
  procedure check_boot (
    -- First instruction after release of reset.
    constant TRACE_PATH : in string
  ) is
    ----------------------------------------------------------------------------
    -- Files
    ----------------------------------------------------------------------------
    -- Close and reopen the same capture before the full retirement check.
    file stream : text open read_mode is TRACE_PATH;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The first record must represent an instruction, never a status write.
    variable first : retire_t;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not endfile(stream) report "Missing boot instruction" severity failure;
    read_retire(stream, first);
    file_close(stream);
    assert first.status = x"00000000" and first.pc = x"0000000080000000"
      report "Unexpected reset vector " & to_hstring(first.pc) severity failure;
  end procedure check_boot;

  -- Reject missing, zero, signed, malformed or repeated debug counts.
  procedure check_debug (
    -- One decimal count of acknowledged debug writes.
    constant DEBUG_PATH : in string
  ) is
    ----------------------------------------------------------------------------
    -- Files
    ----------------------------------------------------------------------------
    file stream : text open read_mode is DEBUG_PATH;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Parse the complete line to prevent an accepted numeric prefix.
    variable row   : line;
    variable count : integer;
    variable ok    : boolean;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not endfile(stream) report "Missing debug count" severity failure;
    readline(stream, row);
    assert endfile(stream) report "Extra debug records" severity failure;
    file_close(stream);
    for pos in row.all'range loop
      assert row(pos) >= '0' and row(pos) <= '9'
        report "Expected a decimal debug count" severity failure;
    end loop;
    read(row, count, ok);
    deallocate(row);
    assert ok and count > 0 report "No acknowledged debug writes" severity failure;
    report "Acknowledged debug writes " & integer'image(count);
  end procedure check_debug;

  -- Process the complete run before the caller can report a pass.
  procedure check_module (
    -- Path to the ordered transaction capture.
    constant TRACE_PATH : in string;
    -- Path to the debug activity count.
    constant DEBUG_PATH : in string
  ) is
    ----------------------------------------------------------------------------
    -- Files
    ----------------------------------------------------------------------------
    -- Replay the entire capture, including the boot instruction and tohost.
    file stream : text;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    check_boot(TRACE_PATH);
    file_open(stream, TRACE_PATH, read_mode);
    replay_trace(stream, "MODULE");
    file_close(stream);
    check_debug(DEBUG_PATH);
  end procedure check_module;

end package body pu_riscv_module_procedures_pkg;
