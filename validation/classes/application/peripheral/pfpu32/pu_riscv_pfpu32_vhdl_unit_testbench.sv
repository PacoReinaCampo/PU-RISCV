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
//              Native class verification                                     //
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
  // Bind the floating-point data and status ports.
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
