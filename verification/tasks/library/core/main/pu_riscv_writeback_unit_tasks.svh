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
//              Writeback unit tasks                                          //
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
// Check responses and drive directed scenarios for writeback in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "writeback sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples           = 0;
  rst_ni            = '0;
  clk_i             = '0;
  mem_pc_i          = '0;
  mem_instr_i       = '0;
  mem_bubble_i      = '0;
  mem_exception_i   = '0;
  mem_r_i           = '0;
  mem_memadr_i      = '0;
  dmem_ack_i        = '0;
  dmem_err_i        = '0;
  dmem_q_i          = '0;
  dmem_misaligned_i = '0;
  dmem_page_fault_i = '0;
  tick();
  tick();
  rst_ni = 1;
  #1;

  // A byte load into x5 waits for memory and sign-extends byte lane one.
  mem_instr_i  = 32'h0000_0283;
  mem_pc_i     = 32'h8000_0040;
  mem_memadr_i = 32'h2001;
  dmem_q_i     = 32'h12ab_8055;
  tick();
  check_value(wb_stall_o, 1);
  check_value(wb_we_o, 0);
  dmem_ack_i = 1'b1;
  tick();
  check_value(wb_stall_o, 0);
  check_value(wb_dst_o, 5);
  check_value(wb_we_o, 1);
  check_value(wb_r_o, {{(XLEN - 8) {1'b1}}, 8'h80});
  check_value(wb_bubble_o, 0);
  check_value(wb_instr_o, 32'h283);
  check_value(wb_pc_o, 32'h8000_0040);

  // LBU extracts the same lane and clears all upper bits.
  mem_instr_i = 32'h0000_4283;
  tick();
  check_value(wb_r_o, 8'h80);

  // Floating destinations must not modify the integer register file.
  mem_r_i     = 32'h6175_8342;
  mem_instr_i = 32'h0000_02d3;  // FADD.S f5, f0, f0
  tick();
  check_value(wb_we_o, 0);
  check_value(wb_bubble_o, 0);
  mem_instr_i = 32'h0000_02c3;  // FMADD.S f5, f0, f0, f0
  tick();
  check_value(wb_we_o, 0);
  mem_instr_i = 32'h0000_1287;  // FLH f5, 0(x0)
  tick();
  check_value(wb_we_o, 0);
  mem_instr_i = 32'h0000_3427;  // FSD f0, 8(x0)
  tick();
  check_value(wb_we_o, 0);

  // Comparisons, classification and float-to-integer conversions write x registers.
  mem_instr_i = 32'ha000_22d3;  // FEQ.S x5, f0, f0
  tick();
  check_value(wb_we_o, 1);
  check_value(wb_dst_o, 5);
  check_value(wb_r_o, 32'h6175_8342);
  mem_instr_i = 32'he200_12d3;  // FCLASS.D x5, f0
  tick();
  check_value(wb_we_o, 1);
  mem_instr_i = 32'hc400_02d3;  // FCVT.W.H x5, f0
  tick();
  check_value(wb_we_o, 1);
  mem_instr_i = 32'hc400_0053;  // FCVT.W.H x0, f0
  tick();
  check_value(wb_we_o, 0);

  // A misaligned load terminates the wait without writing a destination.
  mem_instr_i       = 32'h0000_2283;
  dmem_ack_i        = 1'b0;
  dmem_misaligned_i = 1'b1;
  tick();
  check_value(wb_stall_o, 0);
  check_value(wb_we_o, 0);
  check_value(wb_exception_o, 16'h0010);
  check_value(wb_badaddr_o, 32'h2001);
endtask
