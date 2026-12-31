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
//              PFPU64 iterative division and square root                     //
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

// Restore one significand bit per cycle for FDIV and FSQRT at all three precisions.
module pu_riscv_pfpu64_muldiv (
  // Accept operands on start and return the final digits when busy falls.
  input         clk,
  input         rstn,
  input         start_i,
  input         root_i,
  input         odd_i,
  input  [52:0] numerator_i,
  input  [52:0] divisor_i,
  output        busy_o,
  output [61:0] result_o
);

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // One shared trial subtraction produces each new digit.
  logic [  5:0] remaining;
  logic         square_root;
  logic [121:0] radicand;
  logic [ 52:0] divisor;
  logic [ 63:0] remainder;
  logic [ 60:0] digits;
  // The borrow bit decides whether to restore the partial remainder.
  wire  [ 63:0] trial = square_root ? {1'b0, digits, 2'b01} : {11'b0, divisor};
  wire  [ 63:0] partial = square_root ? {remainder[61:0], radicand[121:120]} : remainder;
  wire  [ 64:0] difference = {1'b0, partial} - {1'b0, trial};
  wire  [ 63:0] residual = difference[64] ? partial : difference[63:0];

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // The final remainder supplies the sticky bit for the shared rounding step.
  assign result_o = {digits, |remainder};
  assign busy_o   = |remaining;

  // A new divide starts with the entire numerator in the residual register.
  // Square root instead consumes two new radicand bits on each active cycle.
  always @(posedge clk or negedge rstn) begin : p_restore
    if (!rstn) begin
      remaining   <= '0;
      square_root <= 1'b0;
      radicand    <= '0;
      divisor     <= '0;
      remainder   <= '0;
      digits      <= '0;
    end else if (start_i) begin
      remaining   <= 6'd61;
      square_root <= root_i;
      radicand    <= {1'b0, numerator_i, 68'b0} << odd_i;
      divisor     <= divisor_i;
      remainder   <= root_i ? 64'b0 : {11'b0, numerator_i};
      digits      <= '0;
    end else if (busy_o) begin
      remaining <= remaining - 6'd1;
      radicand  <= radicand << 2;
      digits    <= {digits[59:0], !difference[64]};
      remainder <= square_root ? residual : {residual[62:0], 1'b0};
    end
  end
endmodule
