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
//              TL to AXI bridge testbench                                    //
//              Native class verification                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_tl2axi_testbench #(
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
  localparam logic [1:0] AXI4_OKAY = 2'b00;
  localparam logic [1:0] AXI4_DECERR = 2'b11;

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Capture the complete observed set before each active edge. The final
  // snapshot verifies that no response survives a completed transfer.
  typedef struct packed {
    // Preserve each monitored output in four-state form.
    logic               tl_a_ready;
    logic               tl_d_valid;
    logic               axi4_aw_valid;
    logic [9:0]         axi4_aw_id;
    logic [7:0]         axi4_aw_len;
    logic [XLEN - 1:0]  axi4_aw_addr;
    logic [2:0]         axi4_aw_size;
    logic               axi4_w_valid;
    logic [XLEN - 1:0]  axi4_w_data;
    logic [LANES - 1:0] axi4_w_strb;
    logic               axi4_w_last;
    logic               axi4_b_ready;
    logic               axi4_ar_valid;
    logic [XLEN - 1:0]  axi4_ar_addr;
    logic [2:0]         axi4_ar_size;
    logic [9:0]         axi4_ar_id;
    logic [7:0]         axi4_ar_len;
    logic               axi4_r_ready;
    logic [2:0]         tl_d_opcode;
    logic [9:0]         tl_d_source;
    logic [2:0]         tl_d_size;
    logic               tl_d_denied;
    logic               tl_d_corrupt;
    logic [XLEN - 1:0]  tl_d_data;
  } pin_sample_t;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Start in reset and drive only the request and response inputs of the bridge.
  logic               clk = 1'b0;
  logic               rst_l = 1'b0;
  logic               tl_a_valid = 1'b0;
  logic               tl_a_ready;
  logic [        2:0] tl_a_opcode = '0;
  logic [        2:0] tl_a_param = '0;
  logic [        2:0] tl_a_size = '0;
  logic [        9:0] tl_a_source = '0;
  logic [ XLEN - 1:0] tl_a_address = '0;
  logic [LANES - 1:0] tl_a_mask = '0;
  logic [ XLEN - 1:0] tl_a_data = '0;
  logic               tl_a_corrupt = 1'b0;
  logic               tl_d_valid;
  logic               tl_d_ready = 1'b0;
  logic [        2:0] tl_d_opcode;
  logic [        1:0] tl_d_param;
  logic [        2:0] tl_d_size;
  logic [        9:0] tl_d_source;
  logic               tl_d_sink;
  logic               tl_d_denied;
  logic [ XLEN - 1:0] tl_d_data;
  logic               tl_d_corrupt;
  logic [        9:0] axi4_aw_id;
  logic [ XLEN - 1:0] axi4_aw_addr;
  logic [        7:0] axi4_aw_len;
  logic [        2:0] axi4_aw_size;
  logic [        1:0] axi4_aw_burst;
  logic               axi4_aw_lock;
  logic [        3:0] axi4_aw_cache;
  logic [        2:0] axi4_aw_prot;
  logic [        3:0] axi4_aw_qos;
  logic [        3:0] axi4_aw_region;
  logic [        9:0] axi4_aw_user;
  logic               axi4_aw_valid;
  logic               axi4_aw_ready = 1'b0;
  logic [ XLEN - 1:0] axi4_w_data;
  logic [LANES - 1:0] axi4_w_strb;
  logic               axi4_w_last;
  logic [        9:0] axi4_w_user;
  logic               axi4_w_valid;
  logic               axi4_w_ready = 1'b0;
  logic [        9:0] axi4_b_id = '0;
  logic [        1:0] axi4_b_resp = '0;
  logic [        9:0] axi4_b_user = '0;
  logic               axi4_b_valid = 1'b0;
  logic               axi4_b_ready;
  logic [        9:0] axi4_ar_id;
  logic [ XLEN - 1:0] axi4_ar_addr;
  logic [        7:0] axi4_ar_len;
  logic [        2:0] axi4_ar_size;
  logic [        1:0] axi4_ar_burst;
  logic               axi4_ar_lock;
  logic [        3:0] axi4_ar_cache;
  logic [        2:0] axi4_ar_prot;
  logic [        3:0] axi4_ar_qos;
  logic [        3:0] axi4_ar_region;
  logic [        9:0] axi4_ar_user;
  logic               axi4_ar_valid;
  logic               axi4_ar_ready = 1'b0;
  logic [        9:0] axi4_r_id = '0;
  logic [ XLEN - 1:0] axi4_r_data = '0;
  logic [        1:0] axi4_r_resp = '0;
  logic               axi4_r_last = 1'b0;
  logic [        9:0] axi4_r_user = '0;
  logic               axi4_r_valid = 1'b0;
  logic               axi4_r_ready;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the selected widths to the two sides of the bridge.
  riscv_tl2axi #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk           (clk),
    .rst_l         (rst_l),
    .tl_a_valid    (tl_a_valid),
    .tl_a_ready    (tl_a_ready),
    .tl_a_opcode   (tl_a_opcode),
    .tl_a_param    (tl_a_param),
    .tl_a_size     (tl_a_size),
    .tl_a_source   (tl_a_source),
    .tl_a_address  (tl_a_address),
    .tl_a_mask     (tl_a_mask),
    .tl_a_data     (tl_a_data),
    .tl_a_corrupt  (tl_a_corrupt),
    .tl_d_valid    (tl_d_valid),
    .tl_d_ready    (tl_d_ready),
    .tl_d_opcode   (tl_d_opcode),
    .tl_d_param    (tl_d_param),
    .tl_d_size     (tl_d_size),
    .tl_d_source   (tl_d_source),
    .tl_d_sink     (tl_d_sink),
    .tl_d_denied   (tl_d_denied),
    .tl_d_data     (tl_d_data),
    .tl_d_corrupt  (tl_d_corrupt),
    .axi4_aw_id    (axi4_aw_id),
    .axi4_aw_addr  (axi4_aw_addr),
    .axi4_aw_len   (axi4_aw_len),
    .axi4_aw_size  (axi4_aw_size),
    .axi4_aw_burst (axi4_aw_burst),
    .axi4_aw_lock  (axi4_aw_lock),
    .axi4_aw_cache (axi4_aw_cache),
    .axi4_aw_prot  (axi4_aw_prot),
    .axi4_aw_qos   (axi4_aw_qos),
    .axi4_aw_region(axi4_aw_region),
    .axi4_aw_user  (axi4_aw_user),
    .axi4_aw_valid (axi4_aw_valid),
    .axi4_aw_ready (axi4_aw_ready),
    .axi4_ar_id    (axi4_ar_id),
    .axi4_ar_addr  (axi4_ar_addr),
    .axi4_ar_len   (axi4_ar_len),
    .axi4_ar_size  (axi4_ar_size),
    .axi4_ar_burst (axi4_ar_burst),
    .axi4_ar_lock  (axi4_ar_lock),
    .axi4_ar_cache (axi4_ar_cache),
    .axi4_ar_prot  (axi4_ar_prot),
    .axi4_ar_qos   (axi4_ar_qos),
    .axi4_ar_region(axi4_ar_region),
    .axi4_ar_user  (axi4_ar_user),
    .axi4_ar_valid (axi4_ar_valid),
    .axi4_ar_ready (axi4_ar_ready),
    .axi4_w_data   (axi4_w_data),
    .axi4_w_strb   (axi4_w_strb),
    .axi4_w_last   (axi4_w_last),
    .axi4_w_user   (axi4_w_user),
    .axi4_w_valid  (axi4_w_valid),
    .axi4_w_ready  (axi4_w_ready),
    .axi4_r_id     (axi4_r_id),
    .axi4_r_data   (axi4_r_data),
    .axi4_r_resp   (axi4_r_resp),
    .axi4_r_last   (axi4_r_last),
    .axi4_r_user   (axi4_r_user),
    .axi4_r_valid  (axi4_r_valid),
    .axi4_r_ready  (axi4_r_ready),
    .axi4_b_id     (axi4_b_id),
    .axi4_b_resp   (axi4_b_resp),
    .axi4_b_user   (axi4_b_user),
    .axi4_b_valid  (axi4_b_valid),
    .axi4_b_ready  (axi4_b_ready)
  );

  // Attach only the local bridge classes to this instance.
  `include "riscv_tl2axi_support.svh"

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
    $display("PASS riscv_tl2axi_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end

  // Terminate a stalled scenario.
  initial begin : p_watchdog
    #10000;
    $fatal(1, "Bridge transaction timeout");
  end
endmodule
