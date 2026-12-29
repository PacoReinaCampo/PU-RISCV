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
//              Register file scenario                                        //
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
// Directed classes transactions for the rf interface.
task automatic run_component_scenario;
  // A write to x0 must be invisible to normal and debug reads.
  rf_we[0]   = 1'b1;
  rf_dstv[0] = '1;
  tick();
  tick();
  check_value(rf_srcv1[0], 0);
  check_value(du_dati_rf, 0);

  // Read x5 on two independent ports after the registered read latency.
  rf_dst[0]  = 5'd5;
  rf_dstv[0] = 32'h89ab_cdef;
  rf_src1[0] = 5'd5;
  rf_src2[1] = 5'd5;
  tick();
  rf_we[0] = 1'b0;
  tick();
  check_value(rf_srcv1[0], 32'h89ab_cdef);
  check_value(rf_srcv2[1], 32'h89ab_cdef);
  check_value(rf_srcv1[1], 0);

  // A debug write overrides a competing pipeline write.
  du_stall   = 1'b1;
  du_we_rf   = 1'b1;
  du_addr    = 12'd5;
  du_dato    = 32'h1020_3040;
  rf_we[0]   = 1'b1;
  rf_dstv[0] = 32'hffff_aaaa;
  tick();
  check_value(du_dati_rf, 32'h1020_3040);
  rf_we[0] = 1'b0;
  du_we_rf = 1'b0;
  du_stall = 1'b0;
  tick();
  check_value(rf_srcv2[1], 32'h1020_3040);
endtask
