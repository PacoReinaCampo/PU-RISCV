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
//              PFPU32 rounding and result encoding                           //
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

// RISC-V register boxing, working precision and rounding decisions.
package pu_riscv_pfpu32_rnd_pkg;

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Decode a boxed operand once. Nonzero finite significands have bit 52 set.
  typedef struct packed {
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Keep special classes and the original encoding alongside the normalized magnitude.
    logic sign_bit;
    logic zero;
    logic subnormal;
    logic infinity;
    logic nan;
    logic signaling;
    logic signed [12:0] exponent;
    logic [52:0] significand;
    logic [63:0] bits;
  } fp_parts_t;


  // Unrounded values and pre-encoded special results share the EX register.
  typedef struct packed {
    // Only rounded results consume sign and scale. Direct results occupy the low bits.
    // The aligned addend travels independently until the carry chain.
    logic [127:0] addend;
    logic [6:0] distance_bits;
    logic far_shift;
    logic shift_left_term;
    logic subtract;
    logic round_result;
    logic negative;
    logic signed [12:0] scale;
    logic [127:0] magnitude;
  } fp_pending_t;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Return an exact bit pattern without consuming the rounding stage.
  function automatic fp_pending_t fp_exact(
    input logic [68:0] payload  // The low 64 bits carry the result below the flags.
      );
    fp_exact = {138'b0, 15'b0, 59'b0, payload};
  endfunction

  // Expose the binary point to the single shared rounding stage.
  function automatic fp_pending_t fp_pending(
    // The scale gives the weight of the low bit of the nonnegative magnitude.
    input logic [127:0] magnitude,  // Magnitude before rounding.
    input integer scale,  // Binary point offset.
    input logic negative);
    fp_pending = {138'b0, 1'b1, negative, scale[12:0], magnitude};
  endfunction

  // Return the positive infinity encoding for each supported precision.
  function automatic logic [63:0] fp_infinity(
  // Instruction precision selects the infinity encoding.
                                              input logic [1:0] fmt);
    begin
      case (fmt)
        2'b01: begin
          fp_infinity = 64'h7ff0000000000000;
        end
        2'b10: begin
          fp_infinity = 64'h0000000000007c00;
        end
        default: begin
          fp_infinity = 64'h000000007f800000;
        end
      endcase
    end
  endfunction

  // Keep the 64-bit register format independent of the integer register width.
  function automatic [63:0] fp_box(
  // Keep the low payload and set all unused register bits.
                                   input logic [63:0] bits,  // Unboxed result bits.
                                   input logic [1:0] fmt);
    begin
      case (fmt)
        2'b01: begin
          fp_box = bits;
        end
        2'b10: begin
          fp_box = {48'hffffffffffff, bits[15:0]};
        end
        default: begin
          fp_box = {32'hffffffff, bits[31:0]};
        end
      endcase
    end
  endfunction

  // Round-to-nearest-even, towards zero, down, up, or nearest with ties away.
  function automatic fp_increment(
  // Combine sign and discarded bits according to the active rounding mode.
                                  input logic [2:0] mode,  // Resolved RISC-V rounding mode.
                                  input logic negative,  // Result sign for directed rounding.
                                  input logic lsb,  // Low retained bit for ties to even.
                                  input logic guard_bit,  // First discarded bit.
                                  input logic sticky);
    begin
      case (mode)
        3'd0: begin
          fp_increment = guard_bit && (lsb || sticky);
        end
        3'd2: begin
          fp_increment = negative && (guard_bit || sticky);
        end
        3'd3: begin
          fp_increment = !negative && (guard_bit || sticky);
        end
        3'd4: begin
          fp_increment = guard_bit;
        end
        default: begin
          fp_increment = 1'b0;
        end
      endcase
    end
  endfunction
endpackage
