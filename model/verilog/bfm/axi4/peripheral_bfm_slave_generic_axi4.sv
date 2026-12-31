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

// Keep independent write slots and return one error per unsupported transaction.
module peripheral_bfm_slave_generic_axi4 #(
  // Data width, address width and AXI sideband dimensions.
  parameter integer XLEN           = 64,
  parameter integer PLEN           = 64,
  parameter integer MEMORY_DEPTH   = 256,
  parameter integer AXI_ID_WIDTH   = 10,
  parameter integer AXI_USER_WIDTH = 10
) (
  // Rising bus clock and asynchronous active-low reset.
  input  wire                         hclk,
  input  wire                         hreset_n,
  // AXI4 write address.
  input  wire  [  AXI_ID_WIDTH - 1:0] axi4_aw_id,
  input  wire  [          PLEN - 1:0] axi4_aw_addr,
  input  wire  [                 7:0] axi4_aw_len,
  input  wire  [                 2:0] axi4_aw_size,
  input  wire  [                 1:0] axi4_aw_burst,
  input  wire                         axi4_aw_lock,
  input  wire  [                 3:0] axi4_aw_cache,
  input  wire  [                 2:0] axi4_aw_prot,
  input  wire  [                 3:0] axi4_aw_qos,
  input  wire  [                 3:0] axi4_aw_region,
  input  wire  [AXI_USER_WIDTH - 1:0] axi4_aw_user,
  input  wire                         axi4_aw_valid,
  output logic                        axi4_aw_ready,
  // AXI4 write data.
  input  wire  [          XLEN - 1:0] axi4_w_data,
  input  wire  [      XLEN / 8 - 1:0] axi4_w_strb,
  input  wire                         axi4_w_last,
  input  wire  [AXI_USER_WIDTH - 1:0] axi4_w_user,
  input  wire                         axi4_w_valid,
  output logic                        axi4_w_ready,
  // AXI4 write response.
  output logic [  AXI_ID_WIDTH - 1:0] axi4_b_id,
  output logic [                 1:0] axi4_b_resp,
  output logic [AXI_USER_WIDTH - 1:0] axi4_b_user,
  output logic                        axi4_b_valid,
  input  wire                         axi4_b_ready,
  // AXI4 read address.
  input  wire  [  AXI_ID_WIDTH - 1:0] axi4_ar_id,
  input  wire  [          PLEN - 1:0] axi4_ar_addr,
  input  wire  [                 7:0] axi4_ar_len,
  input  wire  [                 2:0] axi4_ar_size,
  input  wire  [                 1:0] axi4_ar_burst,
  input  wire                         axi4_ar_lock,
  input  wire  [                 3:0] axi4_ar_cache,
  input  wire  [                 2:0] axi4_ar_prot,
  input  wire  [                 3:0] axi4_ar_qos,
  input  wire  [                 3:0] axi4_ar_region,
  input  wire  [AXI_USER_WIDTH - 1:0] axi4_ar_user,
  input  wire                         axi4_ar_valid,
  output logic                        axi4_ar_ready,
  // AXI4 read data.
  output logic [  AXI_ID_WIDTH - 1:0] axi4_r_id,
  output logic [          XLEN - 1:0] axi4_r_data,
  output logic [                 1:0] axi4_r_resp,
  output logic                        axi4_r_last,
  output logic [AXI_USER_WIDTH - 1:0] axi4_r_user,
  output logic                        axi4_r_valid,
  input  wire                         axi4_r_ready
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Convert byte addresses to words only after checking the entire physical address.
  localparam integer LANES = XLEN / 8;
  localparam integer OFFSET_BITS = $clog2(LANES);  // Byte offset width for a single data word.
  // Reserve an extra index value when the decoder needs an unmapped sentinel.
  localparam integer INDEX_BITS = $clog2(MEMORY_DEPTH + 1);
  // Address bits required for the physical memory array.
  localparam integer ADDR_BITS = MEMORY_DEPTH > 1 ? $clog2(MEMORY_DEPTH) : 1;
  localparam [1:0] OKAY = 2'b00;
  localparam [1:0] SLVERR = 2'b10;
  localparam [1:0] DECERR = 2'b11;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Each half of a write stays in its own slot until both have arrived.
  logic                    address_full;
  logic                    data_full;
  logic [AXI_ID_WIDTH-1:0] write_id;
  logic [  INDEX_BITS-1:0] write_index;
  logic [       LANES-1:0] write_mask;
  logic [        XLEN-1:0] write_data;
  logic [       LANES-1:0] write_strobe;
  logic                    write_last;
  logic                    write_rejected;
  logic [             7:0] read_remaining;
  logic [        XLEN-1:0] memory         [0:MEMORY_DEPTH-1];
  // Permit writes only for a complete and valid transaction.
  wire                     write_enable;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Return a sentinel for invalid addresses to prevent truncated address aliases.
  function automatic [INDEX_BITS-1:0] decode(input [PLEN-1:0] address);  // Full address in bytes before any truncation.
    // Check the complete word address before narrowing the index.
    reg [PLEN+INDEX_BITS-1:0] word_address;
    word_address = {{INDEX_BITS{1'b0}}, address} >> OFFSET_BITS;
    if (word_address < {{PLEN{1'b0}}, MEMORY_DEPTH[INDEX_BITS-1:0]}) begin
      decode = word_address[INDEX_BITS-1:0];
    end else begin
      decode = MEMORY_DEPTH[INDEX_BITS-1:0];
    end
  endfunction

  // A nonempty mask identifies the legal lanes of an aligned transfer.
  function automatic [LANES-1:0] byte_mask(input [PLEN-1:0] address,  // Byte address on the bus.
                                           input [2:0] size  // Encoded byte count.
                                             );
    // Number of bytes and starting lane of the transfer.
    integer count;
    integer offset;
    integer lane;
    count     = 1 << size;
    offset    = {{(32 - OFFSET_BITS) {1'b0}}, address[OFFSET_BITS-1:0]};
    byte_mask = '0;
    if (count <= LANES && (offset & (count - 1)) == 0) begin
      for (lane = 0; lane < LANES; lane++) begin
        byte_mask[lane] = lane >= offset && lane < offset + count;  // Half-open byte interval.
      end
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign write_enable = address_full && data_full && write_last && !write_rejected &&
    write_index != MEMORY_DEPTH[INDEX_BITS-1:0] && write_mask != '0 && (write_strobe & ~write_mask) == '0;
  // Decode the read address independently of any pending write.
  wire [INDEX_BITS-1:0] read_index = decode(axi4_ar_addr);

  // The target can accept a read and a write at the same time.
  assign axi4_aw_ready = !address_full && !axi4_b_valid;
  assign axi4_w_ready  = !data_full && !axi4_b_valid;
  assign axi4_ar_ready = !axi4_r_valid;
  assign axi4_b_user   = '0;
  assign axi4_r_user   = '0;

  // Each word has a local write enable. A reset clears all byte lanes.
  genvar slot;

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  generate
    // Decode the selected word before applying byte strobes.
    for (slot = 0; slot < MEMORY_DEPTH; slot++) begin : gen_words
      // Apply byte enables only to the selected word.
      always_ff @(posedge hclk or negedge hreset_n) begin : p_store
        // Select only the bytes enabled on this transfer.
        integer lane;
        if (!hreset_n) begin
          memory[slot] <= '0;
        end else if (write_enable && write_index == slot[INDEX_BITS-1:0]) begin
          for (lane = 0; lane < LANES; lane++) begin
            if (write_strobe[lane]) begin
              memory[slot][lane*8+:8] <= write_data[lane*8+:8];
            end
          end
        end
      end
    end
  endgenerate

  // Unsupported write bursts drain through WLAST without changing memory.
  always_ff @(posedge hclk or negedge hreset_n) begin : p_write
    if (!hreset_n) begin
      address_full   <= 1'b0;
      data_full      <= 1'b0;
      axi4_b_valid   <= 1'b0;
      axi4_b_resp    <= OKAY;
      axi4_b_id      <= '0;
      write_rejected <= 1'b0;
      write_index    <= '0;
      write_mask     <= '0;
      write_strobe   <= '0;
      write_data     <= '0;
      write_last     <= 1'b0;
      write_id       <= '0;
    end else begin
      if (axi4_b_ready) begin
        axi4_b_valid <= 1'b0;
      end
      if (axi4_aw_valid && axi4_aw_ready) begin
        address_full   <= 1'b1;
        write_id       <= axi4_aw_id;
        write_index    <= decode(axi4_aw_addr);
        write_mask     <= byte_mask(axi4_aw_addr, axi4_aw_size);
        write_rejected <= |axi4_aw_len || axi4_aw_lock || axi4_aw_burst[1];
      end
      if (axi4_w_valid && axi4_w_ready) begin
        data_full    <= 1'b1;
        write_data   <= axi4_w_data;
        write_strobe <= axi4_w_strb;
        write_last   <= axi4_w_last;
      end
      if (address_full && data_full) begin
        data_full <= 1'b0;
        if (!write_last) begin
          write_rejected <= 1'b1;
        end else begin
          address_full <= 1'b0;
          axi4_b_id    <= write_id;
          axi4_b_valid <= 1'b1;
          if (write_index == MEMORY_DEPTH[INDEX_BITS-1:0]) begin
            axi4_b_resp <= DECERR;
          end else if (write_rejected || write_mask == '0 || |(write_strobe & ~write_mask)) begin
            axi4_b_resp <= SLVERR;
          end else begin
            axi4_b_resp <= OKAY;
          end
        end
      end
    end
  end

  // Coincident reads observe the old word. Hold the response during stalls.
  // Return the specified number of beats even for an unsupported burst.
  always_ff @(posedge hclk or negedge hreset_n) begin : p_read
    if (!hreset_n) begin
      axi4_r_valid   <= 1'b0;
      axi4_r_data    <= '0;
      axi4_r_resp    <= OKAY;
      axi4_r_id      <= '0;
      axi4_r_last    <= 1'b0;
      read_remaining <= '0;
    end else if (axi4_ar_valid && axi4_ar_ready) begin
      axi4_r_valid   <= 1'b1;
      axi4_r_id      <= axi4_ar_id;
      axi4_r_data    <= '0;
      read_remaining <= axi4_ar_len;
      axi4_r_last    <= axi4_ar_len == 0;
      if (read_index == MEMORY_DEPTH[INDEX_BITS-1:0]) begin
        axi4_r_resp <= DECERR;
      end else if (|axi4_ar_len || axi4_ar_burst[1] || axi4_ar_lock || byte_mask(
          axi4_ar_addr, axi4_ar_size
        ) == '0) begin
        axi4_r_resp <= SLVERR;
      end else begin
        axi4_r_resp <= OKAY;
        axi4_r_data <= memory[read_index[ADDR_BITS-1:0]];
      end
    end else if (axi4_r_valid && axi4_r_ready) begin
      if (read_remaining == 0) begin
        axi4_r_valid <= 1'b0;
        axi4_r_last  <= 1'b0;
      end else begin
        read_remaining <= read_remaining - 1'b1;
        axi4_r_last    <= read_remaining == 1;
      end
    end
  end
endmodule
