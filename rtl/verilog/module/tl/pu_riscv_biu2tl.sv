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
//              BIU to TileLink adapter                                       //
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

// Translate processor BIU requests to TileLink UL transfers and return completion status.
module pu_riscv_biu2tl #(
  // Processor word width in bits.
  parameter XLEN = 64,
  parameter PLEN = 64,

  // Transaction identifier width in bits.
  parameter AXI_ID_WIDTH   = 10,
  parameter AXI_ADDR_WIDTH = 64,
  parameter AXI_DATA_WIDTH = 64,
  parameter AXI_STRB_WIDTH = 10,
  parameter AXI_USER_WIDTH = 10,

  // Address and data geometry for the bridge ports.
  parameter AHB_ADDR_WIDTH = 64,
  parameter AHB_DATA_WIDTH = 64
) (
  // Active-low reset for the bus interface.
  input wire HRESETn,
  // Clock for the processor and memory links.
  input wire HCLK,

  // Single outstanding TL-UL source. Legacy width parameters remain for
  // named instantiations. PLEN and XLEN define address and data widths.
  output wire                    tl_a_valid,
  input  wire                    tl_a_ready,
  output wire [             2:0] tl_a_opcode,
  output wire [             2:0] tl_a_param,
  output wire [             2:0] tl_a_size,
  output wire [AXI_ID_WIDTH-1:0] tl_a_source,
  output wire [        PLEN-1:0] tl_a_address,
  output wire [      XLEN/8-1:0] tl_a_mask,
  output wire [        XLEN-1:0] tl_a_data,
  output wire                    tl_a_corrupt,
  input  wire                    tl_d_valid,
  output wire                    tl_d_ready,
  input  wire [             2:0] tl_d_opcode,
  input  wire [             1:0] tl_d_param,
  input  wire [             2:0] tl_d_size,
  input  wire [AXI_ID_WIDTH-1:0] tl_d_source,
  input  wire                    tl_d_sink,
  input  wire                    tl_d_denied,
  input  wire [        XLEN-1:0] tl_d_data,
  input  wire                    tl_d_corrupt,
  // BIU Bus (Core ports)
  input  wire                    biu_stb_i,      // strobe
  output wire                    biu_stb_ack_o,  // strobe acknowledge; can send new strobe
  output wire                    biu_d_ack_o,    // data acknowledge (send new biu_d_i); for pipelined buses
  input  wire [       PLEN -1:0] biu_adri_i,
  output wire [       PLEN -1:0] biu_adro_o,
  input  wire [             2:0] biu_size_i,     // transfer size
  input  wire [             2:0] biu_type_i,     // burst type
  input  wire [             2:0] biu_prot_i,     // protection
  // Lock, write direction and data for the current request.
  input  wire                    biu_lock_i,
  input  wire                    biu_we_i,
  input  wire [       XLEN -1:0] biu_d_i,
  output wire [       XLEN -1:0] biu_q_o,
  output wire                    biu_ack_o,      // transfer acknowledge
  output wire                    biu_err_o       // transfer error
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Byte lanes per processor word.
  localparam LANES = XLEN / 8;
  localparam OFFSET = $clog2(LANES);
  // Encodings for request and response messages.
  localparam [2:0] GET = 3'd4;
  localparam [2:0] PUT_FULL = 3'd0;

  // Control state encodings.
  localparam [1:0] IDLE = 0;
  localparam [1:0] REQUEST = 1;
  localparam [1:0] RESPONSE = 2;
  localparam [1:0] REJECT = 3;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Current transfer phase and captured request fields.
  logic [     1:0] state;
  // Number of additional beats in the BIU burst.
  logic [     3:0] beats_left;
  // Low address bits allowed to change in a wrapping burst.
  logic [PLEN-1:0] wrap_mask;
  logic [PLEN-1:0] address;
  logic [XLEN-1:0] data;
  logic [     2:0] size;
  logic            writing;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Decompose BIU cache line bursts into independent single-beat requests.
  function automatic [3:0] burst_count(input [2:0] kind);  // BIU burst encoding
    case (kind[2:1])
      2'd1: begin
        burst_count = 4'd3;
      end
      2'd2: begin
        burst_count = 4'd7;
      end
      2'd3: begin
        burst_count = 4'd15;
      end
      default: begin
        burst_count = 4'd0;
      end
    endcase
  endfunction

  // Address increment between beats.
  wire [ PLEN-1:0] step = 1 << size;
  wire [ PLEN-1:0] next_address = (address & ~wrap_mask) | ((address + step) & wrap_mask);
  // Convert the encoded transfer size to a byte count.
  wire [ PLEN-1:0] byte_count = 1 << biu_size_i;
  wire [LANES-1:0] byte_mask = ~({LANES{1'b1}} << (1 << size));

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign tl_a_valid   = state == REQUEST;
  assign tl_a_opcode  = writing ? PUT_FULL : GET;
  assign tl_a_param   = '0;
  assign tl_a_size    = size;
  assign tl_a_source  = '0;
  assign tl_a_address = address;
  assign tl_a_mask    = tl_a_valid ? (byte_mask << address[OFFSET-1:0]) : '0;
  assign tl_a_data    = data;
  assign tl_a_corrupt = 1'b0;
  assign tl_d_ready   = state == RESPONSE;

  // Only a matching, successful AccessAck or AccessAckData completes a beat.
  wire done = tl_d_ready && tl_d_valid;
  wire failed;
  assign failed = tl_d_denied || tl_d_corrupt || tl_d_source != 0 || tl_d_size != size || tl_d_param != 0 ||
    tl_d_opcode != (writing ? 3'd0 : 3'd1);
  assign biu_adro_o = address;
  assign biu_q_o = tl_d_data;
  assign biu_stb_ack_o = HRESETn && state == IDLE && biu_stb_i;
  assign biu_ack_o = done && !failed;
  assign biu_err_o = state == REJECT || (done && failed);
  assign biu_d_ack_o = biu_ack_o && writing && beats_left != 0;

  // Hold the active beat until the bus returns its response.
  always @(posedge HCLK or negedge HRESETn) begin : p_transfer
    if (!HRESETn) begin
      state      <= IDLE;
      beats_left <= '0;
      wrap_mask  <= '0;
      address    <= '0;
      data       <= '0;
      size       <= '0;
      writing    <= 1'b0;
    end else begin
      case (state)
        IDLE: begin
          if (biu_stb_i) begin
            address <= biu_adri_i;
            data <= biu_we_i ? biu_d_i : '0;
            size <= biu_size_i;
            writing <= biu_we_i;
            beats_left <= burst_count(biu_type_i);
            wrap_mask <= biu_type_i[0] ? '1 : (({{(PLEN - 4) {1'b0}}, burst_count(
              biu_type_i
            )} + 1'b1) << biu_size_i) - 1'b1;
            if (biu_lock_i || biu_size_i > OFFSET[2:0] || (biu_adri_i & (byte_count - 1'b1)) != 0) begin
              state <= REJECT;
            end else begin
              state <= REQUEST;
            end
          end
        end
        REQUEST: begin
          if (tl_a_ready) begin
            state <= RESPONSE;
          end
        end
        RESPONSE: begin
          if (tl_d_valid) begin
            if (failed || beats_left == 0) begin
              state <= IDLE;
            end else begin
              beats_left <= beats_left - 1'b1;
              address    <= next_address;
              if (writing) begin
                data <= biu_d_i;
              end
              state <= REQUEST;
            end
          end
        end
        default: begin
          state <= IDLE;
        end
      endcase
    end
  end
endmodule
