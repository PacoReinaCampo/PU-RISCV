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
//              Floating-point result and exception checks                    //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Directed operands and expected bit patterns do not use DUT arithmetic.
module pu_riscv_pfpu32_vhdl_unit_testbench #(
  // Select the processor word width in bits.
  parameter integer XLEN = 32
);
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Count all completed vectors independently of the timeout.
  integer samples;

  // Drive explicit operands and control inputs for each scenario.
  logic        clk;
  logic        rstn;
  logic        issue;
  logic [31:0] instruction;
  logic [63:0] a;
  logic [63:0] b;
  logic [63:0] c;
  logic [63:0] integer_operand;
  logic [ 2:0] frm;
  // Observe results directly at the DUT boundary.
  wire         busy;
  wire  [68:0] result;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // The VHDL front end exposes its result plan through the simulator adapter.
  pu_riscv_pfpu32_observer u_dut (
    .clk          (clk),
    .rstn         (rstn),
    .issue_i      (issue),
    .instruction_i(instruction),
    .a_i          (a),
    .b_i          (b),
    .c_i          (c),
    .integer_i    (integer_operand),
    .frm_i        (frm),
    .busy_o       (busy),
    .result_o     (result)
  );

  // Compile the stimulus and checker in this module scope.
  `include "pu_riscv_pfpu32_vhdl_unit_testbench_support.svh"

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Run the directed vectors and check the final response count.
  initial begin : p_test
    if (XLEN != 32 && XLEN != 64) begin
      $fatal(1, "Invalid XLEN");
    end
    samples         = 0;
    clk             = 0;
    rstn            = 0;
    issue           = 0;
    instruction     = 0;
    a               = 0;
    b               = 0;
    c               = 0;
    integer_operand = 0;
    frm             = 0;
    tick();
    if (busy !== 1'b0 || result !== 69'b0) begin
      $fatal(1, "PFPU32 reset");
    end
    rstn = 1;

    // Binary16 operations with exact IEEE bit-pattern expectations.
    // Exact addition.
    execute_vector(32'h04000053, 64'hffffffffffff3c00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'hffffffffffff4200, 5'b00000);
    // Subnormal addition.
    execute_vector(32'h04000053, 64'hffffffffffff0001, 64'hffffffffffff0001, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'hffffffffffff0002, 5'b00000);
    // Exact multiplication.
    execute_vector(32'h14000053, 64'hffffffffffff3e00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'hffffffffffff4200, 5'b00000);
    // Fused cancellation leaves the exact residual -2^(-2f).
    execute_vector(32'h04000043, 64'hffffffffffff3c01, 64'hffffffffffff3bfe, 64'hffffffffffffbc00, 64'h0000000000000000,
                   3'b000, 64'hffffffffffff8010, 5'b00000);
    // Invalid infinity times zero.
    execute_vector(32'h14000053, 64'hffffffffffff7c00, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'hffffffffffff7e00, 5'b10000);
    // Signaling NaN raises NV.
    execute_vector(32'h04000053, 64'hffffffffffff7c01, 64'hffffffffffff3c00, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'hffffffffffff7e00, 5'b10000);
    // Positive overflow raises OF and NX.
    execute_vector(32'h14000053, 64'hffffffffffff7bff, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'hffffffffffff7c00, 5'b00101);
    // Half of the smallest subnormal raises UF and NX.
    execute_vector(32'h14000053, 64'hffffffffffff0001, 64'hffffffffffff3800, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'hffffffffffff0000, 5'b00011);
    // Malformed NaN box becomes a quiet NaN.
    execute_vector(32'h04000053, 64'h0000000000003c00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'hffffffffffff7e00, 5'b00000);
    // Ordered less-than.
    execute_vector(32'ha4001053, 64'hffffffffffffbc00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'h0000000000000001, 5'b00000);
    // Convert 1.5 to integer with RNE.
    execute_vector(32'hc4000053, 64'hffffffffffff3e00, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'h0000000000000002, 5'b00001);
    // Convert signed word to floating point.
    execute_vector(32'hd4000053, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h00000000fffffffe,
                   3'b000, 64'hffffffffffffc000, 5'b00000);
    // RNE positive tie.
    execute_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'hffffffffffff3c00, 5'b00001);
    // RNE negative tie.
    execute_vector(32'h04000053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b001, 64'hffffffffffffbc00, 5'b00001);
    // RTZ positive tie.
    execute_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b001, 64'hffffffffffff3c00, 5'b00001);
    // RTZ negative tie.
    execute_vector(32'h04001053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b010, 64'hffffffffffffbc00, 5'b00001);
    // RDN positive tie.
    execute_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b010, 64'hffffffffffff3c00, 5'b00001);
    // RDN negative tie.
    execute_vector(32'h04002053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b011, 64'hffffffffffffbc01, 5'b00001);
    // RUP positive tie.
    execute_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b011, 64'hffffffffffff3c01, 5'b00001);
    // RUP negative tie.
    execute_vector(32'h04003053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b100, 64'hffffffffffffbc00, 5'b00001);
    // RMM positive tie.
    execute_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b100, 64'hffffffffffff3c01, 5'b00001);
    // RMM negative tie.
    execute_vector(32'h04004053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'b000, 64'hffffffffffffbc01, 5'b00001);

    // Binary32 operations with exact IEEE bit-pattern expectations.
    // Exact addition.
    execute_vector(32'h00000053, 64'hffffffff3f800000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'hffffffff40400000, 5'b00000);
    // Subnormal addition.
    execute_vector(32'h00000053, 64'hffffffff00000001, 64'hffffffff00000001, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'hffffffff00000002, 5'b00000);
    // Exact multiplication.
    execute_vector(32'h10000053, 64'hffffffff3fc00000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'hffffffff40400000, 5'b00000);
    // Fused cancellation leaves the exact residual -2^(-2f).
    execute_vector(32'h00000043, 64'hffffffff3f800001, 64'hffffffff3f7ffffe, 64'hffffffffbf800000, 64'h0000000000000000,
                   3'b000, 64'hffffffffa8800000, 5'b00000);
    // Invalid infinity times zero.
    execute_vector(32'h10000053, 64'hffffffff7f800000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'hffffffff7fc00000, 5'b10000);
    // Signaling NaN raises NV.
    execute_vector(32'h00000053, 64'hffffffff7f800001, 64'hffffffff3f800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'hffffffff7fc00000, 5'b10000);
    // Positive overflow raises OF and NX.
    execute_vector(32'h10000053, 64'hffffffff7f7fffff, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'hffffffff7f800000, 5'b00101);
    // Half of the smallest subnormal raises UF and NX.
    execute_vector(32'h10000053, 64'hffffffff00000001, 64'hffffffff3f000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'hffffffff00000000, 5'b00011);
    // Malformed NaN box becomes a quiet NaN.
    execute_vector(32'h00000053, 64'h000000003f800000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'hffffffff7fc00000, 5'b00000);
    // Ordered less-than.
    execute_vector(32'ha0001053, 64'hffffffffbf800000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'h0000000000000001, 5'b00000);
    // Convert 1.5 to integer with RNE.
    execute_vector(32'hc0000053, 64'hffffffff3fc00000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'h0000000000000002, 5'b00001);
    // Convert signed word to floating point.
    execute_vector(32'hd0000053, 64'hffffffff00000000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h00000000fffffffe,
                   3'b000, 64'hffffffffc0000000, 5'b00000);
    // RNE positive tie.
    execute_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'hffffffff3f800000, 5'b00001);
    // RNE negative tie.
    execute_vector(32'h00000053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b001, 64'hffffffffbf800000, 5'b00001);
    // RTZ positive tie.
    execute_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b001, 64'hffffffff3f800000, 5'b00001);
    // RTZ negative tie.
    execute_vector(32'h00001053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b010, 64'hffffffffbf800000, 5'b00001);
    // RDN positive tie.
    execute_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b010, 64'hffffffff3f800000, 5'b00001);
    // RDN negative tie.
    execute_vector(32'h00002053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b011, 64'hffffffffbf800001, 5'b00001);
    // RUP positive tie.
    execute_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b011, 64'hffffffff3f800001, 5'b00001);
    // RUP negative tie.
    execute_vector(32'h00003053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b100, 64'hffffffffbf800000, 5'b00001);
    // RMM positive tie.
    execute_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b100, 64'hffffffff3f800001, 5'b00001);
    // RMM negative tie.
    execute_vector(32'h00004053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'b000, 64'hffffffffbf800001, 5'b00001);
    // Disabled binary64 request raises NV.
    execute_vector(32'h02000053, 64'h3ff0000000000000, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'b000, 64'hffffffff7fc00000, 5'b10000);
    if (samples != 45) begin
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
