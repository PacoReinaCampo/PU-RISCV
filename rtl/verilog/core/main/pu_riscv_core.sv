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
//              Processor core                                                //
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

module pu_riscv_core #(
  // Processor word size and associated interface widths.
  parameter            XLEN           = 64,
  parameter            PLEN           = 64,
  parameter            ILEN           = 64,
  parameter            EXCEPTION_SIZE = 16,
  parameter [XLEN-1:0] PC_INIT        = 'h200,
  parameter            HAS_USER       = 1,
  parameter            HAS_SUPER      = 1,
  parameter            HAS_HYPER      = 0,
  parameter            HAS_BPU        = 1,
  parameter            HAS_FPU        = 1,
  parameter            HAS_MMU        = 1,
  parameter            HAS_RVA        = 1,
  parameter            HAS_RVM        = 1,
  parameter            HAS_RVC        = 1,
  parameter            IS_RV32E       = 0,

  // Execution latency and optional arithmetic extensions.
  parameter MULT_LATENCY = 1,

  // Available debug comparators.
  parameter BREAKPOINTS = 8,

  // Number of configurable memory attribute regions.
  parameter PMA_CNT = 4,
  parameter PMP_CNT = 16,

  // Branch history and predictor table geometry.
  parameter BP_GLOBAL_BITS    = 2,
  parameter BP_LOCAL_BITS     = 10,
  parameter BP_LOCAL_BITS_LSB = 2,

  // Width of debug register addresses.
  parameter DU_ADDR_SIZE    = 12,
  parameter MAX_BREAKPOINTS = 8,

  // Memory implementation and target technology.
  parameter TECHNOLOGY = "GENERIC",

  // Reset values for interrupt and trap vectors.
  parameter MNMIVEC_DEFAULT = PC_INIT - 'h004,
  parameter MTVEC_DEFAULT   = PC_INIT - 'h040,
  parameter HTVEC_DEFAULT   = PC_INIT - 'h080,
  parameter STVEC_DEFAULT   = PC_INIT - 'h0C0,
  parameter UTVEC_DEFAULT   = PC_INIT - 'h100,

  // Processor identification fields.
  parameter JEDEC_BANK            = 10,
  parameter JEDEC_MANUFACTURER_ID = 'h6e,

  // Hardware thread identifier and processor configuration.
  parameter HARTID = 0,

  // Instruction fetch granularity and buffering.
  parameter PARCEL_SIZE = 64
) (
  // Reset and clock inputs.
  input rstn,  // Reset
  input clk,   // Rising-edge clock

  // Instruction Memory Access bus
  input                       if_stall_nxt_pc,
  output [XLEN          -1:0] if_nxt_pc,
  output                      if_stall,
  output                      if_flush,
  input  [PARCEL_SIZE   -1:0] if_parcel,
  input  [XLEN          -1:0] if_parcel_pc,
  input  [PARCEL_SIZE/16-1:0] if_parcel_valid,
  input                       if_parcel_misaligned,
  input                       if_parcel_page_fault,

  // Data Memory Access bus
  output [XLEN         -1:0] dmem_adr,
  output [XLEN         -1:0] dmem_d,
  input  [XLEN         -1:0] dmem_q,
  output                     dmem_we,
  output [              2:0] dmem_size,
  output                     dmem_req,
  input                      dmem_ack,
  input                      dmem_err,
  input                      dmem_misaligned,
  input                      dmem_page_fault,

  // cpu state
  output [        1:0]           st_prv,
  output [PMP_CNT-1:0][     7:0] st_pmpcfg,
  output [PMP_CNT-1:0][XLEN-1:0] st_pmpaddr,

  // Cache invalidation and pipeline controls.
  output bu_cacheflush,

  // External interrupt sources.
  input       ext_nmi,
  input       ext_tint,
  input       ext_sint,
  input [3:0] ext_int,

  // Debug Interface
  input                           dbg_stall,
  input                           dbg_strb,
  input                           dbg_we,
  input       [PLEN         -1:0] dbg_addr,
  input       [XLEN         -1:0] dbg_dati,
  output      [XLEN         -1:0] dbg_dato,
  output                          dbg_ack,
  output                          dbg_bp,
  output wire [         XLEN+4:0] vm_context_o,
  input  wire                     if_parcel_error
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // RF access
  parameter AR_BITS = 5;
  parameter RDPORTS = 2;
  parameter WRPORTS = 2;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Address selected by the branch unit.
  logic [XLEN           -1:0] bu_nxt_pc;
  logic [XLEN           -1:0] st_nxt_pc;
  logic [XLEN           -1:0] if_pc;
  logic [XLEN           -1:0] id_pc;
  logic [XLEN           -1:0] ex_pc;
  logic [XLEN           -1:0] mem_pc;
  logic [XLEN           -1:0] wb_pc;

  // Instruction fields passed from fetch.
  logic [ILEN           -1:0] if_instr;
  logic [ILEN           -1:0] id_instr;
  logic [ILEN           -1:0] ex_instr;
  logic [ILEN           -1:0] mem_instr;
  logic [ILEN           -1:0] wb_instr;

  // Fetch stage validity.
  logic if_bubble;
  logic id_bubble;
  logic ex_bubble;
  logic mem_bubble;
  logic wb_bubble;

  // Branch redirection and flush controls.
  logic bu_flush;
  logic st_flush;
  logic du_flush;

  // Pipeline stall and bypass controls.
  logic id_stall;
  logic ex_stall;
  logic wb_stall;
  logic du_stall;
  logic du_stall_dly;

  // Branch Prediction
  logic [1:0] bp_bp_predict;
  logic [1:0] if_bp_predict;
  logic [1:0] id_bp_predict;
  logic [1:0] bu_bp_predict;

  // Branch prediction history and update information.
  logic [BP_GLOBAL_BITS -1:0] bu_bp_history;
  logic                       bu_bp_btaken;
  logic                       bu_bp_update;

  // Pipeline exceptions originating in fetch.
  logic [EXCEPTION_SIZE -1:0] if_exception;
  logic [EXCEPTION_SIZE -1:0] id_exception;
  logic [EXCEPTION_SIZE -1:0] ex_exception;
  logic [EXCEPTION_SIZE -1:0] mem_exception;
  logic [EXCEPTION_SIZE -1:0] wb_exception;

  // Decoded source values.
  logic [XLEN   -1:0]              id_srcv2;
  logic [RDPORTS-1:0][AR_BITS-1:0] rf_src1;
  logic [RDPORTS-1:0][AR_BITS-1:0] rf_src2;
  logic [WRPORTS-1:0][AR_BITS-1:0] rf_dst;
  logic [RDPORTS-1:0][XLEN   -1:0] rf_srcv1;
  logic [RDPORTS-1:0][XLEN   -1:0] rf_srcv2;
  logic [WRPORTS-1:0][XLEN   -1:0] rf_dstv;
  logic [WRPORTS-1:0]              rf_we;

  // ALU signals
  logic [XLEN           -1:0] id_op_a;
  logic [XLEN           -1:0] id_op_b;
  logic [XLEN           -1:0] ex_r;
  logic [XLEN           -1:0] ex_memadr;
  logic [XLEN           -1:0] mem_r;
  logic [XLEN           -1:0] mem_memadr;

  // Register file and forwarding controls.
  logic id_userf_op_a;
  logic id_userf_op_b;
  logic id_bypex_op_a;
  logic id_bypex_op_b;
  logic id_bypmem_op_a;
  logic id_bypmem_op_b;
  logic id_bypwb_op_a;
  logic id_bypwb_op_b;

  // CPU state
  logic [                1:0] st_xlen;
  logic [                4:0] fp_control;
  logic [                4:0] fp_flags;
  logic                       fp_dirty;
  logic                       st_tvm;
  logic                       st_tw;
  logic                       st_tsr;
  logic [XLEN           -1:0] st_mcounteren;
  logic [XLEN           -1:0] st_scounteren;
  logic                       st_interrupt;
  logic [               11:0] ex_csr_reg;
  logic [XLEN           -1:0] ex_csr_wval;
  logic [XLEN           -1:0] st_csr_rval;
  logic                       ex_csr_we;

  // Write back
  logic [                4:0] wb_dst;
  logic [XLEN           -1:0] wb_r;
  logic [                0:0] wb_we;
  logic [XLEN           -1:0] wb_badaddr;

  // Debug register write enables.
  logic                       du_we_rf;
  logic                       du_we_frf;
  logic                       du_we_csr;
  logic                       du_we_pc;
  logic [DU_ADDR_SIZE   -1:0] du_addr;
  logic [XLEN           -1:0] du_dato;
  logic [XLEN           -1:0] du_dati_rf;
  logic [XLEN           -1:0] du_dati_frf;

  // No floating register debug read port is exposed by this implementation.


  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  // Return CSR data, interrupt enables and exception status to the debugger.
  logic [XLEN           -1:0] du_dati_csr;
  logic [               31:0] du_ie;
  logic [               31:0] du_exceptions;
  // Isolate live exception selection from the debug resume and retirement paths.
  logic [               31:0] debug_events;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Single machine-mode address trigger. TSELECT is WARL zero. The compare
  // precedes fetch retirement and suppresses matching data bus side effects.
  logic [          XLEN-1:0] trigger_address;
  logic [          XLEN-1:0] trigger_config;
  // Machine trigger enable and interrupt drain request from the CSR unit.
  wire                       trigger_enable;
  wire                       irq_hold;
  // Observe requests and exceptions before applying debug trigger overrides.
  wire  [          XLEN-1:0] state_value;
  wire  [EXCEPTION_SIZE-1:0] fetch_exception;
  wire  [EXCEPTION_SIZE-1:0] execute_exception;
  wire                       memory_request;

  // BP packets enter an elastic four-instruction FIFO before decode.
  // Lane one owns a separate register pair, RAT mapping and ROB slot.
  logic                      bp_pair;
  logic                      decode_pair;
  logic                      id_pair;
  logic                      rf_pair;
  logic                      ren_pair;
  logic                      dis_pair;
  logic                      issue_pair;
  logic                      commit2_valid;
  logic                      commit2_we;
  logic                      need2_a;
  logic                      need2_b;
  logic [               1:0] fq_next;
  logic [               1:0] fq_second;
  logic [               2:0] push_count;
  logic [               2:0] pop_count;
  logic [               3:0] alloc2_idx;
  logic [               3:0] issue2_idx;
  logic [               3:0] head2_idx;
  logic [               4:0] src2_a;
  logic [               4:0] src2_b;
  logic [               4:0] ren2_rd;
  logic [               4:0] commit2_rd;
  logic [               4:0] previous2_rd;
  logic [               4:0] fast_candidate;
  logic [               4:0] alloc2_tag;
  logic [               4:0] issue2_tag;
  logic [               4:0] head2_tag;
  logic [              15:0] rob_pair;
  logic [              15:0] pair_issued;
  logic [              31:0] decoded2_raw;
  logic [              31:0] decoded2_instr;
  logic [              31:0] rf2_raw;
  logic [              31:0] rf2_instr;
  logic [              31:0] commit2_instr;
  logic [              31:0] commit2_raw;
  logic [              63:0] commit2_order;
  logic [          XLEN-1:0] rf2_pc;
  logic [          XLEN-1:0] rename2_a;
  logic [          XLEN-1:0] rename2_b;
  logic [          XLEN-1:0] previous2_value;
  logic [          XLEN-1:0] commit2_data;
  logic [          XLEN-1:0] commit2_pc;
  logic [             127:0] bp_packet;
  logic [          XLEN-1:0] bp_pc;
  logic [               1:0] bp_prediction;
  logic [EXCEPTION_SIZE-1:0] bp_fault;
  logic                      bp_empty;
  logic                      bp_hold;
  logic                      fetch_pop;
  logic                      fetch_push;
  logic                      frontend_flush;
  logic                      decode_block;
  logic                      decode_hold;
  logic                      decode_take;
  logic [               2:0] fetch_count;
  logic [               1:0] fetch_read;
  logic [               1:0] fetch_write;
  logic [              63:0] fetch_packet     [0:3];
  logic [          XLEN-1:0] fetch_pc         [0:3];
  logic [EXCEPTION_SIZE-1:0] fetch_fault      [0:3];
  logic [               1:0] fetch_predict    [0:3];
  logic [              31:0] decoded_raw;
  logic [              31:0] rf_raw;
  logic                      decode_valid;
  logic                      rf_valid;
  logic                      rf_use_a;
  logic                      rf_use_b;
  logic                      serialize_decode;
  logic [          XLEN-1:0] rf_pc;
  logic [          XLEN-1:0] rf_imm_a;
  logic [          XLEN-1:0] rf_imm_b;
  logic [          XLEN-1:0] previous_value;
  logic [              31:0] rf_instr;
  logic [               1:0] rf_predict;
  logic [EXCEPTION_SIZE-1:0] rf_fault;
  logic [               4:0] previous_rd;

  // Each pointer includes a wrap bit. The allocation and dispatch boundaries are distinct.
  logic [               4:0] rob_head;
  logic [               4:0] ren_tail;
  logic [               4:0] dis_tail;
  logic [               4:0] sch_head;
  logic [               4:0] rob_count;
  logic [               4:0] ex_tag;
  logic [               4:0] mem_tag;
  logic [               4:0] wb_tag;
  logic                      rob_full;
  logic                      rob_empty;
  logic                      ren_valid;
  logic                      dis_valid;
  logic                      sch_valid;
  logic                      sch_issue;
  logic                      ex_valid;
  logic                      mem_valid;
  logic                      wb_valid;
  logic                      exclusive_busy;
  logic                      sch_exclusive;
  logic                      sch_faulted;
  logic                      head_ready;
  logic                      return_commit;
  logic                      state_empty;
  logic [          XLEN-1:0] sch_pc;
  logic [          XLEN-1:0] sch_a;
  logic [          XLEN-1:0] sch_b;
  logic [          XLEN-1:0] commit_badaddr;
  logic [          ILEN-1:0] sch_instr;
  logic [               1:0] sch_prediction;
  logic [EXCEPTION_SIZE-1:0] sch_fault;
  logic [              31:0] commit_raw;
  logic                      commit_short;

  // The ROB holds the issue operands and the completed result until in-order retirement.
  logic [          XLEN-1:0] rob_pc     [0:15];
  logic [          XLEN-1:0] rob_a      [0:15];
  logic [          XLEN-1:0] rob_b      [0:15];
  logic [          XLEN-1:0] rob_result [0:15];
  logic [          XLEN-1:0] rob_badaddr[0:15];
  logic [              31:0] rob_instr  [0:15];
  logic [              31:0] rob_raw    [0:15];
  logic [               1:0] rob_predict[0:15];
  logic [EXCEPTION_SIZE-1:0] rob_fault  [0:15];
  logic [               4:0] rob_tag    [0:15];
  logic [               4:0] producer_a [0:15];
  logic [               4:0] producer_b [0:15];
  logic [              15:0] rob_done;
  logic [              15:0] rob_we;
  logic [              15:0] wait_a;
  logic [              15:0] wait_b;
  logic [              31:0] rat_valid;
  logic [               4:0] rat_tag    [0:31];

  // Rename reads both old mappings before installing the new destination.
  logic [               4:0] src_a;
  logic [               4:0] src_b;
  logic [               4:0] ren_rd;
  logic                      ren_writes;
  logic                      need_a;
  logic                      need_b;
  logic [          XLEN-1:0] rename_a;
  logic [          XLEN-1:0] rename_b;
  logic [               3:0] alloc_idx;
  logic [               3:0] issue_idx;
  logic [               3:0] wb_idx;
  logic [               3:0] head_idx;
  // Report the instruction and its trap status at the architectural boundary.
  wire                       commit_valid;
  wire                       commit_trap;
  wire  [EXCEPTION_SIZE-1:0] commit_exception;
  wire  [          XLEN-1:0] commit_pc;
  wire  [              31:0] commit_instr;
  // Count successful retirements modulo 2**64. Traps leave this count unchanged.
  logic [              63:0] commit_order;
  // Expose an integer destination only for architectural writes to nonzero registers.
  wire                       commit_we;
  wire  [               4:0] commit_rd;
  wire  [          XLEN-1:0] commit_data;

  // Decode serializes CSR accesses until their pending write has retired.
  // Register the address at issue so retirement never drives the EX read mux.
  logic [    11:0] pending_csr_addr;
  logic            csr_pending;
  logic [XLEN-1:0] pending_csr_data;
  // Select the CSR write address only when the pending operation retires.
  wire             commit_csr_we;
  wire  [    11:0] state_csr_addr;

  // Remember valid decode state while the debugger masks the decoder output.
  logic            id_occupied;
  // Tag the one pending memory instruction independently of its individual beats.
  logic [   5-1:0] memory_tag;
  // Retain the grant until the access retires or raises a precise fault.
  logic            memory_owned;
  // Gate every external request with both queue identities.
  logic            memory_authorized;
  // Reserve four memory positions in program order, including atomic and block operations.
  logic [   3-1:0] mq_head;
  logic [   3-1:0] mq_tail;
  logic [   3-1:0] mq_count;
  // Control queue allocation, head selection and release.
  logic            mq_full;
  logic            mq_match;
  logic            mq_push;
  logic            mq_pop;
  logic            ren_memory;
  // Classify each slot at rename to shorten the ready selection path.
  logic [  16-1:0] rob_memory;
  logic [  16-1:0] fast_capable;
  // EX bypass class aligned with the full producer tag.
  logic            forward_integer;
  logic [  16-1:0] fast_taken;
  // Mark previously issued operations when the in-order frontier catches up.
  logic            sch_skip;
  // One global grant per cycle selects either the main pipeline or a ready integer operation.
  logic            fast_found;
  logic            fast_issue;
  // Carry the complete circular identity through the independent ALU pipeline.
  logic [   5-1:0] fast_tag;
  logic [   5-1:0] fast_ex_tag;
  logic [   5-1:0] fast_mem_tag;
  logic [   5-1:0] fast_wb_tag;
  // Track validity separately so a redirect cancels even a simultaneous writeback.
  logic            fast_ex_valid;
  logic            fast_mem_valid;
  logic            fast_wb_valid;
  logic            fast_publish;
  // Store the issued operands before evaluating the fast arithmetic operation.
  logic [XLEN-1:0] fast_left;
  logic [XLEN-1:0] fast_right;
  logic [XLEN-1:0] fast_mem_data;
  logic [XLEN-1:0] fast_wb_data;
  // Limit the fast path to decoded, nonfaulting integer operations.
  logic [  32-1:0] fast_instr;
  // Do not acknowledge debugger access until older external effects are drained.
  logic            primary_active;
  logic            debug_access;
  logic            debug_replay;
  logic            step_mode;
  logic            step_busy;
  logic            step_start;
  // Preserve the restart address on architectural debugger writes.
  logic [XLEN-1:0] replay_pc;
  // Present the retiring instruction and its precise PC to the debug unit.
  logic [ILEN-1:0] debug_instr;
  // Remember the last successfully retired address for a halted debugger.
  logic [XLEN-1:0] debug_pc;
  // Flush both the frontend and the reservation on a debugger restart.
  logic            pipeline_redirect;
  // Choose the architectural restart address for the fetch unit.
  logic [XLEN-1:0] redirect_pc;
  // The head tag also protects multi-beat transfers.
  logic [     4:0] mq_tags           [0:3];

  // Stop issue while older work drains and retain a restart PC for debug or interrupt entry.
  wire            commit_interrupt = st_interrupt && st_flush;
  wire            older_busy;
  wire            issue_bubble;
  wire [XLEN-1:0] restart_pc;
  wire            trigger_active = st_prv == 2'b11 && trigger_enable && trigger_config[6];
  wire            fetch_match;
  assign fetch_match = trigger_active && trigger_config[2] && !if_bubble && if_pc == trigger_address;
  // The LSU issues integer, FP, atomic and block-zero beats on this same path.
  // Test both directions before the read phase of a read-modify-write AMO.
  wire atomic_rmw = ex_instr[6:0] == 7'h2f && ex_instr[31:27] != 5'b00010 && ex_instr[31:27] != 5'b00011;
  wire data_match;

  // Retain every completion indication with the last acknowledged data word.
  logic            response_ack;
  logic            response_err;
  logic            response_misaligned;
  logic            response_page_fault;
  logic [XLEN-1:0] response_q;

  // The memory controller blocks unauthorized beats immediately. Register
  // its entire response before releasing WB, LSU and debug on the same edge.
  always @(posedge clk or negedge rstn) begin : p_memory_response
    if (!rstn) begin
      response_ack        <= 1'b0;
      response_err        <= 1'b0;
      response_misaligned <= 1'b0;
      response_page_fault <= 1'b0;
      response_q          <= '0;
    end else begin
      response_ack        <= dmem_ack;
      response_err        <= dmem_err;
      response_misaligned <= dmem_misaligned;
      response_page_fault <= dmem_page_fault;
      if (dmem_ack) begin
        response_q <= dmem_q;
      end
    end
  end

  assign data_match = trigger_active && memory_request && dmem_adr == trigger_address &&
    ((dmem_we || atomic_rmw) && trigger_config[1] || !dmem_we && trigger_config[0]);
  assign if_exception = fetch_match ? EXCEPTION_SIZE'(8) : fetch_exception;
  assign ex_exception = data_match ? EXCEPTION_SIZE'(8) : execute_exception;
  // Do not expose a younger access on an older fault or a matched trigger.
  assign dmem_req = rstn && memory_authorized && memory_request && !data_match && !(|mem_exception) && !(|wb_exception);
  assign st_csr_rval = du_stall ? state_value : ex_csr_reg == 12'h7a0 ? '0 :
    ex_csr_reg == 12'h7a1 ? trigger_config : ex_csr_reg == 12'h7a2 ? trigger_address : state_value;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Integer destinations are renamed only for instructions that produce an X result.
  function automatic logic writes_x(
  // Instruction fields selecting an integer destination.
                                    input logic [31:0] insn);
    case (insn[6:2])
      5'h00, 5'h04, 5'h05, 5'h06, 5'h0b, 5'h0c, 5'h0d, 5'h0e, 5'h19, 5'h1b: begin
        writes_x = 1'b1;
      end
      5'h1c: begin
        writes_x = |insn[14:12];
      end
      5'h14: begin
        writes_x = insn[31:27] == 20 || insn[31:27] == 24 || insn[31:27] == 28;
      end
      default: begin
        writes_x = 1'b0;
      end
    endcase
  endfunction

  // Keep speculative execution limited to integer operations and long arithmetic.
  function automatic logic exclusive(
  // Opcode used to serialize issue at the head of the reorder buffer.
                                     input logic [31:0] insn);
    case (insn[6:2])
      5'h04, 5'h05, 5'h06, 5'h0c, 5'h0d, 5'h0e: begin
        exclusive = 1'b0;
      end
      default: begin
        exclusive = 1'b1;
      end
    endcase
  endfunction

  // BP hands the full packet to ID. A redirect invalidates all younger packets.
  // Integer and floating memory operations share the ordered LSU.
  function automatic logic uses_memory(
  // Expanded opcode and function bits, including the block-zero encoding.
                                       input logic [31:0] insn);
    case (insn[6:0])
      7'h03, 7'h23, 7'h07, 7'h27, 7'h2f: begin
        uses_memory = 1'b1;
      end
      7'h0f: begin
        uses_memory = insn[31:20] == 12'h004 && insn[14:12] == 3'b010;
      end
      default: begin
        uses_memory = 1'b0;
      end
    endcase
  endfunction

  // Exclude shifts, bit manipulation and every instruction with side effects.
  function automatic logic simple_integer(
  // Expanded instruction tested for execution on the independent ALU.
                                          input logic [31:0] insn);
    case (insn[6:0])
      7'h37, 7'h17: begin
        simple_integer = 1'b1;
      end
      7'h13: begin
        simple_integer = insn[13:12] != 2'b01;
      end
      7'h33: begin
        simple_integer = (insn[31:25] == 0 && insn[13:12] != 2'b01) || (insn[31:25] == 7'h20 && insn[14:12] == 0);
      end
      7'h1b: begin
        simple_integer = XLEN == 64 && insn[14:12] == 0;
      end
      7'h3b: begin
        simple_integer = XLEN == 64 && insn[14:12] == 0 && (insn[31:25] == 0 || insn[31:25] == 7'h20);
      end
      default: begin
        simple_integer = 1'b0;
      end
    endcase
  endfunction

  // Operands are captured after renaming, including sign-extended immediates.
  function automatic logic [XLEN-1:0] integer_result(
  // Operation and resolved left and right operand values at issue.
                                                     input logic [31:0] insn,  // Operation and result width.
                                                     input logic [XLEN-1:0] lhs,  // First resolved source value.
                                                     input logic [XLEN-1:0] rhs);
    // Evaluate the full-width result before applying RV64 word sign extension.
    logic [XLEN-1:0] value;
    value = (insn[5] && insn[30] && insn[4:2] != 3'b101) ? lhs - rhs : lhs + rhs;
    if (insn[6:0] == 7'h33 || insn[6:0] == 7'h13) begin
      case (insn[14:12])
        3'b010: begin
          value = XLEN'($signed(lhs) < $signed(rhs));
        end
        3'b011: begin
          value = XLEN'(lhs < rhs);
        end
        3'b100: begin
          value = lhs ^ rhs;
        end
        3'b110: begin
          value = lhs | rhs;
        end
        3'b111: begin
          value = lhs & rhs;
        end
        default: begin
          value = value;
        end
      endcase
    end
    integer_result = insn[3] ? {{XLEN - 32{value[31]}}, value[31:0]} : value;
  endfunction

  // Admit only base ALU instructions that cannot fault after decode.
  function automatic logic pair_alu(
  // Expanded ALU operation, including the architectural destination.
                                    input logic [31:0] op);
    pair_alu = op[11:7] != 0 && op[13:12] != 1 &&
      (op[6:0] == 7'h13 || (op[6:0] == 7'h33 && (op[31:25] == 0 || (op[31:25] == 7'h20 && op[14:12] == 0))));
  endfunction

  // Search eight dispatched entries in age order. The main path has priority.
  // The selection depends on ready bits, never on a speculative memory read.
  always @(*) begin : p_select_ready
    // Rotate readiness once instead of reading four arrays per candidate.
    logic [15:0] ready_slots;
    logic [31:0] ring;
    logic [ 7:0] window;
    logic [ 7:0] eligible;
    logic [ 7:0] grant;
    logic [ 2:0] offset;
    ready_slots = fast_capable & ~(fast_taken | wait_a | wait_b);
    ring        = {ready_slots, ready_slots};
    window      = ring[{1'b0, sch_head[3:0]}+:8];
    eligible    = '0;
    for (integer distance = 0; distance < 8; distance = distance + 1) begin
      if (5'(distance) < (dis_tail - sch_head) && window[distance]) begin
        eligible[distance] = 1'b1;
      end
    end
    // The least significant request is oldest. Add its offset with wrap.
    grant          = eligible & (~eligible + 8'd1);
    offset[0]      = |(grant & 8'haa);
    offset[1]      = |(grant & 8'hcc);
    offset[2]      = |(grant & 8'hf0);
    fast_found     = |eligible;
    fast_candidate = sch_head + {2'b00, offset};
  end

  assign sch_skip = sch_valid && fast_taken[issue_idx];
  // Give an adjacent ready partner priority over independent lookahead.
  assign issue2_tag = sch_head + 1'b1;
  assign issue2_idx = issue2_tag[3:0];
  assign issue_pair = sch_issue && !step_mode && rob_pair[issue_idx] && issue2_tag != dis_tail &&
    !fast_taken[issue2_idx] && !wait_a[issue2_idx] && !wait_b[issue2_idx] && fast_capable[issue2_idx];
  assign fast_tag = issue_pair ? issue2_tag : fast_candidate;
  // During catch-up keep a ready pair together for the next dual issue.
  assign fast_issue = issue_pair || (fast_found && !sch_issue && !(sch_skip && rob_pair[fast_candidate[3:0]]) &&
                                     !frontend_flush && !irq_hold && !du_stall && !step_mode && !commit_trap);
  assign fast_publish = fast_wb_valid && !frontend_flush && fast_taken[fast_wb_tag[3:0]] &&
    rob_tag[fast_wb_tag[3:0]] == fast_wb_tag;

  // Independent EX/MEM/WB registers allow completion while the divider is held.
  // A return on the main path and this path may update distinct ROB slots together.
  always @(posedge clk or negedge rstn) begin : p_fast_pipeline
    if (!rstn) begin
      fast_ex_valid  <= 1'b0;
      fast_mem_valid <= 1'b0;
      fast_wb_valid  <= 1'b0;
      fast_taken     <= '0;
    end else if (frontend_flush) begin
      fast_ex_valid  <= 1'b0;
      fast_mem_valid <= 1'b0;
      fast_wb_valid  <= 1'b0;
      fast_taken     <= '0;
    end else begin
      fast_ex_valid  <= fast_issue;
      fast_mem_valid <= fast_ex_valid;
      fast_wb_valid  <= fast_mem_valid;
      if (ren_valid) begin
        fast_taken[alloc_idx]   <= 1'b0;
        fast_capable[alloc_idx] <= simple_integer(rf_instr) && !(|rf_fault) && (XLEN == 32 || st_xlen == 2'b10);
      end
      if (ren_pair) begin
        fast_capable[alloc2_idx] <= 1'b1;
        fast_taken[alloc2_idx]   <= 1'b0;
      end
      if (fast_issue) begin
        fast_taken[fast_tag[3:0]] <= 1'b1;
        fast_ex_tag               <= fast_tag;
        fast_instr                <= rob_instr[fast_tag[3:0]];
        fast_left                 <= rob_a[fast_tag[3:0]];
        fast_right                <= rob_b[fast_tag[3:0]];
      end
      if (fast_ex_valid) begin
        fast_mem_tag  <= fast_ex_tag;
        fast_mem_data <= integer_result(fast_instr, fast_left, fast_right);
      end
      if (fast_mem_valid) begin
        fast_wb_tag  <= fast_mem_tag;
        fast_wb_data <= fast_mem_data;
      end
    end
  end

  // A four-entry queue owns data requests in program order. The shared memory
  // controller performs translation and permission checks after this grant.
  assign ren_memory        = rf_valid && uses_memory(rf_instr);
  assign mq_count          = mq_tail - mq_head;
  assign mq_full           = mq_count == 4;
  assign mq_match          = mq_count != 0 && mq_tags[mq_head[1:0]] == rob_head;
  assign mq_push           = ren_valid && ren_memory;
  assign mq_pop            = commit_valid && rob_memory[head_idx] && mq_match;
  assign memory_authorized = memory_owned && memory_tag == rob_head && mq_match;

  // Reserve a queue slot at rename and release it after retirement or a flush.
  always @(posedge clk or negedge rstn) begin : p_memory_queue
    if (!rstn) begin
      mq_head      <= '0;
      mq_tail      <= '0;
      memory_owned <= 1'b0;
    end else if (frontend_flush) begin
      mq_head      <= '0;
      mq_tail      <= '0;
      memory_owned <= 1'b0;
    end else begin
      if (ren_valid) begin
        rob_memory[alloc_idx] <= ren_memory;
        if (ren_pair) begin
          rob_memory[alloc2_idx] <= 1'b0;
        end
      end
      if (mq_push) begin
        mq_tags[mq_tail[1:0]] <= ren_tail;
        mq_tail               <= mq_tail + 1'b1;
      end
      if (mq_pop) begin
        mq_head      <= mq_head + 1'b1;
        memory_owned <= 1'b0;
      end
      if (sch_issue && rob_memory[issue_idx]) begin
        memory_owned <= 1'b1;
        memory_tag   <= sch_head;
      end
    end
  end

  // Debugger writes invalidate unissued operands. Drain accepted work before
  // allowing the access. In step mode permit exactly one issue per resume.
  assign primary_active = ex_valid || mem_valid || wb_valid || ex_stall || memory_request;
  assign debug_access = dbg_strb &&
    (!dbg_stall || !(primary_active || head_ready || fast_ex_valid || fast_mem_valid || fast_wb_valid));
  assign debug_replay = du_stall && (du_we_pc || (!state_empty && (du_we_rf || du_we_frf || du_we_csr || step_start)));
  assign replay_pc = du_we_pc ? du_dato : restart_pc;
  assign pipeline_redirect = st_flush || debug_replay;
  assign redirect_pc = st_flush ? st_nxt_pc : replay_pc;
  assign debug_instr = ILEN'(commit_instr);

  // Track the debugger restart address and hold single-step issue until retirement.
  always @(posedge clk or negedge rstn) begin : p_step_control
    if (!rstn) begin
      debug_events <= '0;
      debug_pc     <= PC_INIT;
      id_occupied  <= 1'b0;
      step_mode    <= 1'b0;
      step_start   <= 1'b0;
      step_busy    <= 1'b0;
    end else begin
      debug_events <= du_stall ? (debug_events | du_exceptions) : du_exceptions;
      if (frontend_flush) begin
        id_occupied <= 1'b0;
      end else if (!decode_hold) begin
        id_occupied <= decode_take;
      end
      if (commit_valid) begin
        debug_pc <= commit2_valid ? commit2_pc : commit_pc;
      end
      step_start <= 1'b0;
      if (debug_access && dbg_we && dbg_addr == 0) begin
        step_mode  <= dbg_dati[0];
        step_start <= dbg_dati[0] && !step_mode;
      end
      if (du_stall || commit_trap || !step_mode) begin
        step_busy <= 1'b0;
      end else if (sch_issue) begin
        step_busy <= 1'b1;
      end
    end
  end

  assign frontend_flush = bu_flush || pipeline_redirect || du_flush;
  // The BP FIFO accepts both expanded halfwords atomically. Decode can split them.
  assign bp_pair        = !bp_empty && |bp_packet[111:96];
  assign bp_hold        = fetch_count == 4 || (bp_pair && fetch_count == 3);
  assign fq_next        = fetch_read + 1'b1;
  assign fq_second      = fetch_write + 1'b1;
  assign push_count     = !fetch_push ? 0 : bp_pair ? 2 : 1;
  assign pop_count      = !fetch_pop ? 0 : decode_pair ? 2 : 1;

  // Separate RAW and WAW pairs. Both WAR operands read the old mapping.
  assign decode_pair = decode_take && fetch_count >= 2 && !step_mode && !trigger_active && !(|du_ie) &&
    (XLEN == 32 || st_xlen == 2'b10) && !(|fetch_exception) && !(|fetch_fault[fq_next]) && pair_alu(
    if_instr[31:0]
  ) && pair_alu(
    fetch_packet[fq_next][31:0]
  ) && ((fetch_packet[fetch_read][33:32] == 3) == (fetch_packet[fq_next][33:32] == 3)) &&
    fetch_pc[fq_next] == if_pc + (fetch_packet[fetch_read][33:32] == 3 ? XLEN'(4) : XLEN'(2)) &&
    if_instr[11:7] != fetch_packet[fq_next][11:7] && if_instr[11:7] != fetch_packet[fq_next][19:15] &&
    (!fetch_packet[fq_next][5] || if_instr[11:7] != fetch_packet[fq_next][24:20]);
  assign fetch_push = !bp_empty && !bp_hold;
  assign if_bubble = fetch_count == 0;
  assign if_instr = if_bubble ? ILEN'(32'h13) : ILEN'(fetch_packet[fetch_read][31:0]);
  assign if_pc = if_bubble ? bp_pc : fetch_pc[fetch_read];
  assign if_bp_predict = if_bubble ? '0 : fetch_predict[fetch_read];
  assign fetch_exception = if_bubble ? '0 : fetch_fault[fetch_read];
  assign decode_block = serialize_decode || irq_hold;
  assign decode_hold = (rf_valid && (rob_full || (rf_pair && rob_count == 15))) || (ren_memory && mq_full) || du_stall;
  assign fetch_pop = !if_bubble && !decode_block && !decode_hold && !id_stall;
  assign decode_take = fetch_pop && !frontend_flush;
  assign decode_valid = !id_bubble || (|id_exception);

  // The synchronous RF is addressed by ID. Refresh its read during a full ROB.
  assign rf_src1[0] = decode_hold ? rf_instr[19:15] : id_instr[19:15];
  assign rf_src2[0] = decode_hold ? rf_instr[24:20] : id_instr[24:20];

  assign rf_src1[1] = decode_hold ? rf2_instr[19:15] : decoded2_instr[19:15];
  assign rf_src2[1] = decode_hold ? rf2_instr[24:20] : decoded2_instr[24:20];

  // Advance the packet FIFO and RF capture together, discarding younger work on a redirect.
  always @(posedge clk or negedge rstn) begin : p_frontend
    if (!rstn) begin
      fetch_count      <= '0;
      fetch_read       <= '0;
      fetch_write      <= '0;
      rf_valid         <= 1'b0;
      id_pair          <= 1'b0;
      rf_pair          <= 1'b0;
      serialize_decode <= 1'b0;
    end else if (frontend_flush) begin
      fetch_count      <= '0;
      fetch_read       <= '0;
      fetch_write      <= '0;
      rf_valid         <= 1'b0;
      id_pair          <= 1'b0;
      rf_pair          <= 1'b0;
      serialize_decode <= 1'b0;
    end else begin
      if (fetch_push) begin
        fetch_packet[fetch_write]  <= bp_packet[63:0];
        fetch_pc[fetch_write]      <= bp_pc;
        fetch_fault[fetch_write]   <= bp_fault;
        fetch_predict[fetch_write] <= bp_prediction;
        fetch_write                <= fetch_write + push_count[1:0];
        if (bp_pair) begin
          fetch_packet[fq_second]  <= bp_packet[127:64];
          fetch_pc[fq_second]      <= bp_pc + (bp_packet[33:32] == 3 ? XLEN'(4) : XLEN'(2));
          fetch_fault[fq_second]   <= '0;
          fetch_predict[fq_second] <= '0;
        end
      end
      if (decode_take) begin
        decoded_raw <= fetch_packet[fetch_read][63:32];
        fetch_read  <= fetch_read + pop_count[1:0];
        if (if_instr[6:2] == 5'h1c || if_instr[6:2] == 5'h03) begin
          serialize_decode <= 1'b1;
        end
      end
      if (commit_valid && (commit_instr[6:2] == 5'h1c || commit_instr[6:2] == 5'h03)) begin
        serialize_decode <= 1'b0;
      end
      fetch_count <= fetch_count + push_count - pop_count;
      if (!decode_hold) begin
        id_pair        <= decode_pair;
        decoded2_raw   <= fetch_packet[fq_next][63:32];
        decoded2_instr <= fetch_packet[fq_next][31:0];
        rf_pair        <= id_pair && decode_valid && !(|id_exception);
        rf2_pc         <= id_pc + (decoded_raw[1:0] == 3 ? XLEN'(4) : XLEN'(2));
        rf2_instr      <= decoded2_instr;
        rf2_raw        <= decoded2_raw;
        rf_valid       <= decode_valid;
        rf_pc          <= id_pc;
        rf_instr       <= id_instr[31:0];
        rf_raw         <= decoded_raw;
        rf_fault       <= id_exception;
        rf_predict     <= id_bp_predict;
        rf_imm_a       <= id_op_a;
        rf_imm_b       <= id_op_b;
        rf_use_a       <= id_userf_op_a;
        rf_use_b       <= id_userf_op_b;
      end
    end
  end

  assign rob_count  = ren_tail - rob_head;
  assign rob_full   = rob_count == 16;
  assign rob_empty  = ren_tail == rob_head;
  assign alloc_idx  = ren_tail[3:0];
  assign head_idx   = rob_head[3:0];
  assign issue_idx  = sch_head[3:0];
  assign wb_idx     = wb_tag[3:0];
  assign src_a      = rf_valid ? rf_instr[19:15] : '0;
  assign src_b      = rf_valid ? rf_instr[24:20] : '0;
  assign ren_rd     = rf_valid ? rf_instr[11:7] : '0;
  assign ren_writes = writes_x(rf_instr) && (|ren_rd) && !(|rf_fault);
  assign ren_valid  = rf_valid && !decode_hold && !frontend_flush;
  assign ren_pair   = ren_valid && rf_pair;
  assign alloc2_tag = ren_tail + 1'b1;
  assign alloc2_idx = alloc2_tag[3:0];
  assign src2_a     = rf_pair ? rf2_instr[19:15] : '0;
  assign src2_b     = rf_pair ? rf2_instr[24:20] : '0;
  assign ren2_rd    = rf_pair ? rf2_instr[11:7] : '0;
  assign dis_pair   = dis_valid && rob_pair[dis_tail[3:0]];
  assign dis_valid  = dis_tail != ren_tail;
  assign sch_valid  = sch_head != dis_tail;

  // A concurrent broadcast and a retiring producer both bypass stale RF data.
  always @(*) begin : p_resolve_sources
    rename_a = rf_imm_a;
    need_a   = 1'b0;
    if (rf_use_a && rf_valid) begin
      rename_a = rf_srcv1[0];
      if (src_a == 0) begin
        rename_a = '0;
      end else if (rat_valid[src_a]) begin
        if (wb_valid && rat_tag[src_a] == wb_tag) begin
          rename_a = wb_r;
        end else if (fast_publish && rat_tag[src_a] == fast_wb_tag) begin
          rename_a = fast_wb_data;
        end else if (rob_done[rat_tag[src_a][3:0]] && rob_tag[rat_tag[src_a][3:0]] == rat_tag[src_a]) begin
          rename_a = rob_result[rat_tag[src_a][3:0]];
        end else if (commit_we && rat_tag[src_a] == rob_head) begin
          rename_a = commit_data;
        end else begin
          need_a = 1'b1;
        end
      end else if (previous2_rd == src_a) begin
        rename_a = previous2_value;
      end else if (previous_rd == src_a) begin
        rename_a = previous_value;
      end
    end
    rename_b = rf_imm_b;
    need_b   = 1'b0;
    if (rf_use_b && rf_valid) begin
      rename_b = rf_srcv2[0];
      if (src_b == 0) begin
        rename_b = '0;
      end else if (rat_valid[src_b]) begin
        if (wb_valid && rat_tag[src_b] == wb_tag) begin
          rename_b = wb_r;
        end else if (fast_publish && rat_tag[src_b] == fast_wb_tag) begin
          rename_b = fast_wb_data;
        end else if (rob_done[rat_tag[src_b][3:0]] && rob_tag[rat_tag[src_b][3:0]] == rat_tag[src_b]) begin
          rename_b = rob_result[rat_tag[src_b][3:0]];
        end else if (commit_we && rat_tag[src_b] == rob_head) begin
          rename_b = commit_data;
        end else begin
          need_b = 1'b1;
        end
      end else if (previous2_rd == src_b) begin
        rename_b = previous2_value;
      end else if (previous_rd == src_b) begin
        rename_b = previous_value;
      end
    end
  end

  // Resolve the second source pair before updating either rename mapping.
  always @(*) begin : p_resolve_partner
    rename2_a = '0;
    need2_a   = 1'b0;
    if (rf_pair) begin
      rename2_a = rf_srcv1[1];
      if (src2_a == 0) begin
        rename2_a = '0;
      end else if (rat_valid[src2_a]) begin
        if (wb_valid && rat_tag[src2_a] == wb_tag) begin
          rename2_a = wb_r;
        end else if (fast_publish && rat_tag[src2_a] == fast_wb_tag) begin
          rename2_a = fast_wb_data;
        end else if (rob_done[rat_tag[src2_a][3:0]] && rob_tag[rat_tag[src2_a][3:0]] == rat_tag[src2_a]) begin
          rename2_a = rob_result[rat_tag[src2_a][3:0]];
        end else if (commit_we && rat_tag[src2_a] == rob_head) begin
          rename2_a = commit_data;
        end else begin
          need2_a = 1'b1;
        end
      end else if (previous2_rd == src2_a) begin
        rename2_a = previous2_value;
      end else if (previous_rd == src2_a) begin
        rename2_a = previous_value;
      end
    end
    rename2_b = {{XLEN - 12{rf2_instr[31]}}, rf2_instr[31:20]};
    need2_b   = 1'b0;
    if (rf_pair && rf2_instr[5]) begin
      rename2_b = rf_srcv2[1];
      if (src2_b == 0) begin
        rename2_b = '0;
      end else if (rat_valid[src2_b]) begin
        if (wb_valid && rat_tag[src2_b] == wb_tag) begin
          rename2_b = wb_r;
        end else if (fast_publish && rat_tag[src2_b] == fast_wb_tag) begin
          rename2_b = fast_wb_data;
        end else if (rob_done[rat_tag[src2_b][3:0]] && rob_tag[rat_tag[src2_b][3:0]] == rat_tag[src2_b]) begin
          rename2_b = rob_result[rat_tag[src2_b][3:0]];
        end else if (commit_we && rat_tag[src2_b] == rob_head) begin
          rename2_b = commit_data;
        end else begin
          need2_b = 1'b1;
        end
      end else if (previous2_rd == src2_b) begin
        rename2_b = previous2_value;
      end else if (previous_rd == src2_b) begin
        rename2_b = previous_value;
      end
    end
  end

  // The main path serves the oldest unissued operation. The LSU and PFPU own the
  // head exclusively through COMMIT. No memory request can pass an older fault.
  assign sch_pc = sch_valid ? rob_pc[issue_idx] : '0;

  // Read the next instruction at the DIS/SCH boundary, before ALU decode.
  // DIS cannot expose a slot on its allocation edge. Operand wakeups may
  // still update the ROB during a stall, so only the immutable word is held.
  always @(posedge clk or negedge rstn) begin : p_schedule_word
    // Keep the wrap bit for the empty-queue comparison.
    logic [4:0] next_head;
    if (!rstn) begin
      sch_instr <= ILEN'(32'h13);
    end else begin
      next_head = sch_head;
      if (sch_issue || sch_skip) begin
        next_head = sch_head + (issue_pair ? 5'd2 : 5'd1);
      end
      if (frontend_flush || (next_head == dis_tail && !dis_valid)) begin
        sch_instr <= ILEN'(32'h13);
      end else begin
        sch_instr <= ILEN'(rob_instr[next_head[3:0]]);
      end
    end
  end

  assign sch_prediction = sch_valid ? rob_predict[issue_idx] : '0;
  assign sch_a = rob_a[issue_idx];
  assign sch_b = rob_b[issue_idx];
  assign sch_faulted = sch_valid && (|rob_fault[issue_idx]);
  assign sch_exclusive = sch_faulted || exclusive(sch_instr[31:0]);
  assign sch_issue = sch_valid && !sch_skip && !step_busy &&
    (!rob_memory[issue_idx] || (mq_match && !memory_owned && sch_head == rob_head)) && !wait_a[issue_idx] &&
    !wait_b[issue_idx] && !exclusive_busy && (!sch_exclusive || sch_head == rob_head) && !frontend_flush && !irq_hold &&
    !ex_stall && !du_stall && !commit_trap;
  assign issue_bubble = !sch_issue || sch_faulted;
  assign sch_fault = sch_issue ? rob_fault[issue_idx] : '0;

  // WB deposits results. Only the completed, matching head publishes state.
  assign head_ready = !pipeline_redirect && !du_flush && !rob_empty && rob_done[head_idx] &&
    rob_tag[head_idx] == rob_head && !(irq_hold && fast_taken[head_idx] && !primary_active);
  assign commit_exception = head_ready ? rob_fault[head_idx] : '0;
  assign commit_trap = |commit_exception;
  assign commit_valid = head_ready && !commit_trap;
  assign commit_pc = head_ready ? rob_pc[head_idx] : '0;
  assign commit_instr = head_ready ? rob_instr[head_idx] : 32'h13;
  assign commit_raw = head_ready ? rob_raw[head_idx] : '0;
  assign commit_short = head_ready && HAS_RVC && commit_raw[1:0] != 2'b11;
  assign commit_badaddr = head_ready ? rob_badaddr[head_idx] : '0;
  assign commit_we = commit_valid && rob_we[head_idx] && (|commit_instr[11:7]) && !du_we_rf;
  assign commit_rd = commit_we ? commit_instr[11:7] : '0;
  assign commit_data = commit_we ? rob_result[head_idx] : '0;
  // Two retirements require two distinct live, completed and non-faulting slots.
  assign head2_tag = rob_head + 1'b1;
  assign head2_idx = head2_tag[3:0];
  assign commit2_valid = commit_we && pair_issued[head_idx] && !step_mode && rob_count >= 2 &&
    rob_tag[head2_idx] == head2_tag && rob_done[head2_idx] && rob_we[head2_idx] && !(|rob_fault[head2_idx]);
  assign commit2_order = commit_order + 1'b1;
  assign commit2_pc = commit2_valid ? rob_pc[head2_idx] : '0;
  assign commit2_instr = commit2_valid ? rob_instr[head2_idx] : 32'h13;
  assign commit2_raw = commit2_valid ? rob_raw[head2_idx] : '0;
  assign commit2_we = commit2_valid;
  assign commit2_rd = commit2_instr[11:7];
  assign commit2_data = commit2_valid ? rob_result[head2_idx] : '0;
  assign return_commit = commit_valid && (commit_instr == 32'h30200073 || commit_instr == 32'h10200073);
  assign older_busy = !return_commit && (ex_valid || mem_valid || wb_valid || head_ready || ex_stall || memory_request);
  assign restart_pc = !rob_empty ? rob_pc[head_idx] : rf_valid ? rf_pc : id_occupied ? id_pc : if_pc;
  assign state_empty = rob_empty && !rf_valid && !id_occupied && if_bubble;

  // Issued identities travel with the units through multicycle and memory waits.
  always @(posedge clk or negedge rstn) begin : p_pipeline_tags
    if (!rstn) begin
      ex_valid       <= 1'b0;
      mem_valid      <= 1'b0;
      wb_valid       <= 1'b0;
      exclusive_busy <= 1'b0;
      previous_rd    <= '0;
      previous2_rd   <= '0;
    end else if (pipeline_redirect || du_flush) begin
      ex_valid       <= 1'b0;
      mem_valid      <= 1'b0;
      wb_valid       <= 1'b0;
      exclusive_busy <= 1'b0;
      previous_rd    <= '0;
      previous2_rd   <= '0;
    end else begin
      previous_rd     <= commit_rd;
      previous2_rd    <= commit2_rd;
      previous2_value <= commit2_data;
      previous_value  <= commit_data;
      if (!ex_stall) begin
        ex_valid <= sch_issue;
        ex_tag   <= sch_head;
      end
      if (!wb_stall) begin
        mem_valid <= ex_valid && !ex_stall;
        mem_tag   <= ex_tag;
      end
      wb_valid <= mem_valid && !wb_stall;
      wb_tag   <= mem_tag;
      if (sch_issue && sch_exclusive) begin
        exclusive_busy <= 1'b1;
      end else if (head_ready) begin
        exclusive_busy <= 1'b0;
      end
    end
  end

  // Register eligibility at issue. Only fault-free, single-cycle integer
  // producers may wake consumers early. WB still owns ROB completion.
  always @(posedge clk) begin : p_forward_class
    if (!ex_stall) begin
      forward_integer <= fast_capable[issue_idx];
    end
  end

  // Only live tag matches wake operands. A newer WAW mapping survives retirement.
  always @(posedge clk or negedge rstn) begin : p_rob
    if (!rstn) begin
      rob_head     <= '0;
      ren_tail     <= '0;
      dis_tail     <= '0;
      sch_head     <= '0;
      rat_valid    <= '0;
      rob_done     <= '0;
      commit_order <= '0;
    end else if (pipeline_redirect || du_flush) begin
      rob_head  <= ren_tail;
      sch_head  <= ren_tail;
      dis_tail  <= ren_tail;
      rat_valid <= '0;
      rob_done  <= '0;
    end else begin
      if (commit_valid) begin
        rob_head           <= rob_head + (commit2_valid ? 5'd2 : 5'd1);
        rob_done[head_idx] <= 1'b0;
        commit_order       <= commit_order + (commit2_valid ? 64'd2 : 64'd1);
        if (commit2_valid) begin
          rob_done[head2_idx] <= 1'b0;
          if (rat_tag[commit2_rd] == head2_tag) begin
            rat_valid[commit2_rd] <= 1'b0;
          end
        end
        if (commit_we && rat_tag[commit_rd] == rob_head) begin
          rat_valid[commit_rd] <= 1'b0;
        end
      end
      // Only a matching live producer can replace a pending operand.
      // Compare all five tag bits so reuse after wrap cannot wake a stale slot.
      if (ex_valid && forward_integer && !ex_bubble && !ex_stall && !(|ex_exception)) begin
        for (integer entry = 0; entry < 16; entry = entry + 1) begin
          if (wait_a[entry] && producer_a[entry] == ex_tag) begin
            rob_a[entry]  <= ex_r;
            wait_a[entry] <= 1'b0;
          end
          if (wait_b[entry] && producer_b[entry] == ex_tag) begin
            rob_b[entry]  <= ex_r;
            wait_b[entry] <= 1'b0;
          end
        end
      end
      if (wb_valid && rob_tag[wb_idx] == wb_tag) begin
        rob_done[wb_idx]    <= 1'b1;
        rob_result[wb_idx]  <= wb_r;
        rob_we[wb_idx]      <= wb_we[0];
        rob_badaddr[wb_idx] <= wb_badaddr;
        rob_fault[wb_idx]   <= wb_exception;
        for (integer slot = 0; slot < 16; slot = slot + 1) begin
          if (wait_a[slot] && producer_a[slot] == wb_tag) begin
            rob_a[slot]  <= wb_r;
            wait_a[slot] <= 1'b0;
          end
          if (wait_b[slot] && producer_b[slot] == wb_tag) begin
            rob_b[slot]  <= wb_r;
            wait_b[slot] <= 1'b0;
          end
        end
      end
      if (fast_publish) begin
        rob_done[fast_wb_tag[3:0]]    <= 1'b1;
        rob_result[fast_wb_tag[3:0]]  <= fast_wb_data;
        rob_we[fast_wb_tag[3:0]]      <= 1'b1;
        rob_badaddr[fast_wb_tag[3:0]] <= '0;
        for (integer consumer = 0; consumer < 16; consumer = consumer + 1) begin
          if (wait_a[consumer] && producer_a[consumer] == fast_wb_tag) begin
            rob_a[consumer]  <= fast_wb_data;
            wait_a[consumer] <= 1'b0;
          end
          if (wait_b[consumer] && producer_b[consumer] == fast_wb_tag) begin
            rob_b[consumer]  <= fast_wb_data;
            wait_b[consumer] <= 1'b0;
          end
        end
      end
      if (bu_flush) begin
        // Control transfers issue only at the head. Preserve a JALR link.
        ren_tail  <= sch_head;
        dis_tail  <= sch_head;
        rat_valid <= '0;
        if (ex_valid && writes_x(ex_instr[31:0]) && (|ex_instr[11:7])) begin
          rat_valid[ex_instr[11:7]] <= 1'b1;
          rat_tag[ex_instr[11:7]]   <= ex_tag;
        end
      end else begin
        if (sch_issue || sch_skip) begin
          sch_head <= sch_head + (issue_pair ? 5'd2 : 5'd1);
          if (issue_pair) begin
            pair_issued[issue_idx] <= 1'b1;
          end
        end
        if (dis_valid) begin
          dis_tail <= dis_tail + (dis_pair ? 5'd2 : 5'd1);
        end
        if (ren_valid) begin
          ren_tail               <= ren_tail + (ren_pair ? 5'd2 : 5'd1);
          rob_pair[alloc_idx]    <= ren_pair;
          pair_issued[alloc_idx] <= 1'b0;
          if (ren_pair) begin
            rob_pair[alloc2_idx]    <= 1'b0;
            pair_issued[alloc2_idx] <= 1'b0;
            rob_tag[alloc2_idx]     <= alloc2_tag;
            rob_pc[alloc2_idx]      <= rf2_pc;
            rob_instr[alloc2_idx]   <= rf2_instr;
            rob_raw[alloc2_idx]     <= rf2_raw;
            rob_predict[alloc2_idx] <= '0;
            rob_fault[alloc2_idx]   <= '0;
            rob_done[alloc2_idx]    <= 1'b0;
            rob_a[alloc2_idx]       <= rename2_a;
            rob_b[alloc2_idx]       <= rename2_b;
            producer_a[alloc2_idx]  <= rat_tag[src2_a];
            producer_b[alloc2_idx]  <= rat_tag[src2_b];
            wait_a[alloc2_idx]      <= need2_a;
            wait_b[alloc2_idx]      <= need2_b;
            rat_valid[ren2_rd]      <= 1'b1;
            rat_tag[ren2_rd]        <= alloc2_tag;
          end
          rob_tag[alloc_idx]     <= ren_tail;
          rob_pc[alloc_idx]      <= rf_pc;
          rob_instr[alloc_idx]   <= rf_instr;
          rob_raw[alloc_idx]     <= rf_raw;
          rob_predict[alloc_idx] <= rf_predict;
          rob_fault[alloc_idx]   <= rf_fault;
          rob_done[alloc_idx]    <= 1'b0;
          rob_a[alloc_idx]       <= rename_a;
          rob_b[alloc_idx]       <= rename_b;
          producer_a[alloc_idx]  <= rat_tag[src_a];
          producer_b[alloc_idx]  <= rat_tag[src_b];
          wait_a[alloc_idx]      <= need_a;
          wait_b[alloc_idx]      <= need_b;
          if (ren_writes) begin
            rat_valid[ren_rd] <= 1'b1;
            rat_tag[ren_rd]   <= ren_tail;
          end
        end
      end
    end
  end

  // Keep the address of the read port available during operand capture.
  // Only an accepted, nonfaulting write may update CSRs or debug triggers.
  assign
    commit_csr_we = commit_valid && csr_pending && !du_we_csr && commit_instr[6:0] == 7'h73 && (|commit_instr[14:12]);
  assign state_csr_addr = csr_pending ? pending_csr_addr : ex_csr_reg;

  // Hold the CSR result from issue until retirement or cancellation by a trap.
  always @(posedge clk or negedge rstn) begin : p_csr_pending
    if (!rstn) begin
      pending_csr_addr <= '0;
      csr_pending      <= 1'b0;
      pending_csr_data <= '0;
    end else if (frontend_flush || commit_trap || commit_csr_we) begin
      csr_pending <= 1'b0;
    end else if (!issue_bubble && !ex_stall && sch_instr[6:0] == 7'h73 && (|sch_instr[14:12])) begin
      pending_csr_addr <= ex_csr_reg;
      csr_pending      <= ex_csr_we;
      pending_csr_data <= ex_csr_wval;
    end
  end

  // Update address-trigger configuration on machine-mode CSR writes.
  always @(posedge clk or negedge rstn) begin : p_address_trigger
    if (!rstn) begin
      trigger_address <= '0;
      trigger_config  <= '0;
    end else if (commit_csr_we && st_prv == 3) begin
      case (state_csr_addr)
        12'h7a1: begin
          trigger_config <= pending_csr_data[XLEN-1-:4] == 2 ?
            {4'h2, {(XLEN - 11) {1'b0}}, pending_csr_data[6], 3'b000, pending_csr_data[2:0]} : '0;
        end
        12'h7a2: begin
          trigger_address <= pending_csr_data;
        end
        default: begin
        end
      endcase
    end
  end

  // Instruction Fetch
  //
  // Calculate next Program Counter
  // Fetch next instruction

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Transfer parcel faults and fetch data into instruction decode.
  pu_riscv_if #(
    .XLEN(XLEN),
    .ILEN(128),

    .PC_INIT          (PC_INIT),
    .PACK_RAW         (1),
    .PREDICTOR_ENABLED(HAS_BPU),
    .HAS_RVC          (HAS_RVC),
    .PARCEL_SIZE      (PARCEL_SIZE),
    .EXCEPTION_SIZE   (EXCEPTION_SIZE)
  ) u_if_unit (
    .rstn                (rstn),
    .clk                 (clk),
    .id_stall            (bp_hold),
    .if_stall_nxt_pc     (if_stall_nxt_pc),
    .if_parcel           (if_parcel),
    .if_parcel_pc        (if_parcel_pc),
    .if_parcel_valid     (if_parcel_valid),
    .if_parcel_misaligned(if_parcel_misaligned),
    .if_parcel_page_fault(if_parcel_page_fault),
    .if_parcel_error     (if_parcel_error === 1'b1),
    .if_instr            (bp_packet),
    .if_bubble           (bp_empty),
    .if_exception        (bp_fault),
    .bp_bp_predict       (bp_bp_predict),
    .if_bp_predict       (bp_prediction),
    .bu_flush            (bu_flush),
    .st_flush            (pipeline_redirect),
    .du_flush            (du_flush),
    .bu_nxt_pc           (bu_nxt_pc),
    .st_nxt_pc           (redirect_pc),
    .if_nxt_pc           (if_nxt_pc),
    .if_stall            (if_stall),
    .if_flush            (if_flush),
    .if_pc               (bp_pc)
  );

  // Instruction Decoder
  //
  // Data from RF/ROB is available here

  pu_riscv_id #(
    .HAS_RVA  (HAS_RVA),
    .HAS_RVM  (HAS_RVM),
    .HAS_USER (HAS_USER),
    .HAS_SUPER(HAS_SUPER),
    .XLEN     (XLEN),
    .ILEN     (ILEN),

    .EXCEPTION_SIZE(EXCEPTION_SIZE)
  ) u_id_unit (
    .rstn         (rstn),
    .clk          (clk),
    .id_stall     (id_stall),
    .ex_stall     (decode_hold),
    .du_stall     (du_stall),
    .bu_flush     (bu_flush),
    .st_flush     (pipeline_redirect),
    .du_flush     (du_flush),
    .bu_nxt_pc    (bu_nxt_pc),
    .st_nxt_pc    (redirect_pc),
    .if_pc        (if_pc),
    .id_pc        (id_pc),
    .if_bp_predict(if_bp_predict),
    .id_bp_predict(id_bp_predict),
    .if_instr     (if_instr),
    .if_bubble    (if_bubble || decode_block),
    .id_instr     (id_instr),
    .id_bubble    (id_bubble),
    .ex_instr     (ex_instr),
    .ex_bubble    (ex_bubble),
    .mem_instr    (mem_instr),
    .mem_bubble   (mem_bubble),
    .wb_instr     (wb_instr),
    .wb_bubble    (1'b1),
    .if_exception (if_exception),
    .ex_exception (ex_exception),
    .mem_exception(mem_exception),
    .wb_exception (wb_exception),
    .id_exception (id_exception),
    .st_prv       (st_prv),
    .st_xlen      (st_xlen),
    .st_tvm       (st_tvm),
    .st_tw        (st_tw),
    .st_tsr       (st_tsr),
    .st_mcounteren(st_mcounteren),
    .st_scounteren(st_scounteren),

    .id_src1(),
    .id_src2(),

    .id_opa       (id_op_a),
    .id_opb       (id_op_b),
    .id_userf_opa (id_userf_op_a),
    .id_userf_opb (id_userf_op_b),
    .id_bypex_opa (id_bypex_op_a),
    .id_bypex_opb (id_bypex_op_b),
    .id_bypmem_opa(id_bypmem_op_a),
    .id_bypmem_opb(id_bypmem_op_b),
    .id_bypwb_opa (id_bypwb_op_a),
    .id_bypwb_opb (id_bypwb_op_b),
    .mem_r        (mem_r),
    .fp_control   (fp_control),
    .wb_r         (wb_r)
  );

  // Execution units
  pu_riscv_execution #(
    .XLEN(XLEN),
    .ILEN(ILEN),

    .EXCEPTION_SIZE(EXCEPTION_SIZE),
    .BP_GLOBAL_BITS(BP_GLOBAL_BITS),

    .HAS_RVC(HAS_RVC),
    .HAS_RVA(HAS_RVA),
    .HAS_RVM(HAS_RVM),

    .MULT_LATENCY(MULT_LATENCY),
    .HAS_FPU     (HAS_FPU),

    .DEFER_FP(1),
    .PC_INIT (PC_INIT)

  ) u_execution_unit (
    .fp_rm        (fp_control[2:0]),
    .fp_flags     (fp_flags),
    .fp_dirty     (fp_dirty),
    .du_we_frf    (du_we_frf),
    .du_faddr     (du_addr[4:0]),
    .du_frdata    (du_dati_frf),
    // Cancel a serialized operation locally. No response will arrive for a suppressed beat.
    .dmem_err     (response_err || data_match),
    .rstn         (rstn),
    .clk          (clk),
    .wb_stall     (wb_stall),
    .ex_stall     (ex_stall),
    .id_pc        (sch_pc),
    .ex_pc        (ex_pc),
    .bu_nxt_pc    (bu_nxt_pc),
    .bu_flush     (bu_flush),
    .bu_cacheflush(bu_cacheflush),
    .id_bp_predict(sch_prediction),
    .bu_bp_predict(bu_bp_predict),
    .bu_bp_history(bu_bp_history),
    .bu_bp_btaken (bu_bp_btaken),
    .bu_bp_update (bu_bp_update),
    .id_bubble    (issue_bubble),
    .id_instr     (sch_instr),
    .ex_bubble    (ex_bubble),
    .ex_instr     (ex_instr),
    .id_exception (sch_fault),
    .mem_exception(mem_exception),
    .wb_exception (wb_exception),
    .ex_exception (execute_exception),
    .id_userf_opa (1'b0),
    .id_userf_opb (1'b0),
    .id_bypex_opa (1'b0),
    .id_bypex_opb (1'b0),
    .id_bypmem_opa(1'b0),
    .id_bypmem_opb(1'b0),
    .id_bypwb_opa (1'b0),
    .id_bypwb_opb (1'b0),
    .id_opa       (sch_a),
    .id_opb       (sch_b),

    .rf_srcv1(rf_srcv1[0]),
    .rf_srcv2(rf_srcv2[0]),

    .ex_r           (ex_r),
    .mem_r          (mem_r),
    .wb_r           (wb_r),
    .ex_csr_reg     (ex_csr_reg),
    .ex_csr_wval    (ex_csr_wval),
    .ex_csr_we      (ex_csr_we),
    .st_prv         (st_prv),
    .st_xlen        (st_xlen),
    .st_flush       (pipeline_redirect),
    .st_csr_rval    (st_csr_rval),
    .dmem_adr       (dmem_adr),
    .dmem_d         (dmem_d),
    .dmem_req       (memory_request),
    .dmem_we        (dmem_we),
    .dmem_size      (dmem_size),
    .dmem_ack       (response_ack),
    .dmem_q         (response_q),
    .dmem_misaligned(response_misaligned),
    .dmem_page_fault(response_page_fault),
    .du_stall       (du_stall),
    .du_stall_dly   (du_stall_dly),
    .du_flush       (du_flush),
    .du_we_pc       (1'b0),
    .du_dato        (du_dato),
    .du_ie          (du_ie)
  );

  // Memory access
  pu_riscv_memory #(
    .XLEN(XLEN),
    .ILEN(ILEN),

    .EXCEPTION_SIZE(EXCEPTION_SIZE),

    .PC_INIT(PC_INIT)

  ) u_memory_unit (
    .rstn         (rstn),
    .clk          (clk),
    .wb_stall     (wb_stall),
    .ex_pc        (ex_pc),
    .mem_pc       (mem_pc),
    .ex_bubble    (ex_bubble | (|wb_exception)),
    .ex_instr     (ex_instr),
    .mem_bubble   (mem_bubble),
    .mem_instr    (mem_instr),
    .ex_exception (ex_exception),
    .wb_exception (wb_exception),
    .mem_exception(mem_exception),
    .ex_r         (ex_r),
    .dmem_adr     (dmem_adr),
    .mem_r        (mem_r),
    .mem_memadr   (mem_memadr)
  );

  // Memory acknowledge + Write Back unit
  pu_riscv_writeback #(
    .XLEN(XLEN),
    .ILEN(ILEN),

    .EXCEPTION_SIZE(EXCEPTION_SIZE),

    .PC_INIT(PC_INIT)

  ) u_wb_unit (
    .rst_ni           (rstn),
    .clk_i            (clk),
    .mem_pc_i         (mem_pc),
    .mem_instr_i      (mem_instr),
    .mem_bubble_i     (mem_bubble | (|wb_exception)),
    .mem_r_i          (mem_r),
    .mem_exception_i  ((|wb_exception) ? '0 : mem_exception),
    .mem_memadr_i     (mem_memadr),
    .wb_pc_o          (wb_pc),
    .wb_stall_o       (wb_stall),
    .wb_instr_o       (wb_instr),
    .wb_bubble_o      (wb_bubble),
    .wb_exception_o   (wb_exception),
    .wb_badaddr_o     (wb_badaddr),
    .dmem_ack_i       (response_ack),
    .dmem_err_i       (response_err),
    .dmem_q_i         (response_q),
    .dmem_misaligned_i(response_misaligned),
    .dmem_page_fault_i(response_page_fault),
    .wb_dst_o         (wb_dst),
    .wb_r_o           (wb_r),
    .wb_we_o          (wb_we)
  );

  assign rf_dst[1]  = commit2_rd;
  assign rf_dstv[1] = commit2_data;
  assign rf_we[1]   = commit2_we;
  assign rf_dst[0]  = commit_rd;
  assign rf_dstv[0] = commit_data;
  assign rf_we[0]   = commit_we;

  // Thread state
  pu_riscv_state #(
    .HAS_RVA  (HAS_RVA),
    .HAS_RVM  (HAS_RVM),
    .HAS_RVC  (HAS_RVC),
    .IS_RV32E (IS_RV32E),
    .XLEN     (XLEN),
    .PC_INIT  (PC_INIT),
    .HAS_FPU  (HAS_FPU),
    .HAS_MMU  (HAS_MMU),
    .HAS_USER (HAS_USER),
    .HAS_SUPER(HAS_SUPER),
    .HAS_HYPER(HAS_HYPER),

    .MNMIVEC_DEFAULT(MNMIVEC_DEFAULT),
    .MTVEC_DEFAULT  (MTVEC_DEFAULT),
    .HTVEC_DEFAULT  (HTVEC_DEFAULT),
    .STVEC_DEFAULT  (STVEC_DEFAULT),
    .UTVEC_DEFAULT  (UTVEC_DEFAULT),

    .JEDEC_BANK           (JEDEC_BANK),
    .JEDEC_MANUFACTURER_ID(JEDEC_MANUFACTURER_ID),

    .PMP_CNT(PMP_CNT),
    .HARTID (HARTID)
  ) u_cpu_state (
    .vm_context_o  (vm_context_o),
    .rstn          (rstn),
    .clk           (clk),
    .id_pc         (restart_pc),
    .id_bubble     (state_empty),
    .id_instr      (return_commit ? ILEN'(commit_instr) : '0),
    .id_stall      (older_busy),
    .irq_hold      (irq_hold),
    .trigger_enable(trigger_enable),
    .wb_second     (commit2_valid),
    .bu_flush      (bu_flush),
    .bu_nxt_pc     (bu_nxt_pc),
    .st_flush      (st_flush),
    .st_nxt_pc     (st_nxt_pc),
    .wb_pc         (commit_pc),
    .wb_bubble     (!commit_valid),
    .wb_instr      (ILEN'(commit_raw)),
    .wb_exception  (commit_exception),
    .wb_badaddr    (commit_badaddr),
    .st_interrupt  (st_interrupt),
    .st_prv        (st_prv),
    .st_xlen       (st_xlen),
    .st_tvm        (st_tvm),
    .st_tw         (st_tw),
    .st_tsr        (st_tsr),
    .st_mcounteren (st_mcounteren),
    .st_scounteren (st_scounteren),
    .st_pmpcfg     (st_pmpcfg),
    .st_pmpaddr    (st_pmpaddr),
    .ext_int       (ext_int),
    .ext_tint      (ext_tint),
    .ext_sint      (ext_sint),
    .ext_nmi       (ext_nmi),
    .ex_csr_reg    (state_csr_addr),
    .ex_csr_we     (commit_csr_we),
    .ex_csr_wval   (pending_csr_data),
    .st_csr_rval   (state_value),
    .du_stall      (du_stall),
    .du_flush      (du_flush),
    .du_we_csr     (du_we_csr),
    .du_dato       (du_dato),
    .du_addr       (du_addr),
    .du_ie         (du_ie),
    .fp_control    (fp_control),
    .fp_flags      (fp_flags),
    .fp_dirty      (fp_dirty),
    .du_exceptions (du_exceptions)
  );

  // Integer Register File
  pu_riscv_rf #(
    .XLEN(XLEN),

    .AR_BITS(AR_BITS),

    .RDPORTS(RDPORTS),
    .WRPORTS(WRPORTS)
  ) u_rf_unit (
    .rstn      (rstn),
    .clk       (clk),
    .rf_src1   (rf_src1),
    .rf_src2   (rf_src2),
    .rf_srcv1  (rf_srcv1),
    .rf_srcv2  (rf_srcv2),
    .rf_dst    (rf_dst),
    .rf_dstv   (rf_dstv),
    .rf_we     (rf_we),
    .du_stall  (du_stall),
    .du_we_rf  (du_we_rf),
    .du_dato   (du_dato),
    .du_dati_rf(du_dati_rf),
    .du_addr   (du_addr)
  );

  // Branch Prediction Unit

  // Get Branch Prediction for Next Program Counter
  generate
    // Disable branch prediction.
    if (HAS_BPU == 0) begin : gen_without_bpu
      assign bp_bp_predict = 2'b00;
    end else begin : gen_with_bpu  // Instantiate the configured branch predictor.
      // Preserve the RAM address selected at lookup across FIFO, RF and ROB waits.
      localparam KEY_BITS = BP_GLOBAL_BITS + BP_LOCAL_BITS;
      // Carry the index through each queue slot until its branch issues.
      wire  [KEY_BITS+1:0] prediction;
      // Register each key at the same queue index as its instruction.
      logic [KEY_BITS-1:0] packet_key;
      logic [KEY_BITS-1:0] fetch_key   [ 0:3];
      logic [KEY_BITS-1:0] decoded_key;
      logic [KEY_BITS-1:0] rf_key;
      logic [KEY_BITS-1:0] rob_key     [0:15];
      logic [KEY_BITS-1:0] update_key;
      assign bp_bp_predict = prediction[1:0];
      // Advance the tag only when its associated instruction moves.
      always @(posedge clk) begin : p_branch_key
        if (!bp_hold) begin
          packet_key <= prediction[KEY_BITS+1:2];
        end
        if (fetch_push) begin
          fetch_key[fetch_write] <= packet_key;
        end
        if (decode_take) begin
          decoded_key <= fetch_key[fetch_read];
        end
        if (!decode_hold) begin
          rf_key <= decoded_key;
        end
        if (ren_valid) begin
          rob_key[alloc_idx] <= rf_key;
        end
        if (sch_issue) begin
          update_key <= rob_key[issue_idx];
        end
      end
      // Only a live, resolved primary instruction may train the predictor.
      pu_riscv_bp #(
        .XLEN    (XLEN),
        .KEY_BITS(KEY_BITS),

        .BP_GLOBAL_BITS   (BP_GLOBAL_BITS),
        .BP_LOCAL_BITS    (BP_LOCAL_BITS),
        .BP_LOCAL_BITS_LSB(BP_LOCAL_BITS_LSB),

        .TECHNOLOGY(TECHNOLOGY),

        .PC_INIT(PC_INIT)
      ) u_bp_unit (
        .rst_ni(rstn),
        .clk_i (clk),

        .id_stall_i     (bp_hold),
        .if_parcel_pc_i (if_parcel_pc),
        .bp_bp_predict_o(prediction),

        .ex_pc_i        (ex_pc),
        .bu_bp_history_i(bu_bp_history),
        .bu_bp_predict_i({update_key, bu_bp_predict}),                                 // prediction bits for branch
        .bu_bp_btaken_i (bu_bp_btaken),
        .bu_bp_update_i (bu_bp_update && ex_valid && !pipeline_redirect && !du_flush)
      );
    end
  endgenerate

  // Debug Unit
  pu_riscv_du #(
    .XLEN(XLEN),
    .PLEN(PLEN),
    .ILEN(ILEN),

    .EXCEPTION_SIZE(EXCEPTION_SIZE),

    .DU_ADDR_SIZE   (DU_ADDR_SIZE),
    .MAX_BREAKPOINTS(MAX_BREAKPOINTS),

    .BREAKPOINTS(BREAKPOINTS)
  ) u_du_unit (
    .rstn         (rstn),
    .clk          (clk),
    .dbg_stall    (dbg_stall),
    .dbg_strb     (debug_access),
    .dbg_we       (dbg_we),
    .dbg_addr     (dbg_addr),
    .dbg_dati     (dbg_dati),
    .dbg_dato     (dbg_dato),
    .dbg_ack      (dbg_ack),
    .dbg_bp       (dbg_bp),
    .du_stall     (du_stall),
    .du_stall_dly (du_stall_dly),
    .du_flush     (du_flush),
    .du_we_rf     (du_we_rf),
    .du_we_frf    (du_we_frf),
    .du_we_csr    (du_we_csr),
    .du_we_pc     (du_we_pc),
    .du_addr      (du_addr),
    .du_dato      (du_dato),
    .du_ie        (du_ie),
    .du_dati_rf   (du_dati_rf),
    .du_dati_frf  (du_dati_frf),
    .st_csr_rval  (st_csr_rval),
    .if_pc        (commit_pc),
    .id_pc        (restart_pc),
    .ex_pc        (debug_pc),
    .bu_nxt_pc    (bu_nxt_pc),
    .bu_flush     (bu_flush),
    .st_flush     (st_flush),
    .if_instr     (debug_instr),
    .mem_instr    (mem_instr),
    .if_bubble    (!commit_valid),
    .mem_bubble   (mem_bubble),
    .mem_exception(mem_exception),
    .mem_memadr   (mem_memadr),
    .dmem_ack     (response_ack),
    .ex_stall     (ex_stall),
    .du_exceptions(debug_events)
  );
endmodule
