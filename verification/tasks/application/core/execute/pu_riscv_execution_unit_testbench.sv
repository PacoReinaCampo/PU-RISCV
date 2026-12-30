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
//              Execution unit testbench                                      //
//              Task-based verification                                       //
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

// Exercise the execution component in isolation using the tasks methodology.
module pu_riscv_execution_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);
`ifdef PU_RISCV_MSIM_VHDL
  // ModelSim maps a driving zero to std_logic enumeration position two.
  // Enumeration position of '0' in VHDL std_logic.
  localparam integer LOGIC_ZERO = 2;
`else
  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Other bindings consume the binary parameter directly.
  // Binary zero for a directly mapped logic generic.
  localparam integer LOGIC_ZERO = 0;
`endif

  // Match the native port widths and feature configuration.
  localparam ILEN = 64;
  localparam EXCEPTION_SIZE = 16;
  localparam BP_GLOBAL_BITS = 2;
  localparam HAS_RVC = 1;
  localparam HAS_RVA = 1;
  localparam HAS_RVM = 1;
  localparam MULT_LATENCY = 1;
  localparam [XLEN-1:0] PC_INIT = 'h8000_0000;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                      rstn;
  logic                      clk;
  logic                      wb_stall;
  logic [          XLEN-1:0] id_pc;
  logic [               1:0] id_bp_predict;
  logic                      id_bubble;
  logic [          ILEN-1:0] id_instr;
  logic [EXCEPTION_SIZE-1:0] id_exception;
  logic [EXCEPTION_SIZE-1:0] mem_exception;
  logic [EXCEPTION_SIZE-1:0] wb_exception;
  logic                      id_userf_op_a;
  logic                      id_userf_op_b;
  logic                      id_bypex_op_a;
  logic                      id_bypex_op_b;
  logic                      id_bypmem_op_a;
  logic                      id_bypmem_op_b;
  logic                      id_bypwb_op_a;
  logic                      id_bypwb_op_b;
  logic [          XLEN-1:0] id_op_a;
  logic [          XLEN-1:0] id_op_b;
  logic [          XLEN-1:0] rf_srcv1;
  logic [          XLEN-1:0] rf_srcv2;
  logic [          XLEN-1:0] mem_r;
  logic [          XLEN-1:0] wb_r;
  logic [               1:0] st_prv;
  logic [               1:0] st_xlen;
  logic                      st_flush;
  logic [          XLEN-1:0] st_csr_rval;
  logic                      dmem_ack;
  logic [          XLEN-1:0] dmem_q;
  logic                      dmem_misaligned;
  logic                      dmem_page_fault;
  logic                      du_stall;
  logic                      du_stall_dly;
  logic                      du_flush;
  logic                      du_we_pc;
  logic [          XLEN-1:0] du_dato;
  logic [              31:0] du_ie;

  // Observe only the DUT response pins.
  wire                      ex_stall;
  wire [          XLEN-1:0] ex_pc;
  wire [          XLEN-1:0] bu_nxt_pc;
  wire                      bu_flush;
  wire                      bu_cacheflush;
  wire [               1:0] bu_bp_predict;
  wire [BP_GLOBAL_BITS-1:0] bu_bp_history;
  wire                      bu_bp_btaken;
  wire                      bu_bp_update;
  wire                      ex_bubble;
  wire [          ILEN-1:0] ex_instr;
  wire [EXCEPTION_SIZE-1:0] ex_exception;
  wire [          XLEN-1:0] ex_r;
  wire [              11:0] ex_csr_reg;
  wire [          XLEN-1:0] ex_csr_wval;
  wire                      ex_csr_we;
  wire [          XLEN-1:0] dmem_adr;
  wire [          XLEN-1:0] dmem_d;
  wire                      dmem_req;
  wire                      dmem_we;
  wire [               2:0] dmem_size;

  // The active XLEN selects a low word or the complete register pattern.
  localparam logic [63:0] CSR_PATTERN = 64'h9182_7364_55aa_f00d;

  // Count successful comparisons in execution order.
  integer samples;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_execution #(
    .XLEN          (XLEN),
    .ILEN          (ILEN),
    .EXCEPTION_SIZE(EXCEPTION_SIZE),
    .BP_GLOBAL_BITS(BP_GLOBAL_BITS),
    .HAS_RVC       (LOGIC_ZERO + HAS_RVC),
    .HAS_RVA       (LOGIC_ZERO + HAS_RVA),
    .HAS_RVM       (LOGIC_ZERO + HAS_RVM),
    .MULT_LATENCY  (MULT_LATENCY),
`ifdef PU_RISCV_VHDL
    .PC_INIT       (64'(PC_INIT))
`else
    .PC_INIT       (PC_INIT)
`endif
  ) u_dut (
    .dmem_err       (1'b0),
    .fp_rm          (3'b000),
    .fp_flags       (),
    .fp_dirty       (),
    .du_we_frf      (1'b0),
    .du_faddr       (5'b0),
    .du_frdata      (),
    .rstn           (rstn),
    .clk            (clk),
    .wb_stall       (wb_stall),
    .ex_stall       (ex_stall),
    .id_pc          (id_pc),
    .ex_pc          (ex_pc),
    .bu_nxt_pc      (bu_nxt_pc),
    .bu_flush       (bu_flush),
    .bu_cacheflush  (bu_cacheflush),
    .id_bp_predict  (id_bp_predict),
    .bu_bp_predict  (bu_bp_predict),
    .bu_bp_history  (bu_bp_history),
    .bu_bp_btaken   (bu_bp_btaken),
    .bu_bp_update   (bu_bp_update),
    .id_bubble      (id_bubble),
    .id_instr       (id_instr),
    .ex_bubble      (ex_bubble),
    .ex_instr       (ex_instr),
    .id_exception   (id_exception),
    .mem_exception  (mem_exception),
    .wb_exception   (wb_exception),
    .ex_exception   (ex_exception),
    .id_userf_opA   (id_userf_op_a),
    .id_userf_opB   (id_userf_op_b),
    .id_bypex_opA   (id_bypex_op_a),
    .id_bypex_opB   (id_bypex_op_b),
    .id_bypmem_opA  (id_bypmem_op_a),
    .id_bypmem_opB  (id_bypmem_op_b),
    .id_bypwb_opA   (id_bypwb_op_a),
    .id_bypwb_opB   (id_bypwb_op_b),
    .id_opA         (id_op_a),
    .id_opB         (id_op_b),
    .rf_srcv1       (rf_srcv1),
    .rf_srcv2       (rf_srcv2),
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
    .dmem_req       (dmem_req),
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

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Settle responses away from the rising edge, including combinational units.
  task automatic tick;
    #4;
    clk = 1;
    #5;
    clk = 0;
    #1;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Detect a stalled sequence independently of the scoreboard.
  initial begin : p_timeout
    #100000;
    $fatal(1, "execution unit timeout");
  end

  `include "pu_riscv_execution_unit_tasks.svh"

  // Completion requires the full directed test, including the last comparison.
  initial begin : p_test
    run_scenarios();
    if (samples != 34) begin
      $fatal(1, "Incomplete execution sequence");
    end
    $display("TASKS execution checks=%0d", samples);
    $display("* PASSED 1");
    $finish;
  end
endmodule
