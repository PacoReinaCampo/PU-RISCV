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
//              BFM slave                                                     //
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

// Connect the native bus to its local generic memory model.
module peripheral_bfm_slave_ahb4 #(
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
  // Each target owns its storage and transfer state.
  peripheral_bfm_slave_generic_ahb4 #(
    .XLEN        (XLEN),
    .PLEN        (PLEN),
    .MEMORY_DEPTH(MEMORY_DEPTH)
  ) u_memory (
    .hclk    (hclk),
    .hreset_n(hreset_n),
    .htrans  (htrans),
    .hready  (hready),
    .hresp   (hresp),
    .haddr   (haddr),
    .hwrite  (hwrite),
    .hsize   (hsize),
    .hburst  (hburst),
    .hwdata  (hwdata),
    .hrdata  (hrdata)
  );
endmodule
