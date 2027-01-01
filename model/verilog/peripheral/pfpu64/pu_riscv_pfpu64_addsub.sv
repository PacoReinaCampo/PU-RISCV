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

  // Keep the full significand product independent of alignment and cancellation.
  function automatic logic [105:0] fp_product(
  // Multiplicand with the normalized hidden bit in position 52.
                                              input fp_parts_t x,
                                              // Multiplier in the same fixed-point representation.
                                              input fp_parts_t y);
    // Keep all 106 product bits for alignment before the sole rounding step.
    logic [105:0] product;
    begin
      // Shared 24-bit high limb covers H and S. D contributes three low limbs.
      product    = {fp_product24(x.significand[52:29], y.significand[52:29]), 58'b0};
      product    = product + ((x.significand[52:29] * y.significand[28:0]) << 29);
      product    = product + ((x.significand[28:0] * y.significand[52:29]) << 29);
      product    = product + x.significand[28:0] * y.significand[28:0];
      fp_product = product;
    end
  endfunction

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
    input logic [105:0] product,  // Exact product before alignment.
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

    logic        [127:0] left;
    logic        [127:0] right;
    fp_pending_t         terms;
    logic                left_negative;
    logic                right_negative;
    logic                negative;
    logic                left_infinite;
    logic                right_infinite;
    logic                invalid_product;
    logic                invalid;
    logic                any_nan;
    // Use signed exponents when aligning operands of different magnitudes.
    integer              left_exp;
    integer              right_exp;
    integer              exponent;
    integer              distance;
    logic                swap;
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
        swap                  = left_exp < right_exp;
        exponent              = swap ? right_exp : left_exp;
        distance              = swap ? right_exp - left_exp : left_exp - right_exp;
        terms                 = fp_pending(left, exponent - 124, left_negative);
        terms.addend          = right;
        terms.shift_left_term = swap;
        terms.distance_bits   = distance[6:0];
        terms.far_shift       = distance >= 128;
        terms.subtract        = use_addend && (left_negative != right_negative);
        fp_multiply_add       = terms;
      end
    end
  endfunction
  // Shift only the smaller term. A shift beyond the accumulator retains sticky.
  function automatic fp_pending_t fp_align_terms(
  // The exponent comparison identifies the operand to shift.
                                                 input fp_pending_t terms);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Preserve discarded bits through the least significant bit.
    logic [127:0] aligned;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      aligned = fp_shift_jam(terms.shift_left_term ? terms.magnitude : terms.addend,
                             {24'b0, terms.far_shift, terms.distance_bits});
      fp_align_terms = terms;
      if (terms.shift_left_term) begin
        fp_align_terms.magnitude = aligned;
      end else begin
        fp_align_terms.addend = aligned;
      end
    end
  endfunction

  // Keep the 128-bit carry chain on its own cycle. Exact cancellation uses RDN.
  function automatic fp_pending_t fp_sum_terms(
    // Aligned magnitudes and rounding direction determine the sign of exact zero.
    input fp_pending_t terms,  // Both terms now use the same binary exponent.
    input logic [2:0] mode);
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      fp_sum_terms = terms;
      if (!terms.subtract) begin
        fp_sum_terms.magnitude = terms.magnitude + terms.addend;
      end else if (terms.magnitude == terms.addend) begin
        fp_sum_terms.magnitude = '0;
        fp_sum_terms.negative  = mode == 2;
      end else if (terms.magnitude > terms.addend) begin
        fp_sum_terms.magnitude = terms.magnitude - terms.addend;
      end else begin
        fp_sum_terms.magnitude = terms.addend - terms.magnitude;
        fp_sum_terms.negative  = !terms.negative;
      end
    end
  endfunction
endpackage
