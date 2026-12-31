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
//              Load/store unit                                               //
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
import peripheral_biu_verilog_pkg::*;

// Issue load and store requests and report address exceptions.
module pu_riscv_lsu #(
  // Processor word size and associated interface widths.
  parameter XLEN           = 64,
  parameter ILEN           = 64,
  parameter EXCEPTION_SIZE = 16
) (
  // Reset and clock inputs.
  input rstn,
  input clk,

  // Execution stage backpressure.
  input      ex_stall,
  output reg lsu_stall,

  // Instruction validity and decode information.
  input            id_bubble,
  input [ILEN-1:0] id_instr,

  // Load and store stage status.
  output reg                      lsu_bubble,
  output     [XLEN          -1:0] lsu_r,

  // Exceptions propagated from decode.
  input      [EXCEPTION_SIZE-1:0] id_exception,
  input      [EXCEPTION_SIZE-1:0] ex_exception,
  input      [EXCEPTION_SIZE-1:0] mem_exception,
  input      [EXCEPTION_SIZE-1:0] wb_exception,
  output reg [EXCEPTION_SIZE-1:0] lsu_exception,

  // Arithmetic source operands.
  input [XLEN-1:0] opa,
  input [XLEN-1:0] opb,

  // From State
  input [1:0] st_xlen,

  // To Memory
  output reg [XLEN-1:0] dmem_adr,
  output reg [XLEN-1:0] dmem_d,
  output reg            dmem_req,
  output reg            dmem_we,
  output reg [     2:0] dmem_size,

  // From Memory (for AMO)
  input            dmem_ack,
  input [XLEN-1:0] dmem_q,
  input            dmem_misaligned,
  input            dmem_page_fault,
  input            dmem_err,

  // Floating-point register payloads are independent of integer register width.
  input      [63:0] fp_store_data,
  output reg [63:0] fp_load_data
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Control state encodings.
  localparam STATE_IDLE = 2'b00;
  localparam STATE_READ_ATOMIC = 2'b01;
  localparam STATE_WRITE_ATOMIC = 2'b10;
  localparam STATE_TRANSFER = 2'b11;
  localparam LANE_BITS = (XLEN == 64) ? 3 : 2;
  localparam [3:0] BLOCK_LAST = (XLEN == 64) ? 4'd7 : 4'd15;
  localparam LR_OP = 5'b00010;
  localparam SC_OP = 5'b00011;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Encoded operation and function fields.
  logic [6:2] opcode;
  logic [2:0] func3;
  logic [6:0] func7;
  logic       xlen32;

  // Operand generation
  logic [XLEN  -1:0] imm_s;

  // Current execution state and control flags.
  logic [1:0] state;

  // Effective address and transfer attributes.
  logic [XLEN  -1:0] adr;
  logic [XLEN  -1:0] d;
  logic [       2:0] size;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Instruction
  assign func7  = id_instr[31:25];
  assign func3  = id_instr[14:12];
  assign opcode = id_instr[6:2];

  assign xlen32 = (st_xlen == RV32I);

  // One hart owns this port. Requests are serialized through the complete
  // read/modify/write sequence, including both acquire and release variants.
  logic [          4:0] atomic_op;
  logic [     XLEN-1:0] atomic_operand;
  logic [     XLEN-1:0] atomic_result;
  logic [     XLEN-1:0] reservation_address;
  logic [          2:0] reservation_size;
  logic                 reservation_valid;
  // The reservation must match both the byte address and the access size.
  wire  [          4:0] operation = id_instr[31:27];
  wire                  misaligned = |opa[1:0] || (func3 == DWORD && opa[2]);
  wire                  sc_valid = reservation_valid && reservation_address == opa && reservation_size == func3;
  wire  [     XLEN-1:0] aligned_word = dmem_q >> (XLEN == 64 && dmem_adr[2] ? 32 : 0);
  wire  [     XLEN-1:0] original = dmem_size == WORD ? {{XLEN - 32{aligned_word[31]}}, aligned_word[31:0]} : dmem_q;
  // The atomic operation produces a write value without changing the returned operand.
  logic [     XLEN-1:0] modified;
  // Serial transfers retain their payload and remaining beat count across stalls.
  logic [          3:0] beats_left;
  logic [         31:0] paired_word;
  logic                 paired_transfer;
  // Use the effective address for store alignment and the captured address for load extraction.
  wire  [     XLEN-1:0] fp_offset = opcode == OPC_STORE_FP ? imm_s : {{XLEN - 12{id_instr[31]}}, id_instr[31:20]};
  wire  [     XLEN-1:0] fp_address = opa + fp_offset;
  wire  [LANE_BITS-1:0] fp_lane = fp_address[LANE_BITS-1:0];
  wire  [LANE_BITS-1:0] load_lane = dmem_adr[LANE_BITS-1:0];
  // The memory controller assembles misaligned accesses in the low lanes.
  wire  [     XLEN-1:0] fp_read;
  assign fp_read = ((dmem_size == HWORD && dmem_adr[0]) || (dmem_size == WORD && |dmem_adr[1:0])) ? dmem_q :
    dmem_q >> (8 * load_lane);
  // Use the captured direction for split transfers and the atomic opcode for reservations.
  wire transfer_read = state == STATE_TRANSFER ? !dmem_we : atomic_op == LR_OP;
  assign lsu_r = atomic_result;

  // Sign extension of both word operands preserves their unsigned ordering
  // too. Only the addressed 32 bits of the computed result are written.
  always @(*) begin : p_atomic_function
    case (atomic_op)
      5'b00000: begin
        modified = original + atomic_operand;
      end
      5'b00001: begin
        modified = atomic_operand;
      end
      5'b00100: begin
        modified = original ^ atomic_operand;
      end
      5'b01000: begin
        modified = original | atomic_operand;
      end
      5'b01100: begin
        modified = original & atomic_operand;
      end
      5'b10000: begin
        modified = $signed(original) < $signed(atomic_operand) ? original : atomic_operand;
      end
      5'b10100: begin
        modified = $signed(original) > $signed(atomic_operand) ? original : atomic_operand;
      end
      5'b11000: begin
        modified = original < atomic_operand ? original : atomic_operand;
      end
      5'b11100: begin
        modified = original > atomic_operand ? original : atomic_operand;
      end
      default: begin
        modified = original;
      end
    endcase
  end

  // Decode Immediates
  assign imm_s = {{XLEN - 11{id_instr[31]}}, id_instr[30:25], id_instr[11:8], id_instr[7]};

  // The execution stage remains occupied until all required memory responses
  // have arrived. A failed SC neither sends a write nor keeps a reservation.
  always @(posedge clk or negedge rstn) begin : p_memory_handshake
    if (!rstn) begin
      state             <= STATE_IDLE;
      lsu_stall         <= 1'b0;
      lsu_bubble        <= 1'b1;
      lsu_exception     <= '0;
      dmem_req          <= 1'b0;
      dmem_we           <= 1'b0;
      reservation_valid <= 1'b0;
      atomic_result     <= '0;
      fp_load_data      <= '0;
      paired_transfer   <= 1'b0;
      paired_word       <= '0;
      beats_left        <= '0;
    end else begin
      dmem_req <= 1'b0;
      if (|wb_exception) begin
        reservation_valid <= 1'b0;
      end
      case (state)
        STATE_IDLE: begin
          if (!ex_stall) begin
            lsu_exception <= '0;
            lsu_bubble    <= 1'b1;
            atomic_result <= '0;
            if (!id_bubble && !(|id_exception || |ex_exception || |mem_exception || |wb_exception)) begin
              case (opcode)
                OPC_LOAD, OPC_STORE: begin
                  dmem_req  <= 1'b1;
                  dmem_we   <= opcode == OPC_STORE;
                  dmem_adr  <= adr;
                  dmem_size <= size;
                  // The data controller splits unaligned main-memory stores.
                  // Preserve all source bytes even when they cross a bus word.
                  if ((size == HWORD && adr[0]) || (size == WORD && |adr[1:0]) || (size == DWORD && |adr[2:0])) begin
                    dmem_d <= opb;
                  end else begin
                    dmem_d <= d;
                  end
                  lsu_bubble <= 1'b0;
                  if (opcode == OPC_STORE) begin
                    reservation_valid <= 1'b0;
                  end
                end
                OPC_LOAD_FP, OPC_STORE_FP: begin
                  // RV32 uses two consecutive words for one aligned doubleword.
                  dmem_adr        <= fp_address;
                  dmem_we         <= opcode == OPC_STORE_FP;
                  dmem_size       <= (XLEN == 32 && func3 == DWORD) ? WORD : func3;
                  paired_transfer <= XLEN == 32 && func3 == DWORD;
                  paired_word     <= fp_store_data[63:32];
                  beats_left      <= (XLEN == 32 && func3 == DWORD) ? 4'd1 : 4'd0;
                  if (func3 == HWORD && !fp_address[0]) begin
                    dmem_d <= {{XLEN - 16{1'b0}}, fp_store_data[15:0]} << (8 * fp_lane);
                  end else if (func3 == WORD && !(|fp_address[1:0])) begin
                    dmem_d <= {{XLEN - 32{1'b0}}, fp_store_data[31:0]} << (8 * fp_lane);
                  end else begin
                    dmem_d <= fp_store_data[XLEN-1:0];
                  end
                  if (opcode == OPC_STORE_FP) begin
                    reservation_valid <= 1'b0;
                  end
                  if (XLEN == 32 && func3 == DWORD && |fp_address[2:0]) begin
                    lsu_exception[opcode==OPC_LOAD_FP?CAUSE_MISALIGNED_LOAD : CAUSE_MISALIGNED_STORE] <= 1'b1;
                  end else if (func3 == HWORD || func3 == WORD || func3 == DWORD) begin
                    state     <= STATE_TRANSFER;
                    dmem_req  <= 1'b1;
                    lsu_stall <= 1'b1;
                  end
                end
                OPC_MISC_MEM: begin
                  // CBO.ZERO serializes an aligned 64-byte block on the normal store path.
                  if (id_instr[31:20] == 12'h004 && id_instr[14:0] == 15'h200f) begin
                    state             <= STATE_TRANSFER;
                    beats_left        <= BLOCK_LAST;
                    paired_transfer   <= 1'b0;
                    reservation_valid <= 1'b0;
                    dmem_adr          <= {opa[XLEN-1:6], 6'b0};
                    dmem_d            <= '0;
                    dmem_size         <= XLEN == 64 ? DWORD : WORD;
                    dmem_we           <= 1'b1;
                    dmem_req          <= 1'b1;
                    lsu_stall         <= 1'b1;
                  end
                end
                OPC_AMO: begin
                  atomic_op         <= operation;
                  atomic_operand    <= func3 == WORD ? {{XLEN - 32{opb[31]}}, opb[31:0]} : opb;
                  reservation_valid <= 1'b0;
                  dmem_adr          <= opa;
                  dmem_size         <= func3;
                  dmem_we           <= operation == SC_OP;
                  dmem_d            <= func3 == WORD ? opb[31:0] << (XLEN == 64 && opa[2] ? 32 : 0) : opb;
                  if (misaligned) begin
                    lsu_exception[operation==LR_OP?CAUSE_MISALIGNED_LOAD : CAUSE_MISALIGNED_STORE] <= 1'b1;
                  end else if (operation == SC_OP && !sc_valid) begin
                    atomic_result <= 1;
                    lsu_bubble    <= 1'b0;
                  end else begin
                    state     <= operation == SC_OP ? STATE_WRITE_ATOMIC : STATE_READ_ATOMIC;
                    dmem_req  <= 1'b1;
                    lsu_stall <= 1'b1;
                  end
                end
                default: begin
                  // No memory side effects for arithmetic instructions.
                end
              endcase
            end
          end
        end
        STATE_READ_ATOMIC, STATE_WRITE_ATOMIC, STATE_TRANSFER: begin
          if (dmem_page_fault || dmem_misaligned || dmem_err) begin
            if (dmem_page_fault) begin
              lsu_exception[transfer_read?CAUSE_LOAD_PAGE_FAULT : CAUSE_STORE_PAGE_FAULT] <= 1'b1;
            end else if (dmem_misaligned) begin
              lsu_exception[transfer_read?CAUSE_MISALIGNED_LOAD : CAUSE_MISALIGNED_STORE] <= 1'b1;
            end else begin
              lsu_exception[transfer_read?CAUSE_LOAD_ACCESS_FAULT : CAUSE_STORE_ACCESS_FAULT] <= 1'b1;
            end
            state     <= STATE_IDLE;
            lsu_stall <= 1'b0;
          end else if (dmem_ack && state == STATE_TRANSFER) begin
            if (beats_left != 0) begin
              // Preserve the first read privately until both words have succeeded.
              if (!dmem_we) begin
                paired_word <= dmem_q[31:0];
              end
              dmem_adr   <= dmem_adr + XLEN / 8;
              dmem_d     <= paired_transfer ? {{XLEN - 32{1'b0}}, paired_word} : '0;
              beats_left <= beats_left - 1'b1;
              dmem_req   <= 1'b1;
            end else begin
              if (!dmem_we) begin
                // Loads transfer raw bits and NaN-box narrow formats.
                if (paired_transfer) begin
                  fp_load_data <= {dmem_q[31:0], paired_word};
                end else if (dmem_size == HWORD) begin
                  fp_load_data <= {48'hffff_ffff_ffff, fp_read[15:0]};
                end else if (dmem_size == WORD) begin
                  fp_load_data <= {32'hffff_ffff, fp_read[31:0]};
                end else begin
                  fp_load_data <= {{64 - XLEN{1'b0}}, dmem_q};
                end
              end
              state      <= STATE_IDLE;
              lsu_stall  <= 1'b0;
              lsu_bubble <= 1'b0;
            end
          end else if (dmem_ack) begin
            if (state == STATE_READ_ATOMIC) begin
              atomic_result <= original;
            end
            if (state == STATE_READ_ATOMIC && atomic_op != LR_OP) begin
              state    <= STATE_WRITE_ATOMIC;
              dmem_req <= 1'b1;
              dmem_we  <= 1'b1;
              dmem_d   <= dmem_size == WORD ? modified[31:0] << (XLEN == 64 && dmem_adr[2] ? 32 : 0) : modified;
            end else begin
              if (atomic_op == LR_OP) begin
                reservation_address <= dmem_adr;
                reservation_size    <= dmem_size;
                reservation_valid   <= 1'b1;
              end
              state      <= STATE_IDLE;
              lsu_stall  <= 1'b0;
              lsu_bubble <= 1'b0;
            end
          end
        end
        default: begin
          state      <= STATE_IDLE;
          lsu_stall  <= 1'b0;
          lsu_bubble <= 1'b1;
        end
      endcase
    end
  end

  // memory address
  always @(*) begin : p_address
    casex ({
      xlen32, func7, func3, opcode
    })
      {
        1'b?, LB
      } : begin
        adr = opa + opb;
      end
      {
        1'b?, LH
      } : begin
        adr = opa + opb;
      end
      {
        1'b?, LW
      } : begin
        adr = opa + opb;
      end
      {
        1'b0, LD
      } : begin
        adr = opa + opb;
      end  // RV64
      {
        1'b?, LBU
      } : begin
        adr = opa + opb;
      end
      {
        1'b?, LHU
      } : begin
        adr = opa + opb;
      end
      {
        1'b0, LWU
      } : begin
        adr = opa + opb;
      end  // RV64
      {
        1'b?, SB
      } : begin
        adr = opa + imm_s;
      end
      {
        1'b?, SH
      } : begin
        adr = opa + imm_s;
      end
      {
        1'b?, SW
      } : begin
        adr = opa + imm_s;
      end
      {
        1'b0, SD
      } : begin
        adr = opa + imm_s;
      end  // RV64
      default: begin
        adr = opa + opb;
      end  // 'hx;
    endcase
  end

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  generate
    // memory byte enable
    if (XLEN == 64) begin : gen_rv64_store
      // RV64
      // Decode the memory access width.
      always @(*) begin : p_transfer_size
        casex ({
          func7, func3, opcode
        })  // func7 is don't care
          LB: begin
            size = BYTE;
          end
          LH: begin
            size = HWORD;
          end
          LW: begin
            size = WORD;
          end
          LD: begin
            size = DWORD;
          end
          LBU: begin
            size = BYTE;
          end
          LHU: begin
            size = HWORD;
          end
          LWU: begin
            size = WORD;
          end
          SB: begin
            size = BYTE;
          end
          SH: begin
            size = HWORD;
          end
          SW: begin
            size = WORD;
          end
          SD: begin
            size = DWORD;
          end
          default: begin
            size = UNDEF_SIZE;
          end
        endcase
      end

      // memory write data
      always @(*) begin : p_store_data
        casex ({
          func7, func3, opcode
        })  // func7 is don't care
          SB: begin
            d = opb[7:0] << (8 * adr[2:0]);
          end
          SH: begin
            d = opb[15:0] << (8 * adr[2:0]);
          end
          SW: begin
            d = opb[31:0] << (8 * adr[2:0]);
          end
          SD: begin
            d = opb;
          end
          default: begin
            d = 'hx;
          end
        endcase
      end
    end else begin : gen_narrow_store  // Select byte lanes for the narrower data path.
      // RV32
      // Decode the memory access width.
      always @(*) begin : p_transfer_size
        casex ({
          func7, func3, opcode
        })  // func7 is don't care
          LB: begin
            size = BYTE;
          end
          LH: begin
            size = HWORD;
          end
          LW: begin
            size = WORD;
          end
          LBU: begin
            size = BYTE;
          end
          LHU: begin
            size = HWORD;
          end
          SB: begin
            size = BYTE;
          end
          SH: begin
            size = HWORD;
          end
          SW: begin
            size = WORD;
          end
          default: begin
            size = UNDEF_SIZE;
          end
        endcase
      end

      // memory write data
      always @(*) begin : p_store_data
        casex ({
          func7, func3, opcode
        })  // func7 is don't care
          SB: begin
            d = opb[7:0] << (8 * adr[1:0]);
          end
          SH: begin
            d = opb[15:0] << (8 * adr[1:0]);
          end
          SW: begin
            d = opb;
          end
          default: begin
            d = 'hx;
          end
        endcase
      end
    end
  endgenerate

endmodule
