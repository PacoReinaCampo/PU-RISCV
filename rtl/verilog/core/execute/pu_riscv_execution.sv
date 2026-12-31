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
//              Execution                                                     //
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

module pu_riscv_execution #(
  // Processor word size and associated interface widths.
  parameter XLEN           = 64,
  parameter ILEN           = 64,
  parameter EXCEPTION_SIZE = 16,
  parameter BP_GLOBAL_BITS = 2,
  parameter HAS_RVC        = 1,
  parameter HAS_RVA        = 1,
  parameter HAS_RVM        = 1,
  parameter HAS_FPU        = 1,
  parameter MULT_LATENCY   = 1,

  // Initial program counter and trap vector addresses.
  parameter [XLEN-1:0] PC_INIT  = 'h8000_0000,
  // The integrated scalar ROB commits one cycle after result writeback.
  parameter            DEFER_FP = 0
) (
  // Reset and clock inputs.
  input rstn,
  input clk,

  // Backpressure from the writeback stage.
  input  wb_stall,
  output ex_stall,

  // Program counter
  input      [XLEN          -1:0] id_pc,
  output reg [XLEN          -1:0] ex_pc,
  output reg [XLEN          -1:0] bu_nxt_pc,
  output                          bu_flush,
  output                          bu_cacheflush,
  input      [               1:0] id_bp_predict,
  output     [               1:0] bu_bp_predict,
  output     [BP_GLOBAL_BITS-1:0] bu_bp_history,
  output                          bu_bp_btaken,
  output                          bu_bp_update,

  // Instruction validity and decode information.
  input                           id_bubble,
  input      [ILEN          -1:0] id_instr,
  output                          ex_bubble,
  output reg [ILEN          -1:0] ex_instr,

  // Exceptions propagated from decode.
  input      [EXCEPTION_SIZE-1:0] id_exception,
  input      [EXCEPTION_SIZE-1:0] mem_exception,
  input      [EXCEPTION_SIZE-1:0] wb_exception,
  output reg [EXCEPTION_SIZE-1:0] ex_exception,

  // from ID
  input                      id_userf_opa,
  input                      id_userf_opb,
  input                      id_bypex_opa,
  input                      id_bypex_opb,
  input                      id_bypmem_opa,
  input                      id_bypmem_opb,
  input                      id_bypwb_opa,
  input                      id_bypwb_opb,
  input [XLEN          -1:0] id_opa,
  input [XLEN          -1:0] id_opb,

  // from RF
  input [XLEN-1:0] rf_srcv1,
  input [XLEN-1:0] rf_srcv2,

  // to MEM
  output reg [XLEN-1:0] ex_r,

  // Results forwarded from memory.
  input [XLEN-1:0] mem_r,
  input [XLEN-1:0] wb_r,

  // To State
  output [    11:0] ex_csr_reg,
  output [XLEN-1:0] ex_csr_wval,
  output            ex_csr_we,

  // From State
  input [     1:0] st_prv,
  input [     1:0] st_xlen,
  input            st_flush,
  input [XLEN-1:0] st_csr_rval,

  // To DCACHE/Memory
  output [XLEN-1:0] dmem_adr,
  output [XLEN-1:0] dmem_d,
  output            dmem_req,
  output            dmem_we,
  output [     2:0] dmem_size,
  input             dmem_ack,
  input  [XLEN-1:0] dmem_q,
  input             dmem_misaligned,
  input             dmem_page_fault,

  // Debug Unit
  input             du_stall,
  input             du_stall_dly,
  input             du_flush,
  input             du_we_pc,
  input  [XLEN-1:0] du_dato,
  input  [    31:0] du_ie,
  input             dmem_err,
  input  [     2:0] fp_rm,
  output [     4:0] fp_flags,
  output            fp_dirty,
  input             du_we_frf,
  input  [     4:0] du_faddr,
  output [XLEN-1:0] du_frdata
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // The RISC-V register file is always FLEN=64, independent of XLEN.

  // The five exception flags accompany the 64-bit register payload.
  wire  [68:0] fp_result;
  wire         fp_busy;
  // A valid operation can retire only after the iterative path releases the pipeline.
  logic        fp_valid;
  // Couple the split load and store payloads to the floating-point register bank.
  wire  [63:0] fp_load_data;
  wire  [63:0] fp_store_data;
  wire         fp_issue;
  assign fp_issue = !id_bubble && (id_instr[6:0] == 7'h53 || id_instr[6:0] == 7'h43 || id_instr[6:0] == 7'h47 ||
                                   id_instr[6:0] == 7'h4b || id_instr[6:0] == 7'h4f);
  // Route comparisons, classification, moves and integer conversions to the integer file.
  wire fp_integer;
  assign
    fp_integer = ex_instr[6:0] == 7'h53 && (ex_instr[31:27] == 20 || ex_instr[31:27] == 24 || ex_instr[31:27] == 28);

  // Preserve the serialized FP result while its instruction crosses MEM and WB.
  // The validity bits move on the same edges as the integer retirement slot.
  logic            fp_mem_valid;
  logic            fp_wb_valid;
  logic            fp_retire_valid;
  logic            fp_pending_write;
  logic [     4:0] fp_pending_flags;
  logic [     4:0] fp_commit_rd;
  logic [    63:0] fp_commit_data;
  logic [XLEN-1:0] fp_commit_pc;
  // Qualify the FP register write with the retired operation and its saved write intent.
  wire             fp_commit_write;

  // Operand generation
  logic [XLEN-1:0] op_a;
  logic [XLEN-1:0] op_b;

  // Arithmetic result and completion signals.
  logic [XLEN-1:0] alu_r;
  logic [XLEN-1:0] lsu_r;
  logic [XLEN-1:0] mul_r;
  logic [XLEN-1:0] div_r;

  // Pipeline Bubbles
  logic alu_bubble;
  logic lsu_bubble;
  logic mul_bubble;
  logic div_bubble;

  // Pipeline stalls
  logic lsu_stall;
  logic mul_stall;
  logic div_stall;

  // Branch unit exception status.
  logic [EXCEPTION_SIZE-1:0] bu_exception;
  logic [EXCEPTION_SIZE-1:0] lsu_exception;
  // Cancel an LR reservation at a precise context boundary using the LSU kill input.
  wire                       translation_change;
  assign translation_change = !id_bubble && !ex_stall && id_instr[6:0] == 7'h73 &&
    ((id_instr[31:25] == 7'h09 && id_instr[14:12] == 0) || id_instr[31:20] == 12'h180);
  // Reuse the LSU cancellation path for redirects and translation changes.
  wire  [EXCEPTION_SIZE-1:0] lsu_cancel = wb_exception | EXCEPTION_SIZE'(st_flush || du_flush || translation_change);
  // Keep the branch exception independent of the reservation cancellation.
  logic [EXCEPTION_SIZE-1:0] branch_exception;

  // The decode interlock drains older instructions before any floating-point update.
  wire fp_load = !lsu_bubble && ex_instr[6:0] == 7'h07;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Program Counter
  always @(posedge clk, negedge rstn) begin : p_ex_pc
    if (!rstn) begin
      ex_pc <= PC_INIT;
    end else if (!ex_stall && !du_stall) begin
      ex_pc <= id_pc;  // stall during DBG to retain PPC
    end
  end

  // Retain the instruction in the execution stage.
  always @(posedge clk) begin : p_ex_instr
    if (!ex_stall) begin
      ex_instr <= id_instr;
    end
  end

  // Bypasses

  // Ignore the bypasses during dbg_stall, use register-file instead
  // use du_stall_dly, because this is combinatorial
  // When the pipeline is longer than the time for the debugger to access the system, this fails
  always @(*) begin : p_op_a
    casex ({
      id_userf_opa, id_bypwb_opa, id_bypmem_opa, id_bypex_opa
    })
      4'b???1: begin
        op_a = du_stall_dly ? rf_srcv1 : ex_r;
      end
      4'b??10: begin
        op_a = du_stall_dly ? rf_srcv1 : mem_r;
      end
      4'b?100: begin
        op_a = du_stall_dly ? rf_srcv1 : wb_r;
      end
      4'b1000: begin
        op_a = rf_srcv1;
      end
      default: begin
        op_a = id_opa;
      end
    endcase
  end

  // Select the second operand from forwarded or decoded data.
  always @(*) begin : p_op_b
    casex ({
      id_userf_opb, id_bypwb_opb, id_bypmem_opb, id_bypex_opb
    })
      4'b???1: begin
        op_b = du_stall_dly ? rf_srcv2 : ex_r;
      end
      4'b??10: begin
        op_b = du_stall_dly ? rf_srcv2 : mem_r;
      end
      4'b?100: begin
        op_b = du_stall_dly ? rf_srcv2 : wb_r;
      end
      4'b1000: begin
        op_b = rf_srcv2;
      end
      default: begin
        op_b = id_opb;
      end
    endcase
  end

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  generate
    // Allocate the arithmetic and register datapath only when requested.
    if (HAS_FPU) begin : gen_floating
      //////////////////////////////////////////////////////////////////////////
      // Signals
      //////////////////////////////////////////////////////////////////////////
      // Each floating-point register holds the full boxed operand at either XLEN.
      logic [63:0] fp_registers        [0:31];
      // A single launch pulse precedes the wait for the registered response.
      logic        request_valid;
      logic        response_pending;
      logic [68:0] response_data;
      // The PFPU returns five exception flags above the 64-bit result.
      wire         unit_busy;
      wire  [68:0] unit_result;
      // The saved instruction, operands and rounding mode remain stable throughout execution.
      logic [31:0] request_instruction;
      logic [63:0] request_a;
      logic [63:0] request_b;
      logic [63:0] request_c;
      logic [63:0] request_integer;
      logic [ 2:0] request_mode;

      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      assign fp_store_data = fp_registers[id_instr[24:20]];
      assign du_frdata     = fp_registers[du_faddr][XLEN-1:0];
      assign fp_busy       = request_valid || response_pending;
      assign fp_result     = response_data;

      // Sample all sources on the same ID advance. Memory protection may
      // block admission but never drives normalization or fused arithmetic.
      always @(posedge clk) begin : p_floating_payload
        if (fp_issue && !ex_stall) begin
          request_instruction <= id_instr[31:0];
          request_a           <= fp_registers[id_instr[19:15]];
          request_b           <= fp_registers[id_instr[24:20]];
          request_c           <= fp_registers[id_instr[31:27]];
          request_integer     <= {{64 - XLEN{1'b0}}, op_a};
          request_mode        <= fp_rm;
        end
      end

      // Launch once, then hold EX until the rounded data and flags are
      // registered. Downstream backpressure cannot replay the operation.
      always @(posedge clk or negedge rstn) begin : p_floating_transaction
        if (!rstn) begin
          request_valid    <= 1'b0;
          response_pending <= 1'b0;
          response_data    <= '0;
        end else begin
          request_valid <= fp_issue && !ex_stall;
          if (request_valid) begin
            response_pending <= 1'b1;
          end else if (response_pending && !unit_busy) begin
            response_data    <= unit_result;
            response_pending <= 1'b0;
          end
        end
      end

      //////////////////////////////////////////////////////////////////////////
      // Instances
      //////////////////////////////////////////////////////////////////////////
      // Drive the arithmetic unit exclusively from the registered request.
      pu_riscv_pfpu64_top u_floating (
        .clk          (clk),
        .rstn         (rstn),
        .issue_i      (request_valid),
        .instruction_i(request_instruction),
        .a_i          (request_a),
        .b_i          (request_b),
        .c_i          (request_c),
        .integer_i    (request_integer),
        .frm_i        (request_mode),
        .busy_o       (unit_busy),
        .result_o     (unit_result)
      );

      // Debug writes are independent of normal instruction retirement.
      assign fp_dirty        = rstn && (DEFER_FP ? fp_retire_valid : fp_wb_valid) && !(|wb_exception) && !du_we_frf;
      assign fp_flags        = fp_dirty ? fp_pending_flags : '0;
      assign fp_commit_write = fp_dirty && fp_pending_write;

      // A load deposits a boxed FP value. Comparisons and conversions may
      // accrue flags while writing their result to the integer file instead.
      always @(posedge clk or negedge rstn) begin : p_floating_execute
        if (!rstn) begin
          fp_valid         <= 1'b0;
          fp_mem_valid     <= 1'b0;
          fp_wb_valid      <= 1'b0;
          fp_retire_valid  <= 1'b0;
          fp_pending_write <= 1'b0;
          fp_pending_flags <= '0;
          fp_commit_rd     <= '0;
          fp_commit_data   <= '0;
          fp_commit_pc     <= '0;
          for (integer slot = 0; slot < 32; slot = slot + 1) begin
            fp_registers[slot] <= '0;
          end
        end else begin
          if (!ex_stall) begin
            fp_valid <= fp_issue;
          end
          fp_retire_valid <= fp_wb_valid && !(|wb_exception);
          fp_wb_valid     <= !wb_stall && fp_mem_valid && !(|mem_exception || |wb_exception);
          if (!wb_stall) begin
            fp_mem_valid <= !ex_stall && !(|ex_exception || |mem_exception || |wb_exception) &&
              (fp_load || (fp_valid && (!fp_integer || |fp_result[68:64])));
          end
          if (!ex_stall && (fp_load || fp_valid)) begin
            fp_pending_flags <= fp_valid ? fp_result[68:64] : '0;
            fp_pending_write <= fp_load || !fp_integer;
            fp_commit_pc     <= ex_pc;
            fp_commit_rd     <= ex_instr[11:7];
            fp_commit_data   <= fp_load ? fp_load_data : fp_result[63:0];
          end
          if (du_we_frf) begin
            fp_registers[du_faddr] <= {{(64 - XLEN) {1'b1}}, du_dato};
          end else if (fp_commit_write) begin
            fp_registers[fp_commit_rd] <= fp_commit_data;
          end
        end
      end
    end else begin : gen_no_floating  // No FP result, stall or CSR side effect.
      assign fp_store_data   = '0;
      assign fp_result       = '0;
      assign fp_busy         = 1'b0;
      assign fp_valid        = 1'b0;
      assign fp_flags        = '0;
      assign fp_dirty        = 1'b0;
      assign fp_commit_write = 1'b0;
      assign du_frdata       = '0;
    end
  endgenerate

  // Execution Units

  // Arithmetic Logic Unit
  pu_riscv_alu #(
    .XLEN   (XLEN),
    .ILEN   (ILEN),
    .HAS_RVC(HAS_RVC)
  ) u_alu (
    .rstn       (rstn),
    .clk        (clk),
    .ex_stall   (ex_stall),
    .id_pc      (id_pc),
    .id_bubble  (id_bubble),
    .id_instr   (id_instr),
    .opa        (op_a),
    .opb        (op_b),
    .alu_bubble (alu_bubble),
    .alu_r      (alu_r),
    .ex_csr_reg (ex_csr_reg),
    .ex_csr_wval(ex_csr_wval),
    .ex_csr_we  (ex_csr_we),
    .st_csr_rval(st_csr_rval),
    .st_xlen    (st_xlen)
  );

  // Load-Store Unit
  pu_riscv_lsu #(
    .XLEN          (XLEN),
    .ILEN          (ILEN),
    .EXCEPTION_SIZE(EXCEPTION_SIZE)
  ) u_lsu (
    .rstn           (rstn),
    .clk            (clk),
    .ex_stall       (ex_stall),
    .lsu_stall      (lsu_stall),
    .id_bubble      (id_bubble),
    .id_instr       (id_instr),
    .lsu_bubble     (lsu_bubble),
    .lsu_r          (lsu_r),
    .id_exception   (id_exception),
    .ex_exception   (ex_exception),
    .mem_exception  (mem_exception),
    .wb_exception   (lsu_cancel),
    .lsu_exception  (lsu_exception),
    .opa            (op_a),
    .opb            (op_b),
    .st_xlen        (st_xlen),
    .dmem_adr       (dmem_adr),
    .dmem_d         (dmem_d),
    .dmem_req       (dmem_req),
    .dmem_we        (dmem_we),
    .dmem_size      (dmem_size),
    .dmem_ack       (dmem_ack),
    .dmem_q         (dmem_q),
    .dmem_misaligned(dmem_misaligned),
    .dmem_page_fault(dmem_page_fault),
    .fp_store_data  (fp_store_data),
    .fp_load_data   (fp_load_data),
    .dmem_err       (dmem_err)
  );

  // Branch Unit
  pu_riscv_bu #(
    .XLEN          (XLEN),
    .ILEN          (ILEN),
    .EXCEPTION_SIZE(EXCEPTION_SIZE),
    .PC_INIT       (PC_INIT),
    .BP_GLOBAL_BITS(BP_GLOBAL_BITS),
    .HAS_RVC       (HAS_RVC)
  ) u_bu (
    .rstn         (rstn),
    .clk          (clk),
    .ex_stall     (ex_stall),
    .st_flush     (st_flush),
    .id_pc        (id_pc),
    .bu_nxt_pc    (bu_nxt_pc),
    .bu_flush     (bu_flush),
    .bu_cacheflush(bu_cacheflush),
    .id_bp_predict(id_bp_predict),
    .bu_bp_predict(bu_bp_predict),
    .bu_bp_history(bu_bp_history),
    .bu_bp_btaken (bu_bp_btaken),
    .bu_bp_update (bu_bp_update),
    .id_bubble    (id_bubble),
    .id_instr     (id_instr),
    .id_exception (id_exception),
    .ex_exception (ex_exception),
    .mem_exception(mem_exception),
    .wb_exception (wb_exception),
    .bu_exception (branch_exception),
    .opa          (op_a),
    .opb          (op_b),
    .du_stall     (du_stall),
    .du_flush     (du_flush),
    .du_we_pc     (du_we_pc),
    .du_dato      (du_dato),
    .du_ie        (du_ie)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  generate
    // Instantiate the optional integer multiply and divide units.
    if (HAS_RVM) begin : gen_multiply_divide
      // Compute the multiply result when the M extension is enabled.
      pu_riscv_multiplier #(
        .XLEN        (XLEN),
        .ILEN        (ILEN),
        .MULT_LATENCY(MULT_LATENCY)
      ) u_multiplier (
        .rstn      (rstn),
        .clk       (clk),
        .ex_stall  (ex_stall),
        .mul_stall (mul_stall),
        .id_bubble (id_bubble),
        .id_instr  (id_instr),
        .opa       (op_a),
        .opb       (op_b),
        .st_xlen   (st_xlen),
        .mul_bubble(mul_bubble),
        .mul_r     (mul_r)
      );

      // Compute the quotient or remainder when the M extension is enabled.
      pu_riscv_divider #(
        .XLEN(XLEN),
        .ILEN(ILEN)
      ) u_divider (
        .rstn      (rstn),
        .clk       (clk),
        .ex_stall  (ex_stall),
        .div_stall (div_stall),
        .id_bubble (id_bubble),
        .id_instr  (id_instr),
        .opa       (op_a),
        .opb       (op_b),
        .st_xlen   (st_xlen),
        .div_bubble(div_bubble),
        .div_r     (div_r)
      );
    end else begin : gen_without_m_extension  // Disable multiply and divide responses.
      assign mul_bubble = 1'b1;
      assign mul_r      = 'h0;
      assign mul_stall  = 1'b0;

      assign div_bubble = 1'b1;
      assign div_r      = 'h0;
      assign div_stall  = 1'b0;
    end
  endgenerate

  // Combine outputs into 1 single EX output
  assign ex_exception = branch_exception | lsu_exception;
  assign ex_bubble    = (!fp_valid || fp_busy) & alu_bubble & lsu_bubble & mul_bubble & div_bubble;
  assign ex_stall     = wb_stall | lsu_stall | mul_stall | div_stall | fp_busy;

  // Select the execution result for the memory stage.
  always @(*) begin : p_ex_r
    casex ({
      mul_bubble, div_bubble, lsu_bubble
    })
      3'b110: begin
        ex_r = lsu_r;
      end
      3'b101: begin
        ex_r = div_r;
      end
      3'b011: begin
        ex_r = mul_r;
      end
      default: begin
        ex_r = fp_valid ? fp_result[XLEN-1:0] : alu_r;
      end
    endcase
  end
endmodule
