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
      $fatal(1, "riscv_tl2ahb mismatch on tl_a_ready");
    end
    tick();
    tl_a_valid = 1'b0;
    // Check payload and control on consecutive cycles under backpressure.
    repeat (2) begin
      if (tl_d_valid !== 1'b0) begin
        $fatal(1, "riscv_tl2ahb mismatch on tl_d_valid");
      end
      if (ahb4_hsel !== 1'b1) begin
        $fatal(1, "riscv_tl2ahb mismatch on ahb4_hsel");
      end
      if (ahb4_htrans !== 2'd2) begin
        $fatal(1, "riscv_tl2ahb mismatch on ahb4_htrans");
      end
      if (ahb4_haddr !== address) begin
        $fatal(1, "riscv_tl2ahb mismatch on ahb4_haddr");
      end
      if (ahb4_hwrite !== write_en) begin
        $fatal(1, "riscv_tl2ahb mismatch on ahb4_hwrite");
      end
      if (ahb4_hsize !== size_code) begin
        $fatal(1, "riscv_tl2ahb mismatch on ahb4_hsize");
      end
      tick();
    end
    ahb4_hreadyout = 1'b1;
    tick();
    ahb4_hreadyout = 1'b0;
    ahb4_hresp     = failed;
    ahb4_hrdata    = READ_DATA;
    if (ahb4_hsel !== 1'b0) begin
      $fatal(1, "riscv_tl2ahb mismatch on ahb4_hsel");
    end
    if (write_en) begin
      if (ahb4_hwdata !== WRITE_DATA) begin
        $fatal(1, "riscv_tl2ahb mismatch on ahb4_hwdata");
      end
    end
    tick();
    if (tl_d_valid !== 1'b0) begin
      $fatal(1, "riscv_tl2ahb mismatch on tl_d_valid");
    end
    ahb4_hreadyout = 1'b1;
    tick();
    ahb4_hreadyout = 1'b0;
    ahb4_hresp     = 1'b0;
    // Check response identity, data and error propagation before consuming it.
    repeat (2) begin
      if (tl_d_valid !== 1'b1) begin
        $fatal(1, "riscv_tl2ahb mismatch on tl_d_valid");
      end
      if (tl_d_opcode !== (write_en ? TL_ACCESS_ACK : TL_ACCESS_ACK_DATA)) begin
        $fatal(1, "riscv_tl2ahb mismatch on tl_d_opcode");
      end
      if (tl_d_source !== 10'd11) begin
        $fatal(1, "riscv_tl2ahb mismatch on tl_d_source");
      end
      if (tl_d_size !== size_code) begin
        $fatal(1, "riscv_tl2ahb mismatch on tl_d_size");
      end
      if (tl_d_denied !== failed) begin
        $fatal(1, "riscv_tl2ahb mismatch on tl_d_denied");
      end
      if (tl_d_corrupt !== failed && !write_en) begin
        $fatal(1, "riscv_tl2ahb mismatch on tl_d_corrupt");
      end
      if (!write_en && !failed) begin
        if (tl_d_data !== READ_DATA) begin
          $fatal(1, "riscv_tl2ahb mismatch on tl_d_data");
        end
      end
      tick();
    end
    tl_d_ready = 1'b1;
    tick();
    tl_d_ready = 1'b0;
    if (tl_d_valid !== 1'b0) begin
      $fatal(1, "riscv_tl2ahb mismatch on tl_d_valid");
    end
    if (ahb4_hsel !== 1'b0) begin
      $fatal(1, "riscv_tl2ahb mismatch on ahb4_hsel");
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
    $display("PASS riscv_tl2ahb_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end
endmodule
