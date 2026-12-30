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
//              TL to AHB bridge testbench                                    //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_tl2ahb_testbench #(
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
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Track only transfers that reached the end of response and drain checks.
  integer       completed_transfers = 0;
  // Index by {write_en, failed, partial} to detect missing or repeated scenarios.
  logic   [7:0] checked_scenarios = '0;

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
  logic               ahb4_hsel;
  logic [ XLEN - 1:0] ahb4_haddr;
  logic [        1:0] ahb4_htrans;
  logic               ahb4_hwrite;
  logic [        2:0] ahb4_hsize;
  logic [        2:0] ahb4_hburst;
  logic [        3:0] ahb4_hprot;
  logic               ahb4_hmastlock;
  logic               ahb4_hreadyin;
  logic [ XLEN - 1:0] ahb4_hwdata;
  logic [ XLEN - 1:0] ahb4_hrdata = '0;
  logic               ahb4_hreadyout = 1'b0;
  logic               ahb4_hresp = 1'b0;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the selected widths to the two sides of the bridge.
  riscv_tl2ahb #(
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

  // Attach only the local bridge tasks to this instance.
  `include "riscv_tl2ahb_support.svh"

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
    $display("PASS riscv_tl2ahb_testbench XLEN=%0d transactions=%0d", XLEN, completed_transfers);
    $finish;
  end
endmodule
