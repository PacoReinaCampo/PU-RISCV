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
//              Debug unit                                                    //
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

// Decode debug accesses and track breakpoint conditions.
module pu_riscv_du #(
  // Processor word size and associated interface widths.
  parameter XLEN = 64,
  parameter PLEN = 64,
  parameter ILEN = 64,

  // Exception vector width.
  parameter EXCEPTION_SIZE = 16,

  // Width of debug register addresses.
  parameter DU_ADDR_SIZE    = 12,
  parameter MAX_BREAKPOINTS = 8,

  // Available debug comparators.
  parameter BREAKPOINTS = 3
) (
  // Reset and clock inputs.
  input rstn,
  input clk,

  // Debug Port interface
  input                           dbg_stall,
  input                           dbg_strb,
  input                           dbg_we,
  input      [PLEN          -1:0] dbg_addr,
  input      [XLEN          -1:0] dbg_dati,
  output reg [XLEN          -1:0] dbg_dato,
  output                          dbg_ack,
  output reg                      dbg_bp,

  // CPU signals
  output                          du_stall,
  output reg                      du_stall_dly,
  output                          du_flush,
  output reg                      du_we_rf,
  output reg                      du_we_frf,
  output reg                      du_we_csr,
  output reg                      du_we_pc,
  output reg [DU_ADDR_SIZE  -1:0] du_addr,
  output reg [XLEN          -1:0] du_dato,
  output     [              31:0] du_ie,
  input      [XLEN          -1:0] du_dati_rf,
  input      [XLEN          -1:0] du_dati_frf,
  input      [XLEN          -1:0] st_csr_rval,
  input      [XLEN          -1:0] if_pc,
  input      [XLEN          -1:0] id_pc,
  input      [XLEN          -1:0] ex_pc,
  input      [XLEN          -1:0] bu_nxt_pc,
  input                           bu_flush,
  input                           st_flush,

  // Fetched instruction and decode metadata.
  input [ILEN          -1:0] if_instr,
  input [ILEN          -1:0] mem_instr,
  input                      if_bubble,
  input                      mem_bubble,
  input [EXCEPTION_SIZE-1:0] mem_exception,
  input [XLEN          -1:0] mem_memadr,
  input                      dmem_ack,
  input                      ex_stall,

  // From state
  input [31:0] du_exceptions
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Align the debug request with its response.
  logic                       dbg_strb_dly;
  logic [PLEN-1:DU_ADDR_SIZE] du_bank_addr;
  logic                       du_sel_internal;
  logic                       du_sel_gprs;
  logic                       du_sel_csrs;
  logic                       du_access;
  logic                       du_we;
  logic [                2:0] du_ack;

  // Select debug register writes.
  logic            du_we_internal;
  logic [XLEN-1:0] du_internal_regs;

  // Debug event enables and hit indicators.
  logic            dbg_branch_break_ena;
  logic            dbg_instr_break_ena;
  logic [    31:0] dbg_ie;
  logic [XLEN-1:0] dbg_cause;

  // Breakpoint match status.
  logic [MAX_BREAKPOINTS-1:0]           dbg_bp_hit;
  logic                                 dbg_branch_break_hit;
  logic                                 dbg_instr_break_hit;
  logic [MAX_BREAKPOINTS-1:0][     2:0] dbg_cc;
  logic [MAX_BREAKPOINTS-1:0]           dbg_enabled;
  logic [MAX_BREAKPOINTS-1:0]           dbg_implemented;
  logic [MAX_BREAKPOINTS-1:0][XLEN-1:0] dbg_data;

  // Instruction breakpoint matching.
  logic                       bp_instr_hit;
  logic                       bp_branch_hit;
  logic [MAX_BREAKPOINTS-1:0] bp_hit;

  // Memory access direction and status.
  logic mem_read;
  logic mem_write;

  // Local index for the current search.
  genvar n;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Debugger Interface

  // Decode incoming address
  assign du_bank_addr    = dbg_addr[PLEN-1:DU_ADDR_SIZE];
  assign du_sel_internal = du_bank_addr == DBG_INTERNAL;
  assign du_sel_gprs     = du_bank_addr == DBG_GPRS;
  assign du_sel_csrs     = du_bank_addr == DBG_CSRS;

  // generate 1 cycle pulse strobe
  always @(posedge clk) begin : p_dbg_strb_dly
    dbg_strb_dly <= dbg_strb;
  end

  // generate (write) access signals
  assign du_access = (dbg_strb & dbg_stall) | (dbg_strb & du_sel_internal);
  assign du_we     = du_access & ~dbg_strb_dly & dbg_we;

  // generate ACK
  always @(posedge clk, negedge rstn) begin : p_du_ack
    if (!rstn) begin
      du_ack <= 'h0;
    end else if (!ex_stall) begin
      du_ack <= {3{du_access & ~dbg_ack}} & {1'b1, du_ack[2:1]};
    end
  end

  assign dbg_ack = du_ack[0];

  // actual BreakPoint signal
  always @(posedge clk, negedge rstn) begin : p_dbg_bp
    if (!rstn) begin
      dbg_bp <= 'b0;
    end else begin
      dbg_bp <= ~ex_stall & ~du_stall & ~du_flush & ~bu_flush & ~st_flush &
        (|du_exceptions | |{dbg_bp_hit, dbg_branch_break_hit, dbg_instr_break_hit});
    end
  end

  // CPU Interface

  // assign CPU signals
  assign du_stall = dbg_stall;

  // Align debug stall requests with pipeline control.
  always @(posedge clk, negedge rstn) begin : p_du_stall_dly
    if (!rstn) begin
      du_stall_dly <= 1'b0;
    end else begin
      du_stall_dly <= du_stall;
    end
  end

  assign du_flush = du_stall_dly & ~dbg_stall & |du_exceptions;

  // Decode debug register access requests.
  always @(posedge clk) begin : p_du_addr
    du_addr <= dbg_addr[DU_ADDR_SIZE-1:0];
    du_dato <= dbg_dati;

    du_we_rf       <= du_we & du_sel_gprs & (dbg_addr[11:5] == DBG_GPR[11:5]);
    du_we_frf      <= du_we & du_sel_gprs & (dbg_addr[11:5] == DBG_FPR[11:5]);
    du_we_internal <= du_we & du_sel_internal;
    du_we_csr      <= du_we & du_sel_csrs;
    du_we_pc       <= du_we & du_sel_gprs & (dbg_addr[DU_ADDR_SIZE-1:0] == DBG_NPC);
  end

  // Return signals
  always @(*) begin : p_du_internal_regs
    case (du_addr)
      DBG_CTRL: begin
        du_internal_regs = {{XLEN - 2{1'b0}}, dbg_branch_break_ena, dbg_instr_break_ena};
      end
      DBG_HIT: begin
        du_internal_regs = {{XLEN - 16{1'b0}}, dbg_bp_hit, 6'h0, dbg_branch_break_hit, dbg_instr_break_hit};
      end
      DBG_IE: begin
        du_internal_regs = {{XLEN - 32{1'b0}}, dbg_ie};
      end
      DBG_CAUSE: begin
        du_internal_regs = {{XLEN - 32{1'b0}}, dbg_cause};
      end

      DBG_BPCTRL0: begin
        du_internal_regs = {{XLEN - 7{1'b0}}, dbg_cc[0], 2'h0, dbg_enabled[0], dbg_implemented[0]};
      end
      DBG_BPDATA0: begin
        du_internal_regs = dbg_data[0];
      end

      DBG_BPCTRL1: begin
        du_internal_regs = {{XLEN - 7{1'b0}}, dbg_cc[1], 2'h0, dbg_enabled[1], dbg_implemented[1]};
      end
      DBG_BPDATA1: begin
        du_internal_regs = dbg_data[1];
      end

      DBG_BPCTRL2: begin
        du_internal_regs = {{XLEN - 7{1'b0}}, dbg_cc[2], 2'h0, dbg_enabled[2], dbg_implemented[2]};
      end
      DBG_BPDATA2: begin
        du_internal_regs = dbg_data[2];
      end

      DBG_BPCTRL3: begin
        du_internal_regs = {{XLEN - 7{1'b0}}, dbg_cc[3], 2'h0, dbg_enabled[3], dbg_implemented[3]};
      end
      DBG_BPDATA3: begin
        du_internal_regs = dbg_data[3];
      end

      DBG_BPCTRL4: begin
        du_internal_regs = {{XLEN - 7{1'b0}}, dbg_cc[4], 2'h0, dbg_enabled[4], dbg_implemented[4]};
      end
      DBG_BPDATA4: begin
        du_internal_regs = dbg_data[4];
      end

      DBG_BPCTRL5: begin
        du_internal_regs = {{XLEN - 7{1'b0}}, dbg_cc[5], 2'h0, dbg_enabled[5], dbg_implemented[5]};
      end
      DBG_BPDATA5: begin
        du_internal_regs = dbg_data[5];
      end

      DBG_BPCTRL6: begin
        du_internal_regs = {{XLEN - 7{1'b0}}, dbg_cc[6], 2'h0, dbg_enabled[6], dbg_implemented[6]};
      end
      DBG_BPDATA6: begin
        du_internal_regs = dbg_data[6];
      end

      DBG_BPCTRL7: begin
        du_internal_regs = {{XLEN - 7{1'b0}}, dbg_cc[7], 2'h0, dbg_enabled[7], dbg_implemented[7]};
      end
      DBG_BPDATA7: begin
        du_internal_regs = dbg_data[7];
      end

      default: begin
        du_internal_regs = 'h0;
      end
    endcase
  end

  // Select read data for the debug port.
  always @(posedge clk) begin : p_dbg_dato
    // The low five bits select a register within the bank, including f0.
    if (du_sel_internal) begin
      dbg_dato <= du_internal_regs;
    end else if (du_sel_csrs) begin
      dbg_dato <= st_csr_rval;
    end else if (du_sel_gprs && dbg_addr[11:5] == DBG_GPR[11:5]) begin
      dbg_dato <= du_dati_rf;
    end else if (du_sel_gprs && dbg_addr[11:5] == DBG_FPR[11:5]) begin
      dbg_dato <= du_dati_frf;
    end else if (du_sel_gprs && dbg_addr[11:0] == DBG_NPC) begin
      dbg_dato <= bu_flush ? bu_nxt_pc : id_pc;
    end else if (du_sel_gprs && dbg_addr[11:0] == DBG_PPC) begin
      dbg_dato <= ex_pc;
    end else begin
      dbg_dato <= '0;
    end
  end

  // Registers

  // DBG CTRL
  always @(posedge clk, negedge rstn) begin : p_dbg_instr_break_ena
    if (!rstn) begin
      dbg_instr_break_ena  <= 1'b0;
      dbg_branch_break_ena <= 1'b0;
    end else if (du_we_internal && du_addr == DBG_CTRL) begin
      dbg_instr_break_ena  <= du_dato[0];
      dbg_branch_break_ena <= du_dato[1];
    end
  end

  // DBG HIT
  always @(posedge clk, negedge rstn) begin : p_dbg_instr_break_hit
    if (!rstn) begin
      dbg_instr_break_hit  <= 1'b0;
      dbg_branch_break_hit <= 1'b0;
    end else if (du_we_internal && du_addr == DBG_HIT) begin
      // An acknowledgement of a previous step cannot erase a new retirement.
      dbg_instr_break_hit  <= du_dato[0] | bp_instr_hit;
      dbg_branch_break_hit <= du_dato[1] | bp_branch_hit;
    end else begin
      if (bp_instr_hit) begin
        dbg_instr_break_hit <= 1'b1;
      end
      if (bp_branch_hit) begin
        dbg_branch_break_hit <= 1'b1;
      end
    end
  end

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  generate
    // Track hits for each available breakpoint slot.
    for (n = 0; n < MAX_BREAKPOINTS; n = n + 1) begin : gen_bp_hits
      // Record hits for an implemented breakpoint slot.
      if (n < BREAKPOINTS) begin : gen_implemented_hit
        // Latch hits for this implemented breakpoint.
        always @(posedge clk, negedge rstn) begin : p_dbg_bp_hit
          if (!rstn) begin
            dbg_bp_hit[n] <= 1'b0;
          end else if (du_we_internal && du_addr == DBG_HIT) begin
            dbg_bp_hit[n] <= du_dato[n+4];
          end else if (bp_hit[n]) begin
            dbg_bp_hit[n] <= 1'b1;
          end
        end
      end else begin : gen_unused_hit  // Keep the unused breakpoint hit inactive.
        // n >= BREAKPOINTS
        assign dbg_bp_hit[n] = 1'b0;
      end
    end
  endgenerate

  // DBG IE
  always @(posedge clk, negedge rstn) begin : p_dbg_ie
    if (!rstn) begin
      dbg_ie <= 'h0;
    end else if (du_we_internal && du_addr == DBG_IE) begin
      dbg_ie <= du_dato[31:0];
    end
  end

  // send to Thread-State
  assign du_ie = dbg_ie;

  // DBG CAUSE
  always @(posedge clk, negedge rstn) begin : p_dbg_cause
    if (!rstn) begin
      dbg_cause <= 'h0;
    end else if (du_we_internal && du_addr == DBG_CAUSE) begin
      dbg_cause <= du_dato;
    end else if (|du_exceptions[15:0]) begin  // traps
      casex (du_exceptions[15:0])
        16'h???1: begin
          dbg_cause <= 0;
        end
        16'h???2: begin
          dbg_cause <= 1;
        end
        16'h???4: begin
          dbg_cause <= 2;
        end
        16'h???8: begin
          dbg_cause <= 3;
        end
        16'h??10: begin
          dbg_cause <= 4;
        end
        16'h??20: begin
          dbg_cause <= 5;
        end
        16'h??40: begin
          dbg_cause <= 6;
        end
        16'h??80: begin
          dbg_cause <= 7;
        end
        16'h?100: begin
          dbg_cause <= 8;
        end
        16'h?200: begin
          dbg_cause <= 9;
        end
        16'h?400: begin
          dbg_cause <= 10;
        end
        16'h?800: begin
          dbg_cause <= 11;
        end
        16'h1000: begin
          dbg_cause <= 12;
        end
        16'h2000: begin
          dbg_cause <= 13;
        end
        16'h4000: begin
          dbg_cause <= 14;
        end
        16'h8000: begin
          dbg_cause <= 15;
        end
        default: begin
          dbg_cause <= 0;
        end
      endcase
    end else if (|du_exceptions[31:16]) begin  // Interrupts
      casex (du_exceptions[31:16])
        16'h???1: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 0;
        end
        16'h???2: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 1;
        end
        16'h???4: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 2;
        end
        16'h???8: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 3;
        end
        16'h??10: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 4;
        end
        16'h??20: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 5;
        end
        16'h??40: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 6;
        end
        16'h??80: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 7;
        end
        16'h?100: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 8;
        end
        16'h?200: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 9;
        end
        16'h?400: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 10;
        end
        16'h?800: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 11;
        end
        16'h1000: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 12;
        end
        16'h2000: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 13;
        end
        16'h4000: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 14;
        end
        16'h8000: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 15;
        end
        default: begin
          dbg_cause <= ('h1 << (XLEN - 1)) | 0;
        end
      endcase
    end
  end

  // DBG BPCTRL / DBG BPDATA
  generate
    // Elaborate one register bank per breakpoint slot.
    for (n = 0; n < MAX_BREAKPOINTS; n = n + 1) begin : gen_bp
      // Implement control and data storage for this breakpoint.
      if (n < BREAKPOINTS) begin : gen_breakpoint_registers
        assign dbg_implemented[n] = 1'b1;

        // Update breakpoint enable and comparison controls.
        always @(posedge clk, negedge rstn) begin : p_dbg_enabled
          if (!rstn) begin
            dbg_enabled[n] <= 'b0;
            dbg_cc[n]      <= 'h0;
          end else if (du_we_internal && du_addr == (DBG_BPCTRL0 + 2 * n)) begin
            dbg_enabled[n] <= du_dato[1];
            dbg_cc[n]      <= du_dato[6:4];
          end
        end
        // Store the programmed breakpoint value.
        always @(posedge clk, negedge rstn) begin : p_dbg_data
          if (!rstn) begin
            dbg_data[n] <= 'h0;
          end else if (du_we_internal && du_addr == (DBG_BPDATA0 + 2 * n)) begin
            dbg_data[n] <= du_dato;
          end
        end
      end else begin : gen_unused_breakpoint  // Tie off registers for unused breakpoint slots.
        assign dbg_cc[n]          = 'h0;
        assign dbg_enabled[n]     = 'h0;
        assign dbg_implemented[n] = 'h0;
        assign dbg_data[n]        = 'h0;
      end
    end
  endgenerate

  // BreakPoints
  //
  // Combinatorial generation of break-point hit logic
  // For actual registers see 'Registers' section

  assign bp_instr_hit  = dbg_instr_break_ena & ~if_bubble;
  assign bp_branch_hit = dbg_branch_break_ena & ~if_bubble & (if_instr[6:2] == OPC_BRANCH);

  // Memory access
  assign mem_read  = ~|mem_exception & ~mem_bubble & (mem_instr[6:2] == OPC_LOAD);
  assign mem_write = ~|mem_exception & ~mem_bubble & (mem_instr[6:2] == OPC_STORE);

  generate
    // Compare each implemented breakpoint with the current access.
    for (n = 0; n < MAX_BREAKPOINTS; n = n + 1) begin : gen_bp_hit
      // Enable matching for an implemented breakpoint.
      if (n < BREAKPOINTS) begin : gen_hit_logic
        // Compare the selected access against the breakpoint.
        always @(*) begin : p_bp_hit
          if (!dbg_enabled[n] || !dbg_implemented[n]) begin
            bp_hit[n] = 1'b0;
          end else begin
            case (dbg_cc[n])
              BP_CTRL_CC_FETCH: begin
                bp_hit[n] = (if_pc == dbg_data[n]) & ~bu_flush & ~st_flush;  // Ignore discarded fetches.
              end
              BP_CTRL_CC_LD_ADR: begin
                bp_hit[n] = (mem_memadr == dbg_data[n]) & dmem_ack & mem_read;  // Match completed loads.
              end
              BP_CTRL_CC_ST_ADR: begin
                bp_hit[n] = (mem_memadr == dbg_data[n]) & dmem_ack & mem_write;  // Match completed stores.
              end
              BP_CTRL_CC_LDST_ADR: begin
                bp_hit[n] = (mem_memadr == dbg_data[n]) & dmem_ack & (mem_read | mem_write);
              end
              default: begin
                bp_hit[n] = 1'b0;
              end
            endcase
          end
        end
      end else begin : gen_no_hit_logic  // Disable matching on unused breakpoint slots.
        // n >= BREAKPOINTS
        assign bp_hit[n] = 1'b0;
      end
    end
  endgenerate
endmodule
