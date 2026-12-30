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
//              Multiplier                                                    //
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

import pu_riscv_verilog_pkg::*;

// Select operand signs and stage the product for the configured multiplication latency.
module pu_riscv_multiplier #(
  // Processor word size and associated interface widths.
  parameter XLEN         = 64,
  parameter ILEN         = 64,
  parameter MULT_LATENCY = 1
) (
  // Reset and clock inputs.
  input rstn,
  input clk,

  // Execution stage backpressure.
  input      ex_stall,
  output reg mul_stall,

  // Instruction validity and decode information.
  input            id_bubble,
  input [ILEN-1:0] id_instr,

  // Arithmetic source operands.
  input [XLEN-1:0] opA,
  input [XLEN-1:0] opB,

  // from State
  input [1:0] st_xlen,

  // to WB
  output reg            mul_bubble,
  output reg [XLEN-1:0] mul_r
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Intermediate width for a full product.
  localparam DXLEN = 2 * XLEN;

  // Bounds for the multiply pipeline.
  localparam MAX_LATENCY = 3;
  localparam LATENCY = MULT_LATENCY > MAX_LATENCY ? MAX_LATENCY : MULT_LATENCY;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////

  // Sign-extend a word to the configured register width.
  function [XLEN-1:0] sext32;
    // Input value before conversion.
    input [31:0] operand;
    // Sign bit used to extend the operand.
    logic sign;

    sign   = operand[31];
    sext32 = {{XLEN - 32{sign}}, operand};
  endfunction

  // Compute the two's complement of an operand.
  function [XLEN-1:0] twos;
    // Operand supplied to the arithmetic helper.
    input [XLEN-1:0] a;

    twos = ~a + 'h1;
  endfunction

  // Compute the two's complement of the full product.
  function [DXLEN-1:0] twos_dxlen;
    // Operand supplied to the arithmetic helper.
    input [DXLEN-1:0] a;

    twos_dxlen = ~a + 'h1;
  endfunction

  // Return the unsigned magnitude of a signed operand.
  function [XLEN-1:0] abs;
    // Operand supplied to the arithmetic helper.
    input [XLEN-1:0] a;

    abs = a[XLEN-1] ? twos(a) : a;
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Transfer state encodings.
  localparam ST_IDLE = 1'b0;
  localparam ST_WAIT = 1'b1;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Select word-width arithmetic.
  logic              xlen32;
  logic [ILEN  -1:0] mul_instr;

  // Encoded operation and function fields.
  logic [6:2] opcode;
  logic [6:2] mul_opcode;
  logic [2:0] func3;
  logic [2:0] mul_func3;
  logic [6:0] func7;
  logic [6:0] mul_func7;

  // Operand generation
  logic [31:0] op_a32;
  logic [31:0] op_b32;

  // Track the sign separately from the product magnitude.
  logic              mult_neg;
  logic              mult_neg_reg;
  logic [XLEN  -1:0] mult_op_a;
  logic [XLEN  -1:0] mult_op_a_reg;
  logic [XLEN  -1:0] mult_op_b;
  logic [XLEN  -1:0] mult_op_b_reg;
  logic [DXLEN -1:0] mult_r;
  logic [DXLEN -1:0] mult_r_reg;
  logic [DXLEN -1:0] mult_r_signed;
  logic [DXLEN -1:0] mult_r_signed_reg;

  // FSM (bubble, stall generation)
  logic       is_mul;
  logic [1:0] cnt;
  logic       state;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Instruction
  assign func7  = id_instr[31:25];
  assign func3  = id_instr[14:12];
  assign opcode = id_instr[6:2];

  assign mul_func7  = mul_instr[31:25];
  assign mul_func3  = mul_instr[14:12];
  assign mul_opcode = mul_instr[6:2];

  assign xlen32 = st_xlen == RV32I;

  // 32bit operands
  assign op_a32 = opA[31:0];
  assign op_b32 = opB[31:0];

  //  Multiply operations
  //
  // Transform all multiplications into 1 unsigned multiplication
  // This avoids building multiple multipliers (signed x signed, signed x unsigned, unsigned x unsigned)
  // at the expense of potentially making the path slower

  // multiplier operand-A
  always @(*) begin : p_mult_op_a
    casex ({
      func7, func3, opcode
    })
      MULW: begin
        mult_op_a = abs(sext32(op_a32));
      end  // RV64
      MULHU: begin
        mult_op_a = opA;
      end
      default: begin
        mult_op_a = abs(opA);
      end
    endcase
  end

  // multiplier operand-B
  always @(*) begin : p_mult_op_b
    casex ({
      func7, func3, opcode
    })
      MULW: begin
        mult_op_b = abs(sext32(op_b32));
      end  // RV64
      MULHSU: begin
        mult_op_b = opB;
      end
      MULHU: begin
        mult_op_b = opB;
      end
      default: begin
        mult_op_b = abs(opB);
      end
    endcase
  end

  // negate multiplier output?
  always @(*) begin : p_mult_neg
    casex ({
      func7, func3, opcode
    })
      MUL: begin
        mult_neg = opA[XLEN-1] ^ opB[XLEN-1];
      end
      MULH: begin
        mult_neg = opA[XLEN-1] ^ opB[XLEN-1];
      end
      MULHSU: begin
        mult_neg = opA[XLEN-1];
      end
      MULHU: begin
        mult_neg = 1'b0;
      end
      MULW: begin
        mult_neg = op_a32[31] ^ op_b32[31];
      end  // RV64
      default: begin
        mult_neg = 'hx;
      end
    endcase
  end

  // Actual multiplier
  assign mult_r = $unsigned(mult_op_a_reg) * $unsigned(mult_op_b_reg);

  // Correct sign
  assign mult_r_signed = mult_neg_reg ? twos_dxlen(mult_r_reg) : mult_r_reg;

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  generate
    // Use the zero-latency multiply path.
    if (LATENCY == 0) begin : gen_combinational_product
      // Single cycle multiplier
      //
      // Registers at: - output

      // Register holding instruction for multiplier-output-selector
      assign mul_instr = id_instr;

      // Registers holding multiplier operands
      assign mult_op_a_reg = mult_op_a;
      assign mult_op_b_reg = mult_op_b;
      assign mult_neg_reg  = mult_neg;

      // Register holding multiplier output
      assign mult_r_reg = mult_r;

      // Register holding sign correction
      assign mult_r_signed_reg = mult_r_signed;
    end else begin : gen_registered_product  // Stage the multiply operation across clock cycles.
      // Multi cycle multiplier
      //
      // Registers at: - input
      //               - output

      // Register holding instruction for multiplier-output-selector
      always @(posedge clk) begin : p_mul_instr
        if (!ex_stall) begin
          mul_instr <= id_instr;
        end
      end

      // Registers holding multiplier operands
      always @(posedge clk) begin : p_mult_op_a_reg
        if (!ex_stall) begin
          mult_op_a_reg <= mult_op_a;
          mult_op_b_reg <= mult_op_b;
          mult_neg_reg  <= mult_neg;
        end
      end

      // Return a product in one pipeline stage.
      if (LATENCY == 1) begin : gen_single_cycle
        // Register holding multiplier output
        assign mult_r_reg = mult_r;

        // Register holding sign correction
        assign mult_r_signed_reg = mult_r_signed;
      end else if (LATENCY == 2) begin : gen_two_cycles  // Register the intermediate product.
        // Register holding multiplier output
        always @(posedge clk) begin : p_mult_r_reg
          mult_r_reg <= mult_r;
        end

        // Register holding sign correction
        assign mult_r_signed_reg = mult_r_signed;
      end else begin : gen_pipelined  // Register the intermediate and signed products.
        // Register holding multiplier output
        always @(posedge clk) begin : p_mult_r_reg
          mult_r_reg <= mult_r;
        end

        // Register holding sign correction
        always @(posedge clk) begin : p_mult_r_signed_reg
          mult_r_signed_reg <= mult_r_signed;
        end
      end
    end
  endgenerate

  // Final output register
  always @(posedge clk) begin : p_mul_r
    casex ({
      mul_func7, mul_func3, mul_opcode
    })
      MUL: begin
        mul_r <= mult_r_signed_reg[XLEN-1:0];
      end
      MULW: begin
        mul_r <= sext32(mult_r_signed_reg[31:0]);
      end  // RV64
      default: begin
        mul_r <= mult_r_signed_reg[DXLEN-1:XLEN];
      end
    endcase
  end

  // Stall / Bubble generation
  always @(*) begin : p_is_mul
    casex ({
      func7, func3, opcode
    })
      MUL: begin
        is_mul = 1'b1;
      end
      MULH: begin
        is_mul = 1'b1;
      end
      MULW: begin
        is_mul = ~xlen32;
      end
      MULHSU: begin
        is_mul = 1'b1;
      end
      MULHU: begin
        is_mul = 1'b1;
      end
      default: begin
        is_mul = 1'b0;
      end
    endcase
  end

  // Advance the arithmetic operation and track completion.
  always @(posedge clk, negedge rstn) begin : p_state
    if (!rstn) begin
      state <= ST_IDLE;
      cnt   <= LATENCY;

      mul_bubble <= 1'b1;
      mul_stall  <= 1'b0;
    end else begin
      mul_bubble <= 1'b1;
      case (state)
        ST_IDLE: begin
          if (!ex_stall) begin
            if (!id_bubble && is_mul) begin
              if (LATENCY == 0) begin
                mul_bubble <= 1'b0;
                mul_stall  <= 1'b0;
              end else begin
                state <= ST_WAIT;
                cnt   <= cnt - 1;

                mul_bubble <= 1'b1;
                mul_stall  <= 1'b1;
              end
            end
          end
        end
        ST_WAIT: begin
          if (|cnt) begin
            cnt <= cnt - 1;
          end else begin
            state <= ST_IDLE;
            cnt   <= LATENCY;

            mul_bubble <= 1'b0;
            mul_stall  <= 1'b0;
          end
        end
      endcase
    end
  end
endmodule
