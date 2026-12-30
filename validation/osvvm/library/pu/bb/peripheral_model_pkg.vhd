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
--              OSVVM / BackBone                                              --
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

library osvvm;
  use osvvm.AlertLogPkg.all;
  use work.peripheral_types_model_pkg.all;
  use work.peripheral_osvvm_model_pkg.all;

-- Apply the MODULE contract to one deterministic regression.
package pu_riscv_osvvm_module_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Read the observation files from the simulation working directory.
  procedure verify_module (
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Path to the captured event stream.
    constant TRACE_FILE : in string;
    -- Path to the wrapper debug activity count.
    constant DEBUG_FILE : in string
  );
end package pu_riscv_osvvm_module_pkg;

package body pu_riscv_osvvm_module_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- An incomplete or malformed stream must never reach the pass marker.
  procedure verify_module (
    -- Path to the captured event stream.
    constant TRACE_FILE : in string;
    -- Path to the wrapper debug activity count.
    constant DEBUG_FILE : in string
  ) is
    ----------------------------------------------------------------------------
    -- Files
    ----------------------------------------------------------------------------
    file stream : text open read_mode is TRACE_FILE;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The initial instruction must retire at the zero-extended reset vector.
    variable first : retire_t;

    ----------------------------------------------------------------------------
    -- Files
    ----------------------------------------------------------------------------
    -- The wrapper exports one decimal count of accepted debug writes.
    file debug_stream : text open read_mode is DEBUG_FILE;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Decode the single decimal count emitted by the wrapper monitor.
    variable row    : line;
    variable writes : integer;
    variable ok     : boolean;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not endfile(stream) report "Missing boot instruction" severity failure;
    read_retire(stream, first);
    file_close(stream);
    AffirmIf(first.status = x"00000000" and first.pc = x"0000000080000000",
             "First retirement must match the boot PC");
    assert not endfile(debug_stream) report "Missing debug count" severity failure;
    readline(debug_stream, row);
    assert row.all'length > 0 report "Blank debug count" severity failure;
    for pos in row.all'range loop
      assert row(pos) >= '0' and row(pos) <= '9'
        report "Invalid decimal debug count" severity failure;
    end loop;
    read(row, writes, ok);
    assert ok report "Malformed debug count" severity failure;
    deallocate(row);
    AffirmIf(writes > 0, "Module must accept debug writes");
    AffirmIf(endfile(debug_stream), "Unexpected additional debug records");
    -- Include these level-specific affirmations in the PU completion gate.
    verify_retirement(TRACE_FILE);
  end procedure verify_module;

end package body pu_riscv_osvvm_module_pkg;
