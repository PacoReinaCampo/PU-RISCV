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
//              Writeback unit testbench                                      //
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

// Exercise the writeback component in isolation using the classes methodology.
module pu_riscv_writeback_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Match the native port widths and feature configuration.
  localparam ILEN = 64;
  localparam EXCEPTION_SIZE = 16;
  localparam [XLEN-1:0] PC_INIT = 'h8000_0000;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                      rst_ni;
  logic                      clk_i;
  logic [          XLEN-1:0] mem_pc_i;
  logic [          ILEN-1:0] mem_instr_i;
  logic                      mem_bubble_i;
  logic [EXCEPTION_SIZE-1:0] mem_exception_i;
  logic [          XLEN-1:0] mem_r_i;
  logic [          XLEN-1:0] mem_memadr_i;
  logic                      dmem_ack_i;
  logic                      dmem_err_i;
  logic [          XLEN-1:0] dmem_q_i;
  logic                      dmem_misaligned_i;
  logic                      dmem_page_fault_i;

  // Observe only the DUT response pins.
  wire                      wb_stall_o;
  wire [          XLEN-1:0] wb_pc_o;
  wire [          ILEN-1:0] wb_instr_o;
  wire                      wb_bubble_o;
  wire [EXCEPTION_SIZE-1:0] wb_exception_o;
  wire [          XLEN-1:0] wb_badaddr_o;
  wire [               4:0] wb_dst_o;
  wire [          XLEN-1:0] wb_r_o;
  wire                      wb_we_o;

  import pu_riscv_writeback_unit_classes_pkg::*;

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
  pu_riscv_writeback #(
    .XLEN          (XLEN),
    .ILEN          (ILEN),
    .EXCEPTION_SIZE(EXCEPTION_SIZE),
`ifdef PU_RISCV_VHDL
    .PC_INIT       (64'(PC_INIT))
`else
    .PC_INIT       (PC_INIT)
`endif
  ) u_dut (
    .rst_ni           (rst_ni),
    .clk_i            (clk_i),
    .wb_stall_o       (wb_stall_o),
    .mem_pc_i         (mem_pc_i),
    .wb_pc_o          (wb_pc_o),
    .mem_instr_i      (mem_instr_i),
    .mem_bubble_i     (mem_bubble_i),
    .wb_instr_o       (wb_instr_o),
    .wb_bubble_o      (wb_bubble_o),
    .mem_exception_i  (mem_exception_i),
    .wb_exception_o   (wb_exception_o),
    .wb_badaddr_o     (wb_badaddr_o),
    .mem_r_i          (mem_r_i),
    .mem_memadr_i     (mem_memadr_i),
    .dmem_ack_i       (dmem_ack_i),
    .dmem_err_i       (dmem_err_i),
    .dmem_q_i         (dmem_q_i),
    .dmem_misaligned_i(dmem_misaligned_i),
    .dmem_page_fault_i(dmem_page_fault_i),
    .wb_dst_o         (wb_dst_o),
    .wb_r_o           (wb_r_o),
    .wb_we_o          (wb_we_o)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Settle responses away from the rising edge, including combinational units.
  task automatic tick;
    #4;
    clk_i = 1;
    #5;
    clk_i = 0;
    #1;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Detect a stalled sequence independently of the scoreboard.
  initial begin : p_timeout
    #100000;
    $fatal(1, "writeback unit timeout");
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

  `include "pu_riscv_writeback_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 25, 25);
    if (environment == null) begin
      $fatal(1, "* FAILED: writeback environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: writeback construction");
    end
    driver.start(XLEN);
    rst_ni            = '0;
    clk_i             = '0;
    mem_pc_i          = '0;
    mem_instr_i       = '0;
    mem_bubble_i      = '0;
    mem_exception_i   = '0;
    mem_r_i           = '0;
    mem_memadr_i      = '0;
    dmem_ack_i        = '0;
    dmem_err_i        = '0;
    dmem_q_i          = '0;
    dmem_misaligned_i = '0;
    dmem_page_fault_i = '0;
    tick();
    tick();
    rst_ni = 1;
    #1;

    run_component_scenario();
    driver.stop(environment.goal);
    environment.drain(generator.issued, monitor.observed, scoreboard.checked, scoreboard.zeros, scoreboard.nonzeros);
    $display("CLASSES writeback RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
