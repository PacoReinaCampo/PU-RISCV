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
//              Class-based verification for BackBone                         //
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

// Exercise the real BB adapter and its memory responder without the processor.
module pu_riscv_bfm_bb #(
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
  wire                        req_valid;
  wire [       1:0]           req_ready;
  wire                        req_write;
  wire [  PLEN-1:0]           req_addr;
  wire [  XLEN-1:0]           req_wdata;
  wire [XLEN/8-1:0]           req_strb;
  wire [       1:0]           rsp_valid;
  wire                        rsp_ready;
  wire [       1:0][XLEN-1:0] rsp_rdata;
  wire [       1:0]           rsp_error;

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
  pu_riscv_biu2bb #(
    .XLEN(XLEN),
    .PLEN(PLEN)
  ) u_dut (
    .hclk         (clk),
    .hresetn      (rst_n),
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
    .req_valid    (req_valid),
    .rsp_ready    (rsp_ready),
    .req_addr     (req_addr),
    .rsp_valid    (rsp_valid[1]),
    .req_write    (req_write),
    .req_strb     (req_strb),
    .req_wdata    (req_wdata),
    .rsp_rdata    (rsp_rdata[1]),
    .req_ready    (req_ready[1]),
    .rsp_error    (rsp_error[1])
  );

  // No program image is needed because the stimulus initializes all tested words.
`ifdef PU_RISCV_NATIVE_BFM
  // The RTL slave connects to the active data port of the adapter.
  peripheral_bfm_slave_bb #(
    .XLEN(XLEN),
    .PLEN(PLEN)
  ) u_native_memory (
    .hclk     (clk),
    .hreset_n (rst_n),
    .req_valid(req_valid),
    .rsp_ready(rsp_ready),
    .req_addr (req_addr),
    .rsp_valid(rsp_valid[1]),
    .req_write(req_write),
    .req_strb (req_strb),
    .req_wdata(req_wdata),
    .rsp_rdata(rsp_rdata[1]),
    .req_ready(req_ready[1]),
    .rsp_error(rsp_error[1])
  );
`else
  // Use the two-port simulation RAM when a programmable wait is required.
  pu_riscv_memory_model_bb #(
    .XLEN       (XLEN),
    .PLEN       (PLEN),
    .MEM_LATENCY(MEM_LATENCY)
  ) u_memory (
    .hclk     (clk),
    .hreset_n (rst_n),
    .req_valid({req_valid, 1'b0}),
    .rsp_ready({rsp_ready, 1'b0}),
    .req_addr ({req_addr, {PLEN{1'b0}}}),
    .rsp_valid(rsp_valid),
    .req_write({req_write, 1'b0}),
    .req_strb ({req_strb, {XLEN / 8{1'b0}}}),
    .req_wdata({req_wdata, {XLEN{1'b0}}}),
    .rsp_rdata(rsp_rdata),
    .req_ready(req_ready),
    .rsp_error(rsp_error)
  );
`endif
endmodule
