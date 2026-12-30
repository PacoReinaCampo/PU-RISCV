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
//              PFPU32 floating-point to integer conversion                   //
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

// Select the signed or unsigned word saturation limit and sign-extend narrow moves.
package pu_riscv_pfpu32_f2i_pkg;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // A negative overflow of an unsigned conversion always yields zero.
  function automatic [31:0] fp_word_limit(input logic negative,  // Select the negative saturation limit.
                                          input logic is_unsigned  // Select unsigned integer semantics.
                                            );
    ////////////////////////////////////////////////////////////////////////////
    // Body
    ////////////////////////////////////////////////////////////////////////////
    if (is_unsigned) begin
      fp_word_limit = negative ? 32'b0 : 32'hffff_ffff;
    end else begin
      fp_word_limit = negative ? 32'h8000_0000 : 32'h7fff_ffff;
    end
  endfunction

  // FMV.X.H and FMV.X.W preserve raw NaN payload bits and sign-extend.
  function automatic [63:0] fp_move_narrow(input logic [31:0] raw,  // Preserve the unmodified register payload.
                                           input logic half  // Use the binary16 sign and fraction fields.
                                             );
    fp_move_narrow = half ? {{48{raw[15]}}, raw[15:0]} : {{32{raw[31]}}, raw};
  endfunction
endpackage
