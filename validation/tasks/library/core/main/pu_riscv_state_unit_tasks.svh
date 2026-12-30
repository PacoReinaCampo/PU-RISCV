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

// Drive the execution write port while the test clock is low.
task automatic write_csr(
// CSR address field.
                         input logic [11:0] address,
                         // CSR write data.
                         input logic [XLEN-1:0] value);
  ex_csr_reg  = address;
  ex_csr_wval = value;
  ex_csr_we   = 1'b1;
  tick();
  ex_csr_we   = 1'b0;
  ex_csr_wval = '0;
endtask

// Sample software-visible values independently of the write address.
task automatic check_csr(
// CSR address field.
                         input logic [11:0] address,
                         // Expected CSR contents.
                         input logic [XLEN-1:0] expected);
  ex_csr_reg = address;
  #1;
  check_value(st_csr_rval, expected);
endtask

// PRV-M03. Only CY and IR inhibit implemented counters. Exercise each
// independently and ensure that explicit writes still work when stopped.
task automatic check_counters;
  check_csr(12'hf15, 0);
  check_csr(12'h320, 0);
  if (XLEN == 32) begin
    write_csr(12'h310, '1);
    check_csr(12'h310, 0);
    write_csr(12'h31a, '1);
    check_csr(12'h31a, 0);
  end
  write_csr(12'h320, '1);
  check_csr(12'h320, 5);
  write_csr(12'hb00, 13);
  write_csr(12'hb02, 29);
  wb_bubble = 1'b0;
  wb_instr  = 32'h0000_0013;
  tick();
  check_csr(12'hb00, 13);
  check_csr(12'hb02, 29);
  wb_bubble = 1'b1;
  write_csr(12'h320, 1);
  wb_bubble = 1'b0;
  tick();
  check_csr(12'hb00, 13);
  check_csr(12'hb02, 30);
  wb_bubble = 1'b1;
  write_csr(12'h320, 4);
  wb_bubble = 1'b0;
  tick();
  check_csr(12'hb00, 14);
  check_csr(12'hb02, 30);
  wb_bubble = 1'b1;
  write_csr(12'h320, 0);
  wb_bubble = 1'b0;
  tick();
  check_csr(12'hb00, 16);
  check_csr(12'hb02, 31);
  wb_bubble = 1'b1;
endtask

// PRV-A01, PRV-A03 and PRV-A05. Preserve valid delegation bits but
// reject reserved causes, machine ECALL and unavailable user delegation.
task automatic check_delegation;
  write_csr(12'h302, '1);
  check_csr(12'h302, 16'hb3ff);
  write_csr(12'h302, 0);
  write_csr(12'h303, '1);
  check_csr(12'h303, 12'h222);
  check_csr(12'h103, 0);
  write_csr(12'h303, 0);
  write_csr(12'h300, 32'h0022_0000);
  check_value(st_tw, 1);
  check_value(vm_context[4:2], 3'b100);
  write_csr(12'h300, 0);
  check_value(st_tw, 0);
  check_value(vm_context[4:2], 0);
endtask

// PRV-A04. Machine code sets CBZE, then a lower-privilege store to either
// environment CSR must have no effect. Trap back to machine mode for readback.
task automatic check_environment;
  write_csr(12'h30a, 128);
  write_csr(12'h10a, 128);
  check_csr(12'h30a, 128);
  check_csr(12'h10a, 128);
  write_csr(12'h341, 32'h8020);
  write_csr(12'h300, 32'h0002_0000);
  id_instr  = 32'h3020_0073;
  id_bubble = 1'b0;
  tick();
  check_value(st_prv, 0);
  check_value(st_nxt_pc, 32'h8020);
  check_value(vm_context[4], 0);
  check_value(fp_control[4], 1);
  id_bubble = 1'b1;
  id_instr  = 32'h0000_0013;
  tick();
  write_csr(12'h30a, 0);
  write_csr(12'h10a, 0);
  write_csr(12'h320, 5);
  check_value(fp_control[4], 1);
  wb_exception = 16'h0100;
  wb_pc        = 32'h8024;
  tick();
  wb_exception = 0;
  check_value(st_prv, 3);
  check_csr(12'h342, 8);
  check_csr(12'h341, 32'h8024);
  check_csr(12'h30a, 128);
  check_csr(12'h10a, 128);
  check_csr(12'h320, 0);
  tick();
endtask

// PRV-A06 and PRV-A07. An instruction address trigger outranks a fetch
// fault. Mask machine triggers while servicing the trap and restore on MRET.
task automatic check_trap_priority;
  write_csr(12'h7a5, 8);
  check_csr(12'h7a5, 8);
  check_value(trigger_enable, 1);
  wb_exception = 16'h100a;
  wb_pc        = 32'h8060;
  tick();
  wb_exception = 0;
  check_value(st_flush, 1);
  check_value(st_interrupt, 0);
  check_csr(12'h342, 3);
  check_csr(12'h341, 32'h8060);
  check_csr(12'h7a5, 128);
  check_value(trigger_enable, 0);
  tick();
  id_instr  = 32'h3020_0073;
  id_bubble = 1'b0;
  tick();
  check_value(st_nxt_pc, 32'h8060);
  check_value(st_flush, 1);
  ex_csr_reg = 12'h7a5;
  #1;
  check_value(st_csr_rval[3], 1);
  check_value(trigger_enable, 1);
  id_instr  = 32'h0000_0013;
  id_bubble = 1'b1;
  tick();
endtask

// PRV-C01 and PRV-C03. Raise one or more pins before a redirect. A bubble
// or a busy pipeline cannot supply the resume PC. The first valid PC names
// an interrupted return, whose MPRV side effect must not reach the CSR.
task automatic check_interrupt(
// External, software and timer requests.
                               input logic [2:0] sources,
                               // Expected cause number.
                               input logic [3:0] cause,
                               // Instruction at the restart address.
                               input logic [31:0] interrupted);
  write_csr(12'h300, 32'h0002_0008);
  write_csr(12'h304, 12'h888);
  ext_int[3] = sources[2];
  ext_sint   = sources[1];
  ext_tint   = sources[0];
  id_pc      = 32'h8100;
  tick();
  check_value(st_interrupt, 0);
  check_value(irq_hold, 1);
  bu_flush  = 1'b1;
  bu_nxt_pc = 32'h8200;
  tick();
  check_value(st_interrupt, 0);
  bu_flush = 1'b0;
  tick();
  check_value(st_interrupt, 0);
  id_pc     = 32'h8200;
  id_stall  = 1'b1;
  id_bubble = 1'b0;
  id_instr  = interrupted;
  tick();
  check_value(st_interrupt, 0);
  check_value(st_flush, 0);
  check_value(irq_hold, 1);
  check_value(st_prv, 3);
  id_stall = 1'b0;
  tick();
  check_value(st_interrupt, 1);
  check_value(irq_hold, 0);
  check_value(st_prv, 3);
  check_value(st_nxt_pc, MTVEC_DEFAULT);
  check_value(vm_context[4:2], 3'b111);
  check_csr(12'h342, (64'd1 << (XLEN - 1)) | cause);
  check_csr(12'h341, 32'h8200);
  ext_int   = 0;
  ext_sint  = 1'b0;
  ext_tint  = 1'b0;
  id_bubble = 1'b1;
  id_instr  = 32'h0000_0013;
  tick();
  check_value(st_interrupt, 0);
  check_value(irq_hold, 0);
endtask

// PRV-C01 through PRV-C03. A fault in an older store must win over the
// return and over an NMI edge. The pending NMI is taken exactly once.
task automatic check_pending_nmi;
  write_csr(12'h300, 32'h0002_0008);
  id_pc        = 32'h9010;
  id_instr     = 32'h3020_0073;
  id_bubble    = 1'b0;
  wb_pc        = 32'h900c;
  wb_exception = 16'h8000;
  wb_badaddr   = 32'h8400;
  ext_nmi      = 1'b1;
  tick();
  check_value(st_flush, 1);
  check_value(st_interrupt, 0);
  check_value(st_prv, 3);
  check_value(vm_context[4:2], 3'b111);
  check_csr(12'h342, 15);
  check_csr(12'h341, 32'h900c);
  check_csr(12'h343, 32'h8400);
  wb_exception = 0;
  id_bubble    = 1'b1;
  ext_nmi      = 1'b0;
  tick();
  check_value(st_interrupt, 0);
  check_value(irq_hold, 1);
  id_bubble = 1'b0;
  id_pc     = MTVEC_DEFAULT;
  tick();
  check_value(st_interrupt, 1);
  check_value(irq_hold, 0);
  check_value(st_flush, 1);
  check_value(st_nxt_pc, MNMIVEC_DEFAULT);
  check_value(vm_context[4:2], 3'b111);
  check_csr(12'h342, 64'd1 << (XLEN - 1));
  check_csr(12'h341, MTVEC_DEFAULT);
  id_instr  = 32'h0000_0013;
  id_bubble = 1'b1;
  tick();
  id_bubble = 1'b0;
  tick();
  check_value(st_interrupt, 0);
  check_value(irq_hold, 0);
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

  check_counters();
  check_delegation();
  check_environment();
  check_trap_priority();
  check_interrupt(3'b111, 11, 32'h3020_0073);
  check_interrupt(3'b011, 3, 32'h1020_0073);
  check_interrupt(3'b001, 7, 32'h3020_0073);
  check_pending_nmi();
endtask
