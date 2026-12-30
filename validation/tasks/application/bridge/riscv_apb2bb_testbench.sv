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
//              APB to BB bridge testbench                                    //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_apb2bb_testbench #(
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
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Start in reset and drive only the request and response inputs of the bridge.
  logic               clk = 1'b0;
  logic               rst_l = 1'b0;
  logic               psel = 1'b0;
  logic               penable = 1'b0;
  logic [ XLEN - 1:0] paddr = '0;
  logic [        2:0] pprot = '0;
  logic               pwrite = 1'b0;
  logic [LANES - 1:0] pstrb = '0;
  logic [ XLEN - 1:0] pwdata = '0;
  logic [ XLEN - 1:0] prdata;
  logic               pready;
  logic               pslverr;
  logic               req_valid;
  logic               rsp_ready;
  logic [ XLEN - 1:0] req_addr;
  logic               rsp_valid = 1'b0;
  logic               req_write;
  logic [LANES - 1:0] req_strb;
  logic [ XLEN - 1:0] req_wdata;
  logic [ XLEN - 1:0] rsp_rdata = '0;
  logic               req_ready = 1'b0;
  logic               rsp_error = 1'b0;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the selected widths to the two sides of the bridge.
  riscv_apb2bb #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk      (clk),
    .rst_l    (rst_l),
    .psel     (psel),
    .penable  (penable),
    .paddr    (paddr),
    .pprot    (pprot),
    .pwrite   (pwrite),
    .pstrb    (pstrb),
    .pwdata   (pwdata),
    .prdata   (prdata),
    .pready   (pready),
    .pslverr  (pslverr),
    .req_valid(req_valid),
    .rsp_ready(rsp_ready),
    .req_addr (req_addr),
    .rsp_valid(rsp_valid),
    .req_write(req_write),
    .req_strb (req_strb),
    .req_wdata(req_wdata),
    .rsp_rdata(rsp_rdata),
    .req_ready(req_ready),
    .rsp_error(rsp_error)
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
    psel   = 1'b1;
    paddr  = TEST_ADDR;
    pwrite = write_en;
    pstrb  = (write_en ? mask : '0);
    pwdata = WRITE_DATA;
    tick();
    penable = 1'b1;
    tick();
    // Check payload and control on consecutive cycles under backpressure.
    repeat (2) begin
      if (pready !== 1'b0) begin
        $fatal(1, "riscv_apb2bb mismatch on pready");
      end
      if (req_valid !== 1'b1) begin
        $fatal(1, "riscv_apb2bb mismatch on req_valid");
      end
      if (req_addr !== TEST_ADDR) begin
        $fatal(1, "riscv_apb2bb mismatch on req_addr");
      end
      if (req_write !== write_en) begin
        $fatal(1, "riscv_apb2bb mismatch on req_write");
      end
      if (req_strb !== (write_en ? mask : '0)) begin
        $fatal(1, "riscv_apb2bb mismatch on req_strb");
      end
      if (write_en) begin
        if (req_wdata !== WRITE_DATA) begin
          $fatal(1, "riscv_apb2bb mismatch on req_wdata");
        end
      end
      tick();
    end
    req_ready = 1'b1;
    tick();
    req_ready = 1'b0;
    if (req_valid !== 1'b0) begin
      $fatal(1, "riscv_apb2bb mismatch on req_valid");
    end
    if (rsp_ready !== 1'b1) begin
      $fatal(1, "riscv_apb2bb mismatch on rsp_ready");
    end
    rsp_valid = 1'b1;
    rsp_error = failed;
    rsp_rdata = READ_DATA;
    tick();
    rsp_valid = 1'b0;
    // Check response identity, data and error propagation before consuming it.
    if (pready !== 1'b1) begin
      $fatal(1, "riscv_apb2bb mismatch on pready");
    end
    if (pslverr !== failed) begin
      $fatal(1, "riscv_apb2bb mismatch on pslverr");
    end
    if (!write_en && !failed) begin
      if (prdata !== READ_DATA) begin
        $fatal(1, "riscv_apb2bb mismatch on prdata");
      end
    end
    tick();
    psel    = 1'b0;
    penable = 1'b0;
    if (pready !== 1'b0) begin
      $fatal(1, "riscv_apb2bb mismatch on pready");
    end
    if (req_valid !== 1'b0) begin
      $fatal(1, "riscv_apb2bb mismatch on req_valid");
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
    $display("PASS riscv_apb2bb_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end
endmodule
