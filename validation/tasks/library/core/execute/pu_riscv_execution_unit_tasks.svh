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
//              Execution unit tasks                                          //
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
// Check responses and drive directed scenarios for execution in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "execution sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples         = 0;
  rstn            = '0;
  clk             = '0;
  wb_stall        = '0;
  id_pc           = '0;
  id_bp_predict   = '0;
  id_bubble       = '0;
  id_instr        = '0;
  id_exception    = '0;
  mem_exception   = '0;
  wb_exception    = '0;
  id_userf_op_a   = '0;
  id_userf_op_b   = '0;
  id_bypex_op_a   = '0;
  id_bypex_op_b   = '0;
  id_bypmem_op_a  = '0;
  id_bypmem_op_b  = '0;
  id_bypwb_op_a   = '0;
  id_bypwb_op_b   = '0;
  id_op_a         = '0;
  id_op_b         = '0;
  rf_srcv1        = '0;
  rf_srcv2        = '0;
  mem_r           = '0;
  wb_r            = '0;
  st_prv          = '0;
  st_xlen         = '0;
  st_flush        = '0;
  st_csr_rval     = '0;
  dmem_ack        = '0;
  dmem_q          = '0;
  dmem_misaligned = '0;
  dmem_page_fault = '0;
  du_stall        = '0;
  du_stall_dly    = '0;
  du_flush        = '0;
  du_we_pc        = '0;
  du_dato         = '0;
  du_ie           = '0;
  tick();
  tick();
  rstn = 1;
  #1;

  // ADD x3,x1,x2 takes both register file sources instead of decoded data.
  st_xlen       = (XLEN == 32) ? 2'b01 : 2'b10;
  id_pc         = 32'h2000;
  id_instr      = 32'h0020_81b3;
  id_userf_op_a = 1;
  id_userf_op_b = 1;
  rf_srcv1      = 7;
  rf_srcv2      = 9;
  tick();
  check_value(ex_pc, 32'h2000);
  check_value(ex_r, 16);
  check_value(ex_bubble, 0);
  check_value(ex_stall, 0);
  check_value(dmem_req, 0);
  check_value(bu_bp_btaken, 0);
  check_value(bu_bp_history, 0);
  check_value(bu_bp_predict, 0);
  check_value(bu_bp_update, 0);
  check_value(bu_cacheflush, 0);
  check_value(bu_flush, 0);
  check_value(bu_nxt_pc, 32'h2004);
  check_value(ex_exception, 0);
  check_value(ex_csr_we, 0);

  // EX forwarding has priority over MEM. Source B uses WB forwarding.
  id_pc          = 32'h2004;
  id_bypex_op_a  = 1;
  id_bypmem_op_a = 1;
  id_bypwb_op_b  = 1;
  mem_r          = 41;
  wb_r           = 3;
  tick();
  check_value(ex_r, 19);
  check_value(ex_pc, 32'h2004);

  // Backpressure freezes the instruction, PC and result together.
  id_instr = 32'h4020_81b3;
  id_pc    = 32'h2008;
  wb_stall = 1;
  tick();
  check_value(ex_stall, 1);
  check_value(ex_instr, 32'h0020_81b3);
  check_value(ex_r, 19);
  check_value(ex_pc, 32'h2004);

  // Release backpressure and execute SUB using MEM and WB sources.
  id_bypex_op_a = 0;
  wb_stall      = 0;
  tick();
  check_value(ex_stall, 0);
  check_value(ex_r, 38);
  check_value(ex_pc, 32'h2008);

  // Exchange all bits of mscratch and verify the old value and the write separately.
  id_bypmem_op_a = 1'b0;
  id_bypwb_op_b  = 1'b0;
  id_instr       = 32'h3400_91f3;
  rf_srcv1       = CSR_PATTERN[XLEN-1:0];
  st_csr_rval    = 'ha5;
  tick();
  check_value(ex_csr_we, 1);
  check_value(ex_csr_reg, 12'h340);
  check_value(ex_csr_wval, CSR_PATTERN[XLEN-1:0]);
  check_value(ex_r, 8'ha5);

  // Squashing the same request must suppress the architectural write.
  id_bubble = 1'b1;
  tick();
  check_value(ex_csr_we, 0);

  // SW x2,0(x1) must issue a word store with no simultaneous CSR write.
  id_bubble = 1'b0;
  id_instr  = 32'h0020_a023;
  rf_srcv1  = 'h140;
  rf_srcv2  = 'h3cc3;
  tick();
  check_value(dmem_req, 1);
  check_value(dmem_we, 1);
  check_value(dmem_size, 2);
  check_value(dmem_adr, 16'h140);
  check_value(dmem_d, 16'h3cc3);
  check_value(ex_csr_we, 0);
endtask
