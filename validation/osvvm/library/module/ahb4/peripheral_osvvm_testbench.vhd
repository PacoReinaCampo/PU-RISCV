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
--              Bus interface - Testbench                                     --
--              OSVVM / AHB4                                                  --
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

-- Replay the AHB4 host and writeback events produced by the tasks harness.

entity pu_riscv_replay is
  generic (
    -- Path to the ordered retirement and completion records.
    TRACE_FILE : string := "retire.log"
  );
end entity pu_riscv_replay;

-- Run the checker on a captured workload without driving the processor.

architecture test of pu_riscv_replay is

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Only the checker may publish a pass after draining the expected status.
  p_replay : process
  begin
    work.peripheral_osvvm_model_pkg.verify_retirement(TRACE_FILE);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_replay;

end architecture test;

-- Preserve the existing standalone simulation entry point.

entity peripheral_osvvm_testbench is
  generic (
    -- Path to the ordered retirement and completion records.
    TRACE_FILE : string := "retire.log"
  );
end entity peripheral_osvvm_testbench;

-- Run the checker on a captured workload without driving the processor.

architecture test of peripheral_osvvm_testbench is

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Forward the configured trace to the shared replay entry point.
  u_replay : entity work.pu_riscv_replay
    generic map (
      TRACE_FILE => TRACE_FILE
    );

end architecture test;
