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
//              BackBone Bus Interface                                        //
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

// Public BackBone target with a private byte-enabled memory.
module peripheral_bfm_slave_bb #(
  // Data width in bits for this transfer path.
  parameter integer XLEN         = 64,
  parameter integer PLEN         = 64,
  parameter integer MEMORY_DEPTH = 256
) (
  // Rising bus clock and asynchronous active-low reset.
  input  logic                  hclk,
  input  logic                  hreset_n,
  // BackBone request.
  input  logic                  req_valid,
  output logic                  req_ready,
  input  logic                  req_write,
  input  logic [    PLEN - 1:0] req_addr,
  input  logic [    XLEN - 1:0] req_wdata,
  input  logic [XLEN / 8 - 1:0] req_strb,
  // BackBone response.
  output logic                  rsp_valid,
  input  logic                  rsp_ready,
  output logic [    XLEN - 1:0] rsp_rdata,
  output logic                  rsp_error
);

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Forward the complete geometry and external handshake to a single target.
  peripheral_bfm_slave_generic_bb #(
    .XLEN        (XLEN),
    .PLEN        (PLEN),
    .MEMORY_DEPTH(MEMORY_DEPTH)
  ) u_memory (
    .hclk     (hclk),
    .hreset_n (hreset_n),
    .req_valid(req_valid),
    .rsp_ready(rsp_ready),
    .req_addr (req_addr),
    .rsp_valid(rsp_valid),
    .req_write(req_write),
    .req_strb (req_strb),
    .req_wdata(req_wdata),
    .rsp_rdata(rsp_rdata),
    .req_ready(req_ready),
    .rsp_error(rsp_error)
  );
endmodule
