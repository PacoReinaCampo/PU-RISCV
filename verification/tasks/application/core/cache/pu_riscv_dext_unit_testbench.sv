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
//              External data access unit testbench                           //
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

// Exercise the dext component in isolation using the tasks methodology.
module pu_riscv_dext_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Match the native port widths and feature configuration.
  localparam PLEN = XLEN;
  localparam DEPTH = 2;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic            rst_ni;
  logic            clk_i;
  logic            clr_i;
  logic            mem_req_i;
  logic [XLEN-1:0] mem_adr_i;
  logic [     2:0] mem_size_i;
  logic [     2:0] mem_type_i;
  logic            mem_lock_i;
  logic [     2:0] mem_prot_i;
  logic            mem_we_i;
  logic [XLEN-1:0] mem_d_i;
  logic            biu_stb_ack_i;
  logic [PLEN-1:0] biu_adro_i;
  logic [XLEN-1:0] biu_q_i;
  logic            biu_ack_i;
  logic            biu_err_i;

  // Observe only the DUT response pins.
  wire            mem_adr_ack_o;
  wire [PLEN-1:0] mem_adr_o;
  wire [XLEN-1:0] mem_q_o;
  wire            mem_ack_o;
  wire            mem_err_o;
  wire            biu_stb_o;
  wire [PLEN-1:0] biu_adri_o;
  wire [     2:0] biu_size_o;
  wire [     2:0] biu_type_o;
  wire            biu_lock_o;
  wire [     2:0] biu_prot_o;
  wire            biu_we_o;
  wire [XLEN-1:0] biu_d_o;

  // Count successful comparisons in execution order.
  integer samples;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_dext #(
    .XLEN (XLEN),
    .PLEN (PLEN),
    .DEPTH(DEPTH)
  ) u_dut (
    .rst_ni       (rst_ni),
    .clk_i        (clk_i),
    .clr_i        (clr_i),
    .mem_req_i    (mem_req_i),
    .mem_adr_i    (mem_adr_i),
    .mem_size_i   (mem_size_i),
    .mem_type_i   (mem_type_i),
    .mem_lock_i   (mem_lock_i),
    .mem_prot_i   (mem_prot_i),
    .mem_we_i     (mem_we_i),
    .mem_d_i      (mem_d_i),
    .mem_adr_ack_o(mem_adr_ack_o),
    .mem_adr_o    (mem_adr_o),
    .mem_q_o      (mem_q_o),
    .mem_ack_o    (mem_ack_o),
    .mem_err_o    (mem_err_o),
    .biu_stb_o    (biu_stb_o),
    .biu_stb_ack_i(biu_stb_ack_i),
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
    $fatal(1, "dext unit timeout");
  end

  `include "pu_riscv_dext_unit_tasks.svh"

  // Completion requires the full directed test, including the last comparison.
  initial begin : p_test
    run_scenarios();
    if (samples != 16) begin
      $fatal(1, "Incomplete dext sequence");
    end
    $display("TASKS dext checks=%0d", samples);
    $display("* PASSED 1");
    $finish;
  end
endmodule
