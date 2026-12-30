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

// Expose the single-beat TileLink memory on the project bus interface.
module peripheral_bfm_slave_tl #(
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
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Pass the complete request and response channels without changing latency.
  peripheral_bfm_slave_generic_tl #(
    .XLEN        (XLEN),
    .PLEN        (PLEN),
    .MEMORY_DEPTH(MEMORY_DEPTH),
    .AXI_ID_WIDTH(AXI_ID_WIDTH)
  ) u_memory (
    .hclk        (hclk),
    .hreset_n    (hreset_n),
    .tl_a_valid  (tl_a_valid),
    .tl_a_ready  (tl_a_ready),
    .tl_a_opcode (tl_a_opcode),
    .tl_a_param  (tl_a_param),
    .tl_a_size   (tl_a_size),
    .tl_a_source (tl_a_source),
    .tl_a_address(tl_a_address),
    .tl_a_mask   (tl_a_mask),
    .tl_a_data   (tl_a_data),
    .tl_a_corrupt(tl_a_corrupt),
    .tl_d_valid  (tl_d_valid),
    .tl_d_ready  (tl_d_ready),
    .tl_d_opcode (tl_d_opcode),
    .tl_d_param  (tl_d_param),
    .tl_d_size   (tl_d_size),
    .tl_d_source (tl_d_source),
    .tl_d_sink   (tl_d_sink),
    .tl_d_denied (tl_d_denied),
    .tl_d_data   (tl_d_data),
    .tl_d_corrupt(tl_d_corrupt)
  );
endmodule
