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
//              Instruction fetch unit tasks                                  //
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
// Check responses and drive directed scenarios for if in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "if sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples              = 0;
  rstn                 = '0;
  clk                  = '0;
  id_stall             = '0;
  if_stall_nxt_pc      = '0;
  if_parcel            = '0;
  if_parcel_pc         = '0;
  if_parcel_valid      = '0;
  if_parcel_misaligned = '0;
  if_parcel_page_fault = '0;
  bp_bp_predict        = '0;
  bu_flush             = '0;
  st_flush             = '0;
  du_flush             = '0;
  bu_nxt_pc            = '0;
  st_nxt_pc            = '0;
  if_parcel_error      = '0;
  tick();
  tick();
  rstn = 1;
  #1;

  // A state redirect outranks a simultaneous branch and stalls.
  st_flush        = 1;
  bu_flush        = 1;
  st_nxt_pc       = 32'h2000;
  bu_nxt_pc       = 32'h3000;
  if_stall_nxt_pc = 1;
  tick();
  check_value(if_nxt_pc, 32'h2000);
  check_value(if_pc, 32'h2000);
  check_value(if_flush, 1);
  check_value(if_bubble, 1);

  // A branch redirect alone must reach the fetch address.
  st_flush = 0;
  tick();
  check_value(if_nxt_pc, 32'h3000);
  bu_flush = 0;
  tick();
  check_value(if_nxt_pc, 32'h3000);
  check_value(if_flush, 0);

  // Feed both halves of ADDI x1,x0,5 and wait for predecode.
  if_stall_nxt_pc = 0;
  if_parcel_pc    = 32'h3000;
  if_parcel       = 32'h0050_0093;
  if_parcel_valid = 3;
  tick();
  check_value(if_nxt_pc, 32'h3004);
  check_value(if_bubble, 1);
  if_parcel_valid = 0;
  tick();
  check_value(if_instr, 32'h0050_0093);
  check_value(if_bubble, 0);
  check_value(if_pc, 32'h3000);
  check_value(if_bp_predict, 0);
  check_value(if_exception, 0);

  // Decode backpressure holds a valid instruction across a missing parcel.
  id_stall = 1;
  tick();
  check_value(if_stall, 1);
  check_value(if_instr, 32'h0050_0093);
  id_stall = 0;
  tick();
  check_value(if_bubble, 1);

  // A fault on the first halfword suppresses the instruction and redirect.
  if_parcel_pc    = 'h3004;
  if_parcel       = 'h6f;
  if_parcel_valid = 'h3;
  if_parcel_error = 1'b1;
  tick();
  if_parcel_valid = '0;
  if_parcel_error = 1'b0;
  tick();
  check_value(if_exception, 64'h2);
  check_value(if_pc, 64'h3004);
  check_value(if_bubble, 64'h0);
  check_value(if_instr, 64'h13);
  check_value(if_flush, 64'h0);

  // Hold the trap under backpressure. A redirect discards the queued error.
  id_stall = 1'b1;
  tick();
  check_value(if_exception, 64'h2);
  check_value(if_pc, 64'h3004);
  id_stall  = 1'b0;
  st_flush  = 1'b1;
  st_nxt_pc = 'h3ffe;
  tick();
  check_value(if_exception, 64'h0);
  check_value(if_bubble, 64'h1);

  // Only the upper halfword of a page-crossing instruction faults.
  st_flush        = 1'b0;
  if_parcel_pc    = 'h3ffc;
  if_parcel       = 'h930001;
  if_parcel_valid = 'h3;
  tick();
  if_parcel_pc    = 'h4000;
  if_parcel       = 'h50;
  if_parcel_error = 1'b1;
  tick();
  check_value(if_bubble, 64'h1);
  if_parcel_error = 1'b0;
  if_parcel_valid = '0;
  tick();
  check_value(if_exception, 64'h2);
  check_value(if_pc, 64'h3ffe);
  check_value(if_bubble, 64'h0);
  check_value(if_instr, 64'h200013);

  // The offset marker identifies the second halfword without changing EPC.
  st_flush  = 1'b1;
  st_nxt_pc = 'h4100;
  tick();
  check_value(if_exception, 64'h0);
endtask
