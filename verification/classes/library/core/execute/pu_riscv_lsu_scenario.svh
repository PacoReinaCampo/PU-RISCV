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
//              Load/store unit scenario                                      //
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
// Directed classes transactions for the lsu interface.
task automatic run_component_scenario;
  // LW x3,12(x1) selects a four-byte read at the computed address.
  st_xlen  = (XLEN == 32) ? 2'b01 : 2'b10;
  id_instr = 32'h00c0_a183;
  op_a     = 32'h1000;
  op_b     = 12;
  tick();
  check_value(dmem_req, 1);
  check_value(dmem_we, 0);
  check_value(dmem_size, 2);
  check_value(dmem_adr, 32'h100c);
  check_value(lsu_bubble, 0);
  check_value(lsu_exception, 0);
  check_value(lsu_r, 0);
  check_value(lsu_stall, 0);

  // SB x2,1(x1) writes only the low byte into the second lane.
  id_instr = 32'h0020_80a3;
  op_b     = 32'h1234_5678;
  tick();
  check_value(dmem_req, 1);
  check_value(dmem_we, 1);
  check_value(dmem_size, 0);
  check_value(dmem_adr, 32'h1001);
  check_value(dmem_d, 32'h7800);

  // Suppress store side effects on a prior exception and on a bubble.
  mem_exception = 1;
  tick();
  check_value(dmem_req, 0);
  check_value(lsu_bubble, 1);
  mem_exception = 0;
  id_bubble     = 1;
  tick();
  check_value(dmem_req, 0);
endtask
