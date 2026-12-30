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
//              AHB4 constants                                                //
//              Class-based verification                                      //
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
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

// AHB transfer encodings used by the local RAM and bus monitors.
package peripheral_ahb4_verilog_pkg;

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Leave the address phase idle without issuing a transfer.
  localparam HTRANS_IDLE = 2'b00;
  // Suppress a transfer while the current burst remains active.
  localparam HTRANS_BUSY = 2'b01;
  // Mark the first address of a new AHB transfer.
  localparam HTRANS_NONSEQ = 2'b10;
  // Encode an 8-bit AHB transfer on hsize.
  localparam HSIZE_B8 = 3'b000;
  // Encode a 16-bit AHB transfer on hsize.
  localparam HSIZE_B16 = 3'b001;
  // Encode a 32-bit AHB transfer on hsize.
  localparam HSIZE_B32 = 3'b010;
  // Encode a 64-bit AHB transfer on hsize.
  localparam HSIZE_B64 = 3'b011;
  // Select the 8-bit access size in the byte-lane decoder.
  localparam HSIZE_BYTE = HSIZE_B8;
  // Select the 16-bit access size in the byte-lane decoder.
  localparam HSIZE_HWORD = HSIZE_B16;
  // Select the 32-bit access size in the byte-lane decoder.
  localparam HSIZE_WORD = HSIZE_B32;
  // Select the 64-bit access size in the byte-lane decoder.
  localparam HSIZE_DWORD = HSIZE_B64;
  // Complete the AHB data phase without reporting an error.
  localparam HRESP_OKAY = 1'b0;
endpackage
