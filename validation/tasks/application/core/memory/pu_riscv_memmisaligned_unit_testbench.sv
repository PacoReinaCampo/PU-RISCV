////////////////////////////////////////////////////////////////////////////////
//                                            __ _      _     _               //
//                                           / _(_)    | |   | |              //
//                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              //
//               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              //
//              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              //
//               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              //
//                  | |                                                       //
//                  |_|                                                       //
//                                                                            //
//                                                                            //
//              MPSoC-RISCV CPU                                               //
//              Misalignment check unit testbench                             //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2017-2018 by the author(s)
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
//
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

// Exercise the memmisaligned component in isolation using the tasks methodology.
module pu_riscv_memmisaligned_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);
  // ModelSim maps integer generics to std_logic by enumeration position.
  // Positions two and three represent the driving values zero and one.
`ifdef PU_RISCV_MSIM_VHDL
  // ModelSim encodes the VHDL std_logic zero literal at ordinal two.
  localparam integer LOGIC_ZERO = 2;
`else
  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  localparam integer LOGIC_ZERO = 0;
`endif

  // Match the native port widths and feature configuration.
  localparam HAS_RVC = 1;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic            clk_i;
  logic            instruction_i;
  logic            req_i;
  logic [XLEN-1:0] adr_i;
  logic [     2:0] size_i;

  // Observe only the DUT response pins.
  wire misaligned_o;

  // Count successful comparisons in execution order.
  integer samples;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_memmisaligned #(
    .XLEN   (XLEN),
    .HAS_RVC(LOGIC_ZERO + HAS_RVC)
  ) u_dut (
    .clk_i        (clk_i),
    .instruction_i(instruction_i),
    .req_i        (req_i),
    .adr_i        (adr_i),
    .size_i       (size_i),
    .misaligned_o (misaligned_o)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Settle responses away from the rising edge, including combinational units.
  task automatic tick;
    #4;
    clk_i = 1;
    #5;
    clk_i = 0;
    #1;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Detect a stalled sequence independently of the scoreboard.
  initial begin : p_timeout
    #100000;
    $fatal(1, "memmisaligned unit timeout");
  end

  `include "pu_riscv_memmisaligned_unit_tasks.svh"

  // Completion requires the full directed test, including the last comparison.
  initial begin : p_test
    run_scenarios();
    if (samples != 7) begin
      $fatal(1, "Incomplete memmisaligned sequence");
    end
    $display("TASKS memmisaligned checks=%0d", samples);
    $display("* PASSED 1");
    $finish;
  end
endmodule
