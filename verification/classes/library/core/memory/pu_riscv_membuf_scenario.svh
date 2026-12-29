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
//              Memory buffer scenario                                        //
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
// Directed classes transactions for the membuf interface.
task automatic run_component_scenario;
  // The first request bypasses the empty FIFO and becomes outstanding.
  ena_i = 1'b1;
  req_i = 1'b1;
  d_i   = 'h5a;
  #1;
  check_value(empty_o, 1'b1);
  check_value(full_o, 0);
  check_value(req_o, 1'b1);
  check_value(q_o, 8'h5a);
  tick();

  // A second request waits for the first acknowledgement.
  d_i = 'ha5;
  #1;
  check_value(req_o, 1'b0);
  tick();
  req_i = 1'b0;
  d_i   = 'h33;
  #1;
  check_value(empty_o, 1'b0);
  check_value(q_o, 8'ha5);
  check_value(full_o, 1);
  ack_i = 1'b1;
  #1;
  check_value(req_o, 1'b1);
  tick();
  check_value(empty_o, 1'b1);
  check_value(req_o, 1'b0);
  check_value(full_o, 0);
  tick();

  // Clear prevents a new request from crossing the empty buffer.
  ack_i = 1'b0;
  req_i = 1'b1;
  clr_i = 1'b1;
  #1;
  check_value(req_o, 1'b0);
  tick();
  clr_i = 1'b0;
  #1;
  check_value(req_o, 1'b1);
  check_value(q_o, 8'h33);
endtask
