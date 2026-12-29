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
//              PMP check unit tasks                                          //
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
// Check responses and drive directed scenarios for pmpchk in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "pmpchk sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples       = 0;
  st_pmpcfg_i   = '0;
  st_pmpaddr_i  = '0;
  st_prv_i      = '0;
  instruction_i = '0;
  req_i         = '0;
  adr_i         = '0;
  size_i        = '0;
  we_i          = '0;
  tick();
  tick();


  // A user access to an unmatched address fails while machine mode can proceed.
  req_i  = 1'b1;
  adr_i  = 'hffc;
  size_i = 3'd2;
  #1;
  check_value(exception_o, 1'b1);
  st_prv_i = 2'b11;
  #1;
  check_value(exception_o, 1'b0);

  // Entry zero grants user reads below 4096 bytes and blocks writes and fetches.
  st_prv_i        = 2'b00;
  st_pmpaddr_i[0] = 'h400;
  st_pmpcfg_i[0]  = 8'h09;
  #1;
  check_value(exception_o, 1'b0);
  instruction_i = 1'b1;
  #1;
  check_value(exception_o, 1'b1);
  instruction_i = 1'b0;
  we_i          = 1'b1;
  #1;
  check_value(exception_o, 1'b1);

  // Locking this entry extends the write restriction to machine mode.
  st_prv_i = 2'b11;
  #1;
  check_value(exception_o, 1'b0);
  st_pmpcfg_i[0] = 8'h89;
  #1;
  check_value(exception_o, 1'b1);
  req_i = 1'b0;
  #1;
  check_value(exception_o, 1'b0);
endtask
