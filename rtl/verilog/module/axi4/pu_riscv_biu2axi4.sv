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
//              BIU to AXI4 adapter                                           //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2017-2018 by the author(s)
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
//   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_axi4_verilog_pkg::*;
import peripheral_biu_verilog_pkg::*;

// Translate processor BIU requests to AXI4 transfers and return completion status.
module pu_riscv_biu2axi4 #(
  // Processor word width in bits.
  parameter XLEN = 64,
  parameter PLEN = 64,

  // Transaction identifier width in bits.
  parameter AXI_ID_WIDTH   = 10,
  parameter AXI_ADDR_WIDTH = PLEN,
  parameter AXI_DATA_WIDTH = XLEN,
  parameter AXI_STRB_WIDTH = AXI_DATA_WIDTH / 8,
  parameter AXI_USER_WIDTH = 10,

  // Address and data geometry for the bridge ports.
  parameter AHB_ADDR_WIDTH = 64,
  parameter AHB_DATA_WIDTH = 64
) (
  // Active-low reset for the bus interface.
  input wire HRESETn,
  // Clock for the processor and memory links.
  input wire HCLK,

  // AXI4 instruction
  output reg  [AXI_ID_WIDTH    -1:0] axi4_aw_id,
  output reg  [AXI_ADDR_WIDTH  -1:0] axi4_aw_addr,
  output reg  [                 7:0] axi4_aw_len,
  output reg  [                 2:0] axi4_aw_size,
  output reg  [                 1:0] axi4_aw_burst,
  output reg                         axi4_aw_lock,
  output reg  [                 3:0] axi4_aw_cache,
  output reg  [                 2:0] axi4_aw_prot,
  output reg  [                 3:0] axi4_aw_qos,
  output reg  [                 3:0] axi4_aw_region,
  output reg  [AXI_USER_WIDTH  -1:0] axi4_aw_user,
  output reg                         axi4_aw_valid,
  input  wire                        axi4_aw_ready,

  // AXI read address channel.
  output reg  [AXI_ID_WIDTH    -1:0] axi4_ar_id,
  output reg  [AXI_ADDR_WIDTH  -1:0] axi4_ar_addr,
  output reg  [                 7:0] axi4_ar_len,
  output reg  [                 2:0] axi4_ar_size,
  output reg  [                 1:0] axi4_ar_burst,
  output reg                         axi4_ar_lock,
  output reg  [                 3:0] axi4_ar_cache,
  output reg  [                 2:0] axi4_ar_prot,
  output reg  [                 3:0] axi4_ar_qos,
  output reg  [                 3:0] axi4_ar_region,
  output reg  [AXI_USER_WIDTH  -1:0] axi4_ar_user,
  output reg                         axi4_ar_valid,
  input  wire                        axi4_ar_ready,

  // AXI write data channel.
  output reg  [AXI_DATA_WIDTH  -1:0] axi4_w_data,
  output reg  [AXI_STRB_WIDTH  -1:0] axi4_w_strb,
  output reg                         axi4_w_last,
  output reg  [AXI_USER_WIDTH  -1:0] axi4_w_user,
  output reg                         axi4_w_valid,
  input  wire                        axi4_w_ready,

  // AXI read response channel.
  input  wire [AXI_ID_WIDTH    -1:0] axi4_r_id,
  input  wire [AXI_DATA_WIDTH  -1:0] axi4_r_data,
  input  wire [                 1:0] axi4_r_resp,
  input  wire                        axi4_r_last,
  input  wire [AXI_USER_WIDTH  -1:0] axi4_r_user,
  input  wire                        axi4_r_valid,
  output reg                         axi4_r_ready,

  // AXI write response channel.
  input  wire [AXI_ID_WIDTH    -1:0] axi4_b_id,
  input  wire [                 1:0] axi4_b_resp,
  input  wire [AXI_USER_WIDTH  -1:0] axi4_b_user,
  input  wire                        axi4_b_valid,
  output reg                         axi4_b_ready,

  // BIU Bus (Core ports)
  input  wire             biu_stb_i,      // strobe
  output reg              biu_stb_ack_o,  // strobe acknowledge; can send new strobe
  output reg              biu_d_ack_o,    // data acknowledge (send new biu_d_i); for pipelined buses
  input  wire [PLEN -1:0] biu_adri_i,
  output reg  [PLEN -1:0] biu_adro_o,
  input  wire [      2:0] biu_size_i,     // transfer size
  input  wire [      2:0] biu_type_i,     // burst type
  input  wire [      2:0] biu_prot_i,     // protection
  // Lock, write direction and data for the current request.
  input  wire             biu_lock_i,
  input  wire             biu_we_i,
  input  wire [XLEN -1:0] biu_d_i,
  output reg  [XLEN -1:0] biu_q_o,
  output reg              biu_ack_o,      // transfer acknowledge
  output reg              biu_err_o       // transfer error
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // One ID and one outstanding AXI transfer. Split cache line requests into
  // single beats to preserve BIU acknowledgements and wrap addresses.
  localparam AXI_BYTES = AXI_DATA_WIDTH / 8;
  localparam CPU_BYTES = XLEN / 8;
  localparam LANE_BITS = $clog2(AXI_BYTES);

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Track the outstanding BIU request until its response.
  logic            busy;
  logic            writing;
  logic [     3:0] remaining;
  // Low address bits allowed to change in a wrapping burst.
  logic [PLEN-1:0] wrap_mask;
  logic [     2:0] size_q;
  logic [     2:0] prot_q;
  logic [XLEN-1:0] write_data;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Encode the last beat index for the requested burst.
  function automatic [3:0] burst_length_minus_one(input [2:0] kind);  // BIU burst encoding
    case (kind)
      WRAP4, INCR4: begin
        burst_length_minus_one = 3;
      end
      WRAP8, INCR8: begin
        burst_length_minus_one = 7;
      end
      WRAP16, INCR16: begin
        burst_length_minus_one = 15;
      end
      default: begin
        burst_length_minus_one = 0;
      end
    endcase
  endfunction

  // Number of beats encoded for the request.
  wire [     3:0] length_i = burst_length_minus_one(biu_type_i);
  wire [PLEN-1:0] increment = PLEN'(1) << size_q;
  wire [PLEN-1:0] next_address;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign next_address = (biu_adro_o & ~wrap_mask) | ((biu_adro_o + increment) & wrap_mask);
  // Byte lane selected by the address.
  wire [LANE_BITS-1:0] lane = biu_adro_o[LANE_BITS-1:0];
  wire [LANE_BITS-1:0] word_lane = lane & LANE_BITS'(~(CPU_BYTES - 1));
  wire [AXI_BYTES-1:0] enables = (AXI_BYTES'(1) << (1 << size_q)) - 1'b1;
  wire                 response;
  assign response = (axi4_r_ready && axi4_r_valid) || (axi4_b_ready && axi4_b_valid);
  // Error indication for the current transfer.
  wire failed;
  assign failed = writing ? (axi4_b_resp[1] || |axi4_b_id) : (axi4_r_resp[1] || |axi4_r_id || !axi4_r_last);

  assign biu_stb_ack_o = HRESETn && !busy && biu_stb_i;
  assign biu_err_o     = response && failed;
  assign biu_ack_o     = response && !failed;
  assign biu_d_ack_o   = biu_ack_o && writing;
  assign biu_q_o       = XLEN'(axi4_r_data >> (word_lane * 8));

  assign axi4_aw_id     = '0;
  assign axi4_aw_addr   = AXI_ADDR_WIDTH'(biu_adro_o);
  assign axi4_aw_len    = '0;
  assign axi4_aw_size   = size_q;
  assign axi4_aw_burst  = AXI_BURST_TYPE_INCR;
  assign axi4_aw_cache  = prot_q[2] ? 4'b1111 : 4'b0000;
  assign axi4_aw_prot   = {~prot_q[0], 1'b0, prot_q[1]};
  assign axi4_aw_qos    = '0;
  assign axi4_aw_region = '0;
  assign axi4_aw_user   = '0;
  assign axi4_ar_id     = '0;
  assign axi4_ar_addr   = axi4_aw_addr;
  assign axi4_ar_len    = '0;
  assign axi4_ar_size   = size_q;
  assign axi4_ar_burst  = AXI_BURST_TYPE_INCR;
  assign axi4_ar_cache  = axi4_aw_cache;
  assign axi4_ar_prot   = axi4_aw_prot;
  assign axi4_ar_lock   = axi4_aw_lock;
  assign axi4_ar_qos    = '0;
  assign axi4_ar_region = '0;
  assign axi4_ar_user   = '0;
  assign axi4_w_data    = AXI_DATA_WIDTH'(write_data) << (word_lane * 8);
  assign axi4_w_strb    = AXI_STRB_WIDTH'(enables << lane);
  assign axi4_w_last    = 1'b1;
  assign axi4_w_user    = '0;
  assign axi4_b_ready   = busy && writing && !axi4_aw_valid && !axi4_w_valid;
  assign axi4_r_ready   = busy && !writing && !axi4_ar_valid;

  // Each channel keeps its payload until its own handshake, including when
  // the target takes W before AW. Never reissue a completed channel.
  always @(posedge HCLK or negedge HRESETn) begin : p_transfer
    if (!HRESETn) begin
      busy          <= 1'b0;
      writing       <= 1'b0;
      axi4_aw_valid <= 1'b0;
      axi4_ar_valid <= 1'b0;
      axi4_w_valid  <= 1'b0;
      axi4_aw_lock  <= 1'b0;
      biu_adro_o    <= '0;
      remaining     <= '0;
      wrap_mask     <= '0;
      size_q        <= '0;
      prot_q        <= '0;
      write_data    <= '0;
    end else if (biu_stb_ack_o) begin
      busy          <= 1'b1;
      writing       <= biu_we_i;
      axi4_aw_valid <= biu_we_i;
      axi4_w_valid  <= biu_we_i;
      axi4_ar_valid <= !biu_we_i;
      axi4_aw_lock  <= biu_lock_i;
      biu_adro_o    <= biu_adri_i;
      remaining     <= length_i;
      if (!biu_type_i[0] && length_i != 0) begin
        wrap_mask <= ((PLEN'(length_i) + 1'b1) << biu_size_i) - 1'b1;
      end else begin
        wrap_mask <= '1;
      end
      size_q     <= biu_size_i;
      prot_q     <= biu_prot_i;
      write_data <= biu_d_i;
    end else if (response) begin
      if (failed || remaining == 0) begin
        busy <= 1'b0;
      end else begin
        remaining     <= remaining - 1'b1;
        biu_adro_o    <= next_address;
        write_data    <= biu_d_i;
        axi4_aw_valid <= writing;
        axi4_w_valid  <= writing;
        axi4_ar_valid <= !writing;
      end
    end else begin
      if (axi4_aw_ready) begin
        axi4_aw_valid <= 1'b0;
      end
      if (axi4_w_ready) begin
        axi4_w_valid <= 1'b0;
      end
      if (axi4_ar_ready) begin
        axi4_ar_valid <= 1'b0;
      end
    end
  end
endmodule
