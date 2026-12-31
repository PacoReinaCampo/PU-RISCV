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
//              PFPU64 alignment and addition                                 //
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

// Fused multiply-add with one shared full-width alignment and no intermediate rounding.
package pu_riscv_pfpu64_addsub_pkg;
  import pu_riscv_pfpu32_rnd_pkg::*;
  import pu_riscv_pfpu32_muldiv_pkg::*;
  import pu_riscv_pfpu32_addsub_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Keep the full product until after addition and cancellation. The binary
  // point lies at bit 124, leaving room for carry and 20 low guard positions.
  function automatic fp_pending_t fp_multiply_add(
    // Operand controls select a product or a single aligned term.
    input fp_parts_t x,  // First multiplicand.
    input fp_parts_t y,  // Second multiplicand.
    input fp_parts_t z,  // Addend for fused or standalone addition.
    input logic use_product,  // Include the full-precision product.
    input logic use_addend,  // Align and include the addend.
    input logic negate_product,  // Invert the sign of the product.
    input logic negate_addend,  // Invert the sign of the addend.
    input logic [1:0] fmt,  // Destination format.
    input logic [2:0] mode,  // Resolved rounding mode.
    input logic [63:0] canonical,  // Canonical NaN for the target precision.
    input logic [63:0] sign_mask);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Retain the full product until after addition and cancellation.
    logic   [105:0] product;
    logic   [127:0] left;
    logic   [127:0] right;
    logic   [127:0] magnitude;
    logic           left_negative;
    logic           right_negative;
    logic           negative;
    logic           left_infinite;
    logic           right_infinite;
    logic           invalid_product;
    logic           invalid;
    logic           any_nan;
    // Use signed exponents when aligning operands of different magnitudes.
    integer         left_exp;
    integer         right_exp;
    integer         exponent;
    logic   [127:0] aligned;
    logic           swap;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      left_negative = x.sign_bit ^ (use_product && y.sign_bit) ^ negate_product;
      right_negative = z.sign_bit ^ negate_addend;
      left_infinite = x.infinity || (use_product && y.infinity);
      right_infinite = use_addend && z.infinity;
      invalid_product = use_product && ((x.zero && y.infinity) || (x.infinity && y.zero));
      any_nan = x.nan || (use_product && y.nan) || (use_addend && z.nan);
      invalid = x.signaling || (use_product && y.signaling) || (use_addend && z.signaling) || invalid_product ||
        (!any_nan && left_infinite && right_infinite && (left_negative != right_negative));
      if (invalid || any_nan) begin
        fp_multiply_add = fp_exact({invalid, 4'b0, canonical});
      end else if (left_infinite || right_infinite) begin
        negative        = left_infinite ? left_negative : right_negative;
        fp_multiply_add = fp_exact({5'b0, fp_box(fp_infinity(fmt) | (negative ? sign_mask : 64'b0), fmt)});
      end else begin
        // Shared 24-bit high limb covers H and S. D contributes three low limbs.
        product  = {fp_product24(x.significand[52:29], y.significand[52:29]), 58'b0};
        product  = product + ((x.significand[52:29] * y.significand[28:0]) << 29);
        product  = product + ((x.significand[28:0] * y.significand[52:29]) << 29);
        product  = product + x.significand[28:0] * y.significand[28:0];
        left     = use_product ? {2'b0, product, 20'b0} : {3'b0, x.significand, 72'b0};
        right    = use_addend ? {3'b0, z.significand, 72'b0} : '0;
        left_exp = 32'($signed(x.exponent));
        if (use_product) begin
          left_exp = left_exp + 32'($signed(y.exponent));
        end
        right_exp = 32'($signed(z.exponent));
        if (left == 0) begin
          left_exp = right_exp;
        end
        if (right == 0) begin
          right_exp = left_exp;
        end
        swap     = left_exp < right_exp;
        exponent = swap ? right_exp : left_exp;
        aligned  = fp_shift_jam(swap ? left : right, swap ? right_exp - left_exp : left_exp - right_exp);
        if (swap) begin
          left = aligned;
        end else begin
          right = aligned;
        end
        if (!use_addend || left_negative == right_negative) begin
          magnitude = left + right;
          negative  = left_negative;
        end else if (left == right) begin
          magnitude = '0;
          negative  = mode == 2;
        end else begin
          magnitude = left > right ? left - right : right - left;
          negative  = left > right ? left_negative : right_negative;
        end
        fp_multiply_add = fp_pending(magnitude, exponent - 124, negative);
      end
    end
  endfunction
endpackage
