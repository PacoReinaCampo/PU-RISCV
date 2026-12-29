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
//              Instruction fetch scenario                                    //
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
// Directed classes transactions for the if interface.
task automatic run_component_scenario;
  // A state redirect outranks a simultaneous branch and stalls.
  st_flush        = 1;
  bu_flush        = 1;
  st_nxt_pc       = 32'h2000;
  bu_nxt_pc       = 32'h3000;
  if_stall_nxt_pc = 1;
  tick();
  check_value(if_nxt_pc, 32'h2000);
  check_value(if_pc, 32'h2000);
  check_value(if_flush, 1);
  check_value(if_bubble, 1);

  // A branch redirect alone must reach the fetch address.
  st_flush = 0;
  tick();
  check_value(if_nxt_pc, 32'h3000);
  bu_flush = 0;
  tick();
  check_value(if_nxt_pc, 32'h3000);
  check_value(if_flush, 0);

  // Feed both halves of ADDI x1,x0,5 and wait for predecode.
  if_stall_nxt_pc = 0;
  if_parcel_pc    = 32'h3000;
  if_parcel       = 32'h0050_0093;
  if_parcel_valid = 3;
  tick();
  check_value(if_nxt_pc, 32'h3004);
  check_value(if_bubble, 1);
  if_parcel_valid = 0;
  tick();
  check_value(if_instr, 32'h0050_0093);
  check_value(if_bubble, 0);
  check_value(if_pc, 32'h3000);
  check_value(if_bp_predict, 0);
  check_value(if_exception, 0);

  // Decode backpressure holds a valid instruction across a missing parcel.
  id_stall = 1;
  tick();
  check_value(if_stall, 1);
  check_value(if_instr, 32'h0050_0093);
  id_stall = 0;
  tick();
  check_value(if_bubble, 1);
endtask
