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
//              BB to AXI bridge testbench                                    //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_bb2axi_testbench #(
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
  localparam logic [1:0] AXI4_OKAY = 2'b00;
  localparam logic [1:0] AXI4_DECERR = 2'b11;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Start in reset and drive only the request and response inputs of the bridge.
  logic               clk = 1'b0;
  logic               rst_l = 1'b0;
  logic               req_valid = 1'b0;
  logic               rsp_ready = 1'b0;
  logic [ XLEN - 1:0] req_addr = '0;
  logic               rsp_valid;
  logic               req_write = 1'b0;
  logic [LANES - 1:0] req_strb = '0;
  logic [ XLEN - 1:0] req_wdata = '0;
  logic [ XLEN - 1:0] rsp_rdata;
  logic               req_ready;
  logic               rsp_error;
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
  logic [ XLEN - 1:0] axi4_w_data;
  logic [LANES - 1:0] axi4_w_strb;
  logic               axi4_w_last;
  logic [        9:0] axi4_w_user;
  logic               axi4_w_valid;
  logic               axi4_w_ready = 1'b0;
  logic [        9:0] axi4_r_id = '0;
  logic [ XLEN - 1:0] axi4_r_data = '0;
  logic [        1:0] axi4_r_resp = '0;
  logic               axi4_r_last = 1'b0;
  logic [        9:0] axi4_r_user = '0;
  logic               axi4_r_valid = 1'b0;
  logic               axi4_r_ready;
  logic [        9:0] axi4_b_id = '0;
  logic [        1:0] axi4_b_resp = '0;
  logic [        9:0] axi4_b_user = '0;
  logic               axi4_b_valid = 1'b0;
  logic               axi4_b_ready;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the selected widths to the two sides of the bridge.
  riscv_bb2axi #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk           (clk),
    .rst_l         (rst_l),
    .req_valid     (req_valid),
    .rsp_ready     (rsp_ready),
    .req_addr      (req_addr),
    .rsp_valid     (rsp_valid),
    .req_write     (req_write),
    .req_strb      (req_strb),
    .req_wdata     (req_wdata),
    .rsp_rdata     (rsp_rdata),
    .req_ready     (req_ready),
    .rsp_error     (rsp_error),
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

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Drive requests while the clock is low and sample after all registered updates.
  task automatic tick;
    #5 clk = 1'b1;
    #5 clk = 1'b0;
  endtask

  // One outstanding request, a stalled destination and exactly one response.
  task automatic transfer(input logic write_en,  // Set for writes and clear for reads.
                          input logic failed,  // Inject a downstream error response.
                          input logic partial);  // Select just the most significant byte lane.
    // Derive enabled bytes independently of the outgoing bus mask.
    logic [LANES - 1:0] mask;
    mask = ALL_LANES;
    if (partial) begin
      mask = LAST_LANE;
    end
    // Issue the upstream request with a nonzero tag where supported.
    req_addr  = TEST_ADDR;
    req_valid = 1'b1;
    req_write = write_en;
    req_strb  = (write_en ? mask : '0);
    req_wdata = WRITE_DATA;
    if (req_ready !== 1'b1) begin
      $fatal(1, "riscv_bb2axi mismatch on req_ready");
    end
    tick();
    req_valid = 1'b0;
    // Check payload and control on consecutive cycles under backpressure.
    if (write_en) begin
      repeat (2) begin
        if (rsp_valid !== 1'b0) begin
          $fatal(1, "riscv_bb2axi mismatch on rsp_valid");
        end
        if (axi4_aw_valid !== 1'b1) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_aw_valid");
        end
        if (axi4_aw_id !== 10'd0) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_aw_id");
        end
        if (axi4_aw_len !== 8'd0) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_aw_len");
        end
        if (axi4_aw_addr !== TEST_ADDR) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_aw_addr");
        end
        if (axi4_aw_size !== FULL_SIZE) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_aw_size");
        end
        if (axi4_w_valid !== 1'b1) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_w_valid");
        end
        if (axi4_w_data !== WRITE_DATA) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_w_data");
        end
        if (axi4_w_strb !== mask) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_w_strb");
        end
        if (axi4_w_last !== 1'b1) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_w_last");
        end
        if (axi4_b_ready !== 1'b0) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_b_ready");
        end
        tick();
      end
      axi4_aw_ready = 1'b1;
      tick();
      axi4_aw_ready = 1'b0;
      if (axi4_aw_valid !== 1'b0) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_aw_valid");
      end
      if (axi4_w_valid !== 1'b1) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_w_valid");
      end
      if (axi4_w_data !== WRITE_DATA) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_w_data");
      end
      if (axi4_w_strb !== mask) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_w_strb");
      end
      if (axi4_b_ready !== 1'b0) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_b_ready");
      end
      axi4_w_ready = 1'b1;
      tick();
      axi4_w_ready = 1'b0;
      if (axi4_w_valid !== 1'b0) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_w_valid");
      end
      if (axi4_b_ready !== 1'b1) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_b_ready");
      end
      axi4_b_valid = 1'b1;
      axi4_b_resp  = (failed ? AXI4_DECERR : AXI4_OKAY);
      tick();
      axi4_b_valid = 1'b0;
    end else begin
      repeat (2) begin
        if (rsp_valid !== 1'b0) begin
          $fatal(1, "riscv_bb2axi mismatch on rsp_valid");
        end
        if (axi4_ar_valid !== 1'b1) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_ar_valid");
        end
        if (axi4_ar_addr !== TEST_ADDR) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_ar_addr");
        end
        if (axi4_ar_size !== FULL_SIZE) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_ar_size");
        end
        if (axi4_ar_id !== 10'd0) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_ar_id");
        end
        if (axi4_ar_len !== 8'd0) begin
          $fatal(1, "riscv_bb2axi mismatch on axi4_ar_len");
        end
        tick();
      end
      axi4_ar_ready = 1'b1;
      tick();
      axi4_ar_ready = 1'b0;
      if (axi4_ar_valid !== 1'b0) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_ar_valid");
      end
      if (axi4_r_ready !== 1'b1) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_r_ready");
      end
      axi4_r_valid = 1'b1;
      axi4_r_data  = READ_DATA;
      axi4_r_last  = 1'b1;
      axi4_r_resp  = (failed ? AXI4_DECERR : AXI4_OKAY);
      tick();
      axi4_r_valid = 1'b0;
    end
    // Check response identity, data and error propagation before consuming it.
    repeat (2) begin
      if (rsp_valid !== 1'b1) begin
        $fatal(1, "riscv_bb2axi mismatch on rsp_valid");
      end
      if (rsp_error !== failed) begin
        $fatal(1, "riscv_bb2axi mismatch on rsp_error");
      end
      if (!write_en && !failed) begin
        if (rsp_rdata !== READ_DATA) begin
          $fatal(1, "riscv_bb2axi mismatch on rsp_rdata");
        end
      end
      tick();
    end
    rsp_ready = 1'b1;
    tick();
    rsp_ready = 1'b0;
    if (rsp_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2axi mismatch on rsp_valid");
    end
    if (axi4_aw_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_aw_valid");
    end
    if (axi4_w_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_w_valid");
    end
    if (axi4_ar_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_ar_valid");
    end
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Hold reset for two ticks before exercising the stalled and error cases.
  initial begin : p_stimulus
    // Keep active-low reset asserted across both edges.
    tick();
    tick();
    rst_l = 1'b1;
    tick();
    // Full read and write, top byte write, failed read and failed write.
    transfer(1'b0, 1'b0, 1'b0);
    transfer(1'b1, 1'b0, 1'b0);
    transfer(1'b1, 1'b0, 1'b1);
    transfer(1'b0, 1'b1, 1'b0);
    transfer(1'b1, 1'b1, 1'b0);
    tick();
    $display("PASS riscv_bb2axi_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end
endmodule
