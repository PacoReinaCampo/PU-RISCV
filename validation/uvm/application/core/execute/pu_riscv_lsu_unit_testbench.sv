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
//              Load/store unit unit testbench                                //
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

// Exercise the lsu component in isolation using the uvm methodology.
module pu_riscv_lsu_unit_testbench #(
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
  logic                      id_bubble;
  logic [          ILEN-1:0] id_instr;
  logic [EXCEPTION_SIZE-1:0] id_exception;
  logic [EXCEPTION_SIZE-1:0] ex_exception;
  logic [EXCEPTION_SIZE-1:0] mem_exception;
  logic [EXCEPTION_SIZE-1:0] wb_exception;
  logic [          XLEN-1:0] op_a;
  logic [          XLEN-1:0] op_b;
  logic [               1:0] st_xlen;
  logic                      dmem_ack;
  logic [          XLEN-1:0] dmem_q;
  logic                      dmem_misaligned;
  logic                      dmem_page_fault;

  // Observe only the DUT response pins.
  wire                      lsu_stall;
  wire                      lsu_bubble;
  wire [          XLEN-1:0] lsu_r;
  wire [EXCEPTION_SIZE-1:0] lsu_exception;
  wire [          XLEN-1:0] dmem_adr;
  wire [          XLEN-1:0] dmem_d;
  wire                      dmem_req;
  wire                      dmem_we;
  wire [               2:0] dmem_size;

  import uvm_pkg::*;
  import pu_riscv_lsu_unit_uvm_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // UVM drives the request and monitors the committed DUT observations.
  pu_riscv_lsu_unit_if u_unit ();

  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_lsu #(
    .XLEN          (XLEN),
    .ILEN          (ILEN),
    .EXCEPTION_SIZE(EXCEPTION_SIZE)
  ) u_dut (
    .dmem_err       (1'b0),
    .fp_store_data  (64'b0),
    .fp_load_data   (),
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
    .wb_exception   (wb_exception),
    .lsu_exception  (lsu_exception),
    .opA            (op_a),
    .opB            (op_b),
    .st_xlen        (st_xlen),
    .dmem_adr       (dmem_adr),
    .dmem_d         (dmem_d),
    .dmem_req       (dmem_req),
    .dmem_we        (dmem_we),
    .dmem_size      (dmem_size),
    .dmem_ack       (dmem_ack),
    .dmem_q         (dmem_q),
    .dmem_misaligned(dmem_misaligned),
    .dmem_page_fault(dmem_page_fault)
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
    u_unit.unit_name    = "lsu";
    u_unit.target_count = 16;
    uvm_config_db#(virtual pu_riscv_lsu_unit_if)::set(null, "uvm_test_top.environment.agent", "unit_vif", u_unit);
    run_test("pu_riscv_lsu_unit_test");
  end

  // Catch a stalled sequence, lost request or missing completion.
  initial begin : p_watchdog
    #100000;
    $fatal(1, "UVM component timeout");
  end

  `include "pu_riscv_lsu_scenario.svh"

  // The sequence driver owns the start of this directed component test.
  initial begin : p_directed_run
    wait (u_unit.start_run);
    rstn            = '0;
    clk             = '0;
    ex_stall        = '0;
    id_bubble       = '0;
    id_instr        = '0;
    id_exception    = '0;
    ex_exception    = '0;
    mem_exception   = '0;
    wb_exception    = '0;
    op_a            = '0;
    op_b            = '0;
    st_xlen         = '0;
    dmem_ack        = '0;
    dmem_q          = '0;
    dmem_misaligned = '0;
    dmem_page_fault = '0;
    tick();
    tick();
    rstn = 1;
    #1;

    run_component_scenario();
    // All committed observations have reached the synchronous analysis port.
    u_unit.run_complete = 1'b1;
  end
endmodule
