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
//              Instruction cache core unit testbench                         //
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

// Exercise the icache_core component in isolation using the uvm methodology.
module pu_riscv_icache_core_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Match the native port widths and feature configuration.
  localparam PLEN = XLEN;
  localparam PARCEL_SIZE = 64;
  localparam ICACHE_SIZE = 64;
  localparam ICACHE_BLOCK_SIZE = 64;
  localparam ICACHE_WAYS = 2;
  localparam ICACHE_REPLACE_ALG = 0;
  localparam TECHNOLOGY = "GENERIC";

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic            rst_ni;
  logic            clk_i;
  logic            clr_i;
  logic            mem_vreq_i;
  logic            mem_preq_i;
  logic [XLEN-1:0] mem_vadr_i;
  logic [PLEN-1:0] mem_padr_i;
  logic [     2:0] mem_size_i;
  logic            mem_lock_i;
  logic [     2:0] mem_prot_i;
  logic            flush_i;
  logic            flushrdy_i;
  logic            biu_stb_ack_i;
  logic            biu_d_ack_i;
  logic [PLEN-1:0] biu_adro_i;
  logic [XLEN-1:0] biu_q_i;
  logic            biu_ack_i;
  logic            biu_err_i;

  // Observe only the DUT response pins.
  wire [PARCEL_SIZE-1:0] mem_q_o;
  wire                   mem_ack_o;
  wire                   mem_err_o;
  wire                   biu_stb_o;
  wire [       PLEN-1:0] biu_adri_o;
  wire [            2:0] biu_size_o;
  wire [            2:0] biu_type_o;
  wire                   biu_lock_o;
  wire [            2:0] biu_prot_o;
  wire                   biu_we_o;
  wire [       XLEN-1:0] biu_d_o;

  import uvm_pkg::*;
  import pu_riscv_icache_core_unit_uvm_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // UVM drives the request and monitors the committed DUT observations.
  pu_riscv_icache_core_unit_if u_unit ();

  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_icache_core #(
    .XLEN              (XLEN),
    .PLEN              (PLEN),
    .PARCEL_SIZE       (PARCEL_SIZE),
    .ICACHE_SIZE       (ICACHE_SIZE),
    .ICACHE_BLOCK_SIZE (ICACHE_BLOCK_SIZE),
    .ICACHE_WAYS       (ICACHE_WAYS),
    .ICACHE_REPLACE_ALG(ICACHE_REPLACE_ALG),
    .TECHNOLOGY        (TECHNOLOGY)
  ) u_dut (
    .rst_ni       (rst_ni),
    .clk_i        (clk_i),
    .clr_i        (clr_i),
    .mem_vreq_i   (mem_vreq_i),
    .mem_preq_i   (mem_preq_i),
    .mem_vadr_i   (mem_vadr_i),
    .mem_padr_i   (mem_padr_i),
    .mem_size_i   (mem_size_i),
    .mem_lock_i   (mem_lock_i),
    .mem_prot_i   (mem_prot_i),
    .mem_q_o      (mem_q_o),
    .mem_ack_o    (mem_ack_o),
    .mem_err_o    (mem_err_o),
    .flush_i      (flush_i),
    .flushrdy_i   (flushrdy_i),
    .biu_stb_o    (biu_stb_o),
    .biu_stb_ack_i(biu_stb_ack_i),
    .biu_d_ack_i  (biu_d_ack_i),
    .biu_adri_o   (biu_adri_o),
    .biu_adro_i   (biu_adro_i),
    .biu_size_o   (biu_size_o),
    .biu_type_o   (biu_type_o),
    .biu_lock_o   (biu_lock_o),
    .biu_prot_o   (biu_prot_o),
    .biu_we_o     (biu_we_o),
    .biu_d_o      (biu_d_o),
    .biu_q_i      (biu_q_i),
    .biu_ack_i    (biu_ack_i),
    .biu_err_i    (biu_err_i)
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
    u_unit.unit_name    = "icache_core";
    u_unit.target_count = 13;
    uvm_config_db#(virtual pu_riscv_icache_core_unit_if)::set(null, "uvm_test_top.environment.agent", "unit_vif",
                                                              u_unit);
    run_test("pu_riscv_icache_core_unit_test");
  end

  // Catch a stalled sequence, lost request or missing completion.
  initial begin : p_watchdog
    #100000;
    $fatal(1, "UVM component timeout");
  end

  `include "pu_riscv_icache_core_scenario.svh"

  // The sequence driver owns the start of this directed component test.
  initial begin : p_directed_run
    wait (u_unit.start_run);
    rst_ni        = '0;
    clk_i         = '0;
    clr_i         = '0;
    mem_vreq_i    = '0;
    mem_preq_i    = '0;
    mem_vadr_i    = '0;
    mem_padr_i    = '0;
    mem_size_i    = '0;
    mem_lock_i    = '0;
    mem_prot_i    = '0;
    flush_i       = '0;
    flushrdy_i    = '0;
    biu_stb_ack_i = '0;
    biu_d_ack_i   = '0;
    biu_adro_i    = '0;
    biu_q_i       = '0;
    biu_ack_i     = '0;
    biu_err_i     = '0;
    tick();
    tick();
    rst_ni = 1;
    #1;

    run_component_scenario();
    // All committed observations have reached the synchronous analysis port.
    u_unit.run_complete = 1'b1;
  end
endmodule
