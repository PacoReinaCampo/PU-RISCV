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
//              Execution scenario                                            //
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
// Directed classes transactions for the execution interface.
task automatic run_component_scenario;
  // ADD x3,x1,x2 takes both register file sources instead of decoded data.
  st_xlen       = (XLEN == 32) ? 2'b01 : 2'b10;
  id_pc         = 32'h2000;
  id_instr      = 32'h0020_81b3;
  id_userf_op_a = 1;
  id_userf_op_b = 1;
  rf_srcv1      = 7;
  rf_srcv2      = 9;
  tick();
  check_value(ex_pc, 32'h2000);
  check_value(ex_r, 16);
  check_value(ex_bubble, 0);
  check_value(ex_stall, 0);
  check_value(dmem_req, 0);
  check_value(bu_bp_btaken, 0);
  check_value(bu_bp_history, 0);
  check_value(bu_bp_predict, 0);
  check_value(bu_bp_update, 0);
  check_value(bu_cacheflush, 0);
  check_value(bu_flush, 0);
  check_value(bu_nxt_pc, 32'h2004);
  check_value(ex_exception, 0);
  check_value(ex_csr_we, 0);

  // EX forwarding has priority over MEM. Source B uses WB forwarding.
  id_pc          = 32'h2004;
  id_bypex_op_a  = 1;
  id_bypmem_op_a = 1;
  id_bypwb_op_b  = 1;
  mem_r          = 41;
  wb_r           = 3;
  tick();
  check_value(ex_r, 19);
  check_value(ex_pc, 32'h2004);

  // Backpressure freezes the instruction, PC and result together.
  id_instr = 32'h4020_81b3;
  id_pc    = 32'h2008;
  wb_stall = 1;
  tick();
  check_value(ex_stall, 1);
  check_value(ex_instr, 32'h0020_81b3);
  check_value(ex_r, 19);
  check_value(ex_pc, 32'h2004);

  // Release backpressure and execute SUB using MEM and WB sources.
  id_bypex_op_a = 0;
  wb_stall      = 0;
  tick();
  check_value(ex_stall, 0);
  check_value(ex_r, 38);
  check_value(ex_pc, 32'h2008);

  // CSRRW returns the old CSR value and writes the unforwarded source.
  id_bypmem_op_a = 0;
  id_bypwb_op_b  = 0;
  id_instr       = 32'h3400_91f3;
  st_csr_rval    = 'haa;
  rf_srcv1       = 64'hdeaf_beef_0123_4567;
  tick();
  check_value(ex_csr_reg, 12'h340);
  check_value(ex_csr_we, 1);
  check_value(ex_csr_wval, XLEN == 32 ? 64'h0123_4567 : 64'hdeaf_beef_0123_4567);
  check_value(ex_r, 8'haa);
  id_bubble = 1;
  tick();
  check_value(ex_csr_we, 0);

  // SW x2,0(x1) emits a word request without a CSR side effect.
  id_bubble = 0;
  id_instr  = 32'h0020_a023;
  rf_srcv1  = 'h180;
  rf_srcv2  = 'h5a5a;
  tick();
  check_value(dmem_req, 1);
  check_value(dmem_we, 1);
  check_value(dmem_size, 2);
  check_value(dmem_adr, 12'h180);
  check_value(dmem_d, 16'h5a5a);
  check_value(ex_csr_we, 0);
endtask
