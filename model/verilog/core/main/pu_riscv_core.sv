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
  parameter WRPORTS = 1;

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
  // Single issue uses only the first integer register read pair.
  generate
    // Prevent unconnected address bits on unused read ports.
    for (genvar port_index = 1; port_index < RDPORTS; port_index = port_index + 1) begin : gen_spare_read_ports
      assign rf_src1[port_index] = '0;
      assign rf_src2[port_index] = '0;
    end
  endgenerate

  // Return CSR data, interrupt enables and exception status to the debugger.
  logic [XLEN           -1:0] du_dati_csr;
  logic [               31:0] du_ie;
  logic [               31:0] du_exceptions;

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
  // Stop accepting new work while older instructions and their memory responses retire.
  // A bubble never supplies its stale PC. Use the held fetch slot once ID is empty.
  wire                       older_busy;
  assign older_busy = ex_stall || wb_stall || !ex_bubble || !mem_bubble || !wb_bubble || memory_request ||
    (|id_exception) || (|ex_exception) || (|mem_exception) || (|wb_exception);
  // Freeze fetch during a request and discard only unissued operations.
  wire            fetch_hold = irq_hold && !if_bubble && !bu_flush;
  wire            issue_bubble = id_bubble || (irq_hold && !older_busy);
  wire [XLEN-1:0] restart_pc = id_bubble ? if_pc : id_pc;
  wire            trigger_active = st_prv == 2'b11 && trigger_enable && trigger_config[6];
  wire            fetch_match;
  assign fetch_match = trigger_active && trigger_config[2] && !if_bubble && if_pc == trigger_address;
  // The LSU issues integer, FP, atomic and block-zero beats on this same path.
  // Test both directions before the read phase of a read-modify-write AMO.
  wire atomic_rmw = ex_instr[6:0] == 7'h2f && ex_instr[31:27] != 5'b00010 && ex_instr[31:27] != 5'b00011;
  wire data_match;
  assign data_match = trigger_active && memory_request && dmem_adr == trigger_address &&
    ((dmem_we || atomic_rmw) && trigger_config[1] || !dmem_we && trigger_config[0]);
  assign if_exception = fetch_match ? EXCEPTION_SIZE'(8) : fetch_exception;
  assign ex_exception = data_match ? EXCEPTION_SIZE'(8) : execute_exception;
  // The WB fault becomes visible on the edge releasing a waiting load.
  assign dmem_req = memory_request && !data_match && !(|wb_exception);
  assign st_csr_rval = du_stall ? state_value : ex_csr_reg == 12'h7a0 ? '0 :
    ex_csr_reg == 12'h7a1 ? trigger_config : ex_csr_reg == 12'h7a2 ? trigger_address : state_value;

  // Update address-trigger configuration on machine-mode CSR writes.
  always @(posedge clk or negedge rstn) begin : p_address_trigger
    if (!rstn) begin
      trigger_address <= '0;
      trigger_config  <= '0;
    end else if (ex_csr_we && st_prv == 3) begin
      case (ex_csr_reg)
        12'h7a1: begin
          trigger_config <= ex_csr_wval[XLEN-1-:4] == 2 ?
            {4'h2, {(XLEN - 11) {1'b0}}, ex_csr_wval[6], 3'b000, ex_csr_wval[2:0]} : '0;
        end
        12'h7a2: begin
          trigger_address <= ex_csr_wval;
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
    .ILEN(ILEN),

    .HAS_RVC       (HAS_RVC),
    .PARCEL_SIZE   (PARCEL_SIZE),
    .EXCEPTION_SIZE(EXCEPTION_SIZE)
  ) u_if_unit (
    .rstn                (rstn),
    .clk                 (clk),
    .id_stall            (id_stall || fetch_hold),
    .if_stall_nxt_pc     (if_stall_nxt_pc),
    .if_parcel           (if_parcel),
    .if_parcel_pc        (if_parcel_pc),
    .if_parcel_valid     (if_parcel_valid),
    .if_parcel_misaligned(if_parcel_misaligned),
    .if_parcel_page_fault(if_parcel_page_fault),
    .if_parcel_error     (if_parcel_error === 1'b1),
    .if_instr            (if_instr),
    .if_bubble           (if_bubble),
    .if_exception        (fetch_exception),
    .bp_bp_predict       (bp_bp_predict),
    .if_bp_predict       (if_bp_predict),
    .bu_flush            (bu_flush),
    .st_flush            (st_flush),
    .du_flush            (du_flush),
    .bu_nxt_pc           (bu_nxt_pc),
    .st_nxt_pc           (st_nxt_pc),
    .if_nxt_pc           (if_nxt_pc),
    .if_stall            (if_stall),
    .if_flush            (if_flush),
    .if_pc               (if_pc)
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
    .ex_stall     (ex_stall),
    .du_stall     (du_stall),
    .bu_flush     (bu_flush),
    .st_flush     (st_flush),
    .du_flush     (du_flush),
    .bu_nxt_pc    (bu_nxt_pc),
    .st_nxt_pc    (st_nxt_pc),
    .if_pc        (if_pc),
    .id_pc        (id_pc),
    .if_bp_predict(if_bp_predict),
    .id_bp_predict(id_bp_predict),
    .if_instr     (if_instr),
    .if_bubble    (if_bubble || irq_hold),
    .id_instr     (id_instr),
    .id_bubble    (id_bubble),
    .ex_instr     (ex_instr),
    .ex_bubble    (ex_bubble),
    .mem_instr    (mem_instr),
    .mem_bubble   (mem_bubble),
    .wb_instr     (wb_instr),
    .wb_bubble    (wb_bubble),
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

    .id_src1(rf_src1[0]),
    .id_src2(rf_src2[0]),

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

    .PC_INIT(PC_INIT)

  ) u_execution_unit (
    .fp_rm        (fp_control[2:0]),
    .fp_flags     (fp_flags),
    .fp_dirty     (fp_dirty),
    .du_we_frf    (du_we_frf),
    .du_faddr     (du_addr[4:0]),
    .du_frdata    (du_dati_frf),
    // Cancel a serialized operation locally. No response will arrive for a suppressed beat.
    .dmem_err     (dmem_err || data_match),
    .rstn         (rstn),
    .clk          (clk),
    .wb_stall     (wb_stall),
    .ex_stall     (ex_stall),
    .id_pc        (id_pc),
    .ex_pc        (ex_pc),
    .bu_nxt_pc    (bu_nxt_pc),
    .bu_flush     (bu_flush),
    .bu_cacheflush(bu_cacheflush),
    .id_bp_predict(id_bp_predict),
    .bu_bp_predict(bu_bp_predict),
    .bu_bp_history(bu_bp_history),
    .bu_bp_btaken (bu_bp_btaken),
    .bu_bp_update (bu_bp_update),
    .id_bubble    (issue_bubble),
    .id_instr     (id_instr),
    .ex_bubble    (ex_bubble),
    .ex_instr     (ex_instr),
    .id_exception (id_exception),
    .mem_exception(mem_exception),
    .wb_exception (wb_exception),
    .ex_exception (execute_exception),
    .id_userf_opa (id_userf_op_a),
    .id_userf_opb (id_userf_op_b),
    .id_bypex_opa (id_bypex_op_a),
    .id_bypex_opb (id_bypex_op_b),
    .id_bypmem_opa(id_bypmem_op_a),
    .id_bypmem_opb(id_bypmem_op_b),
    .id_bypwb_opa (id_bypwb_op_a),
    .id_bypwb_opb (id_bypwb_op_b),
    .id_opa       (id_op_a),
    .id_opb       (id_op_b),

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
    .st_flush       (st_flush),
    .st_csr_rval    (st_csr_rval),
    .dmem_adr       (dmem_adr),
    .dmem_d         (dmem_d),
    .dmem_req       (memory_request),
    .dmem_we        (dmem_we),
    .dmem_size      (dmem_size),
    .dmem_ack       (dmem_ack),
    .dmem_q         (dmem_q),
    .dmem_misaligned(dmem_misaligned),
    .dmem_page_fault(dmem_page_fault),
    .du_stall       (du_stall),
    .du_stall_dly   (du_stall_dly),
    .du_flush       (du_flush),
    .du_we_pc       (du_we_pc),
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
    .dmem_ack_i       (dmem_ack),
    .dmem_err_i       (dmem_err),
    .dmem_q_i         (dmem_q),
    .dmem_misaligned_i(dmem_misaligned),
    .dmem_page_fault_i(dmem_page_fault),
    .wb_dst_o         (wb_dst),
    .wb_r_o           (wb_r),
    .wb_we_o          (wb_we)
  );

  assign rf_dst[0]  = wb_dst;
  assign rf_dstv[0] = wb_r;
  assign rf_we[0]   = wb_we;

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
    .id_bubble     (id_bubble && if_bubble),
    .id_instr      (id_bubble ? '0 : id_instr),
    .id_stall      (older_busy),
    .irq_hold      (irq_hold),
    .trigger_enable(trigger_enable),
    .bu_flush      (bu_flush),
    .bu_nxt_pc     (bu_nxt_pc),
    .st_flush      (st_flush),
    .st_nxt_pc     (st_nxt_pc),
    .wb_pc         (wb_pc),
    .wb_bubble     (wb_bubble | wb_stall),
    .wb_instr      (wb_instr),
    .wb_exception  (wb_exception),
    .wb_badaddr    (wb_badaddr),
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
    .ex_csr_reg    (ex_csr_reg),
    .ex_csr_we     (ex_csr_we),
    .ex_csr_wval   (ex_csr_wval),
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
      // Predict branch direction using fetch history.
      pu_riscv_bp #(
        .XLEN(XLEN),

        .BP_GLOBAL_BITS   (BP_GLOBAL_BITS),
        .BP_LOCAL_BITS    (BP_LOCAL_BITS),
        .BP_LOCAL_BITS_LSB(BP_LOCAL_BITS_LSB),

        .TECHNOLOGY(TECHNOLOGY),

        .PC_INIT(PC_INIT)
      ) u_bp_unit (
        .rst_ni(rstn),
        .clk_i (clk),

        .id_stall_i     (id_stall),
        .if_parcel_pc_i (if_parcel_pc),
        .bp_bp_predict_o(bp_bp_predict),

        .ex_pc_i        (ex_pc),
        .bu_bp_history_i(bu_bp_history),
        .bu_bp_predict_i(bu_bp_predict),  // prediction bits for branch
        .bu_bp_btaken_i (bu_bp_btaken),
        .bu_bp_update_i (bu_bp_update)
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
    .dbg_strb     (dbg_strb),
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
    .if_pc        (if_pc),
    .id_pc        (id_pc),
    .ex_pc        (ex_pc),
    .bu_nxt_pc    (bu_nxt_pc),
    .bu_flush     (bu_flush),
    .st_flush     (st_flush),
    .if_instr     (if_instr),
    .mem_instr    (mem_instr),
    .if_bubble    (if_bubble),
    .mem_bubble   (mem_bubble),
    .mem_exception(mem_exception),
    .mem_memadr   (mem_memadr),
    .dmem_ack     (dmem_ack),
    .ex_stall     (ex_stall),
    .du_exceptions(du_exceptions)
  );
endmodule
