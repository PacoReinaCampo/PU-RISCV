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
//              Generic BFM slave                                             //
//              TileLink Bus Interface                                        //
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

// Single-beat TileLink memory with one registered D-channel response.
module peripheral_bfm_slave_generic_tl #(
  // Data width in bits for this transfer path.
  parameter integer XLEN         = 64,
  parameter integer PLEN         = 64,
  parameter integer MEMORY_DEPTH = 256,
  parameter integer AXI_ID_WIDTH = 10
) (
  // Rising bus clock and asynchronous active-low reset.
  input  wire                       hclk,
  input  wire                       hreset_n,
  // TileLink request a.
  input  wire                       tl_a_valid,
  output logic                      tl_a_ready,
  input  wire  [               2:0] tl_a_opcode,
  input  wire  [               2:0] tl_a_param,
  input  wire  [               2:0] tl_a_size,
  input  wire  [AXI_ID_WIDTH - 1:0] tl_a_source,
  input  wire  [        PLEN - 1:0] tl_a_address,
  input  wire  [    XLEN / 8 - 1:0] tl_a_mask,
  input  wire  [        XLEN - 1:0] tl_a_data,
  input  wire                       tl_a_corrupt,
  // TileLink response d.
  output logic                      tl_d_valid,
  input  wire                       tl_d_ready,
  output logic [               2:0] tl_d_opcode,
  output logic [               1:0] tl_d_param,
  output logic [               2:0] tl_d_size,
  output logic [AXI_ID_WIDTH - 1:0] tl_d_source,
  output logic                      tl_d_sink,
  output logic                      tl_d_denied,
  output logic [        XLEN - 1:0] tl_d_data,
  output logic                      tl_d_corrupt
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // The byte address is checked at full width before selecting a word.
  localparam integer LANES = XLEN / 8;
  localparam integer SHIFT = $clog2(LANES);  // Byte offset width for a single data word.
  // A-channel opcodes identify full writes, partial writes and reads.
  localparam logic [2:0] OPCODE_PUT_FULL = 3'b000;
  localparam logic [2:0] OPCODE_PUT_PARTIAL = 3'b001;
  localparam logic [2:0] OPCODE_GET = 3'b100;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Store each word separately and qualify updates with its address.
  logic [ XLEN-1:0] memory        [0:MEMORY_DEPTH-1];
  logic [LANES-1:0] expected_mask;
  logic             valid_request;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Allow naturally aligned accesses up to the word size.
  always @* begin : p_decode
    // Number of bytes and starting lane of the transfer.
    integer count;
    integer offset;
    count         = 1 << tl_a_size;
    offset        = int'(tl_a_address[SHIFT-1:0]);
    expected_mask = '0;
    for (integer lane = 0; lane < LANES; lane = lane + 1) begin
      if (lane >= offset && lane < offset + count) begin
        expected_mask[lane] = 1'b1;
      end
    end
    valid_request = tl_a_address < MEMORY_DEPTH * LANES && count <= LANES && (offset & (count - 1)) == 0 &&
      !tl_a_corrupt && tl_a_param == 0;
    case (tl_a_opcode)
      OPCODE_PUT_PARTIAL: begin
        valid_request = valid_request && ((tl_a_mask & expected_mask) == tl_a_mask);
      end
      OPCODE_PUT_FULL, OPCODE_GET: begin
        valid_request = valid_request && (tl_a_mask == expected_mask);
      end
      default: begin
        valid_request = 1'b0;
      end
    endcase
  end

  assign tl_a_ready = hreset_n && !tl_d_valid;
  assign tl_d_sink  = 1'b0;
  assign tl_d_param = 2'b00;

  // A stalled response retains its tag, size, data and error status.
  always @(posedge hclk or negedge hreset_n) begin : p_respond
    // Use a word index only after validating the byte address.
    integer word_index;
    if (!hreset_n) begin
      for (integer i = 0; i < MEMORY_DEPTH; i = i + 1) begin
        memory[i] <= '0;
      end
      tl_d_valid   <= 1'b0;
      tl_d_opcode  <= '0;
      tl_d_size    <= '0;
      tl_d_source  <= '0;
      tl_d_data    <= '0;
      tl_d_denied  <= 1'b0;
      tl_d_corrupt <= 1'b0;
    end else if (tl_a_valid && tl_a_ready) begin
      tl_d_valid   <= 1'b1;
      tl_d_opcode  <= tl_a_opcode == OPCODE_GET ? 3'b001 : 3'b000;
      tl_d_size    <= tl_a_size;
      tl_d_source  <= tl_a_source;
      tl_d_data    <= '0;
      tl_d_denied  <= 1'b0;
      tl_d_corrupt <= 1'b0;
      if (valid_request) begin
        word_index = int'(tl_a_address >> SHIFT);
        if (tl_a_opcode == OPCODE_GET) begin
          tl_d_data <= memory[word_index];
        end else begin
          for (integer lane = 0; lane < LANES; lane = lane + 1) begin
            if (tl_a_mask[lane]) begin
              memory[word_index][8*lane+:8] <= tl_a_data[8*lane+:8];
            end
          end
        end
      end else begin
        tl_d_denied  <= 1'b1;
        tl_d_corrupt <= tl_a_opcode == OPCODE_GET;
      end
    end else if (tl_d_ready) begin
      tl_d_valid <= 1'b0;
    end
  end
endmodule
