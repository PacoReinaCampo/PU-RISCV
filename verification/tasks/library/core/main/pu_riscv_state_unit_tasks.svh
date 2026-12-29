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
//              State unit tasks                                              //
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
// Check responses and drive directed scenarios for state in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "state sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples      = 0;
  rstn         = '0;
  clk          = '0;
  id_pc        = '0;
  id_bubble    = '0;
  id_instr     = '0;
  id_stall     = '0;
  bu_flush     = '0;
  bu_nxt_pc    = '0;
  wb_pc        = '0;
  wb_bubble    = '0;
  wb_instr     = '0;
  wb_exception = '0;
  wb_badaddr   = '0;
  ext_int      = '0;
  ext_tint     = '0;
  ext_sint     = '0;
  ext_nmi      = '0;
  ex_csr_reg   = '0;
  ex_csr_we    = '0;
  ex_csr_wval  = '0;
  du_stall     = '0;
  du_flush     = '0;
  du_we_csr    = '0;
  du_dato      = '0;
  du_addr      = '0;
  du_ie        = '0;
  tick();
  tick();
  rstn = 1;
  #1;

  // Machine mode begins with a clear MSCRATCH register.
  id_bubble  = 1'b1;
  wb_bubble  = 1'b1;
  ex_csr_reg = 12'h340;
  #1;
  check_value(st_prv, 3);
  check_value(st_csr_rval, 0);
  // Reset must clear the configuration and address of every PMP region.
  for (integer region = 0; region < PMP_CNT; region = region + 1) begin
    check_value(st_pmpcfg[region], 0);
    check_value(st_pmpaddr[region], 0);
  end
  check_value(du_exceptions, 0);
  check_value(st_flush, 1);
  check_value(st_interrupt, 0);
  check_value(st_mcounteren, 0);
  check_value(st_nxt_pc, PC_INIT);
  check_value(st_scounteren, 0);
  check_value(st_tsr, 0);
  check_value(st_tvm, 0);
  check_value(st_tw, 0);
  check_value(st_xlen, XLEN / 32);

  // Check a machine write and retention while the write gate is low.
  ex_csr_we   = 1'b1;
  ex_csr_wval = 32'h7654_3210;
  tick();
  check_value(st_csr_rval, 32'h7654_3210);
  ex_csr_we   = 1'b0;
  ex_csr_wval = 0;
  tick();
  check_value(st_csr_rval, 32'h7654_3210);

  // The halted debug port can update MSCRATCH independently of the execution address.
  du_stall   = 1'b1;
  du_addr    = 12'h340;
  du_dato    = 32'h1234_5678;
  du_we_csr  = 1'b1;
  ex_csr_reg = 12'hf14;
  tick();
  check_value(st_csr_rval, 32'h1234_5678);
  du_stall  = 1'b0;
  du_we_csr = 1'b0;
  #1;
  check_value(st_csr_rval, 0);
  ex_csr_reg = 12'h340;
  #1;
  check_value(st_csr_rval, 32'h1234_5678);

  // The enabled floating-point profile advertises both precisions on both XLENs.
  ex_csr_reg = 12'h301;
  #1;
  check_value(st_csr_rval[5], 1);
  check_value(st_csr_rval[3], 1);
  check_value(fp_control[4], 1);

  // Check independent FCSR fields and sticky exception accumulation.
  ex_csr_reg = 12'h003;
  #1;
  check_value(st_csr_rval, 0);
  ex_csr_we   = 1'b1;
  ex_csr_wval = 8'h61;
  tick();
  check_value(st_csr_rval, 8'h61);
  check_value(fp_control[3:0], 4'b1011);
  ex_csr_we = 1'b0;
  fp_dirty  = 1'b1;
  fp_flags  = 5'b01000;
  tick();
  check_value(st_csr_rval, 8'h69);
  fp_dirty   = 1'b0;
  fp_flags   = 5'b00000;
  ex_csr_reg = 12'h001;
  #1;
  check_value(st_csr_rval, 9);
  ex_csr_we   = 1'b1;
  ex_csr_wval = 0;
  tick();
  check_value(st_csr_rval, 0);
  ex_csr_we  = 1'b0;
  ex_csr_reg = 12'h002;
  #1;
  check_value(st_csr_rval, 3);
  ex_csr_reg = 12'h300;
  #1;
  check_value(st_csr_rval[14:13], 3);
endtask
