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
--              VHDL procedures / TileLink                                    --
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
  use std.textio.all;
  use work.peripheral_types_model_pkg.all;

-- Replay one completed tasks run. The trace has already crossed the clock boundary.
package peripheral_procedures_pkg is

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Keep the interface file-based so a single test can replay every bus.
  procedure replay_trace (
    -- Captured trace stream.
    file stream : text;
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Bus identifier for the final summary.
    constant BUS_NAME : in string
  );

end package peripheral_procedures_pkg;

package body peripheral_procedures_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Check linear execution only across consecutive cycles. Missing cycles may
  -- contain exceptions, pipeline flushes, stalls or debugger transitions.
  pure function is_linear (
    -- Captured instruction or terminal event.
    constant ITEM : retire_t
  ) return boolean is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    case ITEM.instr(6 downto 0) is
      when "0010011" | "0110011" | "0011011" | "0111011" | "0110111" | "0010111" =>
        return true;
      when others =>
        return false;
    end case;
  end function is_linear;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Sample exactly one trace entry before evaluating its contents.
  procedure drive_sample (
    -- Captured trace stream.
    file stream : text;
    -- Record decoded from the current input line.
    variable item : out retire_t
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    read_retire(stream, item);
  end procedure drive_sample;

  -- Count only committed instructions and check the mandatory terminal event.

  procedure monitor_sample (
    -- Accumulate coverage and cycle history.
    variable sb : inout scoreboard_t;
    -- Captured instruction or terminal event.
    constant ITEM : in retire_t
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    observe(sb, ITEM);

    if ITEM.status = x"00000000" then
      assert ITEM.instr(15 downto 0) /= x"0000" and ITEM.instr /= x"FFFFFFFF"
        report "Illegal instruction at cycle " & positive'image(ITEM.cycle) severity failure;
    end if;
  end procedure monitor_sample;

  -- Compare the fall-through address with the next observed program counter.

  procedure check_transition (
    -- Earlier instruction and next observed event.
    constant PRIOR : in retire_t;
    -- Event immediately following the candidate instruction.
    constant ITEM : in retire_t;
    -- Count of linear transitions compared.
    variable checked : inout natural
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if ITEM.status = x"00000000" and ITEM.cycle - PRIOR.cycle = 1 and is_linear(PRIOR) then
      assert unsigned(ITEM.pc) = unsigned(PRIOR.pc) + 4
        report "Unexpected fall-through PC at cycle " & positive'image(ITEM.cycle) severity failure;
      checked := checked + 1;
    end if;
  end procedure check_transition;

  -- Consume the entire stream even after tohost to catch duplicate completions.

  procedure replay_trace (
    -- Captured trace stream.
    file stream : text;
    -- Bus identifier for the final summary.
    constant BUS_NAME : in string
  ) is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- All history belongs to this invocation.
    variable sb      : scoreboard_t := EMPTY_SCOREBOARD;
    variable prior   : retire_t;
    variable item    : retire_t;
    variable checked : natural      := 0;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    while not endfile(stream) loop
      drive_sample(stream, item);

      if sb.last_cycle > 0 then
        check_transition(prior, item, checked);
      end if;

      monitor_sample(sb, item);
      prior := item;
    end loop;
    check_complete(sb);
    report BUS_NAME & " fall-through checks " & natural'image(checked);
  end procedure replay_trace;

end package body peripheral_procedures_pkg;
