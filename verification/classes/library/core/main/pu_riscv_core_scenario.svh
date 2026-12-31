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
//              Core scenario                                                 //
//              Class-based verification                                      //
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
// Directed classes transactions for the core interface.
task automatic run_component_scenario;
  // The first state redirect loads PC_INIT even when fetch is stalled.
  check_value(st_prv, 3);
  check_value(if_flush, 1);
  check_value(bu_cacheflush, 0);
  check_value(dbg_ack, 0);
  check_value(dbg_bp, 0);
  check_value(dbg_dato, 0);
  check_value(if_stall, 0);

  // Validate every region before the first state-changing instruction.
  for (int region = 0; region < PMP_CNT; region++) begin
    check_value(st_pmpcfg[region], 0);
    check_value(st_pmpaddr[region], 0);
  end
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

  // Transfer SW x0,256(x0) followed by a NOP in the upper word.
  if_parcel       = 64'h0000_0013_1000_2023;
  if_parcel_pc    = PC_INIT;
  if_parcel_valid = '1;
  tick();
  if_parcel_valid = '0;
  for (int cycle = 0; cycle < 8 && dmem_req !== 1'b1; cycle++) begin
    tick();
  end
  check_value(dmem_req, 1);
  check_value(dmem_adr, 12'h100);
  check_value(dmem_size, 2);
  check_value(dmem_we, 1);
  check_value(dmem_d, 0);
endtask
