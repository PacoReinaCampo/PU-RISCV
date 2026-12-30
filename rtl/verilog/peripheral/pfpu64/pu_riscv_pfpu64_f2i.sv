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
//              PFPU64 floating-point to integer conversion                   //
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

// Convert a normalized significand to an integer, saturating before truncation.
package pu_riscv_pfpu64_f2i_pkg;
  import pu_riscv_pfpu32_rnd_pkg::*;
  import pu_riscv_pfpu32_f2i_pkg::*;
  import pu_riscv_pfpu32_addsub_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Saturate invalid integer conversions. Invalid supersedes the inexact flag.
  function automatic [68:0] fp_to_int(
  // The conversion kind selects signedness and integer width.
                                      input fp_parts_t operand,  // Decoded floating-point operand.
                                      input logic [1:0] kind,  // Signedness and width of the integer result.
                                      input logic [2:0] mode);
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Track overflow separately from the final integer bit pattern.
    logic   [127:0] aligned;
    logic   [ 64:0] rounded;
    logic   [ 64:0] maximum;
    logic   [ 63:0] result_bits;
    logic           invalid;
    logic           negative;
    integer         shift_count;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      negative    = operand.sign_bit && !operand.nan;
      shift_count = 50 - 32'($signed(operand.exponent));
      aligned     = {75'b0, operand.significand};
      aligned     = shift_count < 0 ? (aligned << (-shift_count)) : fp_shift_jam(aligned, shift_count);
      rounded     = aligned[66:2] + {64'b0, fp_increment(mode, negative, aligned[2], aligned[1], aligned[0])};
      case (kind)
        2'b00, 2'b01: begin
          maximum = {33'b0, fp_word_limit(negative, kind[0])};
        end
        2'b10: begin
          maximum = negative ? 65'h8000000000000000 : 65'h7fffffffffffffff;
        end
        default: begin
          maximum = negative ? 65'h0 : 65'hffffffffffffffff;
        end
      endcase
      invalid     = operand.nan || operand.infinity || (32'($signed(operand.exponent)) > 63) || (rounded > maximum);
      result_bits = invalid ? maximum[63:0] : rounded[63:0];
      if (negative) begin
        result_bits = -result_bits;
      end
      if (!kind[1]) begin
        result_bits = {{32{result_bits[31]}}, result_bits[31:0]};
      end
      fp_to_int = {invalid, 3'b000, (!invalid && (|aligned[1:0])), result_bits};
    end
  endfunction
endpackage
