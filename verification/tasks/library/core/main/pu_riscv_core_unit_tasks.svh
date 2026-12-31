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
//              Core unit tasks                                               //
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
// Check responses and drive directed scenarios for core in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "core sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Exercise the real register files through the debug handshake.
task automatic debug_register(input integer address,  // Select the register and debug bank.
                              input logic writing,  // Set for a write transaction.
                              input logic [XLEN-1:0] data);  // Value to write or expect on a read.
  dbg_addr = PLEN'(address);
  dbg_dati = data;
  dbg_we   = writing;
  dbg_strb = 1'b1;
  for (integer cycle = 0; cycle < 8 && dbg_ack === 1'b0; cycle++) begin
    tick();
  end
  if (dbg_ack !== 1'b1 || (!writing && dbg_dato !== data)) begin
    $fatal(1, "Debug address %h expected %h observed %h ack %b", address, data, dbg_dato, dbg_ack);
  end
  dbg_strb = 1'b0;
  dbg_we   = 1'b0;
  tick();
  if (dbg_ack !== 1'b0) begin
    $fatal(1, "Debug acknowledgement did not release");
  end
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples              = 0;
  rstn                 = '0;
  clk                  = '0;
  if_stall_nxt_pc      = '0;
  if_parcel            = '0;
  if_parcel_pc         = '0;
  if_parcel_valid      = '0;
  if_parcel_misaligned = '0;
  if_parcel_page_fault = '0;
  dmem_q               = '0;
  dmem_ack             = '0;
  dmem_err             = '0;
  dmem_misaligned      = '0;
  dmem_page_fault      = '0;
  ext_nmi              = '0;
  ext_tint             = '0;
  ext_sint             = '0;
  ext_int              = '0;
  dbg_stall            = '0;
  dbg_strb             = '0;
  dbg_we               = '0;
  dbg_addr             = '0;
  dbg_dati             = '0;
  tick();
  tick();
  rstn = 1;
  #1;

  // The first state redirect loads PC_INIT even when fetch is stalled.
  check_value(st_prv, 3);
  check_value(if_flush, 1);
  // Reset must clear the configuration and address of every PMP region.
  for (integer region = 0; region < PMP_CNT; region = region + 1) begin
    check_value(st_pmpcfg[region], 0);
    check_value(st_pmpaddr[region], 0);
  end
  check_value(bu_cacheflush, 0);
  check_value(dbg_ack, 0);
  check_value(dbg_bp, 0);
  check_value(dbg_dato, 0);
  check_value(if_stall, 0);
  if_stall_nxt_pc = 1'b1;
  tick();
  check_value(if_nxt_pc, PC_INIT);
  check_value(if_flush, 0);
  tick();
  check_value(if_nxt_pc, PC_INIT);

  // Each accepted beat advances the address by the configured transfer width.
  if_stall_nxt_pc = 1'b0;
  tick();
  check_value(if_nxt_pc, PC_INIT + XLEN'(PARCEL_SIZE / 8));
  tick();
  check_value(if_nxt_pc, PC_INIT + XLEN'(2 * (PARCEL_SIZE / 8)));
  check_value(dmem_req, 0);

  // Reset must restart the fetch stream after forward progress.
  rstn = 1'b0;
  tick();
  check_value(if_flush, 1);
  rstn = 1'b1;
  tick();
  check_value(if_nxt_pc, PC_INIT);

  // Supply SW x0,320(x0) and wait at most eight cycles for the first store.
  if_parcel       = 64'h0000_0013_1400_2023;
  if_parcel_pc    = PC_INIT;
  if_parcel_valid = '1;
  tick();
  if_parcel_valid = '0;
  for (integer cycle = 0; cycle < 8 && dmem_req === 1'b0; cycle = cycle + 1) begin
    tick();
  end
  check_value(dmem_req, 1);
  check_value(dmem_size, 2);
  check_value(dmem_we, 1);
  check_value(dmem_adr, 16'h140);
  check_value(dmem_d, 0);

  // Write every slot before reading to expose index and bank aliasing.
  rstn = 1'b0;
  tick();
  rstn      = 1'b1;
  dbg_stall = 1'b1;
  tick();
  for (integer pass = 0; pass < 2; pass++) begin
    for (integer index = 0; index < 32; index++) begin
      debug_register(4096 + index, pass == 0, index == 0 && pass == 1 ? '0 : XLEN'(128 + index));
      debug_register(4352 + index, pass == 0, XLEN'(384 + index));
    end
  end
  $display("DEBUG GPR/FPR readback passed for all 32 indices");
endtask
