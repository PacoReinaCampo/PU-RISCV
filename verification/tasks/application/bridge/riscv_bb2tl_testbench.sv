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
//              BB to TL bridge testbench                                     //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_bb2tl_testbench #(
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
  localparam logic [2:0] TL_GET = 3'd4;
  localparam logic [2:0] TL_PUT_FULL = 3'd0;
  localparam logic [2:0] TL_ACCESS_ACK = 3'd0;
  localparam logic [2:0] TL_ACCESS_ACK_DATA = 3'd1;
  localparam logic [2:0] TL_PUT_PARTIAL = 3'd1;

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
  riscv_bb2tl #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk         (clk),
    .rst_l       (rst_l),
    .req_valid   (req_valid),
    .rsp_ready   (rsp_ready),
    .req_addr    (req_addr),
    .rsp_valid   (rsp_valid),
    .req_write   (req_write),
    .req_strb    (req_strb),
    .req_wdata   (req_wdata),
    .rsp_rdata   (rsp_rdata),
    .req_ready   (req_ready),
    .rsp_error   (rsp_error),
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
      $fatal(1, "riscv_bb2tl mismatch on req_ready");
    end
    tick();
    req_valid = 1'b0;
    // Check payload and control on consecutive cycles under backpressure.
    repeat (2) begin
      if (rsp_valid !== 1'b0) begin
        $fatal(1, "riscv_bb2tl mismatch on rsp_valid");
      end
      if (tl_a_valid !== 1'b1) begin
        $fatal(1, "riscv_bb2tl mismatch on tl_a_valid");
      end
      if (tl_a_address !== TEST_ADDR) begin
        $fatal(1, "riscv_bb2tl mismatch on tl_a_address");
      end
      if (tl_a_size !== FULL_SIZE) begin
        $fatal(1, "riscv_bb2tl mismatch on tl_a_size");
      end
      if (tl_a_opcode !== (write_en ? (partial ? TL_PUT_PARTIAL : TL_PUT_FULL) : TL_GET)) begin
        $fatal(1, "riscv_bb2tl mismatch on tl_a_opcode");
      end
      if (tl_a_mask !== mask) begin
        $fatal(1, "riscv_bb2tl mismatch on tl_a_mask");
      end
      if (tl_a_source !== 10'd0) begin
        $fatal(1, "riscv_bb2tl mismatch on tl_a_source");
      end
      if (write_en) begin
        if (tl_a_data !== WRITE_DATA) begin
          $fatal(1, "riscv_bb2tl mismatch on tl_a_data");
        end
      end
      tick();
    end
    tl_a_ready = 1'b1;
    tick();
    tl_a_ready = 1'b0;
    if (tl_a_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2tl mismatch on tl_a_valid");
    end
    if (tl_d_ready !== 1'b1) begin
      $fatal(1, "riscv_bb2tl mismatch on tl_d_ready");
    end
    tl_d_valid   = 1'b1;
    tl_d_data    = READ_DATA;
    tl_d_opcode  = (write_en ? TL_ACCESS_ACK : TL_ACCESS_ACK_DATA);
    tl_d_size    = FULL_SIZE;
    tl_d_denied  = failed;
    tl_d_corrupt = failed && !write_en;
    tick();
    tl_d_valid = 1'b0;
    // Check response identity, data and error propagation before consuming it.
    repeat (2) begin
      if (rsp_valid !== 1'b1) begin
        $fatal(1, "riscv_bb2tl mismatch on rsp_valid");
      end
      if (rsp_error !== failed) begin
        $fatal(1, "riscv_bb2tl mismatch on rsp_error");
      end
      if (!write_en && !failed) begin
        if (rsp_rdata !== READ_DATA) begin
          $fatal(1, "riscv_bb2tl mismatch on rsp_rdata");
        end
      end
      tick();
    end
    rsp_ready = 1'b1;
    tick();
    rsp_ready = 1'b0;
    if (rsp_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2tl mismatch on rsp_valid");
    end
    if (tl_a_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2tl mismatch on tl_a_valid");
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
    $display("PASS riscv_bb2tl_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end
endmodule
