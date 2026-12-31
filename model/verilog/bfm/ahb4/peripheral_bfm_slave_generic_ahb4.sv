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
//              AMBA4 AHB-Lite Bus Interface                                  //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2022-2025 by the author(s)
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

// Byte-addressed memory target with synchronous writes.
module peripheral_bfm_slave_generic_ahb4 #(
  // Widths in bits and depth in words.
  parameter integer XLEN         = 64,
  parameter integer PLEN         = 64,
  parameter integer MEMORY_DEPTH = 256
) (
  // Rising bus clock and asynchronous active-low reset.
  input  logic              hclk,
  input  logic              hreset_n,
  // AHB4 address and control.
  input  logic [PLEN - 1:0] haddr,
  input  logic [   2 - 1:0] htrans,
  input  logic              hwrite,
  input  logic [   3 - 1:0] hsize,
  input  logic [   3 - 1:0] hburst,
  output logic              hready,
  // AHB4 write data.
  input  logic [XLEN - 1:0] hwdata,
  // AHB4 read data and response.
  output logic [XLEN - 1:0] hrdata,
  output logic              hresp
);

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // The target is always selected and supplies its own HREADY feedback.
  peripheral_design_ahb4 #(
    .MEMORY_DEPTH(MEMORY_DEPTH),
    .HADDR_SIZE  (PLEN),
    .HDATA_SIZE  (XLEN)
  ) u_target (
    .hclk     (hclk),
    .hresetn  (hreset_n),
    .hsel     (1'b1),
    .htrans   (htrans),
    .hreadyout(hready),
    .hready   (hready),
    .hresp    (hresp),
    .haddr    (haddr),
    .hwrite   (hwrite),
    .hsize    (hsize),
    .hburst   (hburst),
    .hwdata   (hwdata),
    .hrdata   (hrdata),
    .hprot    (4'b0),
    .hmastlock(1'b0)
  );
endmodule

// The legacy port set remains available with a bus-qualified module name.
module peripheral_design_ahb4 #(
  parameter MEMORY_SIZE       = 0,          // Memory in Bytes
  parameter MEMORY_DEPTH      = 256,        // Memory depth
  parameter HADDR_SIZE        = 8,
  parameter HDATA_SIZE        = 32,
  parameter TECHNOLOGY        = "GENERIC",
  parameter REGISTERED_OUTPUT = "NO"
) (
  // Rising bus clock and asynchronous active-low reset.
  input hclk,
  input hresetn,

  // AHB4 address and control.
  input                        hsel,
  input       [HADDR_SIZE-1:0] haddr,
  input       [           1:0] htrans,
  input                        hwrite,
  input       [           2:0] hsize,
  input       [           2:0] hburst,
  input       [           3:0] hprot,
  input                        hmastlock,
  input                        hready,
  // AHB4 write data.
  input       [HDATA_SIZE-1:0] hwdata,
  // AHB4 read data and response.
  output wire [HDATA_SIZE-1:0] hrdata,
  output wire                  hreadyout,
  output                       hresp
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Word index, minimum depth and byte lanes all follow the data width.
  localparam integer LANES = HDATA_SIZE / 8;
  localparam integer OFF_BITS = $clog2(LANES);  // Byte offset width for a single data word.
  // Cover the configured storage capacity in complete words.
  localparam integer WORDS = MEMORY_SIZE / LANES > MEMORY_DEPTH ? MEMORY_SIZE / LANES : MEMORY_DEPTH;
  localparam integer INDEX_BITS = WORDS > 1 ? $clog2(WORDS) : 1;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Latched data-phase context. Protection and burst metadata do not restrict access.
  logic [HDATA_SIZE-1:0] memory       [0:WORDS-1];
  logic [INDEX_BITS-1:0] word_index;
  logic [     LANES-1:0] byte_enable;
  logic [HDATA_SIZE-1:0] delayed_read;
  logic                  writing;
  logic                  error_phase;
  logic                  wait_cycle;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // An empty mask denotes an invalid size, alignment or decoded address.
  function automatic logic [LANES-1:0] byte_mask(input logic [HADDR_SIZE-1:0] address,  // Byte address on the bus.
                                                 input logic [2:0] size  // Encoded byte count.
                                                   );
    // Number of bytes and starting lane of the transfer.
    integer count;
    integer offset;
    begin
      byte_mask = '0;
      count     = 1 << size;
      offset    = int'(address) & (LANES - 1);
      if ((address < WORDS * LANES) && (count <= LANES) && ((offset & (count - 1)) == 0)) begin
        for (integer lane = 0; lane < LANES; lane = lane + 1) begin
          if ((lane >= offset) && (lane < offset + count)) begin
            byte_mask[lane] = 1'b1;
          end
        end
      end
    end
  endfunction

  // Check HTRANS before capturing an address. The data phase uses the prior address.
  wire [LANES-1:0] enables = byte_mask(haddr, hsize);

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign hrdata    = REGISTERED_OUTPUT == "NO" ? memory[word_index] : delayed_read;
  assign hresp     = error_phase;
  assign hreadyout = !wait_cycle;

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  // Give each word a single writer. A failed transfer never enables a byte.
  generate
    // Give each addressed word its own write enable.
    for (genvar i = 0; i < WORDS; i = i + 1) begin : gen_memory
      // Apply byte enables only to the selected word.
      always @(posedge hclk or negedge hresetn) begin : p_store
        if (!hresetn) begin
          memory[i] <= '0;
        end else if (writing && hready && !wait_cycle && word_index == i) begin
          for (integer lane = 0; lane < LANES; lane = lane + 1) begin
            if (byte_enable[lane]) begin
              memory[i][8*lane+:8] <= hwdata[8*lane+:8];
            end
          end
        end
      end
    end
  endgenerate

  // The first error cycle stalls the transfer. The second completes it with HRESP high.
  always @(posedge hclk or negedge hresetn) begin : p_pipeline
    if (!hresetn) begin
      writing      <= 1'b0;
      word_index   <= '0;
      byte_enable  <= '0;
      error_phase  <= 1'b0;
      wait_cycle   <= 1'b0;
      delayed_read <= '0;
    end else if (wait_cycle) begin
      wait_cycle   <= 1'b0;
      delayed_read <= memory[word_index];
    end else if (hready) begin
      writing     <= 1'b0;
      error_phase <= 1'b0;
      if (hsel && htrans[1]) begin
        if (enables == '0) begin
          error_phase <= 1'b1;
          wait_cycle  <= 1'b1;
        end else begin
          word_index  <= INDEX_BITS'(haddr >> OFF_BITS);
          byte_enable <= enables;
          writing     <= hwrite;
          if (REGISTERED_OUTPUT != "NO" && !hwrite) begin
            wait_cycle <= 1'b1;
          end
        end
      end
    end
  end
endmodule
