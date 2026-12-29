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
//              Class-based verification                                      //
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

// Exercise the du component in isolation using the classes methodology.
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

  import pu_riscv_du_unit_classes_pkg::*;

  // Compose class handles at the pin adapter for Icarus compatibility.
  unit_environment environment;
  unit_generator   generator;
  unit_driver      driver;
  unit_monitor     monitor;
  unit_scoreboard  scoreboard;
  unit_transaction prediction;
  unit_transaction observation;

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

  // Separate expected values from the sampled four-state DUT outputs.
  task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                             input logic [63:0] expected);  // Predicted value for this response.
    driver.advance(scoreboard.checked);
    prediction.capture(generator.next_step(), expected);
    monitor.sample(actual);
    observation.capture(monitor.observed, monitor.sampled);
    scoreboard.compare(prediction.ordinal, prediction.value, observation.ordinal, observation.value);
  endtask

  `include "pu_riscv_du_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 19, 19);
    if (environment == null) begin
      $fatal(1, "* FAILED: du environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: du construction");
    end
    driver.start(XLEN);
    rstn          = '0;
    clk           = '0;
    dbg_stall     = '0;
    dbg_strb      = '0;
    dbg_we        = '0;
    dbg_addr      = '0;
    dbg_dati      = '0;
    du_dati_rf    = '0;
    du_dati_frf   = '0;
    st_csr_rval   = '0;
    if_pc         = '0;
    id_pc         = '0;
    ex_pc         = '0;
    bu_nxt_pc     = '0;
    bu_flush      = '0;
    st_flush      = '0;
    if_instr      = '0;
    mem_instr     = '0;
    if_bubble     = '0;
    mem_bubble    = '0;
    mem_exception = '0;
    mem_memadr    = '0;
    dmem_ack      = '0;
    ex_stall      = '0;
    du_exceptions = '0;
    tick();
    tick();
    rstn = 1;
    #1;

    run_component_scenario();
    driver.stop(environment.goal);
    environment.drain(generator.issued, monitor.observed, scoreboard.checked, scoreboard.zeros, scoreboard.nonzeros);
    $display("CLASSES du RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
