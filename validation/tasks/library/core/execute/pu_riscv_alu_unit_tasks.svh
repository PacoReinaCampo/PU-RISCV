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
//              ALU unit tasks                                                //
//              Task-based verification                                       //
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
// Check responses and drive directed scenarios for alu in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "alu sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples     = 0;
  rstn        = '0;
  clk         = '0;
  ex_stall    = '0;
  id_pc       = '0;
  id_bubble   = '0;
  id_instr    = '0;
  op_a        = '0;
  op_b        = '0;
  st_csr_rval = '0;
  st_xlen     = '0;
  tick();
  tick();
  rstn = 1;
  #1;

  // ADD x3,x1,x2. Check both issue and the arithmetic result.
  st_xlen  = (XLEN == 32) ? 2'b01 : 2'b10;
  id_instr = 32'h0020_81b3;
  op_a     = 37;
  op_b     = 5;
  tick();
  check_value(alu_bubble, 0);
  check_value(alu_r, 42);
  check_value(ex_csr_we, 0);

  // A stalled SUB cannot overwrite the previous sum.
  id_instr = 32'h4020_81b3;
  ex_stall = 1;
  tick();
  check_value(alu_r, 42);
  ex_stall = 0;
  tick();
  check_value(alu_r, 32);

  // All ones represents -1 for SLT and the largest register for SLTU.
  op_a     = '1;
  op_b     = 1;
  id_instr = 32'h0020_a1b3;
  tick();
  check_value(alu_r, 1);
  id_instr = 32'h0020_b1b3;
  tick();
  check_value(alu_r, 0);

  // Addition wraps at the active register width.
  id_instr = 32'h0020_81b3;
  tick();
  check_value(alu_r, 0);
  id_bubble = 1;
  tick();
  check_value(alu_bubble, 1);
  check_value(ex_csr_we, 0);

  // Exchange all bits of mscratch and verify the old value and the write separately.
  id_bubble   = 1'b0;
  id_instr    = 32'h3400_91f3;
  op_a        = CSR_PATTERN[XLEN-1:0];
  st_csr_rval = 'ha5;
  tick();
  check_value(ex_csr_we, 1);
  check_value(ex_csr_reg, 12'h340);
  check_value(ex_csr_wval, CSR_PATTERN[XLEN-1:0]);
  check_value(alu_r, 8'ha5);

  // Squashing the same request must suppress the architectural write.
  id_bubble = 1'b1;
  tick();
  check_value(ex_csr_we, 0);

  // CSRRS with x0 must read without writing. CSRRCI clears the selected bits.
  id_bubble = 1'b0;
  id_instr  = 32'h3400_21f3;
  op_a      = '0;
  tick();
  check_value(ex_csr_we, 0);
  check_value(alu_r, 8'ha5);
  id_instr = 32'h3403_f1f3;
  op_b     = 7;
  tick();
  check_value(ex_csr_we, 1);
  check_value(ex_csr_reg, 12'h340);
  check_value(ex_csr_wval, 8'ha0);
  check_value(alu_r, 8'ha5);

  // Carry across bit 31 is retained only when the register is wider.
  id_instr = 32'h0020_81b3;
  op_a     = 32'hffff_ffff;
  op_b     = 1;
  tick();
  check_value(alu_r, XLEN == 64 ? 64'h1_0000_0000 : 0);
  check_value(alu_bubble, 0);
  check_value(ex_csr_we, 0);
endtask
