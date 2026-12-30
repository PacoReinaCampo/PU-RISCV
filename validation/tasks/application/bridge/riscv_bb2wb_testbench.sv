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
//              Task-based verification                                       //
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
      $fatal(1, "riscv_bb2wb mismatch on req_ready");
    end
    tick();
    req_valid = 1'b0;
    // Check payload and control on consecutive cycles under backpressure.
    repeat (2) begin
      if (rsp_valid !== 1'b0) begin
        $fatal(1, "riscv_bb2wb mismatch on rsp_valid");
      end
      if (wb_cyc_o !== 1'b1) begin
        $fatal(1, "riscv_bb2wb mismatch on wb_cyc_o");
      end
      if (wb_stb_o !== 1'b1) begin
        $fatal(1, "riscv_bb2wb mismatch on wb_stb_o");
      end
      if (wb_adr_o !== TEST_ADDR) begin
        $fatal(1, "riscv_bb2wb mismatch on wb_adr_o");
      end
      if (wb_we_o !== write_en) begin
        $fatal(1, "riscv_bb2wb mismatch on wb_we_o");
      end
      if (wb_sel_o !== mask) begin
        $fatal(1, "riscv_bb2wb mismatch on wb_sel_o");
      end
      if (wb_cti_o !== 3'd0) begin
        $fatal(1, "riscv_bb2wb mismatch on wb_cti_o");
      end
      if (write_en) begin
        if (wb_dat_o !== WRITE_DATA) begin
          $fatal(1, "riscv_bb2wb mismatch on wb_dat_o");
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
      if (rsp_valid !== 1'b1) begin
        $fatal(1, "riscv_bb2wb mismatch on rsp_valid");
      end
      if (rsp_error !== failed) begin
        $fatal(1, "riscv_bb2wb mismatch on rsp_error");
      end
      if (!write_en && !failed) begin
        if (rsp_rdata !== READ_DATA) begin
          $fatal(1, "riscv_bb2wb mismatch on rsp_rdata");
        end
      end
      tick();
    end
    rsp_ready = 1'b1;
    tick();
    rsp_ready = 1'b0;
    if (rsp_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2wb mismatch on rsp_valid");
    end
    if (wb_cyc_o !== 1'b0) begin
      $fatal(1, "riscv_bb2wb mismatch on wb_cyc_o");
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
    $display("PASS riscv_bb2wb_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end
endmodule
