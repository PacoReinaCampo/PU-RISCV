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
//              PFPU32 multiplier limb                                        //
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

// Use the 24-bit single-precision multiplier as the high limb of a double product.
package pu_riscv_pfpu32_muldiv_pkg;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Preserve all low product bits for fused operations. Half operands use padded fractions.
  function automatic [47:0] fp_product24(input logic [23:0] a,  // Left significand with its implicit bit.
                                         input logic [23:0] b  // Right significand with its implicit bit.
                                           );
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Split each 24-bit operand into a low 16-bit limb and a high 8-bit limb.
    logic [31:0] albl;
    logic [23:0] albh;
    logic [23:0] ahbl;
    logic [15:0] ahbh;
    begin
      albl         = a[15:0] * b[15:0];
      albh         = a[15:0] * b[23:16];
      ahbl         = a[23:16] * b[15:0];
      ahbh         = a[23:16] * b[23:16];
      fp_product24 = {ahbh, albl} + {8'b0, albh, 16'b0} + {8'b0, ahbl, 16'b0};
    end
  endfunction
endpackage
