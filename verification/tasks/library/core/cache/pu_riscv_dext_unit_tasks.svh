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
//              External data access unit tasks                               //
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
// Check responses and drive directed scenarios for dext in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "dext sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples       = 0;
  rst_ni        = '0;
  clk_i         = '0;
  clr_i         = '0;
  mem_req_i     = '0;
  mem_adr_i     = '0;
  mem_size_i    = '0;
  mem_type_i    = '0;
  mem_lock_i    = '0;
  mem_prot_i    = '0;
  mem_we_i      = '0;
  mem_d_i       = '0;
  biu_stb_ack_i = '0;
  biu_adro_i    = '0;
  biu_q_i       = '0;
  biu_ack_i     = '0;
  biu_err_i     = '0;
  tick();
  tick();
  rst_ni = 1;
  #1;

  // The external adapter must retain an unaccepted write despite input changes.
  mem_req_i  = 1'b1;
  mem_adr_i  = 'h100;
  mem_size_i = 3'd2;
  mem_we_i   = 1'b1;
  mem_prot_i = 3'b110;
  mem_lock_i = 1'b1;
  mem_d_i    = 'ha5a5;
  tick();
  mem_req_i  = 1'b0;
  mem_adr_i  = 'h200;
  mem_d_i    = 'h5a5a;
  mem_prot_i = 3'b001;
  mem_lock_i = 1'b0;
  #1;
  check_value(biu_stb_o, 1'b1);
  check_value(biu_adri_o, 16'h100);
  check_value(biu_d_o, 16'ha5a5);
  check_value(biu_size_o, 3'd2);
  check_value(biu_lock_o, 1);
  check_value(biu_type_o, 0);
  check_value(biu_we_o, 1);
  check_value(biu_prot_o, 6);
  biu_stb_ack_i = 1'b1;
  #1;
  check_value(mem_adr_ack_o, 1'b1);
  tick();
  biu_stb_ack_i = 1'b0;
  biu_ack_i     = 1'b1;
  biu_adro_i    = 'h100;
  biu_q_i       = 'hc35a;
  #1;
  check_value(biu_stb_o, 1'b0);
  check_value(mem_ack_o, 1'b1);
  check_value(mem_adr_o, 16'h100);
  check_value(mem_q_o, 16'hc35a);
  tick();

  // Flush the next accepted transfer. Its late error must not reach the CPU.
  biu_ack_i     = 1'b0;
  mem_req_i     = 1'b1;
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;
  mem_req_i     = 1'b0;
  clr_i         = 1'b1;
  tick();
  clr_i     = 1'b0;
  biu_err_i = 1'b1;
  #1;
  check_value(mem_err_o, 1'b0);
  check_value(mem_ack_o, 1'b0);
  tick();
  biu_err_i     = 1'b0;
  mem_req_i     = 1'b1;
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;
  mem_req_i     = 1'b0;
  biu_err_i     = 1'b1;
  #1;
  check_value(mem_err_o, 1'b1);
endtask
