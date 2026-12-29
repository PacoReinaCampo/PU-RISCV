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
//              Task-based verification                                       //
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

// Exercise the mux component in isolation using the tasks methodology.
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

  // The active XLEN selects a low word or the complete register pattern.
  localparam logic [63:0] READ_PATTERN = 64'hf00d_1234_5678_3cc3;

  // Count successful comparisons in execution order.
  integer samples;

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

  `include "pu_riscv_mux_unit_tasks.svh"

  // Completion requires the full directed test, including the last comparison.
  initial begin : p_test
    run_scenarios();
    if (samples != 20) begin
      $fatal(1, "Incomplete mux sequence");
    end
    $display("TASKS mux checks=%0d", samples);
    $display("* PASSED 1");
    $finish;
  end
endmodule
