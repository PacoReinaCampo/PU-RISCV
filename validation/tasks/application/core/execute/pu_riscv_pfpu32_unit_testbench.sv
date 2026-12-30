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
//              PU-RISCV CPU                                                  //
//              Single and half precision operand checks                      //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Directed operands and expected bit patterns do not use DUT arithmetic.
module pu_riscv_pfpu32_unit_testbench #(
  // Select the processor word width in bits.
  parameter integer XLEN = 32
);
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Count all completed vectors independently of the timeout.
  integer samples;

  // Drive explicit operands and control inputs for each scenario.
  logic [63:0] a;
  logic [63:0] b;
  logic [63:0] c;
  logic [ 1:0] source_fmt;
  logic [ 1:0] fmt;
  // Observe results directly at the DUT boundary.
  wire  [63:0] unboxed_a;
  wire  [63:0] unboxed_b;
  wire  [63:0] unboxed_c;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Observe all three operand outputs together.
  // The SV PFPU32 boundary performs operand unboxing only.
  pu_riscv_pfpu32_top u_dut (
    .a_i         (a),
    .b_i         (b),
    .c_i         (c),
    .source_fmt_i(source_fmt),
    .fmt_i       (fmt),
    .a_o         (unboxed_a),
    .b_o         (unboxed_b),
    .c_o         (unboxed_c)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Check the source and instruction operand tags.
  // Only operand A follows the conversion source format.
  task automatic check_operands(input logic [1:0] source_format,  // Encoding of the conversion input format.
                                input logic [1:0] instruction_format,  // Precision encoded in the instruction.
                                input logic [63:0] raw_a,  // First boxed operand before unpacking.
                                input logic [63:0] raw_b,  // Second boxed operand before unpacking.
                                input logic [63:0] raw_c,  // Third boxed operand before unpacking.
                                input logic [63:0] expected_a,  // Expected first operand after NaN-box validation.
                                input logic [63:0] expected_b,  // Expected second operand after NaN-box validation.
                                input logic [63:0] expected_c);  // Expected third operand after NaN-box validation.
    source_fmt = source_format;
    fmt        = instruction_format;
    a          = raw_a;
    b          = raw_b;
    c          = raw_c;
    #1;
    if ({unboxed_a, unboxed_b, unboxed_c} !== {expected_a, expected_b, expected_c}) begin
      $fatal(1, "PFPU32 vector %0d got %h %h %h", samples, unboxed_a, unboxed_b, unboxed_c);
    end
    samples = samples + 1;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Run the directed vectors and check the final response count.
  initial begin : p_test
    samples = 0;
    if (XLEN != 32 && XLEN != 64) begin
      $fatal(1, "Invalid XLEN");
    end
    // All source and destination pairs, including minus zero and subnormals.
    check_operands(2'd2, 2'd2, 64'hffffffffffff8000, 64'hffffffffffff0001, 64'hffffffffffffbc00, 64'h0000000000008000,
                   64'h0000000000000001, 64'h000000000000bc00);
    check_operands(2'd2, 2'd2, 64'h7fffffffffff8000, 64'hfffffffffffe0001, 64'h7fffffffffffbc00, 64'h0000000000007e00,
                   64'h0000000000007e00, 64'h0000000000007e00);
    check_operands(2'd2, 2'd0, 64'hffffffffffff8000, 64'hffffffff00000001, 64'hffffffffbf800000, 64'h0000000000008000,
                   64'h0000000000000001, 64'h00000000bf800000);
    check_operands(2'd2, 2'd0, 64'h7fffffffffff8000, 64'hfffffffe00000001, 64'h7fffffffbf800000, 64'h0000000000007e00,
                   64'h000000007fc00000, 64'h000000007fc00000);
    check_operands(2'd2, 2'd1, 64'hffffffffffff8000, 64'h0000000000000001, 64'hbff0000000000000, 64'h0000000000008000,
                   64'h0000000000000001, 64'hbff0000000000000);
    check_operands(2'd2, 2'd1, 64'h7fffffffffff8000, 64'h0000000000000001, 64'h3ff0000000000000, 64'h0000000000007e00,
                   64'h0000000000000001, 64'h3ff0000000000000);
    check_operands(2'd0, 2'd2, 64'hffffffff80000000, 64'hffffffffffff0001, 64'hffffffffffffbc00, 64'h0000000080000000,
                   64'h0000000000000001, 64'h000000000000bc00);
    check_operands(2'd0, 2'd2, 64'h7fffffff80000000, 64'hfffffffffffe0001, 64'h7fffffffffffbc00, 64'h000000007fc00000,
                   64'h0000000000007e00, 64'h0000000000007e00);
    check_operands(2'd0, 2'd0, 64'hffffffff80000000, 64'hffffffff00000001, 64'hffffffffbf800000, 64'h0000000080000000,
                   64'h0000000000000001, 64'h00000000bf800000);
    check_operands(2'd0, 2'd0, 64'h7fffffff80000000, 64'hfffffffe00000001, 64'h7fffffffbf800000, 64'h000000007fc00000,
                   64'h000000007fc00000, 64'h000000007fc00000);
    check_operands(2'd0, 2'd1, 64'hffffffff80000000, 64'h0000000000000001, 64'hbff0000000000000, 64'h0000000080000000,
                   64'h0000000000000001, 64'hbff0000000000000);
    check_operands(2'd0, 2'd1, 64'h7fffffff80000000, 64'h0000000000000001, 64'h3ff0000000000000, 64'h000000007fc00000,
                   64'h0000000000000001, 64'h3ff0000000000000);
    check_operands(2'd1, 2'd2, 64'h8000000000000000, 64'hffffffffffff0001, 64'hffffffffffffbc00, 64'h8000000000000000,
                   64'h0000000000000001, 64'h000000000000bc00);
    check_operands(2'd1, 2'd2, 64'h0000000000000000, 64'hfffffffffffe0001, 64'h7fffffffffffbc00, 64'h0000000000000000,
                   64'h0000000000007e00, 64'h0000000000007e00);
    check_operands(2'd1, 2'd0, 64'h8000000000000000, 64'hffffffff00000001, 64'hffffffffbf800000, 64'h8000000000000000,
                   64'h0000000000000001, 64'h00000000bf800000);
    check_operands(2'd1, 2'd0, 64'h0000000000000000, 64'hfffffffe00000001, 64'h7fffffffbf800000, 64'h0000000000000000,
                   64'h000000007fc00000, 64'h000000007fc00000);
    check_operands(2'd1, 2'd1, 64'h8000000000000000, 64'h0000000000000001, 64'hbff0000000000000, 64'h8000000000000000,
                   64'h0000000000000001, 64'hbff0000000000000);
    check_operands(2'd1, 2'd1, 64'h0000000000000000, 64'h0000000000000001, 64'h3ff0000000000000, 64'h0000000000000000,
                   64'h0000000000000001, 64'h3ff0000000000000);
    if (samples != 18) begin
      $fatal(1, "Incomplete pfpu32 sequence");
    end
    $display("TASKS pfpu32 XLEN=%0d checks=%0d", XLEN, samples);
    $display("* PASSED 1");
    $finish;
  end

  // Bound completion independently of transaction-level checks.
  initial begin : p_timeout
    #100000;
    $fatal(1, "pfpu32 timeout");
  end
endmodule
