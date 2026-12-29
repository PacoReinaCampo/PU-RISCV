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
//              MMU unit testbench                                            //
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

// Exercise the mmu component in isolation using the uvm methodology.
module pu_riscv_mmu_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Match the native port widths and feature configuration.
  localparam PLEN = XLEN;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic            rst_ni;
  logic            clk_i;
  logic            clr_i;
  logic            vreq_i;
  logic [XLEN-1:0] vadr_i;
  logic [     2:0] vsize_i;
  logic            vlock_i;
  logic [     2:0] vprot_i;
  logic            vwe_i;
  logic [XLEN-1:0] vd_i;
  logic [XLEN-1:0] pq_i;
  logic            pack_i;

  // Observe only the DUT response pins.
  wire            preq_o;
  wire [PLEN-1:0] padr_o;
  wire [     2:0] psize_o;
  wire            plock_o;
  wire [     2:0] pprot_o;
  wire            pwe_o;
  wire [XLEN-1:0] pd_o;
  wire            page_fault_o;

  import uvm_pkg::*;
  import pu_riscv_mmu_unit_uvm_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // UVM drives the request and monitors the committed DUT observations.
  pu_riscv_mmu_unit_if u_unit ();

  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_mmu #(
    .XLEN(XLEN),
    .PLEN(PLEN)
  ) u_dut (
    .rst_ni      (rst_ni),
    .clk_i       (clk_i),
    .clr_i       (clr_i),
    .vreq_i      (vreq_i),
    .vadr_i      (vadr_i),
    .vsize_i     (vsize_i),
    .vlock_i     (vlock_i),
    .vprot_i     (vprot_i),
    .vwe_i       (vwe_i),
    .vd_i        (vd_i),
    .preq_o      (preq_o),
    .padr_o      (padr_o),
    .psize_o     (psize_o),
    .plock_o     (plock_o),
    .pprot_o     (pprot_o),
    .pwe_o       (pwe_o),
    .pd_o        (pd_o),
    .pq_i        (pq_i),
    .pack_i      (pack_i),
    .page_fault_o(page_fault_o)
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
    u_unit.unit_name    = "mmu";
    u_unit.target_count = (XLEN == 32) ? 13 : 13;
    uvm_config_db#(virtual pu_riscv_mmu_unit_if)::set(null, "uvm_test_top.environment.agent", "unit_vif", u_unit);
    run_test("pu_riscv_mmu_unit_test");
  end

  // Catch a stalled sequence, lost request or missing completion.
  initial begin : p_watchdog
    #100000;
    $fatal(1, "UVM component timeout");
  end

  `include "pu_riscv_mmu_scenario.svh"

  // The sequence driver owns the start of this directed component test.
  initial begin : p_directed_run
    wait (u_unit.start_run);
    rst_ni  = '0;
    clk_i   = '0;
    clr_i   = '0;
    vreq_i  = '0;
    vadr_i  = '0;
    vsize_i = '0;
    vlock_i = '0;
    vprot_i = '0;
    vwe_i   = '0;
    vd_i    = '0;
    pq_i    = '0;
    pack_i  = '0;
    tick();
    tick();
    rst_ni = 1;
    #1;

    run_component_scenario();
    // All committed observations have reached the synchronous analysis port.
    u_unit.run_complete = 1'b1;
  end
endmodule
