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
//              Branch predictor unit tasks                                   //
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
// Check responses and drive directed scenarios for bp in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "bp sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples         = 0;
  rst_ni          = '0;
  clk_i           = '0;
  id_stall_i      = '0;
  if_parcel_pc_i  = '0;
  ex_pc_i         = '0;
  bu_bp_history_i = '0;
  bu_bp_predict_i = '0;
  bu_bp_btaken_i  = '0;
  bu_bp_update_i  = '0;
  tick();
  tick();
  rst_ni = 1;
  #1;

  // Train a taken prediction and sample the synchronous RAM one cycle later.
  if_parcel_pc_i  = 32'h8000_0040;
  ex_pc_i         = 32'h8000_0040;
  bu_bp_predict_i = 2'b10;
  bu_bp_btaken_i  = 1'b1;
  bu_bp_update_i  = 1'b1;
  tick();
  bu_bp_update_i = 1'b0;
  tick();
  check_value(bp_bp_predict_o, 2'b10);

  // Keep the stalled fetch address while training a different entry.
  id_stall_i      = 1'b1;
  if_parcel_pc_i  = 32'h8000_0044;
  ex_pc_i         = 32'h8000_0044;
  bu_bp_predict_i = 2'b00;
  bu_bp_btaken_i  = 1'b0;
  bu_bp_update_i  = 1'b1;
  tick();
  check_value(bp_bp_predict_o, 2'b10);
  bu_bp_update_i = 1'b0;
  id_stall_i     = 1'b0;
  tick();
  check_value(bp_bp_predict_o, 2'b00);

  // A taken outcome moves the second prediction out of the strong not-taken state.
  bu_bp_btaken_i = 1'b1;
  bu_bp_update_i = 1'b1;
  tick();
  bu_bp_update_i = 1'b0;
  tick();
  check_value(bp_bp_predict_o, 2'b01);
  if_parcel_pc_i = 32'h8000_0040;
  tick();
  check_value(bp_bp_predict_o, 2'b10);
endtask
