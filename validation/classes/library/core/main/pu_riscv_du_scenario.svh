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
//              Debug unit scenario                                           //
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
// Directed classes transactions for the du interface.
task automatic run_component_scenario;
  // A stalled debug write selects only the CSR bank.
  dbg_stall = 1'b1;
  dbg_we    = 1'b1;
  dbg_strb  = 1'b1;
  dbg_addr  = 16'h2340;
  dbg_dati  = 32'h1357_9bdf;
  tick();
  check_value(du_stall_dly, 1);
  check_value(du_we_csr, 1);
  check_value(du_we_rf, 0);
  check_value(du_addr, 12'h340);
  check_value(du_dato, 32'h1357_9bdf);
  check_value(dbg_ack, 0);
  check_value(dbg_bp, 0);
  check_value(dbg_dato, 0);
  check_value(du_ie, 0);
  check_value(du_stall, 1);
  check_value(du_we_frf, 0);
  check_value(du_we_pc, 0);

  // A sustained request produces only one write and a third-cycle acknowledgement.
  tick();
  check_value(du_we_csr, 0);
  check_value(dbg_ack, 0);
  tick();
  check_value(dbg_ack, 1);
  dbg_strb = 1'b0;
  dbg_we   = 1'b0;
  tick();
  check_value(dbg_ack, 0);

  // Releasing a stalled processor with an exception pending requests a flush.
  du_exceptions = 32'h0000_0004;
  dbg_stall     = 1'b0;
  #1;
  check_value(du_flush, 1);
  tick();
  check_value(du_flush, 0);
  check_value(du_stall, 0);
endtask
