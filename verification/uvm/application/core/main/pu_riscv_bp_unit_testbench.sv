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
//              Branch predictor unit testbench                               //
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

// Exercise the bp component in isolation using the uvm methodology.
module pu_riscv_bp_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);
  // ModelSim maps integer generics to std_logic by enumeration position.
  // Positions two and three represent the driving values zero and one.
`ifdef PU_RISCV_MSIM_VHDL
  // ModelSim encodes the VHDL std_logic zero literal at ordinal two.
  localparam integer LOGIC_ZERO = 2;
`else
  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  localparam integer LOGIC_ZERO = 0;
`endif

  // Match the native port widths and feature configuration.
  localparam HAS_BPU = 1;
  localparam BP_GLOBAL_BITS = 2;
  localparam BP_LOCAL_BITS = 10;
  localparam BP_LOCAL_BITS_LSB = 2;
  localparam TECHNOLOGY = "GENERIC";
  localparam AVOID_X = 0;
  localparam [XLEN-1:0] PC_INIT = 'h8000_0000;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                      rst_ni;
  logic                      clk_i;
  logic                      id_stall_i;
  logic [          XLEN-1:0] if_parcel_pc_i;
  logic [          XLEN-1:0] ex_pc_i;
  logic [BP_GLOBAL_BITS-1:0] bu_bp_history_i;
  logic [               1:0] bu_bp_predict_i;
  logic                      bu_bp_btaken_i;
  logic                      bu_bp_update_i;

  // Observe only the DUT response pins.
  wire [1:0] bp_bp_predict_o;

  import uvm_pkg::*;
  import pu_riscv_bp_unit_uvm_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // UVM drives the request and monitors the committed DUT observations.
  pu_riscv_bp_unit_if u_unit ();

  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_bp #(
    .XLEN             (XLEN),
    .HAS_BPU          (LOGIC_ZERO + HAS_BPU),
    .BP_GLOBAL_BITS   (BP_GLOBAL_BITS),
    .BP_LOCAL_BITS    (BP_LOCAL_BITS),
    .BP_LOCAL_BITS_LSB(BP_LOCAL_BITS_LSB),
    .TECHNOLOGY       (TECHNOLOGY),
    .AVOID_X          (LOGIC_ZERO + AVOID_X),
`ifdef PU_RISCV_VHDL
    .PC_INIT          (64'(PC_INIT))
`else
    .PC_INIT          (PC_INIT)
`endif
  ) u_dut (
    .rst_ni         (rst_ni),
    .clk_i          (clk_i),
    .id_stall_i     (id_stall_i),
    .if_parcel_pc_i (if_parcel_pc_i),
    .bp_bp_predict_o(bp_bp_predict_o),
    .ex_pc_i        (ex_pc_i),
    .bu_bp_history_i(bu_bp_history_i),
    .bu_bp_predict_i(bu_bp_predict_i),
    .bu_bp_btaken_i (bu_bp_btaken_i),
    .bu_bp_update_i (bu_bp_update_i)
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
    u_unit.unit_name    = "bp";
    u_unit.target_count = (XLEN == 32) ? 5 : 5;
    uvm_config_db#(virtual pu_riscv_bp_unit_if)::set(null, "uvm_test_top.environment.agent", "unit_vif", u_unit);
    run_test("pu_riscv_bp_unit_test");
  end

  // Catch a stalled sequence, lost request or missing completion.
  initial begin : p_watchdog
    #100000;
    $fatal(1, "UVM component timeout");
  end

  `include "pu_riscv_bp_scenario.svh"

  // The sequence driver owns the start of this directed component test.
  initial begin : p_directed_run
    wait (u_unit.start_run);
    rst_ni          = '0;
    clk_i           = '0;
    id_stall_i      = '0;
    if_parcel_pc_i  = '0;
    ex_pc_i         = '0;
    bu_bp_history_i = '0;
    bu_bp_predict_i = '0;
    bu_bp_btaken_i  = '0;
    bu_bp_update_i  = '0;
    tick();
    tick();
    rst_ni = 1;
    #1;

    run_component_scenario();
    // All committed observations have reached the synchronous analysis port.
    u_unit.run_complete = 1'b1;
  end
endmodule
