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
//              ALU scenario                                                  //
//              UVM verification                                              //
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
// Directed uvm transactions for the alu interface.
task automatic run_component_scenario;
  // ADD x3,x1,x2. Check both issue and the arithmetic result.
  st_xlen  = (XLEN == 32) ? 2'b01 : 2'b10;
  id_instr = 32'h0020_81b3;
  op_a     = 37;
  op_b     = 5;
  tick();
  check_value(alu_bubble, 0);
  check_value(ex_csr_we, 0);
  check_value(alu_r, 42);

  // A stalled SUB cannot overwrite the previous sum.
  id_instr = 32'h4020_81b3;
  ex_stall = 1;
  tick();
  check_value(alu_r, 42);
  ex_stall = 0;
  tick();
  check_value(alu_r, 32);

  // All ones represents -1 for SLT and the largest register for SLTU.
  op_a     = '1;
  op_b     = 1;
  id_instr = 32'h0020_a1b3;
  tick();
  check_value(alu_r, 1);
  id_instr = 32'h0020_b1b3;
  tick();
  check_value(alu_r, 0);

  // Addition wraps at the active register width.
  id_instr = 32'h0020_81b3;
  tick();
  check_value(alu_r, 0);
  id_bubble = 1;
  tick();
  check_value(alu_bubble, 1);

  // CSR writes must target mscratch and return its old value to the register file.
  id_bubble   = 0;
  id_instr    = 32'h3400_91f3;
  op_a        = (XLEN == 32 ? 64'h0000_0000_2468_ace0 : 64'h1357_9bdf_2468_ace0);
  st_csr_rval = (XLEN == 32 ? 64'h0000_0000_7654_3210 : 64'hfedc_ba98_7654_3210);
  tick();
  check_value(ex_csr_we, 1);
  check_value(ex_csr_reg, 12'h340);
  check_value(ex_csr_wval, (XLEN == 32 ? 64'h0000_0000_2468_ace0 : 64'h1357_9bdf_2468_ace0));
  check_value(alu_r, (XLEN == 32 ? 64'h0000_0000_7654_3210 : 64'hfedc_ba98_7654_3210));

  // CSRRS with x0 as the source is a read-only access.
  id_instr = 32'h3400_21f3;
  op_a     = '0;
  tick();
  check_value(ex_csr_we, 0);

  // CSRRSI uses only the low five bits of the decoded immediate.
  id_instr = 32'h3402_e1f3;
  op_b     = 5;
  tick();
  check_value(ex_csr_we, 1);
  check_value(ex_csr_reg, 12'h340);
  check_value(ex_csr_wval, (XLEN == 32 ? 64'h0000_0000_7654_3215 : 64'hfedc_ba98_7654_3215));

  // Suppress a decoded write during a pipeline bubble.
  id_instr  = 32'h3400_91f3;
  id_bubble = 1;
  tick();
  check_value(ex_csr_we, 0);
endtask
