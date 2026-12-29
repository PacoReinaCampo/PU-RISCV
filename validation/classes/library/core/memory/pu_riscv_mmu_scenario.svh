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
//              MMU scenario                                                  //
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
// Directed classes transactions for the mmu interface.
task automatic run_component_scenario;
  // The current translation stage forwards the virtual address unchanged.
  vreq_i  = 1'b1;
  vadr_i  = {1'b1, {(XLEN - 1) {1'b0}}};
  vsize_i = 3'd2;
  vlock_i = 1'b1;
  vprot_i = 3'b101;
  vwe_i   = 1'b1;
  vd_i    = 'h1234_abcd;
  tick();
  check_value(preq_o, 1'b1);
  check_value(padr_o, 64'd1 << (XLEN - 1));
  check_value(psize_o, 3'd2);
  check_value(plock_o, 1'b1);
  check_value(pprot_o, 3'b101);
  check_value(pwe_o, 1'b1);
  check_value(pd_o, 32'h1234_abcd);
  check_value(page_fault_o, 1'b0);

  // A clear kills the request. A later read starts a new address phase.
  clr_i = 1'b1;
  tick();
  check_value(preq_o, 1'b0);
  clr_i  = 1'b0;
  vwe_i  = 1'b0;
  vadr_i = 'h80;
  tick();
  check_value(preq_o, 1'b1);
  check_value(pwe_o, 1'b0);
  check_value(padr_o, 8'h80);
  vreq_i = 1'b0;
  tick();
  check_value(preq_o, 1'b0);
endtask
