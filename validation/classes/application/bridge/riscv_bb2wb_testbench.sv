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
//              BB to WB bridge testbench                                     //
//              Native class verification                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_bb2wb_testbench #(
  // Select the processor word width in bits.
  parameter integer XLEN = 32
);
  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Keep the reference payload, address and upper byte lane independent of the responder.
  localparam integer LANES = XLEN / 8;
  localparam logic [XLEN - 1:0] TEST_ADDR = XLEN'(32'h81a5_1030);
  localparam logic [XLEN - 1:0] WRITE_DATA = XLEN'(64'h893d_27fc_140b_56a9);
  localparam logic [XLEN - 1:0] READ_DATA = XLEN'(64'he0c5_a23d_1b96_874f);
  localparam logic [LANES - 1:0] ALL_LANES = '1;
  localparam logic [LANES - 1:0] LAST_LANE = LANES'(1) << (LANES - 1);

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Capture the complete observed set before each active edge. The final
  // snapshot verifies that no response survives a completed transfer.
  typedef struct packed {
    // Preserve each monitored output in four-state form.
    logic               req_ready;
    logic               rsp_valid;
    logic               wb_cyc_o;
    logic               wb_stb_o;
    logic [XLEN - 1:0]  wb_adr_o;
    logic               wb_we_o;
    logic [LANES - 1:0] wb_sel_o;
    logic [2:0]         wb_cti_o;
    logic [XLEN - 1:0]  wb_dat_o;
    logic               rsp_error;
    logic [XLEN - 1:0]  rsp_rdata;
  } pin_sample_t;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Start in reset and drive only the request and response inputs of the bridge.
  logic               clk = 1'b0;
  logic               rst_l = 1'b0;
  logic               req_valid = 1'b0;
  logic               req_ready;
  logic               req_write = 1'b0;
  logic [ XLEN - 1:0] req_addr = '0;
  logic [ XLEN - 1:0] req_wdata = '0;
  logic [LANES - 1:0] req_strb = '0;
  logic               rsp_valid;
  logic               rsp_ready = 1'b0;
  logic [ XLEN - 1:0] rsp_rdata;
  logic               rsp_error;
  logic               wb_cyc_o;
  logic               wb_stb_o;
  logic               wb_we_o;
  logic [ XLEN - 1:0] wb_adr_o;
  logic [LANES - 1:0] wb_sel_o;
  logic [        2:0] wb_cti_o;
  logic [        1:0] wb_bte_o;
  logic [ XLEN - 1:0] wb_dat_i = '0;
  logic [ XLEN - 1:0] wb_dat_o;
  logic               wb_ack_i = 1'b0;
  logic               wb_err_i = 1'b0;
  logic [        2:0] wb_rty_i = '0;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the selected widths to the two sides of the bridge.
  riscv_bb2wb #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk      (clk),
    .rst_l    (rst_l),
    .req_valid(req_valid),
    .rsp_ready(rsp_ready),
    .req_addr (req_addr),
    .rsp_valid(rsp_valid),
    .req_write(req_write),
    .req_strb (req_strb),
    .req_wdata(req_wdata),
    .rsp_rdata(rsp_rdata),
    .req_ready(req_ready),
    .rsp_error(rsp_error),
    .wb_adr_o (wb_adr_o),
    .wb_dat_o (wb_dat_o),
    .wb_sel_o (wb_sel_o),
    .wb_we_o  (wb_we_o),
    .wb_cyc_o (wb_cyc_o),
    .wb_stb_o (wb_stb_o),
    .wb_cti_o (wb_cti_o),
    .wb_bte_o (wb_bte_o),
    .wb_dat_i (wb_dat_i),
    .wb_ack_i (wb_ack_i),
    .wb_err_i (wb_err_i),
    .wb_rty_i (wb_rty_i)
  );

  // Attach only the local bridge classes to this instance.
  `include "riscv_bb2wb_support.svh"

  // Retain agent state for the lifetime of the testbench.
  bridge_environment environment;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Sampling uses the active edge, before nonblocking RTL assignments update.
  always @(posedge clk) begin : p_monitor
    if (environment != null) begin
      environment.sample();
    end
  end

  // Run the environment at the selected processor width.
  initial begin : p_stimulus
    if (XLEN != 32 && XLEN != 64) begin
      $fatal(1, "Unsupported XLEN");
    end
    environment = new();
    environment.run();
    $display("PASS riscv_bb2wb_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end

  // Terminate a stalled scenario.
  initial begin : p_watchdog
    #10000;
    $fatal(1, "Bridge transaction timeout");
  end
endmodule
