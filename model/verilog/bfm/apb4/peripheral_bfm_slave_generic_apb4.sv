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
//              AMBA4 APB Bus Interface                                       //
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
module peripheral_bfm_slave_generic_apb4 #(
  // Widths in bits and depth in words.
  parameter integer XLEN         = 64,
  parameter integer PLEN         = 64,
  parameter integer MEMORY_DEPTH = 256
) (
  // Rising bus clock and asynchronous active-low reset.
  input  logic                  hclk,
  input  logic                  hreset_n,
  // APB4 selection and control.
  input  logic                  psel,
  input  logic                  penable,
  input  logic                  pwrite,
  input  logic [       3 - 1:0] pprot,
  // APB4 address, write data and byte strobes.
  input  logic [    PLEN - 1:0] paddr,
  input  logic [    XLEN - 1:0] pwdata,
  input  logic [XLEN / 8 - 1:0] pstrb,
  // APB4 read data and response.
  output logic [    XLEN - 1:0] prdata,
  output logic                  pready,
  output logic                  pslverr
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Word accesses are naturally aligned. PPROT does not restrict this local RAM.
  localparam integer LANES = XLEN / 8;
  localparam integer OFF_BITS = $clog2(LANES);  // Byte offset width for a single data word.
  // Reserve an extra index value when the decoder needs an unmapped sentinel.
  localparam integer INDEX_BITS = MEMORY_DEPTH > 1 ? $clog2(MEMORY_DEPTH) : 1;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Store each word separately and qualify updates with its address.
  logic [XLEN-1:0] memory     [0:MEMORY_DEPTH-1];
  logic            setup_seen;

  // Compare the entire byte address before narrowing the array index.
  wire [INDEX_BITS-1:0] word_index = INDEX_BITS'(paddr >> OFF_BITS);
  wire                  decoded = (paddr < MEMORY_DEPTH * LANES) && (paddr[OFF_BITS-1:0] == '0);

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign pready  = setup_seen && psel && penable;
  assign pslverr = pready && !decoded;
  assign prdata  = pready && !pwrite && decoded ? memory[word_index] : '0;

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  // Give each word a single writer. A failed transfer never enables a byte.
  generate
    // Give each addressed word its own write enable.
    for (genvar i = 0; i < MEMORY_DEPTH; i = i + 1) begin : gen_memory
      // Apply byte enables only to the selected word.
      always @(posedge hclk or negedge hreset_n) begin : p_store
        if (!hreset_n) begin
          memory[i] <= '0;
        end else if (pready && pwrite && decoded && word_index == i) begin
          for (integer lane = 0; lane < LANES; lane = lane + 1) begin
            if (pstrb[lane]) begin
              memory[i][8*lane+:8] <= pwdata[8*lane+:8];
            end
          end
        end
      end
    end
  endgenerate

  // Commit a selected ACCESS exactly once after the corresponding SETUP.
  always @(posedge hclk or negedge hreset_n) begin : p_access
    if (!hreset_n) begin
      setup_seen <= 1'b0;
    end else begin
      setup_seen <= psel && !penable;
    end
  end
endmodule

// The original port set uses word addresses, an active-low reset and whole-word writes.
module peripheral_design_apb4 #(
  // Address and data widths in bits.
  parameter integer PADDR_SIZE = 64,
  parameter integer PDATA_SIZE = 64
) (
  // Sample APB setup and access phases on the rising edge.
  input  logic                  pclk,
  input  logic                  presetn,
  // APB4 selection and control.
  input  logic                  psel,
  input  logic                  penable,
  input  logic                  pwrite,
  // APB4 address, write data and byte strobes.
  input  logic [PADDR_SIZE-1:0] paddr,
  input  logic [PDATA_SIZE-1:0] pwdata,
  input  logic [           1:0] pstrb,
  // APB4 read data and response.
  output logic [PDATA_SIZE-1:0] prdata,
  output logic                  pready,
  output logic                  pslverr
);
  // Extend the address before converting from legacy word units to bytes.
  wire [PADDR_SIZE+2:0] address = {3'b0, paddr} << $clog2(PDATA_SIZE / 8);

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Connect the compatibility interface to the bus target.
  peripheral_bfm_slave_generic_apb4 #(
    .XLEN        (PDATA_SIZE),
    .PLEN        (PADDR_SIZE + 3),
    .MEMORY_DEPTH(32)
  ) u_target (
    .hclk    (pclk),
    .hreset_n(presetn),
    .psel    (psel),
    .penable (penable),
    .paddr   (address),
    .pprot   (3'b0),
    .pwrite  (pwrite),
    .pstrb   ({PDATA_SIZE / 8{pwrite}}),
    .pwdata  (pwdata),
    .prdata  (prdata),
    .pready  (pready),
    .pslverr (pslverr)
  );
endmodule
