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
//              WB to BB bridge testbench                                     //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_wb2bb_testbench #(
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
  // Track only transfers that reached the end of response and drain checks.
  integer       completed_transfers = 0;
  // Index by {write_en, failed, partial} to detect missing or repeated scenarios.
  logic   [7:0] checked_scenarios = '0;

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
  logic               req_valid;
  logic               req_ready = 1'b0;
  logic               req_write;
  logic [ XLEN - 1:0] req_addr;
  logic [ XLEN - 1:0] req_wdata;
  logic [LANES - 1:0] req_strb;
  logic               rsp_valid = 1'b0;
  logic               rsp_ready;
  logic [ XLEN - 1:0] rsp_rdata = '0;
  logic               rsp_error = 1'b0;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the selected widths to the two sides of the bridge.
  riscv_wb2bb #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk      (clk),
    .rst_l    (rst_l),
    .wb_adr_i (wb_adr_i),
    .wb_dat_i (wb_dat_i),
    .wb_sel_i (wb_sel_i),
    .wb_we_i  (wb_we_i),
    .wb_cyc_i (wb_cyc_i),
    .wb_stb_i (wb_stb_i),
    .wb_cti_i (wb_cti_i),
    .wb_bte_i (wb_bte_i),
    .wb_dat_o (wb_dat_o),
    .wb_ack_o (wb_ack_o),
    .wb_err_o (wb_err_o),
    .wb_rty_o (wb_rty_o),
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

  // Attach only the local bridge tasks to this instance.
  `include "riscv_wb2bb_support.svh"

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
    // Require successful read, full and partial writes, and both error responses.
    if (completed_transfers !== 5 || checked_scenarios !== 8'h75) begin
      $fatal(1, "Incomplete bridge coverage: transactions=%0d scenarios=%b", completed_transfers, checked_scenarios);
    end
    $display("PASS riscv_wb2bb_testbench XLEN=%0d transactions=%0d", XLEN, completed_transfers);
    $finish;
  end
endmodule
