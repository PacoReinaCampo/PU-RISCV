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
  // Round magnitude times two to the power scale directly into H, S or D.
  function automatic [68:0] fp_pack(
  // The binary scale identifies the weight of the input least significant bit.
                                    input logic [127:0] magnitude,  // Unsigned magnitude before rounding.
                                    input integer scale,  // Power of two applied to the magnitude.
                                    input logic negative,  // Sign retained for zero and overflow.
                                    input logic [1:0] fmt,  // Destination precision.
                                    input logic [2:0] mode);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Track the target format and the position of the leading one.
    integer         fraction_width;
    integer         bias;
    integer         encoded_exp;
    integer         highest;
    integer         exponent;
    integer         index_bit;
    integer         shift_count;
    // Keep alignment, overflow and tininess information until final packing.
    logic   [127:0] aligned;
    logic   [ 63:0] rounded;
    logic   [ 63:0] boundary;
    logic   [ 63:0] encoded;
    logic   [ 63:0] sign_mask;
    logic   [  4:0] flags;
    logic           overflow_infinite;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      fraction_width = (fmt == 1) ? 52 : (fmt == 2) ? 10 : 23;
      bias           = (fmt == 1) ? 1023 : (fmt == 2) ? 15 : 127;
      sign_mask      = 64'b1 << ((fmt == 1) ? 63 : (fmt == 2) ? 15 : 31);
      flags          = 0;
      encoded        = 0;
      if (magnitude != 0) begin
        highest = 0;
        for (index_bit = 0; index_bit < 128; index_bit = index_bit + 1) begin
          if (magnitude[index_bit]) begin
            highest = index_bit;
          end
        end
        exponent = scale + highest;
        if (exponent < 1 - bias) begin
          exponent = 1 - bias;
        end
        shift_count = exponent - fraction_width - scale - 3;
        aligned     = shift_count < 0 ? (magnitude << (-shift_count)) : fp_shift_jam(magnitude, shift_count);
        // Tininess uses target precision with an unbounded exponent. Just below
        // the smallest normal, that rounding keeps one more bit than the result.
        boundary    = aligned[65:2] + {63'b0, fp_increment(mode, negative, aligned[2], aligned[1], aligned[0])};
        rounded     = aligned[66:3] + {63'b0, fp_increment(mode, negative, aligned[3], aligned[2], |aligned[1:0])};
        flags[0]    = |aligned[2:0];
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
