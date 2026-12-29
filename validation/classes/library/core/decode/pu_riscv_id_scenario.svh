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
//              Instruction decode scenario                                   //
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
// Directed classes transactions for the id interface.
task automatic run_component_scenario;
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
endtask
