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
//              Multiplier scenario                                           //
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
// Directed classes transactions for the multiplier interface.
task automatic run_component_scenario;
  // MUL x3,x1,x2 occupies the configured single pipeline stage.
  st_xlen  = (XLEN == 32) ? 2'b01 : 2'b10;
  id_instr = 32'h0220_81b3;
  op_a     = 13;
  op_b     = 17;
  tick();
  check_value(mul_stall, 1);
  check_value(mul_bubble, 1);
  ex_stall = 1;
  tick();
  check_value(mul_stall, 0);
  check_value(mul_bubble, 0);
  check_value(mul_r, 221);

  // MULHU returns the high word of (2**XLEN - 1) times two.
  ex_stall = 0;
  id_instr = 32'h0220_b1b3;
  op_a     = '1;
  op_b     = 2;
  tick();
  ex_stall = 1;
  tick();
  check_value(mul_r, 1);
  check_value(mul_bubble, 0);

  // The same operands represent a negative product for signed MULH.
  ex_stall = 0;
  id_instr = 32'h0220_91b3;
  tick();
  ex_stall = 1;
  tick();
  check_value(mul_r, {XLEN{1'b1}});
  ex_stall  = 0;
  id_bubble = 1;
  tick();
  check_value(mul_bubble, 1);
  check_value(mul_stall, 0);
endtask
