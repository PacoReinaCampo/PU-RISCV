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
--              pu riscv memory osvvm pkg                                     --
--              OSVVM                                                         --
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

library osvvm;
  use osvvm.AlertLogPkg.all;
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;
  use osvvm.RandomPkg.all;

-- Ordered comparisons and semantic coverage for native memory transactions.
package pu_riscv_ram_1r1w_generic_osvvm_pkg is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Each test registers only the bins corresponding to its device.

  type operation_t is (READ_LOW, READ_HIGH, MASKED_WRITE, COLLISION, PERSISTENCE,
    RESET_STATE, DISABLED, ENQUEUE, SATURATED, REPLACE_HEAD, DEQUEUE, FLUSH);

  -- Each test instance owns its scoreboard and coverage model.

  type monitor_t is record
    -- Handle for the ordered byte scoreboard.
    lanes : ScoreboardIDType;
    -- Handle for the operation coverage bins.
    points : CoverageIDType;
    -- Number of responses credited to the coverage model.
    samples : natural;
  end record;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Allocate one named bin for each required operation.
  procedure initialize (
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Verification state owned by this scenario.
    variable model : out monitor_t;
    -- First operation required for this device.
    constant FIRST_OP : in operation_t;
    -- Last required operation in the coverage range.
    constant LAST_OP : in operation_t
  );

  -- Predict the entire response before the sampling edge.
  procedure predict (
    -- Verification state owned by this scenario.
    variable model : inout monitor_t;
    -- Memory transaction payload.
    constant DATA : in std_logic_vector
  );

  -- Check every bit, including unknown levels, before crediting coverage.
  procedure observe (
    -- Verification state owned by this scenario.
    variable model : inout monitor_t;
    -- Operation credited after checking the response.
    constant OP : in operation_t;
    -- Memory transaction payload.
    constant DATA : in std_logic_vector
  );

  -- Reject missing, duplicate or unconsumed predictions and coverage holes.
  procedure complete (
    -- Verification state owned by this scenario.
    variable model : inout monitor_t;
    -- Required number of checked words.
    constant EXPECTED_SAMPLES : in positive;
    -- Word size for the byte comparison count.
    constant WORD_BITS : in positive
  );
end package pu_riscv_ram_1r1w_generic_osvvm_pkg;

package body pu_riscv_ram_1r1w_generic_osvvm_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Allocate the byte scoreboard and operation coverage bins.
  procedure initialize (
    -- Verification state owned by this scenario.
    variable model : out monitor_t;
    -- First operation required for this device.
    constant FIRST_OP : in operation_t;
    -- Last required operation in the coverage range.
    constant LAST_OP : in operation_t
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    model.lanes   := NewID("Expected memory bytes");
    model.points  := NewID("Memory operations");
    model.samples := 0;
    for op in FIRST_OP to LAST_OP loop
      AddBins(model.points, operation_t'image(op), GenBin(operation_t'pos(op)));
    end loop;
  end procedure initialize;

  -- Queue predicted bytes in sampling order.
  procedure predict (
    -- Verification state owned by this scenario.
    variable model : inout monitor_t;
    -- Memory transaction payload.
    constant DATA : in std_logic_vector
  ) is
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Normalize direction and bounds before splitting the predicted word.
    constant WORD : std_logic_vector(DATA'length - 1 downto 0) := DATA;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    -- An unknown prediction cannot enter the scoreboard.
    a_known_reference : assert not is_x(WORD) report "Unknown reference word" severity failure;
    for lane in 0 to WORD'length / 8 - 1 loop
      Push(model.lanes, to_integer(unsigned(WORD(8 * lane + 7 downto 8 * lane))));
    end loop;
  end procedure predict;

  -- Compare all sampled bytes before crediting coverage.
  procedure observe (
    -- Verification state owned by this scenario.
    variable model : inout monitor_t;
    -- Operation credited after checking the response.
    constant OP : in operation_t;
    -- Memory transaction payload.
    constant DATA : in std_logic_vector
  ) is
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Convert only known byte values to the integer scoreboard domain.
    constant WORD : std_logic_vector(DATA'length - 1 downto 0) := DATA;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    AffirmIf(not is_x(WORD), "Known response for " & operation_t'image(OP));
    -- Do not coerce unknown responses to binary.
    a_known_response : assert not is_x(WORD) report "Unknown memory output" severity failure;
    for lane in 0 to WORD'length / 8 - 1 loop
      Check(model.lanes, to_integer(unsigned(WORD(8 * lane + 7 downto 8 * lane))));
    end loop;
    -- No alert may be credited as a successful response.
    a_comparison : assert GetAlertCount = 0 report "Memory data mismatch" severity failure;
    ICover(model.points, operation_t'pos(OP));
    model.samples := model.samples + 1;
  end procedure observe;

  -- Check the scoreboard drain and operation coverage.
  procedure complete (
    -- Verification state owned by this scenario.
    variable model : inout monitor_t;
    -- Required number of checked words.
    constant EXPECTED_SAMPLES : in positive;
    -- Word size for the byte comparison count.
    constant WORD_BITS : in positive
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    AffirmIf(model.samples = EXPECTED_SAMPLES, "Transaction count");
    AffirmIf(Empty(model.lanes), "No remaining predictions");
    AffirmIf(GetCheckCount(model.lanes) = EXPECTED_SAMPLES * WORD_BITS / 8, "Byte comparison count");
    AffirmIf(IsCovered(model.points), "Every required operation observed");
    ReportAlerts;
    -- The completed run requires sufficient checks and no alerts.
    a_complete : assert GetAlertCount = 0 and GetAffirmCount >= EXPECTED_SAMPLES
      report "OSVVM memory verification failed" severity failure;
    report "OSVVM memory checks " & natural'image(model.samples);
    report "* PASSED 1";
    std.env.finish;
  end procedure complete;

end package body pu_riscv_ram_1r1w_generic_osvvm_pkg;
