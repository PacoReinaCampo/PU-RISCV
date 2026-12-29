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
//              Divider unit tasks                                            //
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

////////////////////////////////////////////////////////////////////////////////
// Tasks
////////////////////////////////////////////////////////////////////////////////
// Check responses and drive directed scenarios for divider in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "divider sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples   = 0;
  rstn      = '0;
  clk       = '0;
  ex_stall  = '0;
  id_bubble = '0;
  id_instr  = '0;
  op_a      = '0;
  op_b      = '0;
  st_xlen   = '0;
  tick();
  tick();
  rstn = 1;
  #1;

  // DIV x3,x1,x2 must stall through XLEN iterative quotient steps.
  st_xlen  = (XLEN == 32) ? 2'b01 : 2'b10;
  id_instr = 32'h0220_c1b3;
  op_a     = 101;
  op_b     = 7;
  tick();
  check_value(div_stall, 1);
  check_value(div_bubble, 1);
  ex_stall = 1;
  repeat (XLEN) begin
    tick();
  end
  check_value(div_stall, 1);
  tick();
  check_value(div_stall, 0);
  check_value(div_bubble, 0);
  check_value(div_r, 14);

  // The signed remainder has the dividend's sign.
  ex_stall = 0;
  id_instr = 32'h0220_e1b3;
  op_a     = -101;
  tick();
  ex_stall = 1;
  repeat (XLEN + 1) begin
    tick();
  end
  check_value(div_stall, 0);
  check_value(div_bubble, 0);
  check_value(div_r, {XLEN{1'b1}} - 64'd2);

  // Division by zero returns all ones without entering the iteration loop.
  ex_stall = 0;
  id_instr = 32'h0220_c1b3;
  op_a     = 37;
  op_b     = 0;
  tick();
  check_value(div_r, {XLEN{1'b1}});
  check_value(div_stall, 0);
  check_value(div_bubble, 0);
endtask
