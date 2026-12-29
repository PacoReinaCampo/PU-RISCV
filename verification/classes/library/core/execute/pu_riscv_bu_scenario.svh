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
//              Branch unit scenario                                          //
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
// Directed classes transactions for the bu interface.
task automatic run_component_scenario;
  // BEQ x1,x2,+8 with a predicted fall-through must redirect on equality.
  id_instr = 32'h0020_8463;
  id_pc    = 32'h1200;
  op_a     = 7;
  op_b     = 7;
  tick();
  check_value(bu_bp_update, 1);
  check_value(bu_bp_btaken, 1);
  check_value(bu_nxt_pc, 32'h1208);
  check_value(bu_flush, 1);
  check_value(bu_cacheflush, 0);
  check_value(bu_exception, 0);
  check_value(bu_bp_history, 0);

  // Correctly predicted taken branches leave the pipeline intact.
  id_bp_predict = 2'b11;
  tick();
  check_value(bu_flush, 0);
  check_value(bu_bp_predict, 3);
  check_value(bu_bp_history, 1);

  // A failed comparison recovers at the sequential address.
  op_b = 9;
  tick();
  check_value(bu_bp_btaken, 0);
  check_value(bu_nxt_pc, 32'h1204);
  check_value(bu_flush, 1);
  check_value(bu_bp_history, 3);

  // JALR clears the low address bit and bypasses branch prediction.
  id_instr = 32'h0030_80e7;
  op_a     = 32'h2400;
  op_b     = 3;
  tick();
  check_value(bu_nxt_pc, 32'h2402);
  check_value(bu_bp_update, 0);
  check_value(bu_flush, 1);
endtask
