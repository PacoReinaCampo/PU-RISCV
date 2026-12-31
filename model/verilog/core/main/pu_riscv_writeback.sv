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
//              Writeback                                                     //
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

// Select execution or load data for register writeback and propagate exceptions.
module pu_riscv_writeback #(
  // Processor word size and associated interface widths.
  parameter XLEN = 64,
  parameter ILEN = 64,

  // Exception vector width.
  parameter EXCEPTION_SIZE = 16,

  // Initial program counter and trap vector addresses.
  parameter [XLEN-1:0] PC_INIT = 'h8000_0000
) (
  // Reset and clock inputs.
  input wire rst_ni,  // Reset
  input wire clk_i,   // Rising-edge clock

  output reg wb_stall_o,  // Stall on memory-wait

  input  wire [XLEN          -1:0] mem_pc_i,
  output reg  [XLEN          -1:0] wb_pc_o,

  // Instruction arriving from memory.
  input  wire [ILEN          -1:0] mem_instr_i,
  input  wire                      mem_bubble_i,
  output reg  [ILEN          -1:0] wb_instr_o,
  output reg                       wb_bubble_o,

  // Memory stage exception status.
  input  wire [EXCEPTION_SIZE-1:0] mem_exception_i,
  output reg  [EXCEPTION_SIZE-1:0] wb_exception_o,
  output reg  [XLEN          -1:0] wb_badaddr_o,

  // Result arriving from memory.
  input wire [XLEN          -1:0] mem_r_i,
  input wire [XLEN          -1:0] mem_memadr_i,

  // From Memory System
  input wire                      dmem_ack_i,
  input wire                      dmem_err_i,
  input wire [XLEN          -1:0] dmem_q_i,
  input wire                      dmem_misaligned_i,
  input wire                      dmem_page_fault_i,

  // To Register File
  output reg [               4:0] wb_dst_o,
  output reg [XLEN          -1:0] wb_r_o,
  output reg                      wb_we_o
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Encoded operation and function fields.
  logic [6:2] opcode;
  logic [2:0] func3;
  logic [6:0] func7;
  logic [4:0] dst;

  // Exception selection and writeback metadata.
  logic [EXCEPTION_SIZE-1:0] exception;

  // Load data after lane selection.
  logic [XLEN          -1:0] m_data;
  logic [               7:0] m_qb;
  logic [              15:0] m_qh;
  logic [              31:0] m_qw;

  // Wide load data before writeback.
  logic [XLEN          -1:0] m_qd;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Program Counter
  always @(posedge clk_i, negedge rst_ni) begin : p_wb_pc_o
    if (!rst_ni) begin
      wb_pc_o <= PC_INIT;
    end else if (!wb_stall_o) begin
      wb_pc_o <= mem_pc_i;
    end
  end

  // Forward retiring instruction metadata.
  always @(posedge clk_i, negedge rst_ni) begin : p_wb_instr_o
    if (!rst_ni) begin
      wb_instr_o <= INSTR_NOP;
    end else if (!wb_stall_o) begin
      wb_instr_o <= mem_instr_i;
    end
  end

  assign func7  = mem_instr_i[31:25];
  assign func3  = mem_instr_i[14:12];
  assign opcode = mem_instr_i[6:2];
  assign dst    = mem_instr_i[11:7];

  // Select exceptions for the current instruction.
  always @(*) begin : p_exception
    exception = mem_exception_i;

    if (opcode == OPC_LOAD && ~mem_bubble_i) begin
      exception[CAUSE_MISALIGNED_LOAD] = dmem_misaligned_i;
    end

    if (opcode == OPC_STORE && ~mem_bubble_i) begin
      exception[CAUSE_MISALIGNED_STORE] = dmem_misaligned_i;
    end

    if (opcode == OPC_LOAD & ~mem_bubble_i) begin
      exception[CAUSE_LOAD_ACCESS_FAULT] = dmem_err_i;
    end

    if (opcode == OPC_STORE & ~mem_bubble_i) begin
      exception[CAUSE_STORE_ACCESS_FAULT] = dmem_err_i;
    end

    if (opcode == OPC_LOAD && ~mem_bubble_i) begin
      exception[CAUSE_LOAD_PAGE_FAULT] = dmem_page_fault_i;
    end

    if (opcode == OPC_STORE && ~mem_bubble_i) begin
      exception[CAUSE_STORE_PAGE_FAULT] = dmem_page_fault_i;
    end
  end

  // Propagate the exceptions associated with writeback.
  always @(posedge clk_i, negedge rst_ni) begin : p_wb_exception_o
    if (!rst_ni) begin
      wb_exception_o <= 'h0;
    end else if (!wb_stall_o) begin
      wb_exception_o <= exception;
    end
  end

  // Preserve the fault address for trap handling.
  always @(posedge clk_i, negedge rst_ni) begin : p_wb_badaddr_o
    if (!rst_ni) begin
      wb_badaddr_o <= 'h0;
    end else if (exception[CAUSE_MISALIGNED_LOAD] || exception[CAUSE_MISALIGNED_STORE] ||
                 exception[CAUSE_LOAD_ACCESS_FAULT] || exception[CAUSE_STORE_ACCESS_FAULT] ||
                 exception[CAUSE_LOAD_PAGE_FAULT] || exception[CAUSE_STORE_PAGE_FAULT]) begin
      wb_badaddr_o <= mem_memadr_i;
    end else if ((exception[CAUSE_INSTRUCTION_PAGE_FAULT] || exception[CAUSE_INSTRUCTION_ACCESS_FAULT]) &&
                 mem_instr_i[31:0] == 32'h0020_0013) begin
      // IF marks the second parcel with ADDI x0,x0,2 on split fetch faults.
      wb_badaddr_o <= mem_pc_i + 2;
    end else begin
      wb_badaddr_o <= mem_pc_i;
    end
  end

  // From Memory
  always @(*) begin : p_wb_stall_o
    casex ({
      mem_bubble_i, |mem_exception_i, opcode
    })
      {
        2'b00, OPC_LOAD
      } : begin
        wb_stall_o = ~(dmem_ack_i | dmem_err_i | dmem_misaligned_i | dmem_page_fault_i);
      end
      {
        2'b00, OPC_STORE
      } : begin
        wb_stall_o = ~(dmem_ack_i | dmem_err_i | dmem_misaligned_i | dmem_page_fault_i);
      end
      default: begin
        wb_stall_o = 1'b0;
      end
    endcase
  end

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  // The byte sequencer returns unaligned values in the low lanes.
  generate
    // Handle doubleword and narrower loads.
    if (XLEN == 64) begin : gen_rv64_load
      assign m_qb = dmem_q_i >> (8 * mem_memadr_i[2:0]);
      assign m_qh = mem_memadr_i[0] ? dmem_q_i : dmem_q_i >> (8 * mem_memadr_i[2:0]);
      assign m_qw = |mem_memadr_i[1:0] ? dmem_q_i : dmem_q_i >> (8 * mem_memadr_i[2:0]);
      assign m_qd = dmem_q_i;

      // Select and extend the requested load data.
      always @(*) begin : p_m_data
        casex ({
          func7, func3, opcode
        })
          LB: begin
            m_data = {{XLEN - 8{m_qb[7]}}, m_qb};
          end
          LH: begin
            m_data = {{XLEN - 16{m_qh[15]}}, m_qh};
          end
          LW: begin
            m_data = {{XLEN - 32{m_qw[31]}}, m_qw};
          end
          LD: begin
            m_data = {m_qd};
          end
          LBU: begin
            m_data = {{XLEN - 8{1'b0}}, m_qb};
          end
          LHU: begin
            m_data = {{XLEN - 16{1'b0}}, m_qh};
          end
          LWU: begin
            m_data = {{XLEN - 32{1'b0}}, m_qw};
          end
          default: begin
            m_data = 'hx;
          end
        endcase
      end
    end else begin : gen_narrow_load  // Handle loads up to the native word width.
      assign m_qb = dmem_q_i >> (8 * mem_memadr_i[1:0]);
      assign m_qh = mem_memadr_i[0] ? dmem_q_i : dmem_q_i >> (8 * mem_memadr_i[1:0]);
      assign m_qw = dmem_q_i;

      // Select and extend the requested load data.
      always @(*) begin : p_m_data
        casex ({
          func7, func3, opcode
        })
          LB: begin
            m_data = {{XLEN - 8{m_qb[7]}}, m_qb};
          end
          LH: begin
            m_data = {{XLEN - 16{m_qh[15]}}, m_qh};
          end
          LW: begin
            m_data = {m_qw};
          end
          LBU: begin
            m_data = {{XLEN - 8{1'b0}}, m_qb};
          end
          LHU: begin
            m_data = {{XLEN - 16{1'b0}}, m_qh};
          end
          default: begin
            m_data = 'hx;
          end
        endcase
      end
    end
  endgenerate

  // Register File Write Back

  // Destination register
  always @(posedge clk_i) begin : p_wb_dst_o
    if (!wb_stall_o) begin
      wb_dst_o <= dst;
    end
  end

  // Result
  // Select register writeback data.
  always @(posedge clk_i) begin : p_wb_r_o
    if (!wb_stall_o) begin
      casex (opcode)
        OPC_LOAD: begin
          wb_r_o <= m_data;
        end
        default: begin
          wb_r_o <= mem_r_i;
        end
      endcase
    end
  end

  // Register File Write
  always @(posedge clk_i, negedge rst_ni) begin : p_wb_we_o
    if (!rst_ni) begin
      wb_we_o <= 'b0;
    end else if (|exception) begin
      wb_we_o <= 'b0;
    end else begin
      casex (opcode)
        OPC_MISC_MEM: begin
          wb_we_o <= 'b0;
        end
        OPC_LOAD: begin
          wb_we_o <= ~mem_bubble_i & |dst & ~wb_stall_o;
        end
        OPC_STORE: begin
          wb_we_o <= 'b0;
        end
        OPC_OP_FP: begin
          wb_we_o <= !mem_bubble_i && |dst &&
            (mem_instr_i[31:27] == 20 || mem_instr_i[31:27] == 24 || mem_instr_i[31:27] == 28);
        end
        OPC_LOAD_FP, OPC_MADD, OPC_MSUB, OPC_NMSUB, OPC_NMADD, OPC_STORE_FP: begin
          wb_we_o <= 'b0;
        end
        OPC_BRANCH: begin
          wb_we_o <= 'b0;
        end
        // OPC_SYSTEM: wb_we_o <= 'b0;
        default: begin
          wb_we_o <= ~mem_bubble_i & |dst;
        end
      endcase
    end
  end

  // Write Back Bubble
  always @(posedge clk_i, negedge rst_ni) begin : p_wb_bubble_o
    if (!rst_ni) begin
      wb_bubble_o <= 1'b1;
    end else if (!wb_stall_o) begin
      wb_bubble_o <= mem_bubble_i;
    end
  end
endmodule
