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
//              PFPU32 operand boxing                                         //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2015-2016 by the author(s)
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

// Validate H and S register boxes before sharing the normalized arithmetic datapath.
module pu_riscv_pfpu32_top (
  // Conversions use the source format for A. B and C use the instruction format.
  input  [63:0] a_i,
  input  [63:0] b_i,
  input  [63:0] c_i,
  input  [ 1:0] source_fmt_i,
  input  [ 1:0] fmt_i,
  output [63:0] a_o,
  output [63:0] b_o,
  output [63:0] c_o
);

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Malformed NaN boxes become canonical quiet NaNs. D values bypass this check.
  function automatic [63:0] fp_unbox(input logic [63:0] raw,  // Preserve the unmodified register payload.
                                     input logic [1:0] fmt  // Select the operand precision.
                                       );
    case (fmt)
      2'b01: begin
        fp_unbox = raw;
      end
      2'b10: begin
        fp_unbox = &raw[63:16] ? {48'b0, raw[15:0]} : 64'h7e00;
      end
      default: begin
        fp_unbox = &raw[63:32] ? {32'b0, raw[31:0]} : 64'h7fc00000;
      end
    endcase
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // For a precision conversion only the first source uses the encoded source format.
  assign a_o = fp_unbox(a_i, source_fmt_i);
  assign b_o = fp_unbox(b_i, fmt_i);
  assign c_o = fp_unbox(c_i, fmt_i);
endmodule
