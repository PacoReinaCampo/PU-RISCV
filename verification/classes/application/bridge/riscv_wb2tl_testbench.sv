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
//              WB to TL bridge testbench                                     //
//              Native class verification                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_wb2tl_testbench #(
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
  localparam logic [2:0] FULL_SIZE = XLEN == 32 ? 3'd2 : 3'd3;
  localparam logic [XLEN - 1:0] LAST_ADDR = TEST_ADDR + XLEN'(LANES - 1);
  localparam logic [2:0] TL_GET = 3'd4;
  localparam logic [2:0] TL_PUT_FULL = 3'd0;
  localparam logic [2:0] TL_ACCESS_ACK = 3'd0;
  localparam logic [2:0] TL_ACCESS_ACK_DATA = 3'd1;

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Capture the complete observed set before each active edge. The final
  // snapshot verifies that no response survives a completed transfer.
  typedef struct packed {
    // Preserve each monitored output in four-state form.
    logic               wb_ack_o;
    logic               wb_err_o;
    logic               tl_a_valid;
    logic [XLEN - 1:0]  tl_a_address;
    logic [2:0]         tl_a_size;
    logic [2:0]         tl_a_opcode;
    logic [LANES - 1:0] tl_a_mask;
    logic [9:0]         tl_a_source;
    logic [XLEN - 1:0]  tl_a_data;
    logic               tl_d_ready;
    logic [2:0]         wb_rty_o;
    logic [XLEN - 1:0]  wb_dat_o;
  } pin_sample_t;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Start in reset and drive only the request and response inputs of the bridge.
  logic               clk = 1'b0;
  logic               rst_l = 1'b0;
  logic               wb_cyc_i = 1'b0;
  logic               wb_stb_i = 1'b0;
  logic               wb_we_i = 1'b0;
  logic [ XLEN - 1:0] wb_adr_i = '0;
  logic [LANES - 1:0] wb_sel_i = '0;
  logic [        2:0] wb_cti_i = '0;
  logic [        1:0] wb_bte_i = '0;
  logic [ XLEN - 1:0] wb_dat_i = '0;
  logic [ XLEN - 1:0] wb_dat_o;
  logic               wb_ack_o;
  logic               wb_err_o;
  logic [        2:0] wb_rty_o;
  logic               tl_a_valid;
  logic               tl_a_ready = 1'b0;
  logic [        2:0] tl_a_opcode;
  logic [        2:0] tl_a_param;
  logic [        2:0] tl_a_size;
  logic [        9:0] tl_a_source;
  logic [ XLEN - 1:0] tl_a_address;
  logic [LANES - 1:0] tl_a_mask;
  logic [ XLEN - 1:0] tl_a_data;
  logic               tl_a_corrupt;
  logic               tl_d_valid = 1'b0;
  logic               tl_d_ready;
  logic [        2:0] tl_d_opcode = '0;
  logic [        1:0] tl_d_param = '0;
  logic [        2:0] tl_d_size = '0;
  logic [        9:0] tl_d_source = '0;
  logic               tl_d_sink = 1'b0;
  logic               tl_d_denied = 1'b0;
  logic [ XLEN - 1:0] tl_d_data = '0;
  logic               tl_d_corrupt = 1'b0;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the selected widths to the two sides of the bridge.
  riscv_wb2tl #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk         (clk),
    .rst_l       (rst_l),
    .wb_adr_i    (wb_adr_i),
    .wb_dat_i    (wb_dat_i),
    .wb_sel_i    (wb_sel_i),
    .wb_we_i     (wb_we_i),
    .wb_cyc_i    (wb_cyc_i),
    .wb_stb_i    (wb_stb_i),
    .wb_cti_i    (wb_cti_i),
    .wb_bte_i    (wb_bte_i),
    .wb_dat_o    (wb_dat_o),
    .wb_ack_o    (wb_ack_o),
    .wb_err_o    (wb_err_o),
    .wb_rty_o    (wb_rty_o),
    .tl_a_valid  (tl_a_valid),
    .tl_a_ready  (tl_a_ready),
    .tl_a_opcode (tl_a_opcode),
    .tl_a_param  (tl_a_param),
    .tl_a_size   (tl_a_size),
    .tl_a_source (tl_a_source),
    .tl_a_address(tl_a_address),
    .tl_a_mask   (tl_a_mask),
    .tl_a_data   (tl_a_data),
    .tl_a_corrupt(tl_a_corrupt),
    .tl_d_valid  (tl_d_valid),
    .tl_d_ready  (tl_d_ready),
    .tl_d_opcode (tl_d_opcode),
    .tl_d_param  (tl_d_param),
    .tl_d_size   (tl_d_size),
    .tl_d_source (tl_d_source),
    .tl_d_sink   (tl_d_sink),
    .tl_d_denied (tl_d_denied),
    .tl_d_data   (tl_d_data),
    .tl_d_corrupt(tl_d_corrupt)
  );

  // Attach only the local bridge classes to this instance.
  `include "riscv_wb2tl_support.svh"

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
    $display("PASS riscv_wb2tl_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end

  // Terminate a stalled scenario.
  initial begin : p_watchdog
    #10000;
    $fatal(1, "Bridge transaction timeout");
  end
endmodule
