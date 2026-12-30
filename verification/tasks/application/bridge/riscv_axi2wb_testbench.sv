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
//              AXI to WB bridge testbench                                    //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_axi2wb_testbench #(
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
  localparam logic [1:0] AXI4_OKAY = 2'b00;
  localparam logic [1:0] AXI4_SLVERR = 2'b10;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Start in reset and drive only the request and response inputs of the bridge.
  logic               clk = 1'b0;
  logic               rst_l = 1'b0;
  logic [        9:0] axi4_aw_id = '0;
  logic [ XLEN - 1:0] axi4_aw_addr = '0;
  logic [        7:0] axi4_aw_len = '0;
  logic [        2:0] axi4_aw_size = '0;
  logic [        1:0] axi4_aw_burst = '0;
  logic               axi4_aw_lock = 1'b0;
  logic [        3:0] axi4_aw_cache = '0;
  logic [        2:0] axi4_aw_prot = '0;
  logic [        3:0] axi4_aw_qos = '0;
  logic [        3:0] axi4_aw_region = '0;
  logic [        9:0] axi4_aw_user = '0;
  logic               axi4_aw_valid = 1'b0;
  logic               axi4_aw_ready;
  logic [        9:0] axi4_ar_id = '0;
  logic [ XLEN - 1:0] axi4_ar_addr = '0;
  logic [        7:0] axi4_ar_len = '0;
  logic [        2:0] axi4_ar_size = '0;
  logic [        1:0] axi4_ar_burst = '0;
  logic               axi4_ar_lock = 1'b0;
  logic [        3:0] axi4_ar_cache = '0;
  logic [        2:0] axi4_ar_prot = '0;
  logic [        3:0] axi4_ar_qos = '0;
  logic [        3:0] axi4_ar_region = '0;
  logic [        9:0] axi4_ar_user = '0;
  logic               axi4_ar_valid = 1'b0;
  logic               axi4_ar_ready;
  logic [ XLEN - 1:0] axi4_w_data = '0;
  logic [LANES - 1:0] axi4_w_strb = '0;
  logic               axi4_w_last = 1'b0;
  logic [        9:0] axi4_w_user = '0;
  logic               axi4_w_valid = 1'b0;
  logic               axi4_w_ready;
  logic [        9:0] axi4_r_id;
  logic [ XLEN - 1:0] axi4_r_data;
  logic [        1:0] axi4_r_resp;
  logic               axi4_r_last;
  logic [        9:0] axi4_r_user;
  logic               axi4_r_valid;
  logic               axi4_r_ready = 1'b0;
  logic [        9:0] axi4_b_id;
  logic [        1:0] axi4_b_resp;
  logic [        9:0] axi4_b_user;
  logic               axi4_b_valid;
  logic               axi4_b_ready = 1'b0;
  logic [ XLEN - 1:0] wb_adr_o;
  logic [ XLEN - 1:0] wb_dat_o;
  logic [LANES - 1:0] wb_sel_o;
  logic               wb_we_o;
  logic               wb_cyc_o;
  logic               wb_stb_o;
  logic [        2:0] wb_cti_o;
  logic [        1:0] wb_bte_o;
  logic [ XLEN - 1:0] wb_dat_i = '0;
  logic               wb_ack_i = 1'b0;
  logic               wb_err_i = 1'b0;
  logic [        2:0] wb_rty_i = '0;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the selected widths to the two sides of the bridge.
  riscv_axi2wb #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk           (clk),
    .rst_l         (rst_l),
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
    .axi4_b_ready  (axi4_b_ready),
    .wb_adr_o      (wb_adr_o),
    .wb_dat_o      (wb_dat_o),
    .wb_sel_o      (wb_sel_o),
    .wb_we_o       (wb_we_o),
    .wb_cyc_o      (wb_cyc_o),
    .wb_stb_o      (wb_stb_o),
    .wb_cti_o      (wb_cti_o),
    .wb_bte_o      (wb_bte_o),
    .wb_dat_i      (wb_dat_i),
    .wb_ack_i      (wb_ack_i),
    .wb_err_i      (wb_err_i),
    .wb_rty_i      (wb_rty_i)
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
    if (write_en) begin
      // Present W before AW. The bridge must buffer the data until AW arrives.
      axi4_w_valid = 1'b1;
      axi4_w_last  = 1'b1;
      axi4_w_strb  = mask;
      axi4_w_data  = WRITE_DATA;
      if (axi4_w_ready !== 1'b1) begin
        $fatal(1, "riscv_axi2wb mismatch on axi4_w_ready");
      end
      tick();
      axi4_w_valid  = 1'b0;
      axi4_aw_valid = 1'b1;
      axi4_aw_id    = 10'd25;
      axi4_aw_addr  = address;
      axi4_aw_size  = size_code;
      axi4_aw_burst = 2'd1;
      if (axi4_aw_ready !== 1'b1) begin
        $fatal(1, "riscv_axi2wb mismatch on axi4_aw_ready");
      end
      if (axi4_b_valid !== 1'b0) begin
        $fatal(1, "riscv_axi2wb mismatch on axi4_b_valid");
      end
      tick();
      axi4_aw_valid = 1'b0;
    end else begin
      axi4_ar_valid = 1'b1;
      axi4_ar_id    = 10'd37;
      axi4_ar_addr  = address;
      axi4_ar_size  = size_code;
      axi4_ar_burst = 2'd1;
      if (axi4_ar_ready !== 1'b1) begin
        $fatal(1, "riscv_axi2wb mismatch on axi4_ar_ready");
      end
      tick();
      axi4_ar_valid = 1'b0;
    end
    tick();
    // Check payload and control on consecutive cycles under backpressure.
    repeat (2) begin
      if (axi4_b_valid !== 1'b0) begin
        $fatal(1, "riscv_axi2wb mismatch on axi4_b_valid");
      end
      if (axi4_r_valid !== 1'b0) begin
        $fatal(1, "riscv_axi2wb mismatch on axi4_r_valid");
      end
      if (wb_cyc_o !== 1'b1) begin
        $fatal(1, "riscv_axi2wb mismatch on wb_cyc_o");
      end
      if (wb_stb_o !== 1'b1) begin
        $fatal(1, "riscv_axi2wb mismatch on wb_stb_o");
      end
      if (wb_adr_o !== TEST_ADDR) begin
        $fatal(1, "riscv_axi2wb mismatch on wb_adr_o");
      end
      if (wb_we_o !== write_en) begin
        $fatal(1, "riscv_axi2wb mismatch on wb_we_o");
      end
      if (wb_sel_o !== mask) begin
        $fatal(1, "riscv_axi2wb mismatch on wb_sel_o");
      end
      if (wb_cti_o !== 3'd0) begin
        $fatal(1, "riscv_axi2wb mismatch on wb_cti_o");
      end
      if (write_en) begin
        if (wb_dat_o !== WRITE_DATA) begin
          $fatal(1, "riscv_axi2wb mismatch on wb_dat_o");
        end
      end
      tick();
    end
    wb_ack_i = !failed;
    wb_err_i = failed;
    wb_dat_i = READ_DATA;
    tick();
    wb_ack_i = 1'b0;
    wb_err_i = 1'b0;
    // Check response identity, data and error propagation before consuming it.
    repeat (2) begin
      if (write_en) begin
        if (axi4_b_valid !== 1'b1) begin
          $fatal(1, "riscv_axi2wb mismatch on axi4_b_valid");
        end
        if (axi4_b_id !== 10'd25) begin
          $fatal(1, "riscv_axi2wb mismatch on axi4_b_id");
        end
        if (axi4_b_resp !== (failed ? AXI4_SLVERR : AXI4_OKAY)) begin
          $fatal(1, "riscv_axi2wb mismatch on axi4_b_resp");
        end
        if (axi4_r_valid !== 1'b0) begin
          $fatal(1, "riscv_axi2wb mismatch on axi4_r_valid");
        end
      end else begin
        if (axi4_r_valid !== 1'b1) begin
          $fatal(1, "riscv_axi2wb mismatch on axi4_r_valid");
        end
        if (axi4_r_id !== 10'd37) begin
          $fatal(1, "riscv_axi2wb mismatch on axi4_r_id");
        end
        if (axi4_r_resp !== (failed ? AXI4_SLVERR : AXI4_OKAY)) begin
          $fatal(1, "riscv_axi2wb mismatch on axi4_r_resp");
        end
        if (axi4_r_last !== 1'b1) begin
          $fatal(1, "riscv_axi2wb mismatch on axi4_r_last");
        end
        if (axi4_b_valid !== 1'b0) begin
          $fatal(1, "riscv_axi2wb mismatch on axi4_b_valid");
        end
      end
      if (!write_en && !failed) begin
        if (axi4_r_data !== READ_DATA) begin
          $fatal(1, "riscv_axi2wb mismatch on axi4_r_data");
        end
      end
      tick();
    end
    axi4_b_ready = 1'b1;
    axi4_r_ready = 1'b1;
    tick();
    axi4_b_ready = 1'b0;
    axi4_r_ready = 1'b0;
    if (axi4_b_valid !== 1'b0) begin
      $fatal(1, "riscv_axi2wb mismatch on axi4_b_valid");
    end
    if (axi4_r_valid !== 1'b0) begin
      $fatal(1, "riscv_axi2wb mismatch on axi4_r_valid");
    end
    if (wb_cyc_o !== 1'b0) begin
      $fatal(1, "riscv_axi2wb mismatch on wb_cyc_o");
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
    $display("PASS riscv_axi2wb_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end
endmodule
