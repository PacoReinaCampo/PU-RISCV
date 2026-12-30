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
//              Multiplexer scenario                                          //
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
// Directed classes transactions for the mux interface.
task automatic run_component_scenario;
  // Port one wins simultaneous requests. Only that port sees the address grant.
  biu_adri_i[0] = 'h40;
  biu_adri_i[1] = 'h80;
  biu_d_i[1]    = 'h55aa;
  biu_we_i      = 2'b10;
  biu_lock_i[1] = 1'b1;
  biu_size_i[1] = 3'd2;
  biu_prot_i[1] = 3'b101;
  biu_req_i     = 2'b11;
  biu_req_ack_i = 1'b1;
  #1;
  check_value(biu_req_o, 1'b1);
  check_value(biu_adri_o, 8'h80);
  check_value(biu_we_o, 1'b1);
  check_value(biu_d_o, 16'h55aa);
  check_value(biu_req_ack_o, 2'b10);
  check_value(biu_lock_o, 1);
  check_value(biu_size_o, 2);
  check_value(biu_type_o, 0);
  check_value(biu_prot_o, 5);
  tick();

  // Back-to-back transfers return the previous response during the next grant.
  biu_req_i   = 2'b01;
  biu_ack_i   = 1'b1;
  biu_d_ack_i = 1'b1;
  biu_adro_i  = 'h80;
  biu_q_i     = RESPONSE_A[XLEN-1:0];
  #1;
  check_value(biu_ack_o, 2'b10);
  check_value(biu_req_ack_o, 2'b01);
  check_value(biu_adri_o, 8'h40);
  check_value(biu_we_o, 1'b0);
  check_value(biu_d_ack_o, 2);
  // Response payload is broadcast to both ports, but only the owner is acknowledged.
  check_value(biu_adro_o[0], 8'h80);
  check_value(biu_adro_o[1], 8'h80);
  check_value(biu_q_o[0], RESPONSE_A[XLEN-1:0]);
  check_value(biu_q_o[1], RESPONSE_A[XLEN-1:0]);
  tick();
  biu_req_i     = '0;
  biu_req_ack_i = 1'b0;
  biu_ack_i     = 1'b0;
  biu_d_ack_i   = 1'b0;
  biu_err_i     = 1'b1;
  biu_adro_i    = 'h40;
  biu_q_i       = RESPONSE_B[XLEN-1:0];
  #1;
  check_value(biu_req_o, 1'b0);
  check_value(biu_err_o, 2'b01);
  check_value(biu_adro_o[0], 8'h40);
  check_value(biu_adro_o[1], 8'h40);
  check_value(biu_q_o[0], RESPONSE_B[XLEN-1:0]);
  check_value(biu_q_o[1], RESPONSE_B[XLEN-1:0]);
  tick();

  // An outstanding read on port zero blocks the next owner despite downstream readiness.
  biu_err_i     = 1'b0;
  biu_we_i      = 2'b00;
  biu_req_i     = 2'b01;
  biu_req_ack_i = 1'b1;
  #1;
  check_value(biu_req_ack_o, 2'b01);
  tick();
  biu_req_i = 2'b10;
  #1;
  check_value(biu_req_o, 1'b0);
  check_value(biu_req_ack_o, 2'b00);
  tick();

  // The completion and new grant must select different ports on this edge.
  biu_ack_i = 1'b1;
  #1;
  check_value(biu_ack_o, 2'b01);
  check_value(biu_req_ack_o, 2'b10);
  tick();
  biu_req_i     = 2'b00;
  biu_req_ack_i = 1'b0;
  biu_ack_i     = 1'b0;
  tick();
  biu_err_i = 1'b1;
  #1;
  check_value(biu_err_o, 2'b10);
endtask
