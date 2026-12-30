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
//              BFM master                                                    //
//              AMBA4 AXI4 Bus Interface                                      //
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

// Serialize command requests while allowing independent AXI write channel handshakes.
module peripheral_bfm_master_axi4 #(
  // Data width, address width and AXI sideband dimensions.
  parameter integer XLEN           = 64,
  parameter integer PLEN           = 64,
  parameter integer AXI_ID_WIDTH   = 10,
  parameter integer AXI_USER_WIDTH = 10
) (
  // Rising bus clock and asynchronous active-low reset.
  input  wire                         hclk,
  input  wire                         hreset_n,
  input  wire                         cmd_valid,
  output logic                        cmd_ready,
  input  wire                         cmd_write,
  input  wire  [          PLEN - 1:0] cmd_addr,
  input  wire  [          XLEN - 1:0] cmd_wdata,
  input  wire  [      XLEN / 8 - 1:0] cmd_strb,
  output logic                        result_valid,
  input  wire                         result_ready,
  output logic [          XLEN - 1:0] result_rdata,
  output logic                        result_error,
  // AXI4 write address.
  output logic [  AXI_ID_WIDTH - 1:0] axi4_aw_id,
  output logic [          PLEN - 1:0] axi4_aw_addr,
  output logic [                 7:0] axi4_aw_len,
  output logic [                 2:0] axi4_aw_size,
  output logic [                 1:0] axi4_aw_burst,
  output logic                        axi4_aw_lock,
  output logic [                 3:0] axi4_aw_cache,
  output logic [                 2:0] axi4_aw_prot,
  output logic [                 3:0] axi4_aw_qos,
  output logic [                 3:0] axi4_aw_region,
  output logic [AXI_USER_WIDTH - 1:0] axi4_aw_user,
  output logic                        axi4_aw_valid,
  input  wire                         axi4_aw_ready,
  // AXI4 write data.
  output logic [          XLEN - 1:0] axi4_w_data,
  output logic [      XLEN / 8 - 1:0] axi4_w_strb,
  output logic                        axi4_w_last,
  output logic [AXI_USER_WIDTH - 1:0] axi4_w_user,
  output logic                        axi4_w_valid,
  input  wire                         axi4_w_ready,
  // AXI4 write response.
  input  wire  [  AXI_ID_WIDTH - 1:0] axi4_b_id,
  input  wire  [                 1:0] axi4_b_resp,
  input  wire  [AXI_USER_WIDTH - 1:0] axi4_b_user,
  input  wire                         axi4_b_valid,
  output logic                        axi4_b_ready,
  // AXI4 read address.
  output logic [  AXI_ID_WIDTH - 1:0] axi4_ar_id,
  output logic [          PLEN - 1:0] axi4_ar_addr,
  output logic [                 7:0] axi4_ar_len,
  output logic [                 2:0] axi4_ar_size,
  output logic [                 1:0] axi4_ar_burst,
  output logic                        axi4_ar_lock,
  output logic [                 3:0] axi4_ar_cache,
  output logic [                 2:0] axi4_ar_prot,
  output logic [                 3:0] axi4_ar_qos,
  output logic [                 3:0] axi4_ar_region,
  output logic [AXI_USER_WIDTH - 1:0] axi4_ar_user,
  output logic                        axi4_ar_valid,
  input  wire                         axi4_ar_ready,
  // AXI4 read data.
  input  wire  [  AXI_ID_WIDTH - 1:0] axi4_r_id,
  input  wire  [          XLEN - 1:0] axi4_r_data,
  input  wire  [                 1:0] axi4_r_resp,
  input  wire                         axi4_r_last,
  input  wire  [AXI_USER_WIDTH - 1:0] axi4_r_user,
  input  wire                         axi4_r_valid,
  output logic                        axi4_r_ready
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Commands use aligned 32-bit or 64-bit words. Write strobes select individual bytes.
  localparam [2:0] WORD_SIZE = XLEN == 32 ? 3'd2 : 3'd3;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // A single outstanding command uses transaction ID zero on both address channels.
  assign axi4_aw_id     = '0;
  assign axi4_aw_len    = '0;
  assign axi4_aw_size   = WORD_SIZE;
  assign axi4_aw_burst  = 2'b01;
  assign axi4_aw_lock   = 1'b0;
  assign axi4_aw_cache  = '0;
  assign axi4_aw_prot   = '0;
  assign axi4_aw_qos    = '0;
  assign axi4_aw_region = '0;
  assign axi4_aw_user   = '0;
  assign axi4_w_last    = 1'b1;
  assign axi4_w_user    = '0;
  assign axi4_ar_id     = '0;
  assign axi4_ar_len    = '0;
  assign axi4_ar_size   = WORD_SIZE;
  assign axi4_ar_burst  = 2'b01;
  assign axi4_ar_lock   = 1'b0;
  assign axi4_ar_cache  = '0;
  assign axi4_ar_prot   = '0;
  assign axi4_ar_qos    = '0;
  assign axi4_ar_region = '0;
  assign axi4_ar_user   = '0;

  // Registered channel enables isolate the command interface from bus backpressure.
  assign cmd_ready = hreset_n &&
    !(axi4_aw_valid || axi4_w_valid || axi4_ar_valid || axi4_b_ready || axi4_r_ready || result_valid);

  // Latch the command once. Retire each outgoing channel on its own handshake.
  always_ff @(posedge hclk or negedge hreset_n) begin : p_transfer
    if (!hreset_n) begin
      axi4_aw_valid <= 1'b0;
      axi4_aw_addr  <= '0;
      axi4_w_valid  <= 1'b0;
      axi4_w_data   <= '0;
      axi4_w_strb   <= '0;
      axi4_b_ready  <= 1'b0;
      axi4_ar_valid <= 1'b0;
      axi4_ar_addr  <= '0;
      axi4_r_ready  <= 1'b0;
      result_valid  <= 1'b0;
      result_error  <= 1'b0;
      result_rdata  <= '0;
    end else begin
      if (result_valid && result_ready) begin
        result_valid <= 1'b0;
      end
      if (cmd_valid && cmd_ready) begin
        result_error <= 1'b0;
        result_rdata <= '0;
        if (cmd_write) begin
          axi4_aw_valid <= 1'b1;
          axi4_aw_addr  <= cmd_addr;
          axi4_w_valid  <= 1'b1;
          axi4_w_data   <= cmd_wdata;
          axi4_w_strb   <= cmd_strb;
        end else begin
          axi4_ar_valid <= 1'b1;
          axi4_ar_addr  <= cmd_addr;
        end
      end
      if (axi4_aw_valid && axi4_aw_ready) begin
        axi4_aw_valid <= 1'b0;
        if (!axi4_w_valid || axi4_w_ready) begin
          axi4_b_ready <= 1'b1;
        end
      end
      if (axi4_w_valid && axi4_w_ready) begin
        axi4_w_valid <= 1'b0;
        if (!axi4_aw_valid || axi4_aw_ready) begin
          axi4_b_ready <= 1'b1;
        end
      end
      if (axi4_b_ready && axi4_b_valid) begin
        axi4_b_ready <= 1'b0;
        result_valid <= 1'b1;
        result_error <= |axi4_b_resp || |axi4_b_id;
      end
      if (axi4_ar_valid && axi4_ar_ready) begin
        axi4_ar_valid <= 1'b0;
        axi4_r_ready  <= 1'b1;
      end
      if (axi4_r_ready && axi4_r_valid) begin
        // Drain unexpected extra beats and report a single failed command.
        result_error <= result_error || |axi4_r_resp || |axi4_r_id || !axi4_r_last;
        if (axi4_r_last) begin
          axi4_r_ready <= 1'b0;
          result_rdata <= axi4_r_data;
          result_valid <= 1'b1;
        end
      end
    end
  end
endmodule
