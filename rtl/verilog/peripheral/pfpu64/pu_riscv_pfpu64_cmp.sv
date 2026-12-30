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
//              PFPU64 comparison                                             //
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

// Double-precision comparison, signed zero ordering and NaN exception selection.
package pu_riscv_pfpu64_cmp_pkg;
  import pu_riscv_pfpu32_rnd_pkg::*;
  import pu_riscv_pfpu32_cmp_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // FMIN and FMAX order negative zero before positive zero.
  function automatic fp_less(input fp_parts_t x,  // Left decoded operand.
                             input fp_parts_t y,  // Right decoded operand.
                             input logic [1:0] fmt  // Select the operand precision.
                               );
    ////////////////////////////////////////////////////////////////////////////
    // Body
    ////////////////////////////////////////////////////////////////////////////
    if (fmt == 1) begin
      fp_less = (x.sign_bit != y.sign_bit) ? x.sign_bit : (x.sign_bit ? x.bits > y.bits : x.bits < y.bits);
    end else begin
      fp_less = fp_less_narrow(x.bits[31:0], y.bits[31:0], fmt == 2);
    end
  endfunction

  // Only FEQ is a quiet comparison.
  function automatic [68:0] fp_compare(
  // The operation distinguishes FEQ from the signaling ordered comparisons.
                                       input logic [2:0] operation,  // Comparison operation.
                                       input logic less,  // Ordered less-than predicate.
                                       input logic equal,  // Numerically equal including zeros.
                                       input logic unordered,  // At least one operand is a NaN.
                                       input logic signaling);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Return the Boolean result separately from the invalid-operation flag.
    logic invalid;
    logic compare;
    begin
      invalid = signaling || (unordered && operation != 2);
      case (operation)
        3'd0: begin
          compare = less || equal;
        end
        3'd1: begin
          compare = less && !equal;
        end
        default: begin
          compare = equal;
        end
      endcase
      fp_compare = {invalid, 67'b0, compare && !unordered};
    end
  endfunction
endpackage
