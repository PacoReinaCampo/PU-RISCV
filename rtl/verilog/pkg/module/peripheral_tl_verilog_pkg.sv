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
//              TileLink SystemVerilog package                                //
//              TileLink Bus Interface                                        //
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

package peripheral_tl_verilog_pkg;

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // BIU Constants Package
  localparam TL_BYTE = 3'b000;
  localparam TL_HWORD = 3'b001;
  localparam TL_WORD = 3'b010;
  localparam TL_DWORD = 3'b011;
  localparam TL_QWORD = 3'b100;
  localparam TL_UNDEF_SIZE = 3'bxxx;

  // Single and multibeat transfer encodings.
  localparam TL_SINGLE = 3'b000;
  localparam TL_INCR = 3'b001;
  localparam TL_WRAP4 = 3'b010;
  localparam TL_INCR4 = 3'b011;
  localparam TL_WRAP8 = 3'b100;
  localparam TL_INCR8 = 3'b101;
  localparam TL_WRAP16 = 3'b110;
  localparam TL_INCR16 = 3'b111;
  localparam TL_UNDEF_BURST = 3'bxxx;

  // Enumeration Codes
  localparam TL_PROT_INSTRUCTION = 3'b000;
  localparam TL_PROT_DATA = 3'b001;
  localparam TL_PROT_USER = 3'b000;
  localparam TL_PROT_PRIVILEGED = 3'b010;
  localparam TL_PROT_NONCACHEABLE = 3'b000;
  localparam TL_PROT_CACHEABLE = 3'b100;

  // Complex Enumerations
  localparam TL_NONCACHEABLE_USER_INSTRUCTION = 3'b000;
  localparam TL_NONCACHEABLE_USER_DATA = 3'b001;
  localparam TL_NONCACHEABLE_PRIVILEGED_INSTRUCTION = 3'b010;
  localparam TL_NONCACHEABLE_PRIVILEGED_DATA = 3'b011;
  localparam TL_CACHEABLE_USER_INSTRUCTION = 3'b100;
  localparam TL_CACHEABLE_USER_DATA = 3'b101;
  localparam TL_CACHEABLE_PRIVILEGED_INSTRUCTION = 3'b110;
  localparam TL_CACHEABLE_PRIVILEGED_DATA = 3'b111;

endpackage
