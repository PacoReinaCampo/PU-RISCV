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
//              External data access scenario                                 //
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
// Directed classes transactions for the dext interface.
task automatic run_component_scenario;
  // The external adapter must retain an unaccepted write despite input changes.
  mem_req_i  = 1'b1;
  mem_adr_i  = 'h100;
  mem_size_i = 3'd2;
  mem_we_i   = 1'b1;
  mem_lock_i = 1'b1;
  mem_prot_i = 3'b101;
  mem_d_i    = 'ha5a5;
  tick();
  mem_req_i  = 1'b0;
  mem_adr_i  = 'h200;
  mem_d_i    = 'h5a5a;
  // Changing the next input must not overwrite the outstanding attributes.
  mem_prot_i = 3'b010;
  mem_lock_i = 1'b0;
  #1;
  check_value(biu_stb_o, 1'b1);
  check_value(biu_adri_o, 16'h100);
  check_value(biu_d_o, 16'ha5a5);
  check_value(biu_size_o, 3'd2);
  check_value(biu_lock_o, 1);
  check_value(biu_type_o, 0);
  check_value(biu_we_o, 1);
  check_value(biu_prot_o, 5);
  biu_stb_ack_i = 1'b1;
  #1;
  check_value(mem_adr_ack_o, 1'b1);
  tick();
  biu_stb_ack_i = 1'b0;
  biu_ack_i     = 1'b1;
  biu_adro_i    = 'h100;
  biu_q_i       = 'hd123;
  #1;
  check_value(biu_stb_o, 1'b0);
  check_value(mem_ack_o, 1'b1);
  check_value(mem_adr_o, 32'h100);
  check_value(mem_q_o, 32'hd123);
  tick();

  // Flush the next accepted transfer. Its late error must not reach the CPU.
  biu_ack_i     = 1'b0;
  mem_req_i     = 1'b1;
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;
  mem_req_i     = 1'b0;
  clr_i         = 1'b1;
  tick();
  clr_i     = 1'b0;
  biu_err_i = 1'b1;
  #1;
  check_value(mem_err_o, 1'b0);
  check_value(mem_ack_o, 1'b0);
  tick();
  biu_err_i     = 1'b0;
  mem_req_i     = 1'b1;
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;
  mem_req_i     = 1'b0;
  biu_err_i     = 1'b1;
  #1;
  check_value(mem_err_o, 1'b1);
endtask
