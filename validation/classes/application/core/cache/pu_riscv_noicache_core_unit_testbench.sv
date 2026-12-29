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
//              Uncached instruction core unit testbench                      //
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

// Exercise the noicache_core component in isolation using the classes methodology.
module pu_riscv_noicache_core_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Match the native port widths and feature configuration.
  localparam PLEN = XLEN;
  localparam PARCEL_SIZE = 64;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic            rstn;
  logic            clk;
  logic            if_stall;
  logic            if_flush;
  logic [XLEN-1:0] if_nxt_pc;
  logic            bu_cacheflush;
  logic            dcflush_rdy;
  logic [     1:0] st_prv;
  logic            biu_stb_ack;
  logic [PLEN-1:0] biu_adro;
  logic [XLEN-1:0] biu_do;
  logic            biu_ack;
  logic            biu_err;

  // Observe only the DUT response pins.
  wire                   if_stall_nxt_pc;
  wire [       XLEN-1:0] if_parcel_pc;
  wire [PARCEL_SIZE-1:0] if_parcel;
  wire                   if_parcel_valid;
  wire                   if_parcel_misaligned;
  wire                   biu_stb;
  wire [       PLEN-1:0] biu_adri;
  wire [            2:0] biu_size;
  wire [            2:0] biu_type;
  wire                   biu_lock;
  wire                   biu_we;
  wire [       XLEN-1:0] biu_di;
  wire                   biu_is_cacheable;
  wire                   biu_is_instruction;
  wire [            1:0] biu_prv;

  import pu_riscv_noicache_core_unit_classes_pkg::*;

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
  pu_riscv_noicache_core #(
    .XLEN       (XLEN),
    .PLEN       (PLEN),
    .PARCEL_SIZE(PARCEL_SIZE)
  ) u_dut (
    .rstn                (rstn),
    .clk                 (clk),
    .if_stall_nxt_pc     (if_stall_nxt_pc),
    .if_stall            (if_stall),
    .if_flush            (if_flush),
    .if_nxt_pc           (if_nxt_pc),
    .if_parcel_pc        (if_parcel_pc),
    .if_parcel           (if_parcel),
    .if_parcel_valid     (if_parcel_valid),
    .if_parcel_misaligned(if_parcel_misaligned),
    .bu_cacheflush       (bu_cacheflush),
    .dcflush_rdy         (dcflush_rdy),
    .st_prv              (st_prv),
    .biu_stb             (biu_stb),
    .biu_stb_ack         (biu_stb_ack),
    .biu_adri            (biu_adri),
    .biu_adro            (biu_adro),
    .biu_size            (biu_size),
    .biu_type            (biu_type),
    .biu_lock            (biu_lock),
    .biu_we              (biu_we),
    .biu_di              (biu_di),
    .biu_do              (biu_do),
    .biu_ack             (biu_ack),
    .biu_err             (biu_err),
    .biu_is_cacheable    (biu_is_cacheable),
    .biu_is_instruction  (biu_is_instruction),
    .biu_prv             (biu_prv)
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
    $fatal(1, "noicache_core unit timeout");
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

  `include "pu_riscv_noicache_core_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 18, 18);
    if (environment == null) begin
      $fatal(1, "* FAILED: noicache_core environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: noicache_core construction");
    end
    driver.start(XLEN);
    rstn          = '0;
    clk           = '0;
    if_stall      = '0;
    if_flush      = '0;
    if_nxt_pc     = '0;
    bu_cacheflush = '0;
    dcflush_rdy   = '0;
    st_prv        = '0;
    biu_stb_ack   = '0;
    biu_adro      = '0;
    biu_do        = '0;
    biu_ack       = '0;
    biu_err       = '0;
    tick();
    tick();
    rstn = 1;
    #1;

    run_component_scenario();
    driver.stop(environment.goal);
    environment.drain(generator.issued, monitor.observed, scoreboard.checked, scoreboard.zeros, scoreboard.nonzeros);
    $display("CLASSES noicache_core RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
