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
//              Instruction decode                                            //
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

// Decode instruction fields and select register or bypass sources for execution.
module pu_riscv_id #(
  // Processor word size and associated interface widths.
  parameter XLEN           = 64,
  parameter ILEN           = 64,
  parameter EXCEPTION_SIZE = 16,
  parameter HAS_RVA        = 1,
  parameter HAS_RVM        = 1,
  parameter HAS_USER       = 1,
  parameter HAS_SUPER      = 1
) (
  // Reset and clock inputs.
  input rstn,
  input clk,

  // Pipeline stall and instruction controls.
  output reg id_stall,
  input      ex_stall,
  input      du_stall,

  // Branch resolution and pipeline redirection.
  input bu_flush,
  input st_flush,
  input du_flush,

  // Next fetch address selected by branch resolution.
  input [XLEN-1:0] bu_nxt_pc,
  input [XLEN-1:0] st_nxt_pc,

  // Program Counter
  input      [XLEN-1:0] if_pc,
  output reg [XLEN-1:0] id_pc,
  input      [     1:0] if_bp_predict,
  output reg [     1:0] id_bp_predict,

  // Fetched instruction and decode metadata.
  input      [ILEN-1:0] if_instr,
  input                 if_bubble,
  output reg [ILEN-1:0] id_instr,
  output reg            id_bubble,
  input      [ILEN-1:0] ex_instr,
  input                 ex_bubble,
  input      [ILEN-1:0] mem_instr,
  input                 mem_bubble,
  input      [ILEN-1:0] wb_instr,
  input                 wb_bubble,

  // Fetch exceptions associated with the instruction.
  input      [EXCEPTION_SIZE-1:0] if_exception,
  input      [EXCEPTION_SIZE-1:0] ex_exception,
  input      [EXCEPTION_SIZE-1:0] mem_exception,
  input      [EXCEPTION_SIZE-1:0] wb_exception,
  output reg [EXCEPTION_SIZE-1:0] id_exception,

  // From State
  input [     1:0] st_prv,
  input [     1:0] st_xlen,
  input            st_tvm,
  input            st_tw,
  input            st_tsr,
  input [XLEN-1:0] st_mcounteren,
  input [XLEN-1:0] st_scounteren,

  // To RF
  output [4:0] id_src1,
  output [4:0] id_src2,

  // To execution units
  output reg [XLEN-1:0] id_opa,
  output reg [XLEN-1:0] id_opb,

  // Register file and forwarding selections for the source operands.
  output reg id_userf_opa,
  output reg id_userf_opb,
  output reg id_bypex_opa,
  output reg id_bypex_opb,
  output reg id_bypmem_opa,
  output reg id_bypmem_opb,
  output reg id_bypwb_opa,
  output reg id_bypwb_opb,

  // from MEM/WB
  input [XLEN-1:0] mem_r,
  input [XLEN-1:0] wb_r,
  input [     4:0] fp_control
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Track validity through decode.
  logic id_bubble_r;
  logic multi_cycle_instruction;
  logic stall;

  // Immediate values extracted from the instruction.
  logic [XLEN-1:0] imm_i;
  logic [XLEN-1:0] imm_u;

  // Opcode field for the fetched instruction.
  logic [6:2] if_opcode;
  logic [6:2] id_opcode;
  logic [6:2] ex_opcode;
  logic [6:2] mem_opcode;
  logic [6:2] wb_opcode;

  // Instruction function fields used during decode.
  logic [2:0] if_func3;
  logic [6:0] if_func7;

  logic xlen;  // Current CPU state XLEN
  logic xlen64;  // Is the CPU state set to RV64?
  logic xlen32;  // Is the CPU state set to RV32?
  logic has_fpu;
  logic has_muldiv;
  logic has_amo;
  logic has_u;
  logic has_s;
  logic has_h;

  // Register indices for the source operands.
  logic [4:0] if_src1;
  logic [4:0] if_src2;
  logic [4:0] id_dst;
  logic [4:0] ex_dst;
  logic [4:0] mem_dst;
  logic [4:0] wb_dst;

  // Operand forwarding eligibility.
  logic can_bypex;
  logic can_bypmem;
  logic can_bypwb;
  logic can_ldwb;

  // Instruction validity and decode exception flags.
  logic illegal_instr;
  logic illegal_alu_instr;
  logic illegal_lsu_instr;
  logic illegal_muldiv_instr;
  logic illegal_csr_rd;
  logic illegal_csr_wr;

  // Wait for older memory requests before fences, privilege changes and CSR side effects.
  logic serialize_memory;
  // Reject unsupported formats, reserved rounding modes and RV64-only encodings.
  wire  fp_rm_ok = if_func3 <= 4 || (if_func3 == 7 && fp_control[2:0] <= 4);
  wire  fp_fmt_ok = if_instr[26:25] != 3;
  wire  fp_move_ok = if_instr[26:25] != 1 || xlen64;
  // Legality depends on the operation, source format and register width.
  logic fp_legal;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // These operations share floating-point state or perform a serialized block store.
  function automatic fp_serial(
  // Complete instruction word from the selected pipeline stage.
                               input [31:0] insn);
    begin
      case (insn[6:2])
        OPC_LOAD_FP, OPC_STORE_FP, OPC_OP_FP, OPC_MADD, OPC_MSUB, OPC_NMSUB, OPC_NMADD: begin
          fp_serial = 1'b1;
        end
        OPC_MISC_MEM: begin
          fp_serial = insn[14:12] == 3'b010;
        end
        OPC_SYSTEM: begin
          fp_serial = insn[31:20] == FCSR || insn[31:20] == FRM || insn[31:20] == FFLAGS;
        end
        default: begin
          fp_serial = 1'b0;
        end
      endcase
    end
  endfunction

  // Distinguish operations using rm from those that encode a suboperation.
  always @(*) begin : p_fp_encoding
    case (if_instr[31:27])
      0, 1, 2, 3: begin
        fp_legal = fp_rm_ok;
      end
      4, 20: begin
        fp_legal = if_func3 <= 2;
      end
      5: begin
        fp_legal = if_func3 <= 1;
      end
      8: begin
        fp_legal = fp_rm_ok && if_src2 <= 2 && if_src2[1:0] != if_instr[26:25];
      end
      11: begin
        fp_legal = fp_rm_ok && if_src2 == 0;
      end
      24, 26: begin
        fp_legal = fp_rm_ok && (if_src2 <= 1 || (xlen64 && if_src2 <= 3));
      end
      28: begin
        fp_legal = if_src2 == 0 && (if_func3 == 1 || (if_func3 == 0 && fp_move_ok));
      end
      30: begin
        fp_legal = if_src2 == 0 && if_func3 == 0 && fp_move_ok;
      end
      default: begin
        fp_legal = 1'b0;
      end
    endcase
  end

  assign serialize_memory = if_opcode == OPC_MISC_MEM || if_opcode == OPC_SYSTEM;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Program Counter
  always @(posedge clk, negedge rstn) begin : p_id_pc
    if (!rstn) begin
      id_pc <= PC_INIT;
    end else if (st_flush) begin
      id_pc <= st_nxt_pc;
    end else if (bu_flush || du_flush) begin
      id_pc <= bu_nxt_pc;  // Is this required?!
    end else if (!stall && !id_stall) begin
      id_pc <= if_pc;
    end
  end

  // Instruction
  // Retain faulting instructions for trap reporting.
  always @(posedge clk) begin : p_id_instr
    if (!stall) begin
      id_instr <= if_instr;
    end
  end

  // Track pipeline bubbles during instruction decode.
  always @(posedge clk, negedge rstn) begin : p_id_bubble_r
    if (!rstn) begin
      id_bubble_r <= 1'b1;
    end else if (bu_flush || st_flush || du_flush) begin
      id_bubble_r <= 1'b1;
    end else if (!stall) begin
      if (id_stall) begin
        id_bubble_r <= 1'b1;
      end else begin
        // Keep exception metadata, but never execute an illegal CSR or memory operation.
        id_bubble_r <= if_bubble || illegal_instr || |if_exception;
      end
    end
  end

  // local stall
  assign stall     = ex_stall | (du_stall & ~|wb_exception);
  assign id_bubble = stall | bu_flush | st_flush | |ex_exception | |mem_exception | |wb_exception | id_bubble_r;

  assign if_opcode = if_instr[6:2];
  assign if_func7  = if_instr[31:25];
  assign if_func3  = if_instr[14:12];

  assign id_opcode  = id_instr[6:2];
  assign ex_opcode  = ex_instr[6:2];
  assign mem_opcode = mem_instr[6:2];
  assign wb_opcode  = wb_instr[6:2];
  assign id_dst     = id_instr[11:7];
  assign ex_dst     = ex_instr[11:7];
  assign mem_dst    = mem_instr[11:7];
  assign wb_dst     = wb_instr[11:7];

  assign has_fpu    = fp_control[3];
  assign has_muldiv = (HAS_RVM != 0);
  assign has_amo    = (HAS_RVA != 0);
  assign has_u      = (HAS_USER != 0);
  assign has_s      = (HAS_SUPER != 0) && has_u;
  assign has_h      = 1'b0;  // No hypervisor unit in this pipeline.

  assign xlen64 = st_xlen == RV64I;
  assign xlen32 = st_xlen == RV32I;

  // Propagate the prediction alongside the decoded instruction.
  always @(posedge clk) begin : p_id_bp_predict
    if (!stall && !id_stall) begin
      id_bp_predict <= if_bp_predict;
    end
  end

  // Forward fetch and decode exceptions.
  always @(posedge clk, negedge rstn) begin : p_id_exception
    if (!rstn) begin
      id_exception <= 'h0;
    end else if (bu_flush || st_flush || du_flush || |ex_exception || |mem_exception || |wb_exception) begin
      // A younger fault must not replace the cause of the retiring trap.
      id_exception <= 'h0;
    end else if (!stall) begin
      if (id_stall || if_bubble) begin
        id_exception <= 'h0;
      end else if (|if_exception) begin
        // Fetch faults and execute triggers take precedence over decoding.
        id_exception <= if_exception;
      end else begin
        id_exception                            <= if_exception;
        id_exception[CAUSE_ILLEGAL_INSTRUCTION] <= ~if_bubble & illegal_instr;
        id_exception[CAUSE_BREAKPOINT]          <= ~if_bubble & (if_instr == EBREAK);
        id_exception[CAUSE_UMODE_ECALL]         <= ~if_bubble & (if_instr == ECALL) & (st_prv == PRV_U) & has_u;
        id_exception[CAUSE_SMODE_ECALL]         <= ~if_bubble & (if_instr == ECALL) & (st_prv == PRV_S) & has_s;
        id_exception[CAUSE_HMODE_ECALL]         <= ~if_bubble & (if_instr == ECALL) & (st_prv == PRV_H) & has_h;
        id_exception[CAUSE_MMODE_ECALL]         <= ~if_bubble & (if_instr == ECALL) & (st_prv == PRV_M);
      end
    end
  end

  // To Register File

  // address into register file. Gets registered in memory
  // Should the hold be handled by the memory?!
  assign id_src1 = ~(du_stall || ex_stall) ? if_instr[19:15] : id_instr[19:15];
  assign id_src2 = ~(du_stall || ex_stall) ? if_instr[24:20] : id_instr[24:20];

  assign if_src1 = if_instr[19:15];
  assign if_src2 = if_instr[24:20];

  // Decode Immediates
  //
  // 31    30          12           11  10           5  4            1            0

  assign imm_i = {{XLEN - 11{if_instr[31]}}, if_instr[30:25], if_instr[24:21], if_instr[20]};
  assign imm_u = {{XLEN - 31{if_instr[31]}}, if_instr[30:12], 12'b0};

  // Create ALU operands

  // generate Load-WB-result
  // result might fall inbetween wb_r and data available in Register File
  always @(*) begin : p_can_ldwb
    casex (wb_opcode)
      OPC_LOAD: begin
        can_ldwb = ~wb_bubble;
      end
      OPC_OP_IMM: begin
        can_ldwb = ~wb_bubble;
      end
      OPC_AUIPC: begin
        can_ldwb = ~wb_bubble;
      end
      OPC_OP_IMM32: begin
        can_ldwb = ~wb_bubble;
      end
      OPC_AMO: begin
        can_ldwb = ~wb_bubble;
      end
      OPC_OP: begin
        can_ldwb = ~wb_bubble;
      end
      OPC_LUI: begin
        can_ldwb = ~wb_bubble;
      end
      OPC_OP32: begin
        can_ldwb = ~wb_bubble;
      end
      OPC_JALR: begin
        can_ldwb = ~wb_bubble;
      end
      OPC_JAL: begin
        can_ldwb = ~wb_bubble;
      end
      OPC_SYSTEM: begin
        can_ldwb = ~wb_bubble;
      end  // TO-DO: not ALL SYSTEM
      default: begin
        can_ldwb = 'b0;
      end
    endcase
  end

  // Select the source of the first operand.
  always @(posedge clk) begin : p_id_userf_op_a
    if (!stall) begin
      casex (if_opcode)
        OPC_OP_IMM: begin
          id_userf_opa <= ~((if_src1 == wb_dst) & |wb_dst & can_ldwb);
          id_userf_opb <= 'b0;
        end
        OPC_AUIPC: begin
          id_userf_opa <= 'b0;
          id_userf_opb <= 'b0;
        end
        OPC_OP_IMM32: begin
          id_userf_opa <= ~((if_src1 == wb_dst) & |wb_dst & can_ldwb);
          id_userf_opb <= 'b0;
        end
        OPC_OP, OPC_AMO: begin
          id_userf_opa <= ~((if_src1 == wb_dst) & |wb_dst & can_ldwb);
          id_userf_opb <= ~((if_src2 == wb_dst) & |wb_dst & can_ldwb);
        end
        OPC_LUI: begin
          id_userf_opa <= 'b0;
          id_userf_opb <= 'b0;
        end
        OPC_OP32: begin
          id_userf_opa <= ~((if_src1 == wb_dst) & |wb_dst & can_ldwb);
          id_userf_opb <= ~((if_src2 == wb_dst) & |wb_dst & can_ldwb);
        end
        OPC_BRANCH: begin
          id_userf_opa <= ~((if_src1 == wb_dst) & |wb_dst & can_ldwb);
          id_userf_opb <= ~((if_src2 == wb_dst) & |wb_dst & can_ldwb);
        end
        OPC_JALR: begin
          id_userf_opa <= ~((if_src1 == wb_dst) & |wb_dst & can_ldwb);
          id_userf_opb <= 'b0;
        end
        OPC_LOAD: begin
          id_userf_opa <= ~((if_src1 == wb_dst) & |wb_dst & can_ldwb);
          id_userf_opb <= 'b0;
        end
        OPC_STORE: begin
          id_userf_opa <= ~((if_src1 == wb_dst) & |wb_dst & can_ldwb);
          id_userf_opb <= ~((if_src2 == wb_dst) & |wb_dst & can_ldwb);
        end
        OPC_SYSTEM: begin
          id_userf_opa <= ~((if_src1 == wb_dst) & |wb_dst & can_ldwb);
          id_userf_opb <= 'b0;
        end
        default: begin
          id_userf_opa <= 'b1;
          id_userf_opb <= 'b1;
        end
      endcase
    end
  end

  // Prepare the first operand for execution.
  always @(posedge clk) begin : p_id_op_a
    if (!stall) begin
      casex (if_opcode)
        OPC_LOAD_FP: begin
        end
        OPC_MISC_MEM: begin
        end
        OPC_OP_IMM: begin
          id_opa <= wb_r;
          id_opb <= imm_i;
        end
        OPC_AUIPC: begin
          id_opa <= if_pc;
          id_opb <= imm_u;
        end
        OPC_OP_IMM32: begin
          id_opa <= wb_r;
          id_opb <= imm_i;
        end
        OPC_LOAD: begin
          id_opa <= wb_r;
          id_opb <= imm_i;
        end
        OPC_STORE: begin
          id_opa <= wb_r;
          id_opb <= wb_r;
        end
        OPC_STORE_FP: begin
        end
        OPC_OP, OPC_AMO: begin
          id_opa <= wb_r;
          id_opb <= wb_r;
        end
        OPC_LUI: begin
          id_opa <= 0;
          id_opb <= imm_u;
        end
        OPC_OP32: begin
          id_opa <= wb_r;
          id_opb <= wb_r;
        end
        OPC_MADD: begin
        end
        OPC_MSUB: begin
        end
        OPC_NMSUB: begin
        end
        OPC_NMADD: begin
        end
        OPC_OP_FP: begin
        end
        OPC_BRANCH: begin
          id_opa <= wb_r;
          id_opb <= wb_r;
        end
        OPC_JALR: begin
          id_opa <= wb_r;
          id_opb <= imm_i;
        end
        OPC_SYSTEM: begin
          id_opa <= wb_r;  // for CSRxx
          id_opb <= {{XLEN - 5{1'b0}}, if_src1};  // for CSRxxI
        end
        default: begin
          id_opa <= 'hx;
          id_opb <= 'hx;
        end
      endcase
    end
  end

  // Detect instructions requiring additional execution cycles.
  always @(posedge clk, negedge rstn) begin : p_multi_cycle_instruction
    if (!rstn) begin
      multi_cycle_instruction <= 1'b0;
    end else if (!stall) begin
      casex ({
        xlen32, if_func7, if_func3, if_opcode
      })
        {
          1'b?, MUL
        } : begin
          multi_cycle_instruction <= MULT_LATENCY > 0 ? has_muldiv : 1'b0;
        end
        {
          1'b?, MULH
        } : begin
          multi_cycle_instruction <= MULT_LATENCY > 0 ? has_muldiv : 1'b0;
        end
        {
          1'b0, MULW
        } : begin
          multi_cycle_instruction <= MULT_LATENCY > 0 ? has_muldiv : 1'b0;
        end
        {
          1'b?, MULHSU
        } : begin
          multi_cycle_instruction <= MULT_LATENCY > 0 ? has_muldiv : 1'b0;
        end
        {
          1'b?, MULHU
        } : begin
          multi_cycle_instruction <= MULT_LATENCY > 0 ? has_muldiv : 1'b0;
        end
        {
          1'b?, DIV
        } : begin
          multi_cycle_instruction <= has_muldiv;
        end
        {
          1'b0, DIVW
        } : begin
          multi_cycle_instruction <= has_muldiv;
        end
        {
          1'b?, DIVU
        } : begin
          multi_cycle_instruction <= has_muldiv;
        end
        {
          1'b0, DIVUW
        } : begin
          multi_cycle_instruction <= has_muldiv;
        end
        {
          1'b?, REM
        } : begin
          multi_cycle_instruction <= has_muldiv;
        end
        {
          1'b0, REMW
        } : begin
          multi_cycle_instruction <= has_muldiv;
        end
        {
          1'b?, REMU
        } : begin
          multi_cycle_instruction <= has_muldiv;
        end
        {
          1'b0, REMUW
        } : begin
          multi_cycle_instruction <= has_muldiv;
        end
        default: begin
          multi_cycle_instruction <= 1'b0;
        end
      endcase
    end
  end

  // Check for each stage if the result should be used
  always @(*) begin : p_can_bypex
    casex (id_opcode)
      OPC_LOAD: begin
        can_bypex = ~id_bubble;
      end
      OPC_OP_IMM: begin
        can_bypex = ~id_bubble;
      end
      OPC_AUIPC: begin
        can_bypex = ~id_bubble;
      end
      OPC_OP_IMM32: begin
        can_bypex = ~id_bubble;
      end
      OPC_AMO: begin
        can_bypex = ~id_bubble;
      end
      OPC_OP: begin
        can_bypex = ~id_bubble;
      end
      OPC_LUI: begin
        can_bypex = ~id_bubble;
      end
      OPC_OP32: begin
        can_bypex = ~id_bubble;
      end
      OPC_JALR: begin
        can_bypex = ~id_bubble;
      end
      OPC_JAL: begin
        can_bypex = ~id_bubble;
      end
      OPC_SYSTEM: begin
        can_bypex = ~id_bubble;
      end  // TO-DO: not ALL SYSTEM
      default: begin
        can_bypex = 1'b0;
      end
    endcase
  end

  // Qualify forwarding from the memory stage.
  always @(*) begin : p_can_bypmem
    casex (ex_opcode)
      OPC_LOAD: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end
      OPC_OP_IMM: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end
      OPC_AUIPC: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end
      OPC_OP_IMM32: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end
      OPC_AMO: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end
      OPC_OP: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end
      OPC_LUI: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end
      OPC_OP32: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end
      OPC_JALR: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end
      OPC_JAL: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end
      OPC_SYSTEM: begin
        can_bypmem = ~ex_bubble & ~multi_cycle_instruction;
      end  // TO-DO: not ALL SYSTEM
      default: begin
        can_bypmem = 1'b0;
      end
    endcase
  end

  // Qualify forwarding from writeback.
  always @(*) begin : p_can_bypwb
    casex (mem_opcode)
      OPC_LOAD: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end
      OPC_OP_IMM: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end
      OPC_AUIPC: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end
      OPC_OP_IMM32: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end
      OPC_AMO: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end
      OPC_OP: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end
      OPC_LUI: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end
      OPC_OP32: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end
      OPC_JALR: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end
      OPC_JAL: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end
      OPC_SYSTEM: begin
        can_bypwb = ~mem_bubble & ~multi_cycle_instruction;
      end  // TO-DO: not ALL SYSTEM
      default: begin
        can_bypwb = 1'b0;
      end
    endcase
  end

  // set bypass switches.
  // 'x0' is used as a black hole. It should always be zero, but may contain other values in the pipeline
  // therefore we check if dst is non-zero

  always @(posedge clk) begin : p_id_bypex_op_a
    if (!stall) begin
      casex (if_opcode)
        OPC_OP_IMM: begin
          id_bypex_opa <= (if_src1 == id_dst) & |id_dst & can_bypex;
          id_bypex_opb <= 1'b0;

          id_bypmem_opa <= (if_src1 == ex_dst) & |ex_dst & can_bypmem;
          id_bypmem_opb <= 1'b0;

          id_bypwb_opa <= (if_src1 == mem_dst) & |mem_dst & can_bypwb;
          id_bypwb_opb <= 1'b0;
        end
        OPC_OP_IMM32: begin
          id_bypex_opa <= (if_src1 == id_dst) & |id_dst & can_bypex;
          id_bypex_opb <= 1'b0;

          id_bypmem_opa <= (if_src1 == ex_dst) & |ex_dst & can_bypmem;
          id_bypmem_opb <= 1'b0;

          id_bypwb_opa <= (if_src1 == mem_dst) & |mem_dst & can_bypwb;
          id_bypwb_opb <= 1'b0;
        end
        OPC_OP, OPC_AMO: begin
          id_bypex_opa <= (if_src1 == id_dst) & |id_dst & can_bypex;
          id_bypex_opb <= (if_src2 == id_dst) & |id_dst & can_bypex;

          id_bypmem_opa <= (if_src1 == ex_dst) & |ex_dst & can_bypmem;
          id_bypmem_opb <= (if_src2 == ex_dst) & |ex_dst & can_bypmem;

          id_bypwb_opa <= (if_src1 == mem_dst) & |mem_dst & can_bypwb;
          id_bypwb_opb <= (if_src2 == mem_dst) & |mem_dst & can_bypwb;
        end
        OPC_OP32: begin
          id_bypex_opa <= (if_src1 == id_dst) & |id_dst & can_bypex;
          id_bypex_opb <= (if_src2 == id_dst) & |id_dst & can_bypex;

          id_bypmem_opa <= (if_src1 == ex_dst) & |ex_dst & can_bypmem;
          id_bypmem_opb <= (if_src2 == ex_dst) & |ex_dst & can_bypmem;

          id_bypwb_opa <= (if_src1 == mem_dst) & |mem_dst & can_bypwb;
          id_bypwb_opb <= (if_src2 == mem_dst) & |mem_dst & can_bypwb;
        end
        OPC_BRANCH: begin
          id_bypex_opa <= (if_src1 == id_dst) & |id_dst & can_bypex;
          id_bypex_opb <= (if_src2 == id_dst) & |id_dst & can_bypex;

          id_bypmem_opa <= (if_src1 == ex_dst) & |ex_dst & can_bypmem;
          id_bypmem_opb <= (if_src2 == ex_dst) & |ex_dst & can_bypmem;

          id_bypwb_opa <= (if_src1 == mem_dst) & |mem_dst & can_bypwb;
          id_bypwb_opb <= (if_src2 == mem_dst) & |mem_dst & can_bypwb;
        end
        OPC_JALR: begin
          id_bypex_opa <= (if_src1 == id_dst) & |id_dst & can_bypex;
          id_bypex_opb <= 1'b0;

          id_bypmem_opa <= (if_src1 == ex_dst) & |ex_dst & can_bypmem;
          id_bypmem_opb <= 1'b0;

          id_bypwb_opa <= (if_src1 == mem_dst) & |mem_dst & can_bypwb;
          id_bypwb_opb <= 1'b0;
        end
        OPC_LOAD: begin
          id_bypex_opa <= (if_src1 == id_dst) & |id_dst & can_bypex;
          id_bypex_opb <= 1'b0;

          id_bypmem_opa <= (if_src1 == ex_dst) & |ex_dst & can_bypmem;
          id_bypmem_opb <= 1'b0;

          id_bypwb_opa <= (if_src1 == mem_dst) & |mem_dst & can_bypwb;
          id_bypwb_opb <= 1'b0;
        end
        OPC_STORE: begin
          id_bypex_opa <= (if_src1 == id_dst) & |id_dst & can_bypex;
          id_bypex_opb <= (if_src2 == id_dst) & |id_dst & can_bypex;

          id_bypmem_opa <= (if_src1 == ex_dst) & |ex_dst & can_bypmem;
          id_bypmem_opb <= (if_src2 == ex_dst) & |ex_dst & can_bypmem;

          id_bypwb_opa <= (if_src1 == mem_dst) & |mem_dst & can_bypwb;
          id_bypwb_opb <= (if_src2 == mem_dst) & |mem_dst & can_bypwb;
        end
        OPC_SYSTEM: begin
          id_bypex_opa <= (if_src1 == id_dst) & |id_dst & can_bypex;
          id_bypex_opb <= 1'b0;

          id_bypmem_opa <= (if_src1 == ex_dst) & |ex_dst & can_bypmem;
          id_bypmem_opb <= 1'b0;

          id_bypwb_opa <= (if_src1 == mem_dst) & |mem_dst & can_bypwb;
          id_bypwb_opb <= 1'b0;
        end
        default: begin
          id_bypex_opa <= 1'b0;
          id_bypex_opb <= 1'b0;

          id_bypmem_opa <= 1'b0;
          id_bypmem_opb <= 1'b0;

          id_bypwb_opa <= 1'b0;
          id_bypwb_opb <= 1'b0;
        end
      endcase
    end
  end

  // Generate STALL

  // rih: todo
  always @(*) begin : p_id_stall
    if (bu_flush || st_flush || du_flush) begin
      id_stall = 'b0;  // flush overrules stall
    end else if (stall) begin
      id_stall = ~if_bubble;  // ignore NOPs e.g. after flush or IF-stall
    end else if (!if_bubble && (if_instr[31:0] == MRET || if_instr[31:0] == SRET) &&
                 (!id_bubble || !ex_bubble || !mem_bubble || !wb_bubble)) begin
      // A memory fault is registered on the very edge that releases writeback.
      id_stall = 1'b1;
    end else if (!if_bubble && ((fp_serial(
        if_instr[31:0]
      ) && (!id_bubble || !ex_bubble || !mem_bubble || !wb_bubble)) || (!id_bubble && fp_serial(
        id_instr[31:0]
      )) || (!ex_bubble && fp_serial(
        ex_instr[31:0]
      )) || (!mem_bubble && fp_serial(
        mem_instr[31:0]
      )) || (!wb_bubble && fp_serial(
        wb_instr[31:0]
      )))) begin
      id_stall = 1'b1;
    end else if (!id_bubble && id_opcode == OPC_AMO) begin
      // An atomic read-modify-write owns the memory path until it completes.
      id_stall = !if_bubble;
    end else if (!if_bubble && if_opcode == OPC_SYSTEM && if_instr[14:12] != 0 &&
                 (if_instr[31:20] == INSTRET || if_instr[31:20] == INSTRETH || if_instr[31:20] == MINSTRET ||
                  if_instr[31:20] == MINSTRETH) && (!id_bubble || !ex_bubble || !mem_bubble)) begin
      // Serialize retired-instruction reads after older writebacks.
      id_stall = 1'b1;
    end else
      if (!if_bubble && (serialize_memory || if_opcode == OPC_LOAD || if_opcode == OPC_STORE || if_opcode == OPC_AMO) &&
      // ID may still issue a memory transfer before this instruction.
      ((!id_bubble && (id_opcode == OPC_LOAD || id_opcode == OPC_STORE)) ||
      // In EX an AMO excludes all younger transfers.
      (!ex_bubble &&
       (ex_opcode == OPC_AMO || (if_opcode != OPC_LOAD && (ex_opcode == OPC_LOAD || ex_opcode == OPC_STORE)))))) begin
      // An independent load may enter ID behind an EX transfer. WB holds
      // it until completion. The RAW checks below still cover its base.
      id_stall = 1'b1;
    end else if (id_opcode == OPC_LOAD && !id_bubble && (|id_dst)) begin
      casex (if_opcode)
        OPC_OP_IMM: begin
          id_stall = (if_src1 == id_dst);
        end
        OPC_OP_IMM32: begin
          id_stall = (if_src1 == id_dst);
        end
        OPC_OP, OPC_AMO: begin
          id_stall = (if_src1 == id_dst) | (if_src2 == id_dst);
        end
        OPC_OP32: begin
          id_stall = (if_src1 == id_dst) | (if_src2 == id_dst);
        end
        OPC_BRANCH: begin
          id_stall = (if_src1 == id_dst) | (if_src2 == id_dst);
        end
        OPC_JALR: begin
          id_stall = (if_src1 == id_dst);
        end
        OPC_LOAD: begin
          id_stall = (if_src1 == id_dst);
        end
        OPC_STORE: begin
          id_stall = (if_src1 == id_dst) | (if_src2 == id_dst);
        end
        OPC_SYSTEM: begin
          id_stall = (if_src1 == id_dst);
        end
        default: begin
          id_stall = 'b0;
        end
      endcase
    end else if ((ex_opcode == OPC_LOAD || ex_opcode == OPC_AMO) && !ex_bubble && (|ex_dst)) begin
      casex (if_opcode)
        OPC_OP_IMM: begin
          id_stall = (if_src1 == ex_dst);
        end
        OPC_OP_IMM32: begin
          id_stall = (if_src1 == ex_dst);
        end
        OPC_OP, OPC_AMO: begin
          id_stall = (if_src1 == ex_dst) | (if_src2 == ex_dst);
        end
        OPC_OP32: begin
          id_stall = (if_src1 == ex_dst) | (if_src2 == ex_dst);
        end
        OPC_BRANCH: begin
          id_stall = (if_src1 == ex_dst) | (if_src2 == ex_dst);
        end
        OPC_JALR: begin
          id_stall = (if_src1 == ex_dst);
        end
        OPC_LOAD: begin
          id_stall = (if_src1 == ex_dst);
        end
        OPC_STORE: begin
          id_stall = (if_src1 == ex_dst) | (if_src2 == ex_dst);
        end
        OPC_SYSTEM: begin
          id_stall = (if_src1 == ex_dst);
        end
        default: begin
          id_stall = 'b0;
        end
      endcase

      //    end else if (mem_opcode == OPC_LOAD) begin
      //      casex (if_opcode)
      //        OPC_OP_IMM  : id_stall = (if_src1 == mem_dst);
      //        OPC_OP_IMM32: id_stall = (if_src1 == mem_dst);
      //        OPC_OP      : id_stall = (if_src1 == mem_dst) | (if_src2 == mem_dst);
      //        OPC_OP32    : id_stall = (if_src1 == mem_dst) | (if_src2 == mem_dst);
      //        OPC_BRANCH  : id_stall = (if_src1 == mem_dst) | (if_src2 == mem_dst);
      //        OPC_JALR    : id_stall = (if_src1 == mem_dst);
      //        OPC_LOAD    : id_stall = (if_src1 == mem_dst);
      //        OPC_STORE   : id_stall = (if_src1 == mem_dst) | (if_src2 == mem_dst);
      //        OPC_SYSTEM  : id_stall = (if_src1 == mem_dst);
      //        default     : id_stall = 'b0;
      //      endcase
      //    end

    end else begin
      id_stall = 'b0;
    end
  end

  // Generate Illegal Instruction
  always @(*) begin : p_illegal_instr
    casex (if_opcode)
      OPC_LOAD_FP, OPC_STORE_FP: begin
        illegal_instr = !has_fpu || if_func3 < 1 || if_func3 > 3;
      end
      OPC_OP_FP: begin
        illegal_instr = !has_fpu || !fp_fmt_ok || !fp_legal;
      end
      OPC_MADD, OPC_MSUB, OPC_NMSUB, OPC_NMADD: begin
        illegal_instr = !has_fpu || !fp_fmt_ok || !fp_rm_ok;
      end
      OPC_MISC_MEM: begin
        illegal_instr = if_func3 == 2 ? ((if_instr[31:0] & 32'hfff07fff) != 32'h0040200f || !fp_control[4]) :
          illegal_alu_instr;
      end

      OPC_AMO: begin
        // aq/rl are independent of funct5. LR reserves rs2 = x0.
        case (if_instr[31:27])
          5'b00000, 5'b00001, 5'b00010, 5'b00011, 5'b00100, 5'b01000, 5'b01100, 5'b10000, 5'b10100, 5'b11000,
            5'b11100: begin
            illegal_instr = !has_amo || !(if_func3 == 3'b010 || (xlen64 && if_func3 == 3'b011)) ||
              (if_instr[31:27] == 5'b00010 && if_src2 != 0);
          end
          default: begin
            illegal_instr = 1'b1;
          end
        endcase
      end
      OPC_LOAD: begin
        illegal_instr = illegal_lsu_instr;
      end
      OPC_STORE: begin
        illegal_instr = illegal_lsu_instr;
      end
      default: begin
        illegal_instr = illegal_alu_instr & (has_muldiv ? illegal_muldiv_instr : 1'b1);
      end
    endcase
  end

  // ALU
  // Check integer operation encodings.
  always @(*) begin : p_illegal_alu_instr
    casex (if_instr[31:0])
      32'b0001001_?????_?????_000_00000_1110011: begin
        // SFENCE.VMA observes the TVM restriction in supervisor mode.
        illegal_alu_instr = !has_s || st_prv < PRV_S || (st_prv == PRV_S && st_tvm);
      end
      WFI: begin
        illegal_alu_instr = (st_prv != PRV_M && st_tw) || (has_s && st_prv == PRV_U);
      end
      FENCE: begin
        illegal_alu_instr = 1'b0;
      end
      FENCE_I: begin
        illegal_alu_instr = 1'b0;
      end
      ECALL: begin
        illegal_alu_instr = 1'b0;
      end
      EBREAK: begin
        illegal_alu_instr = 1'b0;
      end
      URET: begin
        illegal_alu_instr = 1'b1;
      end
      SRET: begin
        illegal_alu_instr = ~has_s || st_prv < PRV_S || (st_prv == PRV_S && st_tsr);
      end
      MRET: begin
        illegal_alu_instr = st_prv != PRV_M;
      end
      default: begin
        casex ({
          xlen32, if_func7, if_func3, if_opcode
        })
          {
            1'b?, LUI
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, AUIPC
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, JAL
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, JALR
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, BEQ
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, BNE
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, BLT
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, BGE
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, BLTU
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, BGEU
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, ADDI
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, ADD
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b0, ADDIW
          } : begin
            illegal_alu_instr = 1'b0;
          end  // RV64
          {
            1'b0, ADDW
          } : begin
            illegal_alu_instr = 1'b0;
          end  // RV64
          {
            1'b?, SUB
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b0, SUBW
          } : begin
            illegal_alu_instr = 1'b0;
          end  // RV64
          {
            1'b?, XORI
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, XORX
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, ORI
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, ORX
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, ANDI
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, ANDX
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, SLLI
          } : begin
            illegal_alu_instr = xlen32 & if_func7[0];
          end  // shamt[5] illegal for RV32
          {
            1'b?, SLLX
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b0, SLLIW
          } : begin
            illegal_alu_instr = 1'b0;
          end  // RV64
          {
            1'b0, SLLW
          } : begin
            illegal_alu_instr = 1'b0;
          end  // RV64
          {
            1'b?, SLTI
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, SLT
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, SLTIU
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, SLTU
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b?, SRLI
          } : begin
            illegal_alu_instr = xlen32 & if_func7[0];
          end  // shamt[5] illegal for RV32
          {
            1'b?, SRLX
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b0, SRLIW
          } : begin
            illegal_alu_instr = 1'b0;
          end  // RV64
          {
            1'b0, SRLW
          } : begin
            illegal_alu_instr = 1'b0;
          end  // RV64
          {
            1'b?, SRAI
          } : begin
            illegal_alu_instr = xlen32 & if_func7[0];
          end  // shamt[5] illegal for RV32
          {
            1'b?, SRAX
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b0, SRAIW
          } : begin
            illegal_alu_instr = 1'b0;
          end
          {
            1'b0, SRAW
          } : begin
            illegal_alu_instr = 1'b0;
          end

          // system
          {
            1'b?, CSRRW
          } : begin
            illegal_alu_instr = illegal_csr_rd | illegal_csr_wr;
          end
          {
            1'b?, CSRRS
          } : begin
            illegal_alu_instr = illegal_csr_rd | (|if_src1 & illegal_csr_wr);
          end
          {
            1'b?, CSRRC
          } : begin
            illegal_alu_instr = illegal_csr_rd | (|if_src1 & illegal_csr_wr);
          end
          {
            1'b?, CSRRWI
          } : begin
            illegal_alu_instr = illegal_csr_rd | illegal_csr_wr;
          end
          {
            1'b?, CSRRSI
          } : begin
            illegal_alu_instr = illegal_csr_rd | (|if_src1 & illegal_csr_wr);
          end
          {
            1'b?, CSRRCI
          } : begin
            illegal_alu_instr = illegal_csr_rd | (|if_src1 & illegal_csr_wr);
          end

          default: begin
            illegal_alu_instr = pu_riscv_verilog_pkg::decode_bit_operation(if_instr[31:0], xlen32) == BM_NONE;
          end
        endcase
      end
    endcase
  end

  // LSU
  // Check load and store encodings.
  always @(*) begin : p_illegal_lsu_instr
    casex ({
      xlen32, has_amo, if_func7, if_func3, if_opcode
    })
      {
        1'b?, 1'b?, LB
      } : begin
        illegal_lsu_instr = 1'b0;
      end
      {
        1'b?, 1'b?, LH
      } : begin
        illegal_lsu_instr = 1'b0;
      end
      {
        1'b?, 1'b?, LW
      } : begin
        illegal_lsu_instr = 1'b0;
      end
      {
        1'b0, 1'b?, LD
      } : begin
        illegal_lsu_instr = 1'b0;
      end  // RV64
      {
        1'b?, 1'b?, LBU
      } : begin
        illegal_lsu_instr = 1'b0;
      end
      {
        1'b?, 1'b?, LHU
      } : begin
        illegal_lsu_instr = 1'b0;
      end
      {
        1'b0, 1'b?, LWU
      } : begin
        illegal_lsu_instr = 1'b0;
      end  // RV64
      {
        1'b?, 1'b?, SB
      } : begin
        illegal_lsu_instr = 1'b0;
      end
      {
        1'b?, 1'b?, SH
      } : begin
        illegal_lsu_instr = 1'b0;
      end
      {
        1'b?, 1'b?, SW
      } : begin
        illegal_lsu_instr = 1'b0;
      end
      {
        1'b0, 1'b?, SD
      } : begin
        illegal_lsu_instr = 1'b0;
      end  // RV64

           // AMO
      default: begin
        illegal_lsu_instr = 1'b1;
      end
    endcase
  end

  // MULDIV
  // Check multiply and divide encodings.
  always @(*) begin : p_illegal_muldiv_instr
    casex ({
      xlen32, if_func7, if_func3, if_opcode
    })
      {
        1'b?, MUL
      } : begin
        illegal_muldiv_instr = 1'b0;
      end
      {
        1'b?, MULH
      } : begin
        illegal_muldiv_instr = 1'b0;
      end
      {
        1'b0, MULW
      } : begin
        illegal_muldiv_instr = 1'b0;
      end  // RV64
      {
        1'b?, MULHSU
      } : begin
        illegal_muldiv_instr = 1'b0;
      end
      {
        1'b?, MULHU
      } : begin
        illegal_muldiv_instr = 1'b0;
      end
      {
        1'b?, DIV
      } : begin
        illegal_muldiv_instr = 1'b0;
      end
      {
        1'b0, DIVW
      } : begin
        illegal_muldiv_instr = 1'b0;
      end  // RV64
      {
        1'b?, DIVU
      } : begin
        illegal_muldiv_instr = 1'b0;
      end
      {
        1'b0, DIVUW
      } : begin
        illegal_muldiv_instr = 1'b0;
      end  // RV64
      {
        1'b?, REM
      } : begin
        illegal_muldiv_instr = 1'b0;
      end
      {
        1'b0, REMW
      } : begin
        illegal_muldiv_instr = 1'b0;
      end  // RV64
      {
        1'b?, REMU
      } : begin
        illegal_muldiv_instr = 1'b0;
      end
      {
        1'b0, REMUW
      } : begin
        illegal_muldiv_instr = 1'b0;
      end
      default: begin
        illegal_muldiv_instr = 1'b1;
      end
    endcase
  end

  // Check CSR accesses
  always @(*) begin : p_illegal_csr_rd
    case (if_instr[31:20])
      // User
      USTATUS: begin
        illegal_csr_rd = 1'b1;
      end
      UIE: begin
        illegal_csr_rd = 1'b1;
      end
      UTVEC: begin
        illegal_csr_rd = 1'b1;
      end
      USCRATCH: begin
        illegal_csr_rd = 1'b1;
      end
      UEPC: begin
        illegal_csr_rd = 1'b1;
      end
      UCAUSE: begin
        illegal_csr_rd = 1'b1;
      end
      UTVAL: begin
        illegal_csr_rd = 1'b1;
      end
      UIP: begin
        illegal_csr_rd = 1'b1;
      end
      12'h30a: begin
        illegal_csr_rd = st_prv != PRV_M;
      end
      12'h10a: begin
        illegal_csr_rd = !has_s || st_prv < PRV_S;
      end
      FFLAGS: begin
        illegal_csr_rd = ~has_fpu;
      end
      FRM: begin
        illegal_csr_rd = ~has_fpu;
      end
      FCSR: begin
        illegal_csr_rd = ~has_fpu;
      end
      CYCLE: begin
        illegal_csr_rd = (st_prv != PRV_M && !st_mcounteren[CY]) || (st_prv == PRV_U && has_s && !st_scounteren[CY]);
      end
      TIMEX: begin
        illegal_csr_rd = (st_prv != PRV_M && !st_mcounteren[TM]) || (st_prv == PRV_U && has_s && !st_scounteren[TM]);
      end
      INSTRET: begin
        illegal_csr_rd = (st_prv != PRV_M && !st_mcounteren[IR]) || (st_prv == PRV_U && has_s && !st_scounteren[IR]);
      end
      CYCLEH: begin
        illegal_csr_rd = !xlen32 || (st_prv != PRV_M && !st_mcounteren[CY]) ||
          (st_prv == PRV_U && has_s && !st_scounteren[CY]);
      end
      TIMEH: begin
        illegal_csr_rd = !xlen32 || (st_prv != PRV_M && !st_mcounteren[TM]) ||
          (st_prv == PRV_U && has_s && !st_scounteren[TM]);
      end
      INSTRETH: begin
        illegal_csr_rd = !xlen32 || (st_prv != PRV_M && !st_mcounteren[IR]) ||
          (st_prv == PRV_U && has_s && !st_scounteren[IR]);
      end
      // TO-DO: hpmcounters

      // Supervisor
      SSTATUS: begin
        illegal_csr_rd = ~has_s | (st_prv < PRV_S);
      end
      SEDELEG, SIDELEG: begin
        // User trap delegation requires the unimplemented N extension.
        illegal_csr_rd = 1'b1;
      end
      SIE: begin
        illegal_csr_rd = ~has_s | (st_prv < PRV_S);
      end
      STVEC, SCOUNTEREN: begin
        illegal_csr_rd = ~has_s | (st_prv < PRV_S);
      end
      SSCRATCH: begin
        illegal_csr_rd = ~has_s | (st_prv < PRV_S);
      end
      SEPC: begin
        illegal_csr_rd = ~has_s | (st_prv < PRV_S);
      end
      SCAUSE: begin
        illegal_csr_rd = ~has_s | (st_prv < PRV_S);
      end
      STVAL: begin
        illegal_csr_rd = ~has_s | (st_prv < PRV_S);
      end
      SIP: begin
        illegal_csr_rd = ~has_s | (st_prv < PRV_S);
      end
      SATP: begin
        illegal_csr_rd = ~has_s | (st_prv < PRV_S) | (st_prv == PRV_S && st_tvm);
      end

      // Hypervisor
      HSTATUS: begin
        illegal_csr_rd = ~has_h | (st_prv < PRV_H);
      end
      HEDELEG: begin
        illegal_csr_rd = ~has_h | (st_prv < PRV_H);
      end
      HIDELEG: begin
        illegal_csr_rd = ~has_h | (st_prv < PRV_H);
      end
      HIE: begin
        illegal_csr_rd = ~has_h | (st_prv < PRV_H);
      end
      HTVEC: begin
        illegal_csr_rd = ~has_h | (st_prv < PRV_H);
      end
      HSCRATCH: begin
        illegal_csr_rd = ~has_h | (st_prv < PRV_H);
      end
      HEPC: begin
        illegal_csr_rd = ~has_h | (st_prv < PRV_H);
      end
      HCAUSE: begin
        illegal_csr_rd = ~has_h | (st_prv < PRV_H);
      end
      HTVAL: begin
        illegal_csr_rd = ~has_h | (st_prv < PRV_H);
      end
      HIP: begin
        illegal_csr_rd = ~has_h | (st_prv < PRV_H);
      end

      // Machine
      MVENDORID: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MARCHID: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MSTATUSH, MENVCFGH: begin
        illegal_csr_rd = st_prv != PRV_M || !xlen32;
      end
      MCONFIGPTR, MIMPID: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MHARTID: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MSTATUS: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MISA: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MEDELEG: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MIDELEG: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MIE: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MTVEC, MNMIVEC: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MCOUNTEREN, MCOUNTINHIBIT, TSELECT, TDATA1, TDATA2, TCONTROL: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MSCRATCH: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MEPC: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MCAUSE: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MTVAL: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MIP: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPCFG0: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPCFG1: begin
        illegal_csr_rd = (XLEN > 32) | (st_prv < PRV_M);
      end
      PMPCFG2: begin
        illegal_csr_rd = (XLEN > 64) | (st_prv < PRV_M);
      end
      PMPCFG3: begin
        illegal_csr_rd = (XLEN > 32) | (st_prv < PRV_M);
      end
      PMPADDR0: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR1: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR2: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR3: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR4: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR5: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR6: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR7: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR8: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR9: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR10: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR11: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR12: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR13: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR14: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      PMPADDR15: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MCYCLE: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end
      MINSTRET: begin
        illegal_csr_rd = (st_prv < PRV_M);
      end

      // TO-DO: performance counters
      MCYCLEH: begin
        illegal_csr_rd = (XLEN > 32) | (st_prv < PRV_M);
      end
      MINSTRETH: begin
        illegal_csr_rd = (XLEN > 32) | (st_prv < PRV_M);
      end

      default: begin
        illegal_csr_rd = 1'b1;
      end
    endcase
  end

  // Detect disallowed control register writes.
  always @(*) begin : p_illegal_csr_wr
    case (if_instr[31:20])
      USTATUS: begin
        illegal_csr_wr = 1'b1;
      end
      UIE: begin
        illegal_csr_wr = 1'b1;
      end
      UTVEC: begin
        illegal_csr_wr = 1'b1;
      end
      USCRATCH: begin
        illegal_csr_wr = 1'b1;
      end
      UEPC: begin
        illegal_csr_wr = 1'b1;
      end
      UCAUSE: begin
        illegal_csr_wr = 1'b1;
      end
      UTVAL: begin
        illegal_csr_wr = 1'b1;
      end
      UIP: begin
        illegal_csr_wr = 1'b1;
      end
      12'h30a: begin
        illegal_csr_wr = st_prv != PRV_M;
      end
      12'h10a: begin
        illegal_csr_wr = !has_s || st_prv < PRV_S;
      end
      FFLAGS: begin
        illegal_csr_wr = ~has_fpu;
      end
      FRM: begin
        illegal_csr_wr = ~has_fpu;
      end
      FCSR: begin
        illegal_csr_wr = ~has_fpu;
      end
      CYCLE: begin
        illegal_csr_wr = 1'b1;
      end
      TIMEX: begin
        illegal_csr_wr = 1'b1;
      end
      INSTRET: begin
        illegal_csr_wr = 1'b1;
      end

      // TO-DO:hpmcounters
      CYCLEH: begin
        illegal_csr_wr = 1'b1;
      end
      TIMEH: begin
        illegal_csr_wr = 1'b1;
      end
      INSTRETH: begin
        illegal_csr_wr = 1'b1;
      end

      // Supervisor
      SSTATUS: begin
        illegal_csr_wr = ~has_s | (st_prv < PRV_S);
      end
      SEDELEG, SIDELEG: begin
        // User trap delegation requires the unimplemented N extension.
        illegal_csr_wr = 1'b1;
      end
      SIE: begin
        illegal_csr_wr = ~has_s | (st_prv < PRV_S);
      end
      STVEC: begin
        illegal_csr_wr = ~has_s | (st_prv < PRV_S);
      end
      SCOUNTEREN: begin
        illegal_csr_wr = ~has_s | (st_prv < PRV_S);
      end
      SSCRATCH: begin
        illegal_csr_wr = ~has_s | (st_prv < PRV_S);
      end
      SEPC: begin
        illegal_csr_wr = ~has_s | (st_prv < PRV_S);
      end
      SCAUSE: begin
        illegal_csr_wr = ~has_s | (st_prv < PRV_S);
      end
      STVAL: begin
        illegal_csr_wr = ~has_s | (st_prv < PRV_S);
      end
      SIP: begin
        illegal_csr_wr = ~has_s | (st_prv < PRV_S);
      end
      SATP: begin
        illegal_csr_wr = ~has_s | (st_prv < PRV_S) | (st_prv == PRV_S && st_tvm);
      end

      // Hypervisor
      HSTATUS: begin
        illegal_csr_wr = ~has_h | (st_prv < PRV_H);
      end
      HEDELEG: begin
        illegal_csr_wr = ~has_h | (st_prv < PRV_H);
      end
      HIDELEG: begin
        illegal_csr_wr = ~has_h | (st_prv < PRV_H);
      end
      HIE: begin
        illegal_csr_wr = ~has_h | (st_prv < PRV_H);
      end
      HTVEC: begin
        illegal_csr_wr = ~has_h | (st_prv < PRV_H);
      end
      HSCRATCH: begin
        illegal_csr_wr = ~has_h | (st_prv < PRV_H);
      end
      HEPC: begin
        illegal_csr_wr = ~has_h | (st_prv < PRV_H);
      end
      HCAUSE: begin
        illegal_csr_wr = ~has_h | (st_prv < PRV_H);
      end
      HTVAL: begin
        illegal_csr_wr = ~has_h | (st_prv < PRV_H);
      end
      HIP: begin
        illegal_csr_wr = ~has_h | (st_prv < PRV_H);
      end

      // Machine
      MVENDORID: begin
        illegal_csr_wr = 1'b1;
      end
      MARCHID: begin
        illegal_csr_wr = 1'b1;
      end
      MSTATUSH, MENVCFGH: begin
        illegal_csr_wr = st_prv != PRV_M || !xlen32;
      end
      MCONFIGPTR, MIMPID: begin
        illegal_csr_wr = 1'b1;
      end
      MHARTID: begin
        illegal_csr_wr = 1'b1;
      end
      MSTATUS: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MISA: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MEDELEG: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MIDELEG: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MIE: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MTVEC: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MNMIVEC: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MCOUNTEREN, MCOUNTINHIBIT, TSELECT, TDATA1, TDATA2, TCONTROL: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MSCRATCH: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MEPC: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MCAUSE: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MTVAL: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MIP: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPCFG0: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPCFG1: begin
        illegal_csr_wr = (XLEN > 32) | (st_prv < PRV_M);
      end
      PMPCFG2: begin
        illegal_csr_wr = (XLEN > 64) | (st_prv < PRV_M);
      end
      PMPCFG3: begin
        illegal_csr_wr = (XLEN > 32) | (st_prv < PRV_M);
      end
      PMPADDR0: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR1: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR2: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR3: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR4: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR5: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR6: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR7: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR8: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR9: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR10: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR11: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR12: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR13: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR14: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      PMPADDR15: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MCYCLE: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end
      MINSTRET: begin
        illegal_csr_wr = (st_prv < PRV_M);
      end

      // TO-DO: performance counters
      MCYCLEH: begin
        illegal_csr_wr = (XLEN > 32) | (st_prv < PRV_M);
      end
      MINSTRETH: begin
        illegal_csr_wr = (XLEN > 32) | (st_prv < PRV_M);
      end

      default: begin
        illegal_csr_wr = 1'b1;
      end
    endcase
  end
endmodule
