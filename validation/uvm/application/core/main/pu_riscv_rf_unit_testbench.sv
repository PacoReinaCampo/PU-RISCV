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
//              Register file unit testbench                                  //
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

// Exercise the rf component in isolation using the uvm methodology.
module pu_riscv_rf_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Match the native port widths and feature configuration.
  localparam AR_BITS = 5;
  localparam RDPORTS = 2;
  localparam WRPORTS = 1;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                            rstn;
  logic                            clk;
  logic [RDPORTS-1:0][AR_BITS-1:0] rf_src1;
  logic [RDPORTS-1:0][AR_BITS-1:0] rf_src2;
  logic [WRPORTS-1:0][AR_BITS-1:0] rf_dst;
  logic [WRPORTS-1:0][   XLEN-1:0] rf_dstv;
  logic [WRPORTS-1:0]              rf_we;
  logic                            du_stall;
  logic                            du_we_rf;
  logic [   XLEN-1:0]              du_dato;
  logic [       11:0]              du_addr;

  // Observe only the DUT response pins.
  wire [RDPORTS-1:0][XLEN-1:0] rf_srcv1;
  wire [RDPORTS-1:0][XLEN-1:0] rf_srcv2;
  wire [   XLEN-1:0]           du_dati_rf;

  import uvm_pkg::*;
  import pu_riscv_rf_unit_uvm_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // UVM drives the request and monitors the committed DUT observations.
  pu_riscv_rf_unit_if u_unit ();

  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_rf #(
    .XLEN   (XLEN),
    .AR_BITS(AR_BITS),
    .RDPORTS(RDPORTS),
    .WRPORTS(WRPORTS)
  ) u_dut (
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
    u_unit.unit_name    = "rf";
    u_unit.target_count = (XLEN == 32) ? 7 : 7;
    uvm_config_db#(virtual pu_riscv_rf_unit_if)::set(null, "uvm_test_top.environment.agent", "unit_vif", u_unit);
    run_test("pu_riscv_rf_unit_test");
  end

  // Catch a stalled sequence, lost request or missing completion.
  initial begin : p_watchdog
    #100000;
    $fatal(1, "UVM component timeout");
  end

  `include "pu_riscv_rf_scenario.svh"

  // The sequence driver owns the start of this directed component test.
  initial begin : p_directed_run
    wait (u_unit.start_run);
    rstn     = '0;
    clk      = '0;
    rf_src1  = '0;
    rf_src2  = '0;
    rf_dst   = '0;
    rf_dstv  = '0;
    rf_we    = '0;
    du_stall = '0;
    du_we_rf = '0;
    du_dato  = '0;
    du_addr  = '0;
    tick();
    tick();
    rstn = 1;
    #1;

    run_component_scenario();
    // All committed observations have reached the synchronous analysis port.
    u_unit.run_complete = 1'b1;
  end
endmodule
