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
//              AHB to APB bridge testbench                                   //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Exercise both data widths against an independent single-beat responder.
module riscv_ahb2apb_testbench #(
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
  logic               ahb4_hsel = 1'b0;
  logic [ XLEN - 1:0] ahb4_haddr = '0;
  logic [ XLEN - 1:0] ahb4_hwdata = '0;
  logic [ XLEN - 1:0] ahb4_hrdata;
  logic               ahb4_hwrite = 1'b0;
  logic [        2:0] ahb4_hsize = '0;
  logic [        2:0] ahb4_hburst = '0;
  logic [        3:0] ahb4_hprot = '0;
  logic [        1:0] ahb4_htrans = '0;
  logic               ahb4_hmastlock = 1'b0;
  logic               ahb4_hreadyin = 1'b1;
  logic               ahb4_hreadyout;
  logic               ahb4_hresp;
  logic               psel;
  logic               penable;
  logic [ XLEN - 1:0] paddr;
  logic [        2:0] pprot;
  logic               pwrite;
  logic [LANES - 1:0] pstrb;
  logic [ XLEN - 1:0] pwdata;
  logic [ XLEN - 1:0] prdata = '0;
  logic               pready = 1'b0;
  logic               pslverr = 1'b0;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the selected widths to the two sides of the bridge.
  riscv_ahb2apb #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk           (clk),
    .rst_l         (rst_l),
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
    .ahb4_hresp    (ahb4_hresp),
    .psel          (psel),
    .penable       (penable),
    .paddr         (paddr),
    .pprot         (pprot),
    .pwrite        (pwrite),
    .pstrb         (pstrb),
    .pwdata        (pwdata),
    .prdata        (prdata),
    .pready        (pready),
    .pslverr       (pslverr)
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
    ahb4_hsel   = 1'b1;
    ahb4_haddr  = address;
    ahb4_hwrite = write_en;
    ahb4_htrans = 2'd2;
    ahb4_hsize  = size_code;
    ahb4_hprot  = 4'd1;
    if (ahb4_hreadyout !== 1'b1) begin
      $fatal(1, "riscv_ahb2apb mismatch on ahb4_hreadyout");
    end
    tick();
    ahb4_hsel     = 1'b0;
    ahb4_htrans   = 2'd0;
    ahb4_hreadyin = 1'b0;
    if (write_en) begin
      ahb4_hwdata = WRITE_DATA;
      tick();
    end
    // Check payload and control on consecutive cycles under backpressure.
    if (psel !== 1'b1) begin
      $fatal(1, "riscv_ahb2apb mismatch on psel");
    end
    if (penable !== 1'b0) begin
      $fatal(1, "riscv_ahb2apb mismatch on penable");
    end
    if (paddr !== TEST_ADDR) begin
      $fatal(1, "riscv_ahb2apb mismatch on paddr");
    end
    if (pwrite !== write_en) begin
      $fatal(1, "riscv_ahb2apb mismatch on pwrite");
    end
    if (pstrb !== (write_en ? mask : '0)) begin
      $fatal(1, "riscv_ahb2apb mismatch on pstrb");
    end
    tick();
    repeat (2) begin
      if (ahb4_hreadyout !== 1'b0) begin
        $fatal(1, "riscv_ahb2apb mismatch on ahb4_hreadyout");
      end
      if (psel !== 1'b1) begin
        $fatal(1, "riscv_ahb2apb mismatch on psel");
      end
      if (penable !== 1'b1) begin
        $fatal(1, "riscv_ahb2apb mismatch on penable");
      end
      if (paddr !== TEST_ADDR) begin
        $fatal(1, "riscv_ahb2apb mismatch on paddr");
      end
      if (pwrite !== write_en) begin
        $fatal(1, "riscv_ahb2apb mismatch on pwrite");
      end
      if (pstrb !== (write_en ? mask : '0)) begin
        $fatal(1, "riscv_ahb2apb mismatch on pstrb");
      end
      if (write_en) begin
        if (pwdata !== WRITE_DATA) begin
          $fatal(1, "riscv_ahb2apb mismatch on pwdata");
        end
      end
      tick();
    end
    pready  = 1'b1;
    pslverr = failed;
    prdata  = READ_DATA;
    tick();
    pready  = 1'b0;
    pslverr = 1'b0;
    // Check response identity, data and error propagation before consuming it.
    if (failed) begin
      if (ahb4_hreadyout !== 1'b0) begin
        $fatal(1, "riscv_ahb2apb mismatch on ahb4_hreadyout");
      end
      if (ahb4_hresp !== 1'b1) begin
        $fatal(1, "riscv_ahb2apb mismatch on ahb4_hresp");
      end
      tick();
    end
    if (ahb4_hreadyout !== 1'b1) begin
      $fatal(1, "riscv_ahb2apb mismatch on ahb4_hreadyout");
    end
    if (ahb4_hresp !== failed) begin
      $fatal(1, "riscv_ahb2apb mismatch on ahb4_hresp");
    end
    ahb4_hreadyin = 1'b1;
    if (!write_en && !failed) begin
      if (ahb4_hrdata !== READ_DATA) begin
        $fatal(1, "riscv_ahb2apb mismatch on ahb4_hrdata");
      end
    end
    tick();
    if (ahb4_hreadyout !== 1'b1) begin
      $fatal(1, "riscv_ahb2apb mismatch on ahb4_hreadyout");
    end
    if (ahb4_hresp !== 1'b0) begin
      $fatal(1, "riscv_ahb2apb mismatch on ahb4_hresp");
    end
    if (psel !== 1'b0) begin
      $fatal(1, "riscv_ahb2apb mismatch on psel");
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
    $display("PASS riscv_ahb2apb_testbench XLEN=%0d transactions=5", XLEN);
    $finish;
  end
endmodule
