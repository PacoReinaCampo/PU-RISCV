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
//              Native class verification                                     //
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

  // Compile the stimulus and checker in this module scope.
  `include "pu_riscv_pfpu32_unit_testbench_support.svh"

  // Retain agent state for the lifetime of the testbench.
  fp_environment environment;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Run the environment at the selected processor width.
  initial begin : p_test
    if (XLEN != 32 && XLEN != 64) begin
      $fatal(1, "Unsupported XLEN");
    end
    environment = new();
    environment.run();
    $display("* PASSED 1");
    $finish;
  end

  // Terminate a stalled scenario.
  initial begin : p_timeout
    #100000;
    $fatal(1, "Floating point test timeout");
  end
endmodule
