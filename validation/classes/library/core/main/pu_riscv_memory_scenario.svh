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
//              Memory scenario                                               //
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
// Directed classes transactions for the memory interface.
task automatic run_component_scenario;
  // Latch one complete execution result and its associated memory address.
  check_value(mem_bubble, 1);
  ex_pc    = 32'h8000_0024;
  ex_instr = 32'h0010_0093;
  ex_r     = 1;
  dmem_adr = 32'h2040;
  tick();
  check_value(mem_bubble, 0);
  check_value(mem_pc, 32'h8000_0024);
  check_value(mem_instr, 32'h0010_0093);
  check_value(mem_r, 1);
  check_value(mem_memadr, 32'h2040);

  // Stall writeback while changing the incoming packet.
  wb_stall     = 1'b1;
  ex_pc        = 32'h8000_0028;
  ex_instr     = 32'h0020_0093;
  ex_r         = 2;
  dmem_adr     = 32'h2048;
  ex_exception = 16'h0004;
  tick();
  check_value(mem_pc, 32'h8000_0024);
  check_value(mem_r, 1);
  check_value(mem_exception, 0);

  // Releasing the stall accepts the new packet and pulses its exception once.
  wb_stall = 1'b0;
  tick();
  check_value(mem_pc, 32'h8000_0028);
  check_value(mem_r, 2);
  check_value(mem_memadr, 32'h2048);
  check_value(mem_exception, 16'h0004);
  tick();
  check_value(mem_exception, 0);
endtask
