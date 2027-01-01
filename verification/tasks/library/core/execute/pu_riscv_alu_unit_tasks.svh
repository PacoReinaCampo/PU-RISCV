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

// Check the reduction against closed-form counts for each source pattern.
// The DUT may implement a tree, but the expected data never traverse it.
task automatic check_population(input logic word_mode,  // Ignore the high half on RV64 word operations.
                                input logic [63:0] pattern,  // Raw source before truncation to XLEN.
                                input integer leading,  // Number of zero bits before the first one.
                                input integer trailing,  // Number of zero bits after the last one.
                                input integer population);  // Number of set bits in the active width.
  op_a     = pattern[XLEN-1:0];
  id_instr = word_mode ? 32'h6000_919b : 32'h6000_9193;
  tick();
  check_value({alu_bubble, ex_csr_we}, 0);
  check_value(alu_r, leading);
  id_instr = word_mode ? 32'h6010_919b : 32'h6010_9193;
  tick();
  check_value({alu_bubble, ex_csr_we}, 0);
  check_value(alu_r, trailing);
  id_instr = word_mode ? 32'h6020_919b : 32'h6020_9193;
  tick();
  check_value({alu_bubble, ex_csr_we}, 0);
  check_value(alu_r, population);
endtask

// Check every singleton and the boundary between the two reduction halves.
task automatic exercise_reduction(input logic word_mode);  // Select CLZW, CTZW and CPOPW.
  // In word mode, poison the upper half to expose accidental full-width counts.
  integer        width;
  logic   [63:0] upper;
  width     = word_mode ? 32 : XLEN;
  upper     = word_mode ? 64'hffff_ffff_0000_0000 : 0;
  id_bubble = 0;
  op_b      = '0;
  for (integer lane = 0; lane < width; lane = lane + 1) begin
    check_population(word_mode, upper | (64'd1 << lane), width - lane - 1, lane, 1);
  end
  check_population(word_mode, upper, width, width, 0);
  check_population(word_mode, upper | (64'd3 << (width / 2 - 1)), width / 2 - 1, width / 2 - 1, 2);
  check_population(word_mode, 64'haaaa_aaaa_aaaa_aaaa, 0, 1, width / 2);
  check_population(word_mode, '1, 0, 0, width);

  // The result must remain available to an ADD across a held execute edge.
  id_instr = 32'h0021_8233;
  op_a     = alu_r;
  op_b     = 1;
  ex_stall = 1;
  tick();
  check_value(alu_r, width);
  ex_stall = 0;
  tick();
  check_value(alu_r, width + 1);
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

  // Exercise the same source boundaries at full width and in RV64 word mode.
  exercise_reduction(1'b0);
  if (XLEN == 64) begin
    exercise_reduction(1'b1);
  end
endtask
