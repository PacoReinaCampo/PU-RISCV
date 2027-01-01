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
  input [XLEN-1:0] opa,
  input [XLEN-1:0] opb,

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
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Number of bits needed to encode a shift amount.
  localparam SBITS = ($clog2(XLEN));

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

  // Address generation and integer bit manipulation. Shift amounts come from
  // the forwarded register or from the decoded immediate, modulo the operand width.
  bit_operation_t            bit_operation;
  // Keep the selected bit manipulation result at the architectural width.
  logic           [XLEN-1:0] bit_result;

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

  // The leaves are in scan order. XLEN marks a subtree without a set bit.
  // CPOP sums both halves while CLZ and CTZ select the first nonempty half.
  function automatic logic [XLEN-1:0] count_bits(
  // Unsigned source before the scan direction is selected.
                                                 input logic [XLEN-1:0] operand,
                                                 // Select whether the full register or only its low word contributes.
                                                 input bit_operation_t operation);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // A word operation terminates at bit 32, even with zero in the upper half.
    logic [XLEN-1:0] scan_bits;
    logic [ SBITS:0] position  [1:2*XLEN-1];
    logic [ SBITS:0] population[1:2*XLEN-1];
    logic            word_mode;
    word_mode = operation == BM_CLZW || operation == BM_CTZW || operation == BM_CPOPW;
    scan_bits = operand;
    for (integer lane = 0; lane < XLEN; lane = lane + 1) begin
      if (operation == BM_CLZ) begin
        scan_bits[lane] = operand[XLEN-1-lane];
      end
      if (operation == BM_CLZW) begin
        scan_bits[lane] = operand[31-(lane%32)];
      end
      if (word_mode && lane >= 32) begin
        scan_bits[lane] = 1'b0;
      end
      position[XLEN+lane]   = scan_bits[lane] ? (SBITS + 1)'(lane) : (SBITS + 1)'(XLEN);
      population[XLEN+lane] = {{SBITS{1'b0}}, scan_bits[lane]};
    end
    // Children have larger indices than their parent in the binary tree.
    for (integer node = XLEN - 1; node > 0; node = node - 1) begin
      position[node]   = position[2*node][SBITS] ? position[2*node+1] : position[2*node];
      population[node] = population[2*node] + population[2*node+1];
    end
    if (operation == BM_CPOP || operation == BM_CPOPW) begin
      count_bits = XLEN'(population[1]);
    end else begin
      count_bits = word_mode && position[1][SBITS] ? XLEN'(32) : XLEN'(position[1]);
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Instruction
  assign func7  = id_instr[31:25];
  assign func3  = id_instr[14:12];
  assign opcode = id_instr[6:2];

  assign xlen32  = (st_xlen == RV32I);
  assign has_rvc = (HAS_RVC != 0);

  assign op_a32  = opa[31:0];
  assign op_b32  = opb[31:0];
  assign shamt   = opb[SBITS-1:0];
  assign shamt32 = opb[4:0];

  assign bit_operation = pu_riscv_verilog_pkg::decode_bit_operation(id_instr[31:0], xlen32);

  // Evaluate bit operations using the decoded register or immediate shift amount.
  always @(*) begin : p_bit_result
    // Temporary masks, products and counters hold the intermediate bit expressions.
    logic   [  XLEN-1:0] one_hot;
    logic   [  XLEN-1:0] word_unsigned;
    logic   [2*XLEN-1:0] product;
    integer              i;
    one_hot       = {{(XLEN - 1) {1'b0}}, 1'b1} << shamt;
    word_unsigned = {{(XLEN - 32) {1'b0}}, op_a32};
    product       = '0;
    bit_result    = '0;
    case (bit_operation)
      BM_SH1ADD: begin
        bit_result = (opa << 1) + opb;
      end
      BM_SH2ADD: begin
        bit_result = (opa << 2) + opb;
      end
      BM_SH3ADD: begin
        bit_result = (opa << 3) + opb;
      end
      BM_ADD_UW: begin
        bit_result = word_unsigned + opb;
      end
      BM_SH1ADD_UW: begin
        bit_result = (word_unsigned << 1) + opb;
      end
      BM_SH2ADD_UW: begin
        bit_result = (word_unsigned << 2) + opb;
      end
      BM_SH3ADD_UW: begin
        bit_result = (word_unsigned << 3) + opb;
      end
      BM_SLLI_UW: begin
        bit_result = word_unsigned << shamt;
      end
      BM_ANDN: begin
        bit_result = opa & ~opb;
      end
      BM_ORN: begin
        bit_result = opa | ~opb;
      end
      BM_XNOR: begin
        bit_result = opa ^ ~opb;
      end
      BM_CLZ, BM_CTZ, BM_CPOP, BM_CLZW, BM_CTZW, BM_CPOPW: begin
        bit_result = count_bits(opa, bit_operation);
      end
      BM_MIN: begin
        bit_result = $signed(opa) < $signed(opb) ? opa : opb;
      end
      BM_MINU: begin
        bit_result = opa < opb ? opa : opb;
      end
      BM_MAX: begin
        bit_result = $signed(opa) > $signed(opb) ? opa : opb;
      end
      BM_MAXU: begin
        bit_result = opa > opb ? opa : opb;
      end
      BM_SEXT_B: begin
        bit_result = {{(XLEN - 8) {opa[7]}}, opa[7:0]};
      end
      BM_SEXT_H: begin
        bit_result = {{(XLEN - 16) {opa[15]}}, opa[15:0]};
      end
      BM_ZEXT_H: begin
        bit_result = {{(XLEN - 16) {1'b0}}, opa[15:0]};
      end
      BM_ROL: begin
        bit_result = (opa << shamt) | (opa >> (XLEN - shamt));
      end
      BM_ROR: begin
        bit_result = (opa >> shamt) | (opa << (XLEN - shamt));
      end
      BM_ROLW: begin
        bit_result = sext32((op_a32 << shamt32) | (op_a32 >> (32 - shamt32)));
      end
      BM_RORW: begin
        bit_result = sext32((op_a32 >> shamt32) | (op_a32 << (32 - shamt32)));
      end
      BM_ORC_B: begin
        for (i = 0; i < XLEN; i = i + 8) begin
          bit_result[i+:8] = {8{|opa[i+:8]}};
        end
      end
      BM_REV8: begin
        for (i = 0; i < XLEN; i = i + 8) begin
          bit_result[i+:8] = opa[XLEN-1-i-:8];
        end
      end
      BM_BCLR: begin
        bit_result = opa & ~one_hot;
      end
      BM_BEXT: begin
        bit_result[0] = opa[shamt];
      end
      BM_BINV: begin
        bit_result = opa ^ one_hot;
      end
      BM_BSET: begin
        bit_result = opa | one_hot;
      end
      BM_CLMUL, BM_CLMULH, BM_CLMULR: begin
        // Polynomial multiplication uses XOR for accumulation, with no carry.
        for (i = 0; i < XLEN; i = i + 1) begin
          product = product ^ (({{XLEN{1'b0}}, opa} << i) & {(2 * XLEN) {opb[i]}});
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
          alu_r <= opa + opb;
        end  // actually just opB, but simplify encoding
        {
          1'b?, AUIPC
        } : begin
          alu_r <= opa + opb;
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
          alu_r <= opa + opb;
        end
        {
          1'b?, ADD
        } : begin
          alu_r <= opa + opb;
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
          alu_r <= opa - opb;
        end
        {
          1'b0, SUBW
        } : begin
          alu_r <= sext32(op_a32 - op_b32);
        end  // RV64
        {
          1'b?, XORI
        } : begin
          alu_r <= opa ^ opb;
        end
        {
          1'b?, XORX
        } : begin
          alu_r <= opa ^ opb;
        end
        {
          1'b?, ORI
        } : begin
          alu_r <= opa | opb;
        end
        {
          1'b?, ORX
        } : begin
          alu_r <= opa | opb;
        end
        {
          1'b?, ANDI
        } : begin
          alu_r <= opa & opb;
        end
        {
          1'b?, ANDX
        } : begin
          alu_r <= opa & opb;
        end
        {
          1'b?, SLLI
        } : begin
          alu_r <= opa << shamt;
        end
        {
          1'b?, SLLX
        } : begin
          alu_r <= opa << shamt;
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
          alu_r <= {~opa[XLEN-1], opa[XLEN-2:0]} < {~opb[XLEN-1], opb[XLEN-2:0]} ? 'h1 : 'h0;
        end
        {
          1'b?, SLT
        } : begin
          alu_r <= {~opa[XLEN-1], opa[XLEN-2:0]} < {~opb[XLEN-1], opb[XLEN-2:0]} ? 'h1 : 'h0;
        end
        {
          1'b?, SLTIU
        } : begin
          alu_r <= opa < opb ? 'h1 : 'h0;
        end
        {
          1'b?, SLTU
        } : begin
          alu_r <= opa < opb ? 'h1 : 'h0;
        end
        {
          1'b?, SRLI
        } : begin
          alu_r <= opa >> shamt;
        end
        {
          1'b?, SRLX
        } : begin
          alu_r <= opa >> shamt;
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
          alu_r <= $signed(opa) >>> shamt;
        end
        {
          1'b?, SRAX
        } : begin
          alu_r <= $signed(opa) >>> shamt;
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
  assign csri       = {{XLEN - 5{1'b0}}, opb[4:0]};

  // Qualify writes to control and status registers.
  always @(*) begin : p_ex_csr_we
    casex ({
      id_bubble, func7, func3, opcode
    })
      {
        1'b0, CSRRW
      } : begin
        ex_csr_we   = 'b1;
        ex_csr_wval = opa;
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
        ex_csr_wval = st_csr_rval | opa;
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
        ex_csr_wval = st_csr_rval & ~opa;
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
