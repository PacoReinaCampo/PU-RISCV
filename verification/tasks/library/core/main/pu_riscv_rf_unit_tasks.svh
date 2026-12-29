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
//              Register file unit tasks                                      //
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
// Check responses and drive directed scenarios for rf in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "rf sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples  = 0;
  rstn     = '0;
  clk      = '0;
  rf_src1  = '0;
  rf_src2  = '0;
  rf_dst   = '0;
  rf_dstv  = '0;
  rf_we    = '0;
  du_stall = '0;
  du_we_rf = '0;
  du_dato  = '0;
  du_addr  = '0;
  tick();
  tick();
  rstn = 1;
  #1;

  // A write to x0 must be invisible to normal and debug reads.
  rf_we[0]   = 1'b1;
  rf_dstv[0] = '1;
  tick();
  tick();
  check_value(rf_srcv1[0], 0);
  check_value(du_dati_rf, 0);

  // Read x5 on two independent ports after the registered read latency.
  rf_dst[0]  = 5'd5;
  rf_dstv[0] = 32'h89ab_cdef;
  rf_src1[0] = 5'd5;
  rf_src2[1] = 5'd5;
  tick();
  rf_we[0] = 1'b0;
  tick();
  check_value(rf_srcv1[0], 32'h89ab_cdef);
  check_value(rf_srcv2[1], 32'h89ab_cdef);
  check_value(rf_srcv1[1], 0);

  // A debug write overrides a competing pipeline write.
  du_stall   = 1'b1;
  du_we_rf   = 1'b1;
  du_addr    = 12'd5;
  du_dato    = 32'h1020_3040;
  rf_we[0]   = 1'b1;
  rf_dstv[0] = 32'hffff_aaaa;
  tick();
  check_value(du_dati_rf, 32'h1020_3040);
  rf_we[0] = 1'b0;
  du_we_rf = 1'b0;
  du_stall = 1'b0;
  tick();
  check_value(rf_srcv2[1], 32'h1020_3040);
endtask
