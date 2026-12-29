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

-- Standalone VHDL-2008 replay of the AHB4 CPU workload.

entity pu_riscv_replay is
  generic (
    -- Path to the ordered retirement and completion records.
    TRACE_FILE : string := "retire.log"
  );
end entity pu_riscv_replay;

-- Route the trace to the replay hierarchy.

architecture test of pu_riscv_replay is

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Pass the selected trace to the type-oriented monitor.
  u_scoreboard : entity work.peripheral_types_model
    generic map (
      TRACE_FILE => TRACE_FILE
    );

end architecture test;

-- Preserve the existing testbench entry point.

entity peripheral_types_testbench is
  generic (
    -- Path to the ordered retirement and completion records.
    TRACE_FILE : string := "retire.log"
  );
end entity peripheral_types_testbench;

-- Route the trace to the replay hierarchy.

architecture test of peripheral_types_testbench is

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Keep the same replay entry point for each processor bus.
  u_replay : entity work.pu_riscv_replay
    generic map (
      TRACE_FILE => TRACE_FILE
    );

end architecture test;
