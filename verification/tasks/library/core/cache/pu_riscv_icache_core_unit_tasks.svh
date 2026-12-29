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
//              Instruction cache core unit tasks                             //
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
// Check responses and drive directed scenarios for icache_core in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "icache_core sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples       = 0;
  rst_ni        = '0;
  clk_i         = '0;
  clr_i         = '0;
  mem_vreq_i    = '0;
  mem_preq_i    = '0;
  mem_vadr_i    = '0;
  mem_padr_i    = '0;
  mem_size_i    = '0;
  mem_lock_i    = '0;
  mem_prot_i    = '0;
  flush_i       = '0;
  flushrdy_i    = '0;
  biu_stb_ack_i = '0;
  biu_d_ack_i   = '0;
  biu_adro_i    = '0;
  biu_q_i       = '0;
  biu_ack_i     = '0;
  biu_err_i     = '0;
  tick();
  tick();
  rst_ni = 1;
  #1;

  // A cold fetch starts a wrapping read burst at the requested word.
  flushrdy_i = 1'b1;
  mem_vadr_i = 'h280;
  mem_padr_i = 'h280;
  mem_vreq_i = 1'b1;
  mem_size_i = 3'd2;
  tick();
  mem_vreq_i = 1'b0;
  mem_preq_i = 1'b1;
  tick();
  mem_preq_i = 1'b0;
  #1;
  check_value(biu_stb_o, 1'b1);
  check_value(biu_adri_o, 16'h280);
  check_value(biu_we_o, 1'b0);
  check_value(biu_prot_o, 3'b100);
  check_value(biu_size_o, XLEN == 64 ? 3'd3 : 3'd2);
  check_value(biu_type_o, XLEN == 64 ? 3'd4 : 3'd6);
  check_value(biu_d_o, 0);
  check_value(biu_lock_o, 0);
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;
  biu_adro_i    = 'h280;
  biu_q_i       = 'h00b5_0533;
  biu_ack_i     = 1'b1;
  #1;
  check_value(mem_ack_o, 1'b1);
  check_value(mem_q_o[31:0], 32'h00b5_0533);
  tick();

  // A subsequent beat cannot acknowledge the same CPU request twice.
  biu_adro_i = 'h280 + XLEN / 8;
  biu_q_i    = 'h0000_0013;
  #1;
  check_value(mem_ack_o, 1'b0);
  tick();
  biu_ack_i = 1'b0;
  biu_err_i = 1'b1;
  #1;
  check_value(mem_err_o, 1'b1);
  tick();
  biu_err_i = 1'b0;
  #1;
  check_value(mem_err_o, 1'b0);
endtask
