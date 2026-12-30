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
//              BB to AHB bridge testbench                                    //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_bb2ahb_testbench #(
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
  logic               ahb4_hsel;
  logic [ XLEN - 1:0] ahb4_haddr;
  logic [ XLEN - 1:0] ahb4_hwdata;
  logic [ XLEN - 1:0] ahb4_hrdata = '0;
  logic               ahb4_hwrite;
  logic [        2:0] ahb4_hsize;
  logic [        2:0] ahb4_hburst;
  logic [        3:0] ahb4_hprot;
  logic [        1:0] ahb4_htrans;
  logic               ahb4_hmastlock;
  logic               ahb4_hreadyin;
  logic               ahb4_hreadyout = 1'b0;
  logic               ahb4_hresp = 1'b0;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the selected widths to the two sides of the bridge.
  riscv_bb2ahb #(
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
    .ahb4_hsel     (ahb4_hsel),
    .ahb4_haddr    (ahb4_haddr),
    .ahb4_hwdata   (ahb4_hwdata),
    .ahb4_hrdata   (ahb4_hrdata),
    .ahb4_hwrite   (ahb4_hwrite),
    .ahb4_hsize    (ahb4_hsize),
    .ahb4_hburst   (ahb4_hburst),
    .ahb4_hprot    (ahb4_hprot),
    .ahb4_htrans   (ahb4_htrans),
    .ahb4_hmastlock(ahb4_hmastlock),
    .ahb4_hreadyin (ahb4_hreadyin),
    .ahb4_hreadyout(ahb4_hreadyout),
    .ahb4_hresp    (ahb4_hresp)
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
    req_addr  = TEST_ADDR;
    req_valid = 1'b1;
    req_write = write_en;
    req_strb  = (write_en ? mask : '0);
    req_wdata = WRITE_DATA;
    if (req_ready !== 1'b1) begin
      $fatal(1, "riscv_bb2ahb mismatch on req_ready");
    end
    tick();
    req_valid = 1'b0;
    // Check payload and control on consecutive cycles under backpressure.
    repeat (2) begin
      if (rsp_valid !== 1'b0) begin
        $fatal(1, "riscv_bb2ahb mismatch on rsp_valid");
      end
      if (ahb4_hsel !== 1'b1) begin
        $fatal(1, "riscv_bb2ahb mismatch on ahb4_hsel");
      end
      if (ahb4_htrans !== 2'd2) begin
        $fatal(1, "riscv_bb2ahb mismatch on ahb4_htrans");
      end
      if (ahb4_haddr !== address) begin
        $fatal(1, "riscv_bb2ahb mismatch on ahb4_haddr");
      end
      if (ahb4_hwrite !== write_en) begin
        $fatal(1, "riscv_bb2ahb mismatch on ahb4_hwrite");
      end
      if (ahb4_hsize !== size_code) begin
        $fatal(1, "riscv_bb2ahb mismatch on ahb4_hsize");
      end
      tick();
    end
    ahb4_hreadyout = 1'b1;
    tick();
    ahb4_hreadyout = 1'b0;
    ahb4_hresp     = failed;
    ahb4_hrdata    = READ_DATA;
    if (ahb4_hsel !== 1'b0) begin
      $fatal(1, "riscv_bb2ahb mismatch on ahb4_hsel");
    end
    if (write_en) begin
      if (ahb4_hwdata !== WRITE_DATA) begin
        $fatal(1, "riscv_bb2ahb mismatch on ahb4_hwdata");
      end
    end
    tick();
    if (rsp_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2ahb mismatch on rsp_valid");
    end
    ahb4_hreadyout = 1'b1;
    tick();
    ahb4_hreadyout = 1'b0;
    ahb4_hresp     = 1'b0;
    // Check response identity, data and error propagation before consuming it.
    repeat (2) begin
      if (rsp_valid !== 1'b1) begin
        $fatal(1, "riscv_bb2ahb mismatch on rsp_valid");
      end
      if (rsp_error !== failed) begin
        $fatal(1, "riscv_bb2ahb mismatch on rsp_error");
      end
      if (!write_en && !failed) begin
        if (rsp_rdata !== READ_DATA) begin
          $fatal(1, "riscv_bb2ahb mismatch on rsp_rdata");
        end
      end
      tick();
    end
    rsp_ready = 1'b1;
    tick();
    rsp_ready = 1'b0;
    if (rsp_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2ahb mismatch on rsp_valid");
    end
    if (ahb4_hsel !== 1'b0) begin
      $fatal(1, "riscv_bb2ahb mismatch on ahb4_hsel");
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
    $display("PASS riscv_bb2ahb_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end
endmodule
