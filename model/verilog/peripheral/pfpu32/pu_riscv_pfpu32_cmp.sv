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
//              PFPU32 comparison                                             //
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

// Compare the original exponent and fraction fields of boxed H and S operands.
package pu_riscv_pfpu32_cmp_pkg;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Ordered comparison of like signs reverses the magnitude order for negatives.
  function automatic fp_less_narrow(
  // The precision bit selects the H or S fields in both encodings.
                                    input logic [31:0] left,  // First encoded operand.
                                    input logic [31:0] right,  // Second encoded operand.
                                    input logic half);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Compare exponent and fraction independently before applying the common sign.
    logic left_sign;
    logic right_sign;
    logic exp_gt;
    logic exp_eq;
    logic fract_gt;
    logic fract_eq;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      left_sign  = half ? left[15] : left[31];
      right_sign = half ? right[15] : right[31];
      exp_gt     = half ? left[14:10] > right[14:10] : left[30:23] > right[30:23];
      exp_eq     = half ? left[14:10] == right[14:10] : left[30:23] == right[30:23];
      fract_gt   = half ? left[9:0] > right[9:0] : left[22:0] > right[22:0];
      fract_eq   = half ? left[9:0] == right[9:0] : left[22:0] == right[22:0];
      if (left_sign != right_sign) begin
        fp_less_narrow = left_sign;
      end else if (exp_eq) begin
        fp_less_narrow = left_sign ? fract_gt : !(fract_gt || fract_eq);
      end else begin
        fp_less_narrow = left_sign ? exp_gt : !exp_gt;
      end
    end
  endfunction
endpackage
