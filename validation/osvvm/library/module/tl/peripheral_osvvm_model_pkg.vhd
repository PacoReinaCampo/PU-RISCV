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
--              OSVVM / TileLink                                              --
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
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;
  use work.peripheral_types_model_pkg.all;

-- One checker consumes the same accepted writeback stream for every PU bus.
package peripheral_osvvm_model_pkg is

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Check event ordering, coverage and terminal status with OSVVM.
  procedure verify_retirement (
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Path to the captured processor trace.
    constant TRACE_FILE : in string
  );

end package peripheral_osvvm_model_pkg;

package body peripheral_osvvm_model_pkg is

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Replay captures the DUT clock count, so file IO adds no simulated latency.
  procedure verify_retirement (
    -- Path to the captured processor trace.
    constant TRACE_FILE : in string
  ) is
    ----------------------------------------------------------------------------
    -- Files
    ----------------------------------------------------------------------------
    file stream : text open read_mode is TRACE_FILE;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The bus monitor emits a single accepted status after the last instruction.
    variable item           : retire_t;
    variable previous_cycle : natural := 0;
    variable retired        : natural := 0;
    variable completed      : boolean := false;
    -- These independent goals require both retirement and successful completion.
    variable events          : CoverageIDType;
    variable expected_status : ScoreboardIDType;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    events          := NewID("CPU events");
    AddBins(events, "retirement", GenBin(0));
    AddBins(events, "successful completion", GenBin(1));
    expected_status := NewID("Expected tohost");
    Push(expected_status, 1);
    while not endfile(stream) loop
      read_retire(stream, item);
      AffirmIf(not completed, "Unexpected record after tohost");
      AffirmIf(item.cycle > previous_cycle, "Retirement cycles must increase");
      previous_cycle := item.cycle;

      if item.status = x"00000000" then
        AffirmIf(item.pc(0) = '0', "Retired PC must be aligned");
        retired := retired + 1;
        ICover(events, 0);
      elsif not completed then
        AffirmIf(item.pc = x"0000000000000000" and item.instr = x"00000000",
                 "Terminal record must contain no instruction");
        AffirmIf(retired > 0, "At least one instruction must retire before tohost");
        if item.status = x"00000001" then
          Check(expected_status, 1);
          ICover(events, 1);
        else
          Check(expected_status, 0);
        end if;
        completed := true;
      end if;
    end loop;
    AffirmIf(Empty(expected_status) and GetCheckCount(expected_status) = 1, "Missing tohost");
    AffirmIf(IsCovered(events), "Missing CPU event coverage");
    ReportAlerts;
    assert GetAlertCount = 0 and GetAffirmCount > 0
      report "OSVVM retirement checks failed" severity failure;
    report "OSVVM retired " & natural'image(retired) & " instructions, checks " &
           natural'image(GetAffirmCount);
  end procedure verify_retirement;

end package body peripheral_osvvm_model_pkg;
