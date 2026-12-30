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
--              Bus functional model - Model package                          --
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

library osvvm;
  use osvvm.AlertLogPkg.all;
  use ieee.numeric_std.all;
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;
  use work.pu_riscv_bfm_pkg.all;

-- Apply the BFM contract to one deterministic regression.
package pu_riscv_osvvm_bfm_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Compare the recorded responses in transaction order.
  procedure verify_bfm (
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- A complete set of independently sampled BIU reads.
    constant OBSERVED : in responses_t
  );
end package pu_riscv_osvvm_bfm_pkg;

package body pu_riscv_osvvm_bfm_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Require a drained scoreboard and both variation bins.
  procedure verify_bfm (
    -- A complete set of independently sampled BIU reads.
    constant OBSERVED : in responses_t
  ) is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Each response is associated with its original transaction cycle.
    variable item       : response_t;
    variable first      : response_t;
    variable last_cycle : natural := 0;
    variable samples    : natural := 0;
    -- The scoreboard stores four unsigned lanes per 64-bit response.
    variable words   : ScoreboardIDType;
    variable changes : CoverageIDType;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    words   := NewID("BFM expected data");
    changes := NewID("BFM variation");
    AddBins(changes, "address changed", GenBin(0));
    AddBins(changes, "data changed", GenBin(1));
    for slot in OBSERVED'range loop
      item       := OBSERVED(slot);
      AffirmIf(item.cycle > last_cycle, "Read cycles must increase");
      last_cycle := item.cycle;
      -- Reject nonbinary digits before conversion to scoreboard lanes.
      assert not is_x(item.actual) report "Unknown BFM data" severity failure;
      for lane in 0 to 3 loop
        Push(words, to_integer(unsigned(item.expected(16 * lane + 15 downto 16 * lane))));
      end loop;
      for lane in 0 to 3 loop
        Check(words, to_integer(unsigned(item.actual(16 * lane + 15 downto 16 * lane))));
      end loop;
      if samples = 0 then
        first := item;
      end if;
      if item.address /= first.address then
        ICover(changes, 0);
      end if;
      if item.actual /= first.actual then
        ICover(changes, 1);
      end if;
      samples := samples + 1;
    end loop;
    AffirmIf(samples = OBSERVED'length, "All four responses are required");
    AffirmIf(Empty(words) and GetCheckCount(words) = samples * 4, "Incomplete response");
    AffirmIf(IsCovered(changes), "Both address and read data must vary");
    ReportAlerts;
    assert GetAlertCount = 0 and GetAffirmCount > 0
      report "BFM response checks failed" severity failure;
    report "OSVVM matched " & natural'image(samples) & " bus reads";
  end procedure verify_bfm;

end package body pu_riscv_osvvm_bfm_pkg;
