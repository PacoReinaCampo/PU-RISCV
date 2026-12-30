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
//              Class-based verification for AXI4                             //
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

// Exercise the real AXI4 adapter and its memory responder without the processor.
module pu_riscv_bfm_axi4 #(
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
  wire [       9:0]           axi4_aw_id;
  wire [  PLEN-1:0]           axi4_aw_addr;
  wire [       7:0]           axi4_aw_len;
  wire [       2:0]           axi4_aw_size;
  wire [       1:0]           axi4_aw_burst;
  wire                        axi4_aw_lock;
  wire [       3:0]           axi4_aw_cache;
  wire [       2:0]           axi4_aw_prot;
  wire [       3:0]           axi4_aw_qos;
  wire [       3:0]           axi4_aw_region;
  wire [       9:0]           axi4_aw_user;
  wire                        axi4_aw_valid;
  wire [       1:0]           axi4_aw_ready;
  wire [  XLEN-1:0]           axi4_w_data;
  wire [XLEN/8-1:0]           axi4_w_strb;
  wire                        axi4_w_last;
  wire [       9:0]           axi4_w_user;
  wire                        axi4_w_valid;
  wire [       1:0]           axi4_w_ready;
  wire [       1:0][     9:0] axi4_b_id;
  wire [       1:0][     1:0] axi4_b_resp;
  wire [       1:0][     9:0] axi4_b_user;
  wire [       1:0]           axi4_b_valid;
  wire                        axi4_b_ready;
  wire [       9:0]           axi4_ar_id;
  wire [  PLEN-1:0]           axi4_ar_addr;
  wire [       7:0]           axi4_ar_len;
  wire [       2:0]           axi4_ar_size;
  wire [       1:0]           axi4_ar_burst;
  wire                        axi4_ar_lock;
  wire [       3:0]           axi4_ar_cache;
  wire [       2:0]           axi4_ar_prot;
  wire [       3:0]           axi4_ar_qos;
  wire [       3:0]           axi4_ar_region;
  wire [       9:0]           axi4_ar_user;
  wire                        axi4_ar_valid;
  wire [       1:0]           axi4_ar_ready;
  wire [       1:0][     9:0] axi4_r_id;
  wire [       1:0][XLEN-1:0] axi4_r_data;
  wire [       1:0][     1:0] axi4_r_resp;
  wire [       1:0]           axi4_r_last;
  wire [       1:0][     9:0] axi4_r_user;
  wire [       1:0]           axi4_r_valid;
  wire                        axi4_r_ready;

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
  pu_riscv_biu2axi4 #(
    .XLEN(XLEN),
    .PLEN(PLEN)
  ) u_dut (
    .hclk          (clk),
    .hresetn       (rst_n),
    .biu_stb_i     (request),
    .biu_stb_ack_o (accepted),
    .biu_d_ack_o   (),
    .biu_adri_i    (address),
    .biu_adro_o    (response_address),
    .biu_size_i    (XLEN == 64 ? 3'd3 : 3'd2),
    .biu_type_i    (3'b000),
    .biu_prot_i    (3'b000),
    .biu_lock_i    (1'b0),
    .biu_we_i      (writing),
    .biu_d_i       (write_data),
    .biu_q_o       (read_data),
    .biu_ack_o     (ack),
    .biu_err_o     (error),
    .axi4_aw_id    (axi4_aw_id),
    .axi4_aw_addr  (axi4_aw_addr),
    .axi4_aw_len   (axi4_aw_len),
    .axi4_aw_size  (axi4_aw_size),
    .axi4_aw_burst (axi4_aw_burst),
    .axi4_aw_lock  (axi4_aw_lock),
    .axi4_aw_cache (axi4_aw_cache),
    .axi4_aw_prot  (axi4_aw_prot),
    .axi4_aw_qos   (axi4_aw_qos),
    .axi4_aw_region(axi4_aw_region),
    .axi4_aw_user  (axi4_aw_user),
    .axi4_aw_valid (axi4_aw_valid),
    .axi4_aw_ready (axi4_aw_ready[1]),
    .axi4_ar_id    (axi4_ar_id),
    .axi4_ar_addr  (axi4_ar_addr),
    .axi4_ar_len   (axi4_ar_len),
    .axi4_ar_size  (axi4_ar_size),
    .axi4_ar_burst (axi4_ar_burst),
    .axi4_ar_lock  (axi4_ar_lock),
    .axi4_ar_cache (axi4_ar_cache),
    .axi4_ar_prot  (axi4_ar_prot),
    .axi4_ar_qos   (axi4_ar_qos),
    .axi4_ar_region(axi4_ar_region),
    .axi4_ar_user  (axi4_ar_user),
    .axi4_ar_valid (axi4_ar_valid),
    .axi4_ar_ready (axi4_ar_ready[1]),
    .axi4_w_data   (axi4_w_data),
    .axi4_w_strb   (axi4_w_strb),
    .axi4_w_last   (axi4_w_last),
    .axi4_w_user   (axi4_w_user),
    .axi4_w_valid  (axi4_w_valid),
    .axi4_w_ready  (axi4_w_ready[1]),
    .axi4_r_id     (axi4_r_id[1]),
    .axi4_r_data   (axi4_r_data[1]),
    .axi4_r_resp   (axi4_r_resp[1]),
    .axi4_r_last   (axi4_r_last[1]),
    .axi4_r_user   (axi4_r_user[1]),
    .axi4_r_valid  (axi4_r_valid[1]),
    .axi4_r_ready  (axi4_r_ready),
    .axi4_b_id     (axi4_b_id[1]),
    .axi4_b_resp   (axi4_b_resp[1]),
    .axi4_b_user   (axi4_b_user[1]),
    .axi4_b_valid  (axi4_b_valid[1]),
    .axi4_b_ready  (axi4_b_ready)
  );

  // No program image is needed because the stimulus initializes all tested words.
`ifdef PU_RISCV_NATIVE_BFM
  // The RTL slave connects to the active data port of the adapter.
  peripheral_bfm_slave_axi4 #(
    .XLEN(XLEN),
    .PLEN(PLEN)
  ) u_native_memory (
    .hclk          (clk),
    .hreset_n      (rst_n),
    .axi4_aw_id    (axi4_aw_id),
    .axi4_aw_addr  (axi4_aw_addr),
    .axi4_aw_len   (axi4_aw_len),
    .axi4_aw_size  (axi4_aw_size),
    .axi4_aw_burst (axi4_aw_burst),
    .axi4_aw_lock  (axi4_aw_lock),
    .axi4_aw_cache (axi4_aw_cache),
    .axi4_aw_prot  (axi4_aw_prot),
    .axi4_aw_qos   (axi4_aw_qos),
    .axi4_aw_region(axi4_aw_region),
    .axi4_aw_user  (axi4_aw_user),
    .axi4_aw_valid (axi4_aw_valid),
    .axi4_aw_ready (axi4_aw_ready[1]),
    .axi4_ar_id    (axi4_ar_id),
    .axi4_ar_addr  (axi4_ar_addr),
    .axi4_ar_len   (axi4_ar_len),
    .axi4_ar_size  (axi4_ar_size),
    .axi4_ar_burst (axi4_ar_burst),
    .axi4_ar_lock  (axi4_ar_lock),
    .axi4_ar_cache (axi4_ar_cache),
    .axi4_ar_prot  (axi4_ar_prot),
    .axi4_ar_qos   (axi4_ar_qos),
    .axi4_ar_region(axi4_ar_region),
    .axi4_ar_user  (axi4_ar_user),
    .axi4_ar_valid (axi4_ar_valid),
    .axi4_ar_ready (axi4_ar_ready[1]),
    .axi4_w_data   (axi4_w_data),
    .axi4_w_strb   (axi4_w_strb),
    .axi4_w_last   (axi4_w_last),
    .axi4_w_user   (axi4_w_user),
    .axi4_w_valid  (axi4_w_valid),
    .axi4_w_ready  (axi4_w_ready[1]),
    .axi4_r_id     (axi4_r_id[1]),
    .axi4_r_data   (axi4_r_data[1]),
    .axi4_r_resp   (axi4_r_resp[1]),
    .axi4_r_last   (axi4_r_last[1]),
    .axi4_r_user   (axi4_r_user[1]),
    .axi4_r_valid  (axi4_r_valid[1]),
    .axi4_r_ready  (axi4_r_ready),
    .axi4_b_id     (axi4_b_id[1]),
    .axi4_b_resp   (axi4_b_resp[1]),
    .axi4_b_user   (axi4_b_user[1]),
    .axi4_b_valid  (axi4_b_valid[1]),
    .axi4_b_ready  (axi4_b_ready)
  );
`else
  // Use the two-port simulation RAM when a programmable wait is required.
  pu_riscv_memory_model_axi4 #(
    .XLEN          (XLEN),
    .PLEN          (PLEN),
    .AXI_ADDR_WIDTH(PLEN),
    .AXI_DATA_WIDTH(XLEN),
    .MEM_LATENCY   (MEM_LATENCY)
  ) u_memory (
    .hclk          (clk),
    .hreset_n      (rst_n),
    .axi4_aw_id    ({axi4_aw_id, 10'b0}),
    .axi4_aw_addr  ({axi4_aw_addr, {PLEN{1'b0}}}),
    .axi4_aw_len   ({axi4_aw_len, 8'b0}),
    .axi4_aw_size  ({axi4_aw_size, 3'b0}),
    .axi4_aw_burst ({axi4_aw_burst, 2'b0}),
    .axi4_aw_lock  ({axi4_aw_lock, 1'b0}),
    .axi4_aw_cache ({axi4_aw_cache, 4'b0}),
    .axi4_aw_prot  ({axi4_aw_prot, 3'b0}),
    .axi4_aw_qos   ({axi4_aw_qos, 4'b0}),
    .axi4_aw_region({axi4_aw_region, 4'b0}),
    .axi4_aw_user  ({axi4_aw_user, 10'b0}),
    .axi4_aw_valid ({axi4_aw_valid, 1'b0}),
    .axi4_aw_ready (axi4_aw_ready),
    .axi4_ar_id    ({axi4_ar_id, 10'b0}),
    .axi4_ar_addr  ({axi4_ar_addr, {PLEN{1'b0}}}),
    .axi4_ar_len   ({axi4_ar_len, 8'b0}),
    .axi4_ar_size  ({axi4_ar_size, 3'b0}),
    .axi4_ar_burst ({axi4_ar_burst, 2'b0}),
    .axi4_ar_lock  ({axi4_ar_lock, 1'b0}),
    .axi4_ar_cache ({axi4_ar_cache, 4'b0}),
    .axi4_ar_prot  ({axi4_ar_prot, 3'b0}),
    .axi4_ar_qos   ({axi4_ar_qos, 4'b0}),
    .axi4_ar_region({axi4_ar_region, 4'b0}),
    .axi4_ar_user  ({axi4_ar_user, 10'b0}),
    .axi4_ar_valid ({axi4_ar_valid, 1'b0}),
    .axi4_ar_ready (axi4_ar_ready),
    .axi4_w_data   ({axi4_w_data, {XLEN{1'b0}}}),
    .axi4_w_strb   ({axi4_w_strb, {XLEN / 8{1'b0}}}),
    .axi4_w_last   ({axi4_w_last, 1'b0}),
    .axi4_w_user   ({axi4_w_user, 10'b0}),
    .axi4_w_valid  ({axi4_w_valid, 1'b0}),
    .axi4_w_ready  (axi4_w_ready),
    .axi4_r_id     (axi4_r_id),
    .axi4_r_data   (axi4_r_data),
    .axi4_r_resp   (axi4_r_resp),
    .axi4_r_last   (axi4_r_last),
    .axi4_r_user   (axi4_r_user),
    .axi4_r_valid  (axi4_r_valid),
    .axi4_r_ready  ({axi4_r_ready, 1'b0}),
    .axi4_b_id     (axi4_b_id),
    .axi4_b_resp   (axi4_b_resp),
    .axi4_b_user   (axi4_b_user),
    .axi4_b_valid  (axi4_b_valid),
    .axi4_b_ready  ({axi4_b_ready, 1'b0})
  );
`endif
endmodule
