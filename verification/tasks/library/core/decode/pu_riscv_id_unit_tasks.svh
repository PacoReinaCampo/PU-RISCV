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
//              Instruction decode unit tasks                                 //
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
// Check responses and drive directed scenarios for id in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "id sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Feed one instruction into an empty pipeline. Check the complete exception
// vector and whether the instruction can produce downstream side effects.
task automatic check_decode(
// Encoded instruction under test.
                            input logic [31:0] instruction,
                            // Current privilege mode.
                            input logic [1:0] privilege,
                            // Expected illegal instruction exception.
                            input logic illegal);
  st_prv    = privilege;
  if_instr  = instruction;
  if_bubble = 1'b0;
  if_pc     = if_pc + 4;
  #1;
  check_value(id_stall, 0);
  tick();
  check_value(id_exception, illegal ? 16'h0004 : 16'h0000);
  check_value(id_bubble, illegal);
  if_bubble = 1'b1;
  tick();
endtask

// CSRRS x1,csr,x0 reads without writing. CSRRW x0,csr,x1 always writes.
task automatic check_access(
// CSR address field.
                            input logic [11:0] address,
                            // Current privilege mode.
                            input logic [1:0] privilege,
                            // Expected read exception.
                            input logic deny_read,
                            // Expected write exception.
                            input logic deny_write);
  check_decode({address, 20'h020f3}, privilege, deny_read);
  check_decode({address, 20'h09073}, privilege, deny_write);
endtask

// PRV-A05 and PRV-M03. Check both read and write forms independently.
// Unsupported user delegation is illegal even for machine-mode software.
task automatic check_privileged_decode;
  bu_flush = 1'b0;
  check_access(12'h102, 3, 1, 1);
  check_access(12'h103, 3, 1, 1);
  check_access(12'h102, 1, 1, 1);
  check_access(12'h103, 1, 1, 1);
  check_access(12'h310, 3, XLEN != 32, XLEN != 32);
  check_access(12'h31a, 3, XLEN != 32, XLEN != 32);
  check_access(12'h320, 3, 0, 0);
  check_access(12'hf15, 3, 0, 1);
  check_access(12'h310, 1, 1, 1);
  check_access(12'h31a, 1, 1, 1);
  check_access(12'h320, 1, 1, 1);
  check_access(12'hf15, 1, 1, 1);
  check_access(12'h30a, 1, 1, 1);
  check_access(12'h10a, 1, 0, 0);
  check_access(12'h10a, 0, 1, 1);

  // PRV-A02 and PRV-A03. M-mode ignores TSR, TVM and TW.
  st_tsr = 1'b1;
  st_tvm = 1'b1;
  st_tw  = 1'b1;
  check_decode(32'h3020_0073, 3, 0);
  check_decode(32'h3020_0073, 1, 1);
  check_decode(32'h1020_0073, 3, 0);
  check_decode(32'h1020_0073, 1, 1);
  check_decode(32'h1200_0073, 3, 0);
  check_decode(32'h1200_0073, 1, 1);
  check_decode(32'h1050_0073, 3, 0);
  check_decode(32'h1050_0073, 1, 1);
  st_tsr = 1'b0;
  st_tvm = 1'b0;
  st_tw  = 1'b0;
  check_decode(32'h1020_0073, 1, 0);
  check_decode(32'h1200_0073, 1, 0);
  check_decode(32'h1050_0073, 1, 0);
  check_decode(32'h1020_0073, 0, 1);
  check_decode(32'h1200_0073, 0, 1);
  check_decode(32'h1050_0073, 0, 1);
  st_prv = 2'b11;
endtask

// PRV-C02. A return must wait until the entire older load has retired.
// Keep the request stable while the earlier load moves from EX to WB.
task automatic check_return_barrier(
// Encoded instruction under test.
                                    input logic [31:0] instruction);
  if_bubble = 1'b0;
  if_instr  = 32'h0000_a283;
  tick();
  if_instr = instruction;
  #1;
  check_value(id_stall, 1);
  tick();
  ex_instr  = 32'h0000_a283;
  ex_bubble = 1'b0;
  #1;
  check_value(id_stall, 1);
  tick();
  ex_bubble  = 1'b1;
  mem_instr  = 32'h0000_a283;
  mem_bubble = 1'b0;
  #1;
  check_value(id_stall, 1);
  check_value(id_bubble, 1);
  tick();
  mem_bubble = 1'b1;
  wb_instr   = 32'h0000_a283;
  wb_bubble  = 1'b0;
  #1;
  check_value(id_stall, 1);
  check_value(id_bubble, 1);
  tick();
  wb_bubble = 1'b1;
  #1;
  check_value(id_stall, 0);
  tick();
  check_value(id_instr, instruction);
  check_value(id_exception, 0);
  check_value(id_bubble, 0);
  if_bubble = 1'b1;
  tick();
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples       = 0;
  rstn          = '0;
  clk           = '0;
  ex_stall      = '0;
  du_stall      = '0;
  bu_flush      = '0;
  st_flush      = '0;
  du_flush      = '0;
  bu_nxt_pc     = '0;
  st_nxt_pc     = '0;
  if_pc         = '0;
  if_bp_predict = '0;
  if_instr      = '0;
  if_bubble     = '0;
  ex_instr      = '0;
  ex_bubble     = '0;
  mem_instr     = '0;
  mem_bubble    = '0;
  wb_instr      = '0;
  wb_bubble     = '0;
  if_exception  = '0;
  ex_exception  = '0;
  mem_exception = '0;
  wb_exception  = '0;
  st_prv        = '0;
  st_xlen       = '0;
  st_tvm        = '0;
  st_tw         = '0;
  st_tsr        = '0;
  st_mcounteren = '0;
  st_scounteren = '0;
  mem_r         = '0;
  wb_r          = '0;
  tick();
  tick();
  rstn = 1;
  #1;

  // Decode ADDI x3,x1,-4 and sign-extend its immediate into operand B.
  st_xlen       = (XLEN == 32) ? 2'b01 : 2'b10;
  st_prv        = 2'b11;
  ex_bubble     = 1;
  mem_bubble    = 1;
  wb_bubble     = 1;
  if_instr      = 32'hffc0_8193;
  if_pc         = 32'h2000;
  if_bp_predict = 2'b10;
  tick();
  check_value(id_src1, 1);
  check_value(id_pc, 32'h2000);
  check_value(id_instr, 32'hffc0_8193);
  check_value(id_bp_predict, 2);
  check_value(id_op_b, {XLEN{1'b1}} - 64'd3);
  check_value(id_userf_op_a, 1);
  check_value(id_userf_op_b, 0);
  check_value(id_bubble, 0);
  check_value(id_bypex_op_a, 0);
  check_value(id_bypex_op_b, 0);
  check_value(id_bypmem_op_a, 0);
  check_value(id_bypmem_op_b, 0);
  check_value(id_bypwb_op_a, 0);
  check_value(id_bypwb_op_b, 0);
  check_value(id_exception, 0);
  check_value(id_op_a, 0);

  // LW x5,0(x1) followed by ADD x3,x5,x2 must interlock.
  if_pc    = 32'h2004;
  if_instr = 32'h0000_a283;
  tick();
  if_instr = 32'h0022_81b3;
  #1;
  check_value(id_src1, 5);
  check_value(id_src2, 2);
  check_value(id_stall, 1);

  // An unrelated source removes the dependency.
  if_instr = 32'h0023_01b3;
  #1;
  check_value(id_stall, 0);

  // Flushing a pending dependency overrides the stall and discards decode.
  if_instr  = 32'h0022_81b3;
  bu_flush  = 1;
  bu_nxt_pc = 32'h3050;
  tick();
  check_value(id_stall, 0);
  check_value(id_bubble, 1);
  check_value(id_pc, 32'h3050);

  check_privileged_decode();
  check_return_barrier(32'h3020_0073);
  check_return_barrier(32'h1020_0073);
endtask
