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
//              Memory unit testbench                                         //
//              UVM verification                                              //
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

// Exercise the memory component in isolation using the uvm methodology.
module pu_riscv_memory_unit_testbench #(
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
  logic                      rstn;
  logic                      clk;
  logic                      wb_stall;
  logic [          XLEN-1:0] ex_pc;
  logic                      ex_bubble;
  logic [          ILEN-1:0] ex_instr;
  logic [EXCEPTION_SIZE-1:0] ex_exception;
  logic [EXCEPTION_SIZE-1:0] wb_exception;
  logic [          XLEN-1:0] ex_r;
  logic [          XLEN-1:0] dmem_adr;

  // Observe only the DUT response pins.
  wire [          XLEN-1:0] mem_pc;
  wire                      mem_bubble;
  wire [          ILEN-1:0] mem_instr;
  wire [EXCEPTION_SIZE-1:0] mem_exception;
  wire [          XLEN-1:0] mem_r;
  wire [          XLEN-1:0] mem_memadr;

  import uvm_pkg::*;
  import pu_riscv_memory_unit_uvm_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // UVM drives the request and monitors the committed DUT observations.
  pu_riscv_memory_unit_if u_unit ();

  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_memory #(
    .XLEN          (XLEN),
    .ILEN          (ILEN),
    .EXCEPTION_SIZE(EXCEPTION_SIZE),
`ifdef PU_RISCV_VHDL
    .PC_INIT       (64'(PC_INIT))
`else
    .PC_INIT       (PC_INIT)
`endif
  ) u_dut (
    .rstn         (rstn),
    .clk          (clk),
    .wb_stall     (wb_stall),
    .ex_pc        (ex_pc),
    .mem_pc       (mem_pc),
    .ex_bubble    (ex_bubble),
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

  // Publish one observation using a setup interval without clock transitions.
  task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                             input logic [63:0] expected);  // Predicted value from the directed test.
    u_unit.observed   = actual;
    u_unit.prediction = expected;
    u_unit.sample_id++;
    #1;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Install the typed interface before UVM constructs the agent.
  initial begin : p_configure_test
    u_unit.unit_name    = "memory";
    u_unit.target_count = (XLEN == 32) ? 14 : 14;
    uvm_config_db#(virtual pu_riscv_memory_unit_if)::set(null, "uvm_test_top.environment.agent", "unit_vif", u_unit);
    run_test("pu_riscv_memory_unit_test");
  end

  // Catch a stalled sequence, lost request or missing completion.
  initial begin : p_watchdog
    #100000;
    $fatal(1, "UVM component timeout");
  end

  `include "pu_riscv_memory_scenario.svh"

  // The sequence driver owns the start of this directed component test.
  initial begin : p_directed_run
    wait (u_unit.start_run);
    rstn         = '0;
    clk          = '0;
    wb_stall     = '0;
    ex_pc        = '0;
    ex_bubble    = '0;
    ex_instr     = '0;
    ex_exception = '0;
    wb_exception = '0;
    ex_r         = '0;
    dmem_adr     = '0;
    tick();
    tick();
    rstn = 1;
    #1;

    run_component_scenario();
    // All committed observations have reached the synchronous analysis port.
    u_unit.run_complete = 1'b1;
  end
endmodule
