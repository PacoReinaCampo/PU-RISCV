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
//              Instruction decode unit testbench                             //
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

// Exercise the id component in isolation using the tasks methodology.
module pu_riscv_id_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Match the native port widths and feature configuration.
  localparam ILEN = 64;
  localparam EXCEPTION_SIZE = 16;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                      rstn;
  logic                      clk;
  logic                      ex_stall;
  logic                      du_stall;
  logic                      bu_flush;
  logic                      st_flush;
  logic                      du_flush;
  logic [          XLEN-1:0] bu_nxt_pc;
  logic [          XLEN-1:0] st_nxt_pc;
  logic [          XLEN-1:0] if_pc;
  logic [               1:0] if_bp_predict;
  logic [          ILEN-1:0] if_instr;
  logic                      if_bubble;
  logic [          ILEN-1:0] ex_instr;
  logic                      ex_bubble;
  logic [          ILEN-1:0] mem_instr;
  logic                      mem_bubble;
  logic [          ILEN-1:0] wb_instr;
  logic                      wb_bubble;
  logic [EXCEPTION_SIZE-1:0] if_exception;
  logic [EXCEPTION_SIZE-1:0] ex_exception;
  logic [EXCEPTION_SIZE-1:0] mem_exception;
  logic [EXCEPTION_SIZE-1:0] wb_exception;
  logic [               1:0] st_prv;
  logic [               1:0] st_xlen;
  logic                      st_tvm;
  logic                      st_tw;
  logic                      st_tsr;
  logic [          XLEN-1:0] st_mcounteren;
  logic [          XLEN-1:0] st_scounteren;
  logic [          XLEN-1:0] mem_r;
  logic [          XLEN-1:0] wb_r;

  // Observe only the DUT response pins.
  wire                      id_stall;
  wire [          XLEN-1:0] id_pc;
  wire [               1:0] id_bp_predict;
  wire [          ILEN-1:0] id_instr;
  wire                      id_bubble;
  wire [EXCEPTION_SIZE-1:0] id_exception;
  wire [               4:0] id_src1;
  wire [               4:0] id_src2;
  wire [          XLEN-1:0] id_op_a;
  wire [          XLEN-1:0] id_op_b;
  wire                      id_userf_op_a;
  wire                      id_userf_op_b;
  wire                      id_bypex_op_a;
  wire                      id_bypex_op_b;
  wire                      id_bypmem_op_a;
  wire                      id_bypmem_op_b;
  wire                      id_bypwb_op_a;
  wire                      id_bypwb_op_b;

  // Count successful comparisons in execution order.
  integer samples;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_id #(
    .XLEN          (XLEN),
    .ILEN          (ILEN),
    .EXCEPTION_SIZE(EXCEPTION_SIZE)
  ) u_dut (
    .fp_control   (5'b11000),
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
    .if_bubble    (if_bubble),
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
    .id_src1      (id_src1),
    .id_src2      (id_src2),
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
    .wb_r         (wb_r)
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
    $fatal(1, "id unit timeout");
  end

  `include "pu_riscv_id_unit_tasks.svh"

  // Completion requires the full directed test, including the last comparison.
  initial begin : p_test
    run_scenarios();
    if (samples != 23 + 3 * (2 * 15 + 14) + 2 * 10) begin
      $fatal(1, "Incomplete id sequence");
    end
    $display("TASKS id checks=%0d", samples);
    $display("* PASSED 1");
    $finish;
  end
endmodule
