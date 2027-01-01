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
  // Bit one is guard and bit zero accumulates all discarded bits.
  function automatic [66:0] fp_integer_align(
    input fp_parts_t operand  // Unpacked source operand.
      );
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // The shift folds all discarded bits into the low bit.
    logic [127:0] scaled;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      scaled           = fp_shift_jam({3'b000, operand.significand, 72'b0}, 122 - 32'($signed(operand.exponent)));
      fp_integer_align = scaled[66:0];
    end
  endfunction

  // Keep the carry above bit 63 to detect unsigned overflow after rounding.
  function automatic [64:0] fp_integer_round(input logic [66:0] aligned,  // Significand including guard and sticky.
                                             input logic negative,  // Sign of the operand.
                                             input logic [2:0] mode  // Active rounding mode.
                                               );
    fp_integer_round = aligned[66:2] + {64'b0, fp_increment(mode, negative, aligned[2], aligned[1], aligned[0])};
  endfunction

  // Compare magnitude in parallel with sign conversion to bound the carry chain.
  function automatic [68:0] fp_integer_finish(input fp_parts_t operand,  // Unpacked source operand.
                                              input logic [1:0] kind,  // Width and destination signedness.
                                              input logic [64:0] rounded,  // Magnitude including carry.
                                              input logic inexact  // Discarded fraction is nonzero.
                                                );
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Use the signed or unsigned limit for the requested width.
    logic [64:0] maximum;
    logic [63:0] result_bits;
    logic        invalid;
    logic        negative;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      negative = operand.sign_bit && !operand.nan;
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
      result_bits = negative ? -rounded[63:0] : rounded[63:0];
      if (invalid) begin
        result_bits = negative ? -maximum[63:0] : maximum[63:0];
      end
      if (!kind[1]) begin
        result_bits = {{32{result_bits[31]}}, result_bits[31:0]};
      end
      fp_integer_finish = {invalid, 3'b000, (!invalid && inexact), result_bits};
    end
  endfunction

  // The standalone package API uses the same three operations as the pipeline.
  function automatic [68:0] fp_to_int(input fp_parts_t operand,  // Unpacked source operand.
                                      input logic [1:0] kind,  // Width and destination signedness.
                                      input logic [2:0] mode  // Active rounding mode.
                                        );
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Pass the low two bits separately to detect an inexact conversion.
    logic [66:0] aligned;
    begin
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      aligned   = fp_integer_align(operand);
      fp_to_int = fp_integer_finish(operand, kind, fp_integer_round(aligned, operand.sign_bit, mode), |aligned[1:0]);
    end
  endfunction
endpackage
