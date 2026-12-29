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
//              Debug unit unit testbench                                     //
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

// Exercise the du component in isolation using the tasks methodology.
module pu_riscv_du_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Match the native port widths and feature configuration.
  localparam PLEN = XLEN;
  localparam ILEN = 64;
  localparam EXCEPTION_SIZE = 16;
  localparam DU_ADDR_SIZE = 12;
  localparam MAX_BREAKPOINTS = 8;
  localparam BREAKPOINTS = 8;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                      rstn;
  logic                      clk;
  logic                      dbg_stall;
  logic                      dbg_strb;
  logic                      dbg_we;
  logic [          PLEN-1:0] dbg_addr;
  logic [          XLEN-1:0] dbg_dati;
  logic [          XLEN-1:0] du_dati_rf;
  logic [          XLEN-1:0] du_dati_frf;
  logic [          XLEN-1:0] st_csr_rval;
  logic [          XLEN-1:0] if_pc;
  logic [          XLEN-1:0] id_pc;
  logic [          XLEN-1:0] ex_pc;
  logic [          XLEN-1:0] bu_nxt_pc;
  logic                      bu_flush;
  logic                      st_flush;
  logic [          ILEN-1:0] if_instr;
  logic [          ILEN-1:0] mem_instr;
  logic                      if_bubble;
  logic                      mem_bubble;
  logic [EXCEPTION_SIZE-1:0] mem_exception;
  logic [          XLEN-1:0] mem_memadr;
  logic                      dmem_ack;
  logic                      ex_stall;
  logic [              31:0] du_exceptions;

  // Observe only the DUT response pins.
  wire [        XLEN-1:0] dbg_dato;
  wire                    dbg_ack;
  wire                    dbg_bp;
  wire                    du_stall;
  wire                    du_stall_dly;
  wire                    du_flush;
  wire                    du_we_rf;
  wire                    du_we_frf;
  wire                    du_we_csr;
  wire                    du_we_pc;
  wire [DU_ADDR_SIZE-1:0] du_addr;
  wire [        XLEN-1:0] du_dato;
  wire [            31:0] du_ie;

  // Count successful comparisons in execution order.
  integer samples;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_du #(
    .XLEN           (XLEN),
    .PLEN           (PLEN),
    .ILEN           (ILEN),
    .EXCEPTION_SIZE (EXCEPTION_SIZE),
    .DU_ADDR_SIZE   (DU_ADDR_SIZE),
    .MAX_BREAKPOINTS(MAX_BREAKPOINTS),
    .BREAKPOINTS    (BREAKPOINTS)
  ) u_dut (
    .rstn         (rstn),
    .clk          (clk),
    .dbg_stall    (dbg_stall),
    .dbg_strb     (dbg_strb),
    .dbg_we       (dbg_we),
`ifdef PU_RISCV_VHDL
    .dbg_addr     (64'(dbg_addr)),
`else
    .dbg_addr     (dbg_addr),
`endif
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
    $fatal(1, "du unit timeout");
  end

  `include "pu_riscv_du_unit_tasks.svh"

  // Completion requires the full directed test, including the last comparison.
  initial begin : p_test
    run_scenarios();
    if (samples != 19) begin
      $fatal(1, "Incomplete du sequence");
    end
    $display("TASKS du checks=%0d", samples);
    $display("* PASSED 1");
    $finish;
  end
endmodule
