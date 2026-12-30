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
--              Bus interface - Verification model                            --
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
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library std;
  use std.textio.all;
  use work.peripheral_types_model_pkg.all;

-- Replay the AHB4 processor's ordered retirement stream.

entity peripheral_types_model is
  generic (
    -- Path to the ordered retirement and completion records.
    TRACE_FILE : string := "retire.log"
  );
end entity peripheral_types_model;

-- Read and validate the captured workload in a single simulation process.

architecture replay of peripheral_types_model is

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Own the scoreboard locally so concurrent tests cannot share state.
  p_check_trace : process
    ----------------------------------------------------------------------------
    -- Files
    ----------------------------------------------------------------------------
    -- File records are observed in their original cycle order.
    file stream : text open read_mode is TRACE_FILE;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Current record and cumulative event counts.
    variable item : retire_t;
    variable sb   : scoreboard_t := EMPTY_SCOREBOARD;
  begin
    while not endfile(stream) loop
      read_retire(stream, item);
      observe(sb, item);
    end loop;
    file_close(stream);
    check_complete(sb);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_check_trace;

end architecture replay;
