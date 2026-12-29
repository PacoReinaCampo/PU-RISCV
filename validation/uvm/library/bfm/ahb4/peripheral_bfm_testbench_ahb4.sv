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
//              BFM testbench                                                 //
//              UVM verification for AHB4                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2018-2019 by the author(s)
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
//
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

`include "pu_riscv_bfm_driver.svh"

// Exercise the real AHB4 adapter and its memory responder without the processor.
module pu_riscv_bfm_ahb4 #(
  // Register and address widths in bits and memory latency in cycles.
  parameter integer XLEN        = 32,
  parameter integer PLEN        = XLEN,
  parameter integer MEM_LATENCY = 1
);

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Single outstanding, full-width processor transactions.
  wire            clk;
  wire            rst_n;
  wire            request;
  wire            writing;
  wire [PLEN-1:0] address;
  wire [XLEN-1:0] write_data;
  wire            accepted;
  wire            ack;
  wire            error;
  wire [PLEN-1:0] response_address;
  wire [XLEN-1:0] read_data;

  // Index one carries data responses. The instruction port is unused.
  wire [PLEN-1:0]           haddr;
  wire [     1:0]           htrans;
  wire                      hwrite;
  wire [     2:0]           hsize;
  wire [     2:0]           hburst;
  wire [     1:0]           hready;
  wire [XLEN-1:0]           hwdata;
  wire [     1:0][XLEN-1:0] hrdata;
  wire [     1:0]           hresp;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Keep the stimulus and scoreboard identical across all six protocols.
  pu_riscv_bfm_driver #(
    .XLEN       (XLEN),
    .PLEN       (PLEN),
    .MEM_LATENCY(MEM_LATENCY)
  ) u_driver (
    .clk_o     (clk),
    .rst_no    (rst_n),
    .request_o (request),
    .write_o   (writing),
    .address_o (address),
    .data_o    (write_data),
    .accepted_i(accepted),
    .ack_i     (ack),
    .error_i   (error),
    .address_i (response_address),
    .data_i    (read_data)
  );

  // Connect the processor adapter to the active responder.
  pu_riscv_biu2ahb4 #(
    .XLEN(XLEN),
    .PLEN(PLEN)
  ) u_dut (
    .HCLK         (clk),
    .HRESETn      (rst_n),
    .biu_stb_i    (request),
    .biu_stb_ack_o(accepted),
    .biu_d_ack_o  (),
    .biu_adri_i   (address),
    .biu_adro_o   (response_address),
    .biu_size_i   (XLEN == 64 ? 3'd3 : 3'd2),
    .biu_type_i   (3'b000),
    .biu_prot_i   (3'b000),
    .biu_lock_i   (1'b0),
    .biu_we_i     (writing),
    .biu_d_i      (write_data),
    .biu_q_o      (read_data),
    .biu_ack_o    (ack),
    .biu_err_o    (error),
    .HTRANS       (htrans),
    .HREADY       (hready[1]),
    .HRESP        (hresp[1]),
    .HADDR        (haddr),
    .HWRITE       (hwrite),
    .HSIZE        (hsize),
    .HBURST       (hburst),
    .HWDATA       (hwdata),
    .HRDATA       (hrdata[1]),
    .HSEL         (),
    .HPROT        (),
    .HMASTLOCK    ()
  );

  // No program image is needed because the stimulus initializes all tested words.
`ifdef PU_RISCV_NATIVE_BFM
  // The RTL slave connects to the active data port of the adapter.
  peripheral_bfm_slave_ahb4 #(
    .XLEN(XLEN),
    .PLEN(PLEN)
  ) u_native_memory (
    .hclk    (clk),
    .hreset_n(rst_n),
    .htrans  (htrans),
    .hready  (hready[1]),
    .hresp   (hresp[1]),
    .haddr   (haddr),
    .hwrite  (hwrite),
    .hsize   (hsize),
    .hburst  (hburst),
    .hwdata  (hwdata),
    .hrdata  (hrdata[1])
  );
`else
  // Use the two-port simulation RAM when a programmable wait is required.
  pu_riscv_memory_model_ahb4 #(
    .XLEN       (XLEN),
    .PLEN       (PLEN),
    .MEM_LATENCY(MEM_LATENCY)
  ) u_memory (
    .hclk    (clk),
    .hreset_n(rst_n),
    .htrans  ({htrans, 2'b0}),
    .hready  (hready),
    .hresp   (hresp),
    .haddr   ({haddr, {PLEN{1'b0}}}),
    .hwrite  ({hwrite, 1'b0}),
    .hsize   ({hsize, 3'b0}),
    .hburst  ({hburst, 3'b0}),
    .hwdata  ({hwdata, {XLEN{1'b0}}}),
    .hrdata  (hrdata)
  );
`endif
endmodule
