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
//              Instruction memory controller scenario                        //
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
// Directed classes transactions for the imem_ctrl interface.
task automatic run_component_scenario;
  // Configure executable uncached memory. No fetch may start during a data flush.
  st_prv_i     = 2'b11;
  pma_cfg_i[0] = 14'h1e01;
  pma_adr_i[0] = 'h400;
  nxt_pc_i     = 'h100;
  #1;
  check_value(stall_nxt_pc_o, 1'b1);
  check_value(parcel_valid_o, 1'b0);
  dcflush_rdy_i = 1'b1;
  #1;
  check_value(stall_nxt_pc_o, 1'b0);
  tick();
  dcflush_rdy_i = 1'b0;
  #1;
  check_value(biu_stb_o, 1'b1);
  check_value(biu_adri_o, 16'h100);
  check_value(biu_we_o, 1'b0);
  check_value(biu_size_o, 3'd2);
  check_value(biu_d_o, 0);
  check_value(biu_lock_o, 0);
  check_value(biu_prot_o, 2);
  check_value(biu_type_o, 0);
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;
  biu_q_i       = 'h0000_0013;
  biu_ack_i     = 1'b1;
  tick();
  biu_ack_i = 1'b0;
  #1;
  check_value(parcel_valid_o[1:0], 2'b11);
  check_value(parcel_pc_o, 16'h100);
  check_value(parcel_o[31:0], 32'h0000_0013);
  check_value(err_o, 1'b0);
  check_value(misaligned_o, 0);
  check_value(page_fault_o, 0);

  // The fetch queue retains a stalled instruction until a pipeline flush.
  stall_i = 1'b1;
  tick();
  check_value(parcel_valid_o[1:0], 2'b11);
  check_value(parcel_pc_o, 16'h100);
  flush_i = 1'b1;
  tick();
  check_value(parcel_valid_o, 1'b0);
endtask
