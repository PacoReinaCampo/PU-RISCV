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
//              Multiplexer unit testbench                                    //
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

// Exercise the mux component in isolation using the classes methodology.
module pu_riscv_mux_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Match the native port widths and feature configuration.
  localparam PLEN = XLEN;
  localparam PORTS = 2;
  // Complementary address and data responses exercise both RV64 halves.
  localparam [63:0] RESPONSE_A = 64'h01ab_cdef_5432_7698;
  localparam [63:0] RESPONSE_B = 64'hfedc_1023_5987_12ed;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                       rst_ni;
  logic                       clk_i;
  logic [PORTS-1:0]           biu_req_i;
  logic [PORTS-1:0][PLEN-1:0] biu_adri_i;
  logic [PORTS-1:0][     2:0] biu_size_i;
  logic [PORTS-1:0][     2:0] biu_type_i;
  logic [PORTS-1:0]           biu_lock_i;
  logic [PORTS-1:0][     2:0] biu_prot_i;
  logic [PORTS-1:0]           biu_we_i;
  logic [PORTS-1:0][XLEN-1:0] biu_d_i;
  logic                       biu_req_ack_i;
  logic                       biu_d_ack_i;
  logic [ PLEN-1:0]           biu_adro_i;
  logic [ XLEN-1:0]           biu_q_i;
  logic                       biu_ack_i;
  logic                       biu_err_i;

  // Observe only the DUT response pins.
  wire [PORTS-1:0]           biu_req_ack_o;
  wire [PORTS-1:0]           biu_d_ack_o;
  wire [PORTS-1:0][PLEN-1:0] biu_adro_o;
  wire [PORTS-1:0][XLEN-1:0] biu_q_o;
  wire [PORTS-1:0]           biu_ack_o;
  wire [PORTS-1:0]           biu_err_o;
  wire                       biu_req_o;
  wire [ PLEN-1:0]           biu_adri_o;
  wire [      2:0]           biu_size_o;
  wire [      2:0]           biu_type_o;
  wire                       biu_lock_o;
  wire [      2:0]           biu_prot_o;
  wire                       biu_we_o;
  wire [ XLEN-1:0]           biu_d_o;

  import pu_riscv_mux_unit_classes_pkg::*;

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
  pu_riscv_mux #(
    .XLEN (XLEN),
    .PLEN (PLEN),
    .PORTS(PORTS)
  ) u_dut (
    .rst_ni       (rst_ni),
    .clk_i        (clk_i),
    .biu_req_i    (biu_req_i),
    .biu_req_ack_o(biu_req_ack_o),
    .biu_d_ack_o  (biu_d_ack_o),
    .biu_adri_i   (biu_adri_i),
    .biu_adro_o   (biu_adro_o),
    .biu_size_i   (biu_size_i),
    .biu_type_i   (biu_type_i),
    .biu_lock_i   (biu_lock_i),
    .biu_prot_i   (biu_prot_i),
    .biu_we_i     (biu_we_i),
    .biu_d_i      (biu_d_i),
    .biu_q_o      (biu_q_o),
    .biu_ack_o    (biu_ack_o),
    .biu_err_o    (biu_err_o),
    .biu_req_o    (biu_req_o),
    .biu_req_ack_i(biu_req_ack_i),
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

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Detect a stalled sequence independently of the scoreboard.
  initial begin : p_timeout
    #100000;
    $fatal(1, "mux unit timeout");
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

  `include "pu_riscv_mux_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 30, 30);
    if (environment == null) begin
      $fatal(1, "* FAILED: mux environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: mux construction");
    end
    driver.start(XLEN);
    rst_ni        = '0;
    clk_i         = '0;
    biu_req_i     = '0;
    biu_adri_i    = '0;
    biu_size_i    = '0;
    biu_type_i    = '0;
    biu_lock_i    = '0;
    biu_prot_i    = '0;
    biu_we_i      = '0;
    biu_d_i       = '0;
    biu_req_ack_i = '0;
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
    driver.stop(environment.goal);
    environment.drain(generator.issued, monitor.observed, scoreboard.checked, scoreboard.zeros, scoreboard.nonzeros);
    $display("CLASSES mux RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
