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
//              PFPU64 rounding and result encoding                           //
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

// Normalize once and round the full result directly to H, S or D.
package pu_riscv_pfpu64_rnd_pkg;
  import pu_riscv_pfpu32_rnd_pkg::*;
  import pu_riscv_pfpu32_addsub_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Derive the target exponent before shifting. Grouping by bytes bounds priority depth.
  function automatic logic signed [13:0] fp_exponent(
    // The binary scale and destination precision set the lower exponent bound.
    input logic [127:0] value,  // Full accumulator or completed restoring digits.
    input logic signed [12:0] scale,  // Binary weight of the accumulator low bit.
    input logic [1:0] fmt);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Locate the most significant nonzero byte and its leading bit.
    logic        [ 3:0] group_index;
    logic        [ 2:0] bit_index;
    logic signed [13:0] minimum;
    logic signed [13:0] exponent;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      group_index = 0;
      bit_index   = 0;
      for (integer group_id = 0; group_id < 16; group_id = group_id + 1) begin
        if (|value[group_id*8+:8]) begin
          group_index = group_id[3:0];
        end
      end
      for (integer lane = 0; lane < 8; lane = lane + 1) begin
        if (value[group_index*8+lane]) begin
          bit_index = lane[2:0];
        end
      end
      minimum     = fmt == 1 ? -14'sd1022 : fmt == 2 ? -14'sd14 : -14'sd126;
      exponent    = $signed({scale[12], scale}) + $signed({7'b0, group_index, bit_index});
      fp_exponent = exponent < minimum ? minimum : exponent;
    end
  endfunction

  // Retain three rounding bits and jam everything below them.
  function automatic logic [127:0] fp_position(
    // Align the accumulator to the encoded exponent at the requested precision.
    input logic [127:0] magnitude,  // The unsigned result of the sum or iteration.
    input integer exponent,  // Exponent after clamping to the minimum normal value.
    input integer scale,  // Binary weight before the positioning shift.
    input logic [1:0] fmt);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // A negative distance shifts the significand toward more significant bits.
    integer shift_count;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      shift_count = exponent - ((fmt == 1) ? 52 : (fmt == 2) ? 10 : 23) - scale - 3;
      fp_position = shift_count < 0 ? (magnitude << (-shift_count)) : fp_shift_jam(magnitude, shift_count);
    end
  endfunction

  // Pack the registered aligned significand once, preserving signed zero.
  function automatic logic [68:0] fp_pack(
    // Encode the aligned magnitude, binary exponent and rounding controls.
    input logic [127:0] aligned,  // The low three bits carry guard, round and sticky.
    input integer exponent,  // Exponent after clamping to the minimum normal value.
    input logic negative,  // Sign retained for zero and overflow.
    input logic [1:0] fmt,  // Destination precision.
    input logic [2:0] mode);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Carry the rounding increment into the encoded exponent and detect tininess.
    integer        fraction_width;
    integer        bias;
    integer        encoded_exp;
    logic   [63:0] rounded;
    logic   [63:0] boundary;
    logic   [63:0] encoded;
    logic   [63:0] sign_mask;
    logic   [ 4:0] flags;
    logic          overflow_infinite;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      fraction_width = (fmt == 1) ? 52 : (fmt == 2) ? 10 : 23;
      bias           = (fmt == 1) ? 1023 : (fmt == 2) ? 15 : 127;
      sign_mask      = 64'b1 << ((fmt == 1) ? 63 : (fmt == 2) ? 15 : 31);
      flags          = 0;
      encoded        = 0;
      if (aligned != 0) begin
        // Tininess uses target precision with an unbounded exponent. Just below
        // the smallest normal, that rounding keeps one more bit than the result.
        boundary    = aligned[65:2] + {63'b0, fp_increment(mode, negative, aligned[2], aligned[1], aligned[0])};
        rounded     = aligned[66:3] + {63'b0, fp_increment(mode, negative, aligned[3], aligned[2], |aligned[1:0])};
        flags[0]    = (|aligned[2:0]);
        // Add the hidden bit as part of the exponent, allowing a rounding carry.
        encoded_exp = exponent + bias - 1;
        encoded     = {32'b0, encoded_exp[31:0]};
        encoded     = (encoded << fraction_width) + rounded;
        if ((exponent > bias) || (encoded >= fp_infinity(fmt))) begin
          flags             = 5'b00101;
          overflow_infinite = (mode == 0) || (mode == 4) || (mode == 2 && negative) || (mode == 3 && !negative);
          encoded           = fp_infinity(fmt) - {63'b0, !overflow_infinite};
        end else begin
          flags[1] = flags[0] && (boundary < (64'b10 << fraction_width));
        end
      end
      fp_pack = {flags, fp_box(encoded | (negative ? sign_mask : 64'b0), fmt)};
    end
  endfunction
endpackage
