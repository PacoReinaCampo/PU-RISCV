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
//              ALU                                                           //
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

// Compute integer results, shifts and control register updates.
module pu_riscv_alu #(
  // Processor word size and associated interface widths.
  parameter XLEN    = 64,
  parameter ILEN    = 64,
  parameter HAS_RVC = 1
) (
  // Reset and clock inputs.
  input rstn,
  input clk,

  // Execution stage backpressure.
  input ex_stall,

  // Program Counter
  input [XLEN-1:0] id_pc,

  // Instruction validity and decode information.
  input            id_bubble,
  input [ILEN-1:0] id_instr,

  // Arithmetic source operands.
  input [XLEN-1:0] opA,
  input [XLEN-1:0] opB,

  // To WB
  output reg            alu_bubble,
  output reg [XLEN-1:0] alu_r,

  // To State
  output     [    11:0] ex_csr_reg,
  output reg [XLEN-1:0] ex_csr_wval,
  output reg            ex_csr_we,

  // From State
  input [XLEN-1:0] st_csr_rval,
  input [     1:0] st_xlen
);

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
    sext32 = {{XLEN - 31{sign}}, operand[30:0]};
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Number of bits needed to encode a shift amount.
  localparam SBITS = $clog2(XLEN);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Encoded operation and function fields.
  logic [6:2] opcode;
  logic [2:0] func3;
  logic [6:0] func7;
  logic [4:0] rs1;
  logic       xlen32;
  logic       has_rvc;

  // Operand generation
  logic [            31:0] op_a32;
  logic [            31:0] op_b32;
  logic [SBITS       -1:0] shamt;
  logic [             4:0] shamt32;
  logic [XLEN        -1:0] csri;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Instruction
  assign func7  = id_instr[31:25];
  assign func3  = id_instr[14:12];
  assign opcode = id_instr[6:2];

  assign xlen32  = (st_xlen == RV32I);
  assign has_rvc = (HAS_RVC != 0);

  assign op_a32  = opA[31:0];
  assign op_b32  = opB[31:0];
  assign shamt   = opB[SBITS-1:0];
  assign shamt32 = opB[4:0];

  // Expanded compressed jumps carry 01 in the low bits and link to PC + 2.
  // Address generation and integer bit manipulation. Shift amounts come from
  // the forwarded register or from the decoded immediate, modulo the operand width.
  bit_operation_t            bit_operation;
  // Keep the selected bit manipulation result at the architectural width.
  logic           [XLEN-1:0] bit_result;

  assign bit_operation = pu_riscv_verilog_pkg::decode_bit_operation(id_instr[31:0], xlen32);

  // Evaluate bit operations using the decoded register or immediate shift amount.
  always @(*) begin : p_bit_result
    // Temporary masks, products and counters hold the intermediate bit expressions.
    logic   [  XLEN-1:0] one_hot;
    logic   [  XLEN-1:0] word_unsigned;
    logic   [2*XLEN-1:0] product;
    integer              count;
    integer              i;
    one_hot       = {{(XLEN - 1) {1'b0}}, 1'b1} << shamt;
    word_unsigned = {{(XLEN - 32) {1'b0}}, op_a32};
    product       = '0;
    count         = 0;
    bit_result    = '0;
    case (bit_operation)
      BM_SH1ADD: begin
        bit_result = (opA << 1) + opB;
      end
      BM_SH2ADD: begin
        bit_result = (opA << 2) + opB;
      end
      BM_SH3ADD: begin
        bit_result = (opA << 3) + opB;
      end
      BM_ADD_UW: begin
        bit_result = word_unsigned + opB;
      end
      BM_SH1ADD_UW: begin
        bit_result = (word_unsigned << 1) + opB;
      end
      BM_SH2ADD_UW: begin
        bit_result = (word_unsigned << 2) + opB;
      end
      BM_SH3ADD_UW: begin
        bit_result = (word_unsigned << 3) + opB;
      end
      BM_SLLI_UW: begin
        bit_result = word_unsigned << shamt;
      end
      BM_ANDN: begin
        bit_result = opA & ~opB;
      end
      BM_ORN: begin
        bit_result = opA | ~opB;
      end
      BM_XNOR: begin
        bit_result = opA ^ ~opB;
      end
      BM_CLZ, BM_CTZ, BM_CPOP, BM_CLZW, BM_CTZW, BM_CPOPW: begin
        // Resetting the count on a set bit leaves the final run of zeroes.
        for (i = 0; i < XLEN; i = i + 1) begin
          case (bit_operation)
            BM_CLZ: begin
              count = opA[i] ? 0 : count + 1;
            end
            BM_CTZ: begin
              count = opA[XLEN-1-i] ? 0 : count + 1;
            end
            BM_CPOP: begin
              count = count + opA[i];
            end
            BM_CLZW: begin
              if (i < 32) begin
                count = opA[i] ? 0 : count + 1;
              end
            end
            BM_CTZW: begin
              if (i < 32) begin
                count = opA[31-i] ? 0 : count + 1;
              end
            end
            default: begin
              if (i < 32) begin
                count = count + opA[i];
              end
            end
          endcase
        end
        bit_result = {{(XLEN - 32) {1'b0}}, count[31:0]};
      end
      BM_MIN: begin
        bit_result = $signed(opA) < $signed(opB) ? opA : opB;
      end
      BM_MINU: begin
        bit_result = opA < opB ? opA : opB;
      end
      BM_MAX: begin
        bit_result = $signed(opA) > $signed(opB) ? opA : opB;
      end
      BM_MAXU: begin
        bit_result = opA > opB ? opA : opB;
      end
      BM_SEXT_B: begin
        bit_result = {{(XLEN - 8) {opA[7]}}, opA[7:0]};
      end
      BM_SEXT_H: begin
        bit_result = {{(XLEN - 16) {opA[15]}}, opA[15:0]};
      end
      BM_ZEXT_H: begin
        bit_result = {{(XLEN - 16) {1'b0}}, opA[15:0]};
      end
      BM_ROL: begin
        bit_result = (opA << shamt) | (opA >> (XLEN - shamt));
      end
      BM_ROR: begin
        bit_result = (opA >> shamt) | (opA << (XLEN - shamt));
      end
      BM_ROLW: begin
        bit_result = sext32((op_a32 << shamt32) | (op_a32 >> (32 - shamt32)));
      end
      BM_RORW: begin
        bit_result = sext32((op_a32 >> shamt32) | (op_a32 << (32 - shamt32)));
      end
      BM_ORC_B: begin
        for (i = 0; i < XLEN; i = i + 8) begin
          bit_result[i+:8] = {8{|opA[i+:8]}};
        end
      end
      BM_REV8: begin
        for (i = 0; i < XLEN; i = i + 8) begin
          bit_result[i+:8] = opA[XLEN-1-i-:8];
        end
      end
      BM_BCLR: begin
        bit_result = opA & ~one_hot;
      end
      BM_BEXT: begin
        bit_result[0] = opA[shamt];
      end
      BM_BINV: begin
        bit_result = opA ^ one_hot;
      end
      BM_BSET: begin
        bit_result = opA | one_hot;
      end
      BM_CLMUL, BM_CLMULH, BM_CLMULR: begin
        // Polynomial multiplication uses XOR for accumulation, with no carry.
        for (i = 0; i < XLEN; i = i + 1) begin
          product = product ^ (({{XLEN{1'b0}}, opA} << i) & {(2 * XLEN) {opB[i]}});
        end
        case (bit_operation)
          BM_CLMUL: begin
            bit_result = product[XLEN-1:0];
          end
          BM_CLMULH: begin
            bit_result = product[2*XLEN-1:XLEN];
          end
          default: begin
            bit_result = product[2*XLEN-2:XLEN-1];
          end
        endcase
      end
      default: begin
        bit_result = '0;
      end
    endcase
  end

  // ALU operations
  always @(posedge clk, negedge rstn) begin : p_alu_r
    if (!rstn) begin
      alu_r <= 'h0;
    end else if (!ex_stall) begin
      casex ({
        xlen32, func7, func3, opcode
      })
        {
          1'b?, LUI
        } : begin
          alu_r <= opA + opB;
        end  // actually just opB, but simplify encoding
        {
          1'b?, AUIPC
        } : begin
          alu_r <= opA + opB;
        end
        {
          1'b?, JAL
        } : begin
          alu_r <= id_pc + ((has_rvc && id_instr[1:0] == 2'b01) ? 2 : 4);
        end
        {
          1'b?, JALR
        } : begin
          alu_r <= id_pc + ((has_rvc && id_instr[1:0] == 2'b01) ? 2 : 4);
        end

        // logical operators
        {
          1'b?, ADDI
        } : begin
          alu_r <= opA + opB;
        end
        {
          1'b?, ADD
        } : begin
          alu_r <= opA + opB;
        end
        {
          1'b0, ADDIW
        } : begin
          alu_r <= sext32(op_a32 + op_b32);
        end  // RV64
        {
          1'b0, ADDW
        } : begin
          alu_r <= sext32(op_a32 + op_b32);
        end  // RV64
        {
          1'b?, SUB
        } : begin
          alu_r <= opA - opB;
        end
        {
          1'b0, SUBW
        } : begin
          alu_r <= sext32(op_a32 - op_b32);
        end  // RV64
        {
          1'b?, XORI
        } : begin
          alu_r <= opA ^ opB;
        end
        {
          1'b?, XORX
        } : begin
          alu_r <= opA ^ opB;
        end
        {
          1'b?, ORI
        } : begin
          alu_r <= opA | opB;
        end
        {
          1'b?, ORX
        } : begin
          alu_r <= opA | opB;
        end
        {
          1'b?, ANDI
        } : begin
          alu_r <= opA & opB;
        end
        {
          1'b?, ANDX
        } : begin
          alu_r <= opA & opB;
        end
        {
          1'b?, SLLI
        } : begin
          alu_r <= opA << shamt;
        end
        {
          1'b?, SLLX
        } : begin
          alu_r <= opA << shamt;
        end
        {
          1'b0, SLLIW
        } : begin
          alu_r <= sext32(op_a32 << shamt32);
        end  // RV64
        {
          1'b0, SLLW
        } : begin
          alu_r <= sext32(op_a32 << shamt32);
        end  // RV64
        {
          1'b?, SLTI
        } : begin
          alu_r <= {~opA[XLEN-1], opA[XLEN-2:0]} < {~opB[XLEN-1], opB[XLEN-2:0]} ? 'h1 : 'h0;
        end
        {
          1'b?, SLT
        } : begin
          alu_r <= {~opA[XLEN-1], opA[XLEN-2:0]} < {~opB[XLEN-1], opB[XLEN-2:0]} ? 'h1 : 'h0;
        end
        {
          1'b?, SLTIU
        } : begin
          alu_r <= opA < opB ? 'h1 : 'h0;
        end
        {
          1'b?, SLTU
        } : begin
          alu_r <= opA < opB ? 'h1 : 'h0;
        end
        {
          1'b?, SRLI
        } : begin
          alu_r <= opA >> shamt;
        end
        {
          1'b?, SRLX
        } : begin
          alu_r <= opA >> shamt;
        end
        {
          1'b0, SRLIW
        } : begin
          alu_r <= sext32(op_a32 >> shamt32);
        end  // RV64
        {
          1'b0, SRLW
        } : begin
          alu_r <= sext32(op_a32 >> shamt32);
        end  // RV64
        {
          1'b?, SRAI
        } : begin
          alu_r <= $signed(opA) >>> shamt;
        end
        {
          1'b?, SRAX
        } : begin
          alu_r <= $signed(opA) >>> shamt;
        end
        {
          1'b0, SRAIW
        } : begin
          alu_r <= sext32($signed(op_a32) >>> shamt32);
        end
        {
          1'b0, SRAW
        } : begin
          alu_r <= sext32($signed(op_a32) >>> shamt32);
        end

        // CSR access
        {
          1'b?, CSRRW
        } : begin
          alu_r <= {XLEN{1'b0}} | st_csr_rval;
        end
        {
          1'b?, CSRRWI
        } : begin
          alu_r <= {XLEN{1'b0}} | st_csr_rval;
        end
        {
          1'b?, CSRRS
        } : begin
          alu_r <= {XLEN{1'b0}} | st_csr_rval;
        end
        {
          1'b?, CSRRSI
        } : begin
          alu_r <= {XLEN{1'b0}} | st_csr_rval;
        end
        {
          1'b?, CSRRC
        } : begin
          alu_r <= {XLEN{1'b0}} | st_csr_rval;
        end
        {
          1'b?, CSRRCI
        } : begin
          alu_r <= {XLEN{1'b0}} | st_csr_rval;
        end
        default: begin
          alu_r <= (bit_operation == BM_NONE) ? 'hx : bit_result;
        end
      endcase
    end
  end

  // Propagate integer operation validity.
  always @(posedge clk, negedge rstn) begin : p_alu_bubble
    if (!rstn) begin
      alu_bubble <= 1'b1;
    end else if (!ex_stall) begin
      casex ({
        xlen32, func7, func3, opcode
      })
        {
          1'b?, LUI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, AUIPC
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, JAL
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, JALR
        } : begin
          alu_bubble <= id_bubble;
        end

        // logical operators
        {
          1'b?, ADDI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, ADD
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b0, ADDIW
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b0, ADDW
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SUB
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b0, SUBW
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, XORI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, XORX
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, ORI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, ORX
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, ANDI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, ANDX
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SLLI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SLLX
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b0, SLLIW
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b0, SLLW
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SLTI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SLT
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SLTIU
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SLTU
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SRLI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SRLX
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b0, SRLIW
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b0, SRLW
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SRAI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, SRAX
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b0, SRAIW
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b0, SRAW
        } : begin
          alu_bubble <= id_bubble;
        end

        // CSR access
        {
          1'b?, CSRRW
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, CSRRWI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, CSRRS
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, CSRRSI
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, CSRRC
        } : begin
          alu_bubble <= id_bubble;
        end
        {
          1'b?, CSRRCI
        } : begin
          alu_bubble <= id_bubble;
        end
        default: begin
          alu_bubble <= (bit_operation == BM_NONE) ? 1'b1 : id_bubble;
        end
      endcase
    end
  end

  // CSR
  assign ex_csr_reg = id_instr[31:20];
  assign csri       = {{XLEN - 5{1'b0}}, opB[4:0]};

  // Qualify writes to control and status registers.
  always @(*) begin : p_ex_csr_we
    casex ({
      id_bubble, func7, func3, opcode
    })
      {
        1'b0, CSRRW
      } : begin
        ex_csr_we   = 'b1;
        ex_csr_wval = opA;
      end
      {
        1'b0, CSRRWI
      } : begin
        ex_csr_we   = 1'b1;
        ex_csr_wval = csri;
      end
      {
        1'b0, CSRRS
      } : begin
        ex_csr_we   = |id_instr[19:15];
        ex_csr_wval = st_csr_rval | opA;
      end
      {
        1'b0, CSRRSI
      } : begin
        ex_csr_we   = |csri;
        ex_csr_wval = st_csr_rval | csri;
      end
      {
        1'b0, CSRRC
      } : begin
        ex_csr_we   = |id_instr[19:15];
        ex_csr_wval = st_csr_rval & ~opA;
      end
      {
        1'b0, CSRRCI
      } : begin
        ex_csr_we   = |csri;
        ex_csr_wval = st_csr_rval & ~csri;
      end
      default: begin
        ex_csr_we   = 'b0;
        ex_csr_wval = 'hx;
      end
    endcase
  end
endmodule
