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
//              Task-based verification                                       //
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
    logic [ XLEN - 1:0] address;
    logic [        2:0] size_code;
    mask      = ALL_LANES;
    address   = TEST_ADDR;
    size_code = FULL_SIZE;
    if (partial) begin
      mask      = LAST_LANE;
      address   = LAST_ADDR;
      size_code = 3'd0;
    end
    // Issue the upstream request with a nonzero tag where supported.
    tl_a_valid   = 1'b1;
    tl_a_address = address;
    tl_a_source  = 10'd11;
    tl_a_size    = size_code;
    tl_a_opcode  = (write_en ? TL_PUT_FULL : TL_GET);
    tl_a_mask    = mask;
    tl_a_data    = WRITE_DATA;
    if (tl_a_ready !== 1'b1) begin
      $fatal(1, "riscv_tl2axi mismatch on tl_a_ready");
    end
    tick();
    tl_a_valid = 1'b0;
    // Check payload and control on consecutive cycles under backpressure.
    if (write_en) begin
      repeat (2) begin
        if (tl_d_valid !== 1'b0) begin
          $fatal(1, "riscv_tl2axi mismatch on tl_d_valid");
        end
        if (axi4_aw_valid !== 1'b1) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_aw_valid");
        end
        if (axi4_aw_id !== 10'd0) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_aw_id");
        end
        if (axi4_aw_len !== 8'd0) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_aw_len");
        end
        if (axi4_aw_addr !== address) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_aw_addr");
        end
        if (axi4_aw_size !== size_code) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_aw_size");
        end
        if (axi4_w_valid !== 1'b1) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_w_valid");
        end
        if (axi4_w_data !== WRITE_DATA) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_w_data");
        end
        if (axi4_w_strb !== mask) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_w_strb");
        end
        if (axi4_w_last !== 1'b1) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_w_last");
        end
        if (axi4_b_ready !== 1'b0) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_b_ready");
        end
        tick();
      end
      axi4_aw_ready = 1'b1;
      tick();
      axi4_aw_ready = 1'b0;
      if (axi4_aw_valid !== 1'b0) begin
        $fatal(1, "riscv_tl2axi mismatch on axi4_aw_valid");
      end
      if (axi4_w_valid !== 1'b1) begin
        $fatal(1, "riscv_tl2axi mismatch on axi4_w_valid");
      end
      if (axi4_w_data !== WRITE_DATA) begin
        $fatal(1, "riscv_tl2axi mismatch on axi4_w_data");
      end
      if (axi4_w_strb !== mask) begin
        $fatal(1, "riscv_tl2axi mismatch on axi4_w_strb");
      end
      if (axi4_b_ready !== 1'b0) begin
        $fatal(1, "riscv_tl2axi mismatch on axi4_b_ready");
      end
      axi4_w_ready = 1'b1;
      tick();
      axi4_w_ready = 1'b0;
      if (axi4_w_valid !== 1'b0) begin
        $fatal(1, "riscv_tl2axi mismatch on axi4_w_valid");
      end
      if (axi4_b_ready !== 1'b1) begin
        $fatal(1, "riscv_tl2axi mismatch on axi4_b_ready");
      end
      axi4_b_valid = 1'b1;
      axi4_b_resp  = (failed ? AXI4_DECERR : AXI4_OKAY);
      tick();
      axi4_b_valid = 1'b0;
    end else begin
      repeat (2) begin
        if (tl_d_valid !== 1'b0) begin
          $fatal(1, "riscv_tl2axi mismatch on tl_d_valid");
        end
        if (axi4_ar_valid !== 1'b1) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_ar_valid");
        end
        if (axi4_ar_addr !== address) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_ar_addr");
        end
        if (axi4_ar_size !== size_code) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_ar_size");
        end
        if (axi4_ar_id !== 10'd0) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_ar_id");
        end
        if (axi4_ar_len !== 8'd0) begin
          $fatal(1, "riscv_tl2axi mismatch on axi4_ar_len");
        end
        tick();
      end
      axi4_ar_ready = 1'b1;
      tick();
      axi4_ar_ready = 1'b0;
      if (axi4_ar_valid !== 1'b0) begin
        $fatal(1, "riscv_tl2axi mismatch on axi4_ar_valid");
      end
      if (axi4_r_ready !== 1'b1) begin
        $fatal(1, "riscv_tl2axi mismatch on axi4_r_ready");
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
      if (tl_d_valid !== 1'b1) begin
        $fatal(1, "riscv_tl2axi mismatch on tl_d_valid");
      end
      if (tl_d_opcode !== (write_en ? TL_ACCESS_ACK : TL_ACCESS_ACK_DATA)) begin
        $fatal(1, "riscv_tl2axi mismatch on tl_d_opcode");
      end
      if (tl_d_source !== 10'd11) begin
        $fatal(1, "riscv_tl2axi mismatch on tl_d_source");
      end
      if (tl_d_size !== size_code) begin
        $fatal(1, "riscv_tl2axi mismatch on tl_d_size");
      end
      if (tl_d_denied !== failed) begin
        $fatal(1, "riscv_tl2axi mismatch on tl_d_denied");
      end
      if (tl_d_corrupt !== failed && !write_en) begin
        $fatal(1, "riscv_tl2axi mismatch on tl_d_corrupt");
      end
      if (!write_en && !failed) begin
        if (tl_d_data !== READ_DATA) begin
          $fatal(1, "riscv_tl2axi mismatch on tl_d_data");
        end
      end
      tick();
    end
    tl_d_ready = 1'b1;
    tick();
    tl_d_ready = 1'b0;
    if (tl_d_valid !== 1'b0) begin
      $fatal(1, "riscv_tl2axi mismatch on tl_d_valid");
    end
    if (axi4_aw_valid !== 1'b0) begin
      $fatal(1, "riscv_tl2axi mismatch on axi4_aw_valid");
    end
    if (axi4_w_valid !== 1'b0) begin
      $fatal(1, "riscv_tl2axi mismatch on axi4_w_valid");
    end
    if (axi4_ar_valid !== 1'b0) begin
      $fatal(1, "riscv_tl2axi mismatch on axi4_ar_valid");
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
    $display("PASS riscv_tl2axi_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end
endmodule
