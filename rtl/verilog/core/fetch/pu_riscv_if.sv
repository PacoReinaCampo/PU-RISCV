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
//              Instruction fetch                                             //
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

// Assemble instruction parcels and track fetch addresses and exceptions.
module pu_riscv_if #(
  // Processor word size and associated interface widths.
  parameter XLEN           = 64,
  parameter ILEN           = 64,
  parameter PARCEL_SIZE    = 64,
  parameter EXCEPTION_SIZE = 16,

  // Initial program counter and trap vector addresses.
  parameter [XLEN-1:0] PC_INIT           = 'h8000_0000,
  parameter            HAS_RVC           = 1,
  // Integrated fetch carries both the raw and expanded instruction.
  parameter            PACK_RAW          = 0,
  parameter            PREDICTOR_ENABLED = 1
) (
  // Reset and clock inputs.
  input rstn,     // Reset
  input clk,      // Rising-edge clock
  input id_stall,

  // Control the update of the next fetch address.
  input                      if_stall_nxt_pc,
  input [PARCEL_SIZE   -1:0] if_parcel,
  input [XLEN          -1:0] if_parcel_pc,
  input [PARCEL_SIZE/16-1:0] if_parcel_valid,
  input                      if_parcel_misaligned,
  input                      if_parcel_page_fault,

  output reg [ILEN          -1:0] if_instr,     // Instruction out
  output reg                      if_bubble,    // Insert bubble in the pipe (NOP instruction)
  output reg [EXCEPTION_SIZE-1:0] if_exception, // Exceptions

  input      [1:0] bp_bp_predict,  // Branch Prediction bits
  output reg [1:0] if_bp_predict,  // push down the pipe

  input bu_flush,  // flush pipe & load new program counter
  input st_flush,
  input du_flush,  // flush pipe after debug exit

  input [XLEN          -1:0] bu_nxt_pc,  // Branch Unit Next Program Counter
  input [XLEN          -1:0] st_nxt_pc,  // State Next Program Counter

  output reg  [XLEN-1:0] if_nxt_pc,       // next Program Counter
  output                 if_stall,        // stall instruction fetch BIU (cache/bus-interface)
  output                 if_flush,        // flush instruction fetch BIU (cache/bus-interface)
  output reg  [XLEN-1:0] if_pc,           // Program Counter
  input  wire            if_parcel_error
);

  //////////////////////////////////////////////////////////////////////////////
  // Localparams
  //////////////////////////////////////////////////////////////////////////////

  // The integrated port accepts a whole aligned beat. Keep enough space
  // for one new beat after consuming just one compressed halfword.
  localparam WIDE_FETCH = PACK_RAW && ILEN == 128 && PARCEL_SIZE == 64;
  localparam LANES = WIDE_FETCH ? 4 : 2;
  localparam ALIGN_BITS = WIDE_FETCH ? 3 : 2;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Keep exception metadata with each buffered halfword until it is consumed.
  logic [   111:0] parcels;
  logic [     6:0] faults;
  logic [     6:0] misaligned;
  logic [     6:0] bus_errors;
  logic [     2:0] count;
  logic [     1:0] skip_lower;
  logic [XLEN-1:0] pd_pc;
  logic [XLEN-1:0] branch_pc;
  logic [XLEN-1:0] imm_j;
  logic [XLEN-1:0] imm_b;
  logic [    31:0] pd_instr;
  logic            branch_taken;
  // Privilege and branch redirects override sequential fetch.
  wire             flushes = bu_flush | st_flush | du_flush;
  wire  [XLEN-1:0] target = st_flush ? st_nxt_pc : flushes ? bu_nxt_pc : branch_pc;
  // A fault on the first halfword is complete even if its data is unknown.
  wire             first_fault = faults[0] | misaligned[0] | bus_errors[0];
  wire             short_op = first_fault || (HAS_RVC && parcels[1:0] != 2'b11);
  wire             pd_bubble = (count == 0) || (count == 1 && !short_op);
  // The wide internal packet holds two compressed arithmetic instructions.
  wire  [    31:0] adjacent_instr;
  wire             two_parcels;
  wire             two_words;
  wire  [     2:0] used = pd_bubble ? 0 : two_words ? 4 : short_op && !two_parcels ? 1 : 2;
  wire  [     2:0] left = count - used;
  wire  [    63:0] beat = 64'(if_parcel);
  wire  [     3:0] valid_lanes = 4'(if_parcel_valid);
  // A protected word return may carry only half of a wide fetch.
  wire             split_beat = WIDE_FETCH && valid_lanes == 4'b0011;
  wire  [     2:0] delivered = split_beat ? 3'd2 : LANES;
  wire  [     2:0] incoming = delivered > skip_lower ? delivered - skip_lower : 0;
  wire             page_fault = faults[0] | (!short_op && faults[1]);
  wire             address_fault = misaligned[0] | (!short_op && misaligned[1]);
  wire             access_fault = bus_errors[0] | (!short_op && bus_errors[1]);
  wire  [     6:2] opcode = pd_instr[6:2];

  // IF1 may run ahead of IF2. Match responses against the next address in the active stream.
  logic [XLEN-1:0] expected_pc;
  // Retain original instruction bits even when the decoder expands an RVC parcel.
  wire             parcel_accept;
  wire  [    31:0] raw_instr = short_op ? {16'b0, parcels[15:0]} : parcels[31:0];

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Expand RV32C/RV64C for the execution pipeline. Reserved encodings remain illegal.
  // Only control transfers use internal suffix 01 to retain their two-byte link or fall-through.
  function automatic logic [31:0] expand_c(
  // The input parcel holds a compressed instruction.
                                           input logic [15:0] c);
    // Recover the register fields and sign-extended immediates of the expanded instruction.
    logic [31:0] result;
    logic [ 4:0] rd;
    logic [ 4:0] rs;
    logic [ 4:0] base;
    logic [ 4:0] data_reg;
    logic [11:0] ci;
    logic [11:0] cj;
    logic [ 8:0] cb;
    logic [ 4:0] selector;
    result   = {32'b11111111111111111111111111111111};
    rd       = {c[11:7]};
    rs       = {c[6:2]};
    base     = {2'b01, c[9:7]};
    data_reg = {2'b01, c[4:2]};
    ci       = {{7{c[12]}}, c[6:2]};
    cj       = {c[12], c[8], c[10:9], c[6], c[7], c[2], c[11], c[5:3], 1'b0};
    cb       = {c[12], c[6:5], c[2], c[11:10], c[4:3], 1'b0};
    selector = {c[1:0], c[15:13]};
    case (selector)
      5'b00000: begin
        // C.ADDI4SPN
        if (c[12:5] != 8'b00000000) begin
          result = {2'b00, c[10:7], c[12:11], c[5], c[6], 2'b00, 5'b00010, 3'b000, data_reg, 7'b0010011};
        end
      end
      5'b00001: begin
        // C.FLD uses the doubleword offset on RV32 and RV64.
        result = {4'b0000, c[6:5], c[12:10], 3'b000, base, 3'b011, data_reg, 7'b0000111};
      end
      5'b00010: begin
        // C.LW
        result = {5'b00000, c[5], c[12:10], c[6], 2'b00, base, 3'b010, data_reg, 7'b0000011};
      end
      5'b00011: begin
        // C.LD
        if (XLEN == 64) begin
          result = {4'b0000, c[6:5], c[12:10], 3'b000, base, 3'b011, data_reg, 7'b0000011};
        end else if (XLEN == 32) begin
          // C.FLW selects the single-precision register file.
          result = {5'b00000, c[5], c[12:10], c[6], 2'b00, base, 3'b010, data_reg, 7'b0000111};
        end
      end
      5'b00101: begin
        // C.FSD uses the doubleword offset on RV32 and RV64.
        result = {4'b0000, c[6:5], c[12], data_reg, base, 3'b011, c[11:10], 3'b000, 7'b0100111};
      end
      5'b00110: begin
        // C.SW
        result = {5'b00000, c[5], c[12], data_reg, base, 3'b010, c[11:10], c[6], 2'b00, 7'b0100011};
      end
      5'b00111: begin
        // C.SD
        if (XLEN == 64) begin
          result = {4'b0000, c[6:5], c[12], data_reg, base, 3'b011, c[11:10], 3'b000, 7'b0100011};
        end else if (XLEN == 32) begin
          // C.FSW selects the single-precision register file.
          result = {5'b00000, c[5], c[12], data_reg, base, 3'b010, c[11:10], c[6], 2'b00, 7'b0100111};
        end
      end
      5'b01000: begin
        // C.ADDI and C.NOP
        result = {ci, rd, 3'b000, rd, 7'b0010011};
      end
      5'b01001: begin
        // C.JAL
        if (XLEN == 32) begin
          result = {cj[11], cj[10:1], {9{c[12]}}, 5'b00001, 7'b1101101};
        end
        // C.ADDIW
        if (XLEN == 64 && rd != 5'b00000) begin
          result = {ci, rd, 3'b000, rd, 7'b0011011};
        end
      end
      5'b01010: begin
        // C.LI
        result = {ci, 5'b00000, 3'b000, rd, 7'b0010011};
      end
      5'b01011: begin
        // C.ADDI16SP
        if (rd == 5'b00010 && ci != 12'b000000000000) begin
          result = {{3{c[12]}}, c[4:3], c[5], c[2], c[6], 4'b0000, rd, 3'b000, rd, 7'b0010011};
        end
        // C.LUI
        if (rd != 5'b00010 && ci != 12'b000000000000) begin
          result = {{15{c[12]}}, c[6:2], rd, 7'b0110111};
        end
      end
      5'b01100: begin
        // C.SRLI
        if (c[11:10] == 2'b00 && c[12] == 1'b0) begin
          result = {6'b000000, c[12], rs, base, 3'b101, base, 7'b0010011};
        end
        // C.SRLI RV64
        if (c[11:10] == 2'b00 && c[12] == 1'b1 && XLEN == 64) begin
          result = {6'b000000, c[12], rs, base, 3'b101, base, 7'b0010011};
        end
        // C.SRAI
        if (c[11:10] == 2'b01 && c[12] == 1'b0) begin
          result = {6'b010000, c[12], rs, base, 3'b101, base, 7'b0010011};
        end
        // C.SRAI RV64
        if (c[11:10] == 2'b01 && c[12] == 1'b1 && XLEN == 64) begin
          result = {6'b010000, c[12], rs, base, 3'b101, base, 7'b0010011};
        end
        // C.ANDI
        if (c[11:10] == 2'b10) begin
          result = {ci, base, 3'b111, base, 7'b0010011};
        end
        // C.SUB
        if (c[12:10] == 3'b011 && c[6:5] == 2'b00) begin
          result = {7'b0100000, data_reg, base, 3'b000, base, 7'b0110011};
        end
        // C.XOR
        if (c[12:10] == 3'b011 && c[6:5] == 2'b01) begin
          result = {7'b0000000, data_reg, base, 3'b100, base, 7'b0110011};
        end
        // C.OR
        if (c[12:10] == 3'b011 && c[6:5] == 2'b10) begin
          result = {7'b0000000, data_reg, base, 3'b110, base, 7'b0110011};
        end
        // C.AND
        if (c[12:10] == 3'b011 && c[6:5] == 2'b11) begin
          result = {7'b0000000, data_reg, base, 3'b111, base, 7'b0110011};
        end
        // C.SUBW
        if (c[12:10] == 3'b111 && c[6:5] == 2'b00 && XLEN == 64) begin
          result = {7'b0100000, data_reg, base, 3'b000, base, 7'b0111011};
        end
        // C.ADDW
        if (c[12:10] == 3'b111 && c[6:5] == 2'b01 && XLEN == 64) begin
          result = {7'b0000000, data_reg, base, 3'b000, base, 7'b0111011};
        end
      end
      5'b01101: begin
        // C.J
        result = {cj[11], cj[10:1], {9{c[12]}}, 5'b00000, 7'b1101101};
      end
      5'b01110: begin
        // C.BEQZ
        result = {{4{c[12]}}, cb[7:5], 5'b00000, base, 3'b000, cb[4:1], cb[8], 7'b1100001};
      end
      5'b01111: begin
        // C.BNEZ
        result = {{4{c[12]}}, cb[7:5], 5'b00000, base, 3'b001, cb[4:1], cb[8], 7'b1100001};
      end
      5'b10000: begin
        // C.SLLI
        if (c[12] == 1'b0) begin
          result = {6'b000000, c[12], rs, rd, 3'b001, rd, 7'b0010011};
        end
        // C.SLLI RV64
        if (c[12] == 1'b1 && XLEN == 64) begin
          result = {6'b000000, c[12], rs, rd, 3'b001, rd, 7'b0010011};
        end
      end
      5'b10001: begin
        // C.FLDSP uses the doubleword offset on RV32 and RV64.
        result = {3'b000, c[4:2], c[12], c[6:5], 3'b000, 5'b00010, 3'b011, rd, 7'b0000111};
      end
      5'b10010: begin
        // C.LWSP
        if (rd != 5'b00000) begin
          result = {4'b0000, c[3:2], c[12], c[6:4], 2'b00, 5'b00010, 3'b010, rd, 7'b0000011};
        end
      end
      5'b10011: begin
        // C.LDSP
        if (XLEN == 64 && rd != 5'b00000) begin
          result = {3'b000, c[4:2], c[12], c[6:5], 3'b000, 5'b00010, 3'b011, rd, 7'b0000011};
        end else if (XLEN == 32) begin
          // C.FLWSP selects the single-precision register file.
          result = {4'b0000, c[3:2], c[12], c[6:4], 2'b00, 5'b00010, 3'b010, rd, 7'b0000111};
        end
      end
      5'b10100: begin
        // C.JR and C.JALR
        if (rs == 5'b00000 && rd != 5'b00000) begin
          result = {12'b000000000000, rd, 3'b000, 4'b0000, c[12], 7'b1100101};
        end
        // C.MV
        if (rs != 5'b00000 && c[12] == 1'b0) begin
          result = {7'b0000000, rs, 5'b00000, 3'b000, rd, 7'b0110011};
        end
        // C.ADD
        if (rs != 5'b00000 && c[12] == 1'b1) begin
          result = {7'b0000000, rs, rd, 3'b000, rd, 7'b0110011};
        end
        // C.EBREAK
        if (rs == 5'b00000 && rd == 5'b00000 && c[12] == 1'b1) begin
          result = {32'b00000000000100000000000001110011};
        end
      end
      5'b10101: begin
        // C.FSDSP uses the doubleword offset on RV32 and RV64.
        result = {3'b000, c[9:7], c[12], rs, 5'b00010, 3'b011, c[11:10], 3'b000, 7'b0100111};
      end
      5'b10110: begin
        // C.SWSP
        result = {4'b0000, c[8:7], c[12], rs, 5'b00010, 3'b010, c[11:9], 2'b00, 7'b0100011};
      end
      5'b10111: begin
        // C.SDSP
        if (XLEN == 64) begin
          result = {3'b000, c[9:7], c[12], rs, 5'b00010, 3'b011, c[11:10], 3'b000, 7'b0100011};
        end else if (XLEN == 32) begin
          // C.FSWSP selects the single-precision register file.
          result = {4'b0000, c[8:7], c[12], rs, 5'b00010, 3'b010, c[11:9], 2'b00, 7'b0100111};
        end
      end
      default: begin
        result = 32'hffff_ffff;
      end
    endcase
    expand_c = result;
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Control flow, faults and incomplete fetches always retain scalar alignment.
  assign adjacent_instr = expand_c(parcels[31:16]);
  assign two_parcels = PACK_RAW && ILEN == 128 && short_op && count >= 2 && !(|faults[1:0]) && !(|misaligned[1:0]) &&
    !(|bus_errors[1:0]) && parcels[17:16] != 3 && (pd_instr[6:0] == 7'h13 || pd_instr[6:0] == 7'h33) &&
    (adjacent_instr[6:0] == 7'h13 || adjacent_instr[6:0] == 7'h33);
  // Only ALU words may share a packet. Keep branches, faults and split
  // instructions on the scalar path until the next complete pair is ready.
  assign two_words = WIDE_FETCH && count >= 4 && !(|faults[3:0]) && !(|misaligned[3:0]) && !(|bus_errors[3:0]) &&
    (parcels[6:0] == 7'h13 || parcels[6:0] == 7'h33) && (parcels[38:32] == 7'h13 || parcels[38:32] == 7'h33);
  assign if_stall = id_stall | (count > LANES && !flushes);
  assign if_flush = flushes | (branch_taken && !id_stall);

  assign parcel_accept = !if_stall && (split_beat || &valid_lanes[LANES-1:0]) &&
    (!PACK_RAW || (if_parcel_pc[XLEN-1:2] == expected_pc[XLEN-1:2] && (!WIDE_FETCH || split_beat || !expected_pc[2])));

  // Reset the expected stream on redirects and advance once per accepted memory word.
  always @(posedge clk or negedge rstn) begin : p_response_address
    if (!rstn) begin
      expected_pc <= {PC_INIT[XLEN-1:ALIGN_BITS], {ALIGN_BITS{1'b0}}};
    end else if (if_flush) begin
      expected_pc <= {target[XLEN-1:ALIGN_BITS], {ALIGN_BITS{1'b0}}};
    end else if (parcel_accept) begin
      expected_pc <= expected_pc + 2 * delivered;
    end
  end

  // The CPU address retains bit one even when the bus reads the whole word.
  always @(posedge clk, negedge rstn) begin : p_fetch_queue
    if (!rstn) begin
      if_nxt_pc  <= {PC_INIT[XLEN-1:ALIGN_BITS], {ALIGN_BITS{1'b0}}};
      pd_pc      <= PC_INIT;
      skip_lower <= WIDE_FETCH ? PC_INIT[2:1] : {1'b0, PC_INIT[1]};
      count      <= 0;
      parcels    <= 0;
      faults     <= 0;
      misaligned <= 0;
      bus_errors <= 0;
    end else if (if_flush) begin
      if_nxt_pc  <= {target[XLEN-1:ALIGN_BITS], {ALIGN_BITS{1'b0}}};
      pd_pc      <= target;
      skip_lower <= WIDE_FETCH ? target[2:1] : {1'b0, target[1]};
      count      <= 0;
      parcels    <= 0;
      faults     <= 0;
      misaligned <= 0;
      bus_errors <= 0;
    end else begin
      if (!if_stall_nxt_pc) begin
        if_nxt_pc <= if_nxt_pc + 2 * LANES;
      end
      if (!id_stall) begin
        pd_pc      <= pd_pc + {used, 1'b0};
        count      <= left;
        parcels    <= parcels >> (16 * used);
        faults     <= faults >> used;
        misaligned <= misaligned >> used;
        bus_errors <= bus_errors >> used;
        if (parcel_accept) begin
          skip_lower <= skip_lower > delivered ? skip_lower - delivered : 0;
          count      <= left + incoming;
          // Shift out retired parcels, then overwrite the vacated lanes in order.
          for (integer lane = 0; lane < LANES; lane = lane + 1) begin
            if (lane < incoming) begin
              parcels[16*(left+lane)+:16] <= beat[16*(skip_lower+lane)+:16];
              faults[left+lane]           <= if_parcel_page_fault;
              misaligned[left+lane]       <= if_parcel_misaligned;
              bus_errors[left+lane]       <= if_parcel_error === 1'b1;
            end
          end
          if (left == 0 && skip_lower == 0) begin
            pd_pc <= if_parcel_pc;
          end
        end
      end
    end
  end

  // Do not redirect, write a register or initiate a transfer on a fetch fault.
  always @(*) begin : p_predecode
    if (pd_bubble || page_fault || address_fault || access_fault) begin
      // Encode the faulting parcel offset in ADDI x0,x0,offset. Writeback
      // uses this sideband only on a fetch fault, keeping EPC at the start.
      pd_instr = !pd_bubble && !first_fault ? 32'h0020_0013 : 32'h0000_0013;
    end else if (short_op) begin
      pd_instr = expand_c(parcels[15:0]);
    end else if (parcels[1:0] != 2'b11) begin
      pd_instr = 32'hffff_ffff;
    end else begin
      pd_instr = parcels[31:0];
    end
  end

  // Keep the instruction, address and exception on the same pipeline edge.
  always @(posedge clk, negedge rstn) begin : p_fetch_output
    if (!rstn) begin
      if_pc        <= PC_INIT;
      if_instr     <= ILEN'(INSTR_NOP);
      if_bubble    <= 1'b1;
      if_exception <= '0;
    end else if (flushes) begin
      if_pc        <= target;
      if_instr     <= ILEN'(INSTR_NOP);
      if_bubble    <= 1'b1;
      if_exception <= '0;
    end else if (!id_stall) begin
      if_pc <= pd_pc;
      if_instr <= two_words ? ILEN'({parcels[63:32], parcels[63:32], raw_instr, pd_instr}) :
        two_parcels ? ILEN'({16'b0, parcels[31:16], adjacent_instr, raw_instr, pd_instr}) :
        PACK_RAW ? ILEN'({raw_instr, pd_instr}) : ILEN'(pd_instr);
      if_bubble <= pd_bubble;
      if_exception <= '0;
      if_exception[CAUSE_INSTRUCTION_PAGE_FAULT] <= !pd_bubble && page_fault;
      if_exception[CAUSE_MISALIGNED_INSTRUCTION] <= !pd_bubble && address_fault;
      if_exception[CAUSE_INSTRUCTION_ACCESS_FAULT] <= !pd_bubble && access_fault;
    end
  end

  // Branches & Jump
  assign imm_b = {{XLEN - 12{pd_instr[31]}}, pd_instr[7], pd_instr[30:25], pd_instr[11:8], 1'b0};
  assign imm_j = {{XLEN - 20{pd_instr[31]}}, pd_instr[19:12], pd_instr[20], pd_instr[30:25], pd_instr[24:21], 1'b0};

  // Branch and Jump prediction
  always @(*) begin : p_branch_taken
    case ({
      pd_bubble, opcode
    })
      {
        1'b0, OPC_JAL
      } : begin
        branch_taken = 1'b1;
        branch_pc    = pd_pc + imm_j;
      end
      {
        1'b0, OPC_BRANCH
      } : begin
        // if this CPU has a Branch Predict Unit, then use it's prediction
        // otherwise assume backwards jumps taken, forward jumps not taken
        branch_taken = PREDICTOR_ENABLED ? bp_bp_predict[1] : imm_b[31];
        branch_pc    = pd_pc + imm_b;
      end
      default: begin
        branch_taken = 1'b0;
        branch_pc    = 'hx;
      end
    endcase
  end

  // Align prediction metadata with the fetched instruction.
  always @(posedge clk, negedge rstn) begin : p_if_bp_predict
    if (!rstn) begin
      if_bp_predict <= 2'b00;
    end else if (!id_stall) begin
      if_bp_predict <= (PREDICTOR_ENABLED) ? bp_bp_predict : {branch_taken, 1'b0};
    end
  end

endmodule
