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
//              Uncached instruction core scenario                            //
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
// Directed classes transactions for the noicache_core interface.
task automatic run_component_scenario;
  // Instruction requests stay blocked until the data-side flush completes.
  if_nxt_pc = 'h100;
  st_prv    = 2'b11;
  #1;
  check_value(biu_stb, 1'b0);
  check_value(if_stall_nxt_pc, 1'b1);
  dcflush_rdy = 1'b1;
  biu_stb_ack = 1'b1;
  #1;
  check_value(biu_stb, 1'b1);
  check_value(biu_adri, 16'h0100);
  check_value(biu_size, XLEN == 64 ? 3'd3 : 3'd2);
  check_value(biu_we, 1'b0);
  check_value(biu_prv, 2'b11);
  check_value(biu_is_cacheable, 1'b1);
  check_value(biu_di, 0);
  check_value(biu_is_instruction, 1);
  check_value(biu_lock, 0);
  check_value(biu_type, 0);
  tick();

  // Prime both outstanding address slots, then accept the oldest response.
  if_nxt_pc = 'h104;
  tick();
  biu_stb_ack = 1'b0;
  biu_ack     = 1'b1;
  biu_do      = 'h00f0_0093;
  biu_adro    = 'h100;
  tick();
  biu_ack = 1'b0;
  #1;
  check_value(if_parcel_valid, 1'b1);
  check_value(if_parcel_pc, 16'h100);
  check_value(if_parcel[31:0], 32'h00f0_0093);
  check_value(if_parcel_misaligned, 0);
  if_flush = 1'b1;
  #1;
  check_value(if_parcel_valid, 1'b0);
  check_value(biu_stb, 1'b0);
  tick();
endtask
