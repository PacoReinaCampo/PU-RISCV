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
//              Memory buffer unit tasks                                      //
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
// Check responses and drive directed scenarios for membuf in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "membuf sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples = 0;
  rst_ni  = '0;
  clk_i   = '0;
  clr_i   = '0;
  ena_i   = '0;
  req_i   = '0;
  d_i     = '0;
  ack_i   = '0;
  tick();
  tick();
  rst_ni = 1;
  #1;

  // The first request bypasses the empty FIFO and becomes outstanding.
  ena_i = 1'b1;
  req_i = 1'b1;
  d_i   = 'h5a;
  #1;
  check_value(empty_o, 1'b1);
  check_value(full_o, 0);
  check_value(req_o, 1'b1);
  check_value(q_o, 8'h5a);
  tick();

  // A second request waits for the first acknowledgement.
  d_i = 'ha5;
  #1;
  check_value(req_o, 1'b0);
  tick();
  req_i = 1'b0;
  d_i   = 'h33;
  #1;
  check_value(empty_o, 1'b0);
  check_value(q_o, 8'ha5);
  check_value(full_o, 1);
  ack_i = 1'b1;
  #1;
  check_value(req_o, 1'b1);
  tick();
  check_value(empty_o, 1'b1);
  check_value(req_o, 1'b0);
  check_value(full_o, 0);
  tick();

  // Clear prevents a new request from crossing the empty buffer.
  ack_i = 1'b0;
  req_i = 1'b1;
  clr_i = 1'b1;
  #1;
  check_value(req_o, 1'b0);
  tick();
  clr_i = 1'b0;
  #1;
  check_value(req_o, 1'b1);
  check_value(q_o, 8'h33);
endtask
