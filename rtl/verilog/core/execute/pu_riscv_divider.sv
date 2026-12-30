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
//              Divider                                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2017-2018 by the author(s)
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

import pu_riscv_verilog_pkg::*;

// Iterate the integer divide operation and select the quotient or remainder.
module pu_riscv_divider #(
  // Processor word size and associated interface widths.
  parameter XLEN = 64,
  parameter ILEN = 64
) (
  // Reset and clock inputs.
  input rstn,
  input clk,

  // Execution stage backpressure.
  input      ex_stall,
  output reg div_stall,

  // Instruction validity and decode information.
  input            id_bubble,
  input [ILEN-1:0] id_instr,

  // Arithmetic source operands.
  input [XLEN-1:0] opa,
  input [XLEN-1:0] opb,

  // From State
  input [1:0] st_xlen,

  // To WB
  output reg            div_bubble,
  output reg [XLEN-1:0] div_r
);

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////

  // Sign-extend a word to the configured register width.
  function [XLEN-1:0] sext32;
    // Input value before conversion.
    input [31:0] operand;
    // Sign bit used to extend the operand.
    logic sign;

    sign   = operand[31];
    sext32 = {{XLEN - 32{sign}}, operand};
  endfunction

  // Compute the two's complement of an operand.
  function [XLEN-1:0] twos;
    // Operand supplied to the arithmetic helper.
    input [XLEN-1:0] a;

    twos = ~a + 'h1;
  endfunction

  // Return the unsigned magnitude of a signed operand.
  function [XLEN-1:0] abs;
    // Operand supplied to the arithmetic helper.
    input [XLEN-1:0] a;

    abs = a[XLEN-1] ? twos(a) : a;
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Request processing states.
  localparam ST_CHK = 2'b00;
  localparam ST_DIV = 2'b01;
  localparam ST_RES = 2'b10;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Select word-width arithmetic.
  logic                    xlen32;
  logic [ILEN        -1:0] div_instr;

  // Encoded operation and function fields.
  logic [6:2] opcode;
  logic [6:2] div_opcode;
  logic [2:0] func3;
  logic [2:0] div_func3;
  logic [6:0] func7;
  logic [6:0] div_func7;

  // Operand generation
  logic [31:0] op_a32;
  logic [31:0] op_b32;

  // Track execution latency.
  logic [$clog2(XLEN)-1:0] cnt;
  logic                    neg_q;  // negate quotient
  logic                    neg_s;  // negate remainder

  // divider internals
  logic [XLEN        -1:0] pa_p;
  logic [XLEN        -1:0] pa_a;
  logic [XLEN        -1:0] pa_shifted_p;
  logic [XLEN        -1:0] pa_shifted_a;

  // Intermediate values for the division step.
  logic [        XLEN : 0] p_minus_b;
  logic [XLEN        -1:0] b;

  // Current execution state and control flags.
  logic [1:0] state;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Instruction
  assign func7  = id_instr[31:25];
  assign func3  = id_instr[14:12];
  assign opcode = id_instr[6:2];

  assign div_func7  = div_instr[31:25];
  assign div_func3  = div_instr[14:12];
  assign div_opcode = div_instr[6:2];

  assign xlen32 = st_xlen == RV32I;

  // retain instruction
  always @(posedge clk) begin : p_div_instr
    if (!ex_stall) begin
      div_instr <= id_instr;
    end
  end

  // 32bit operands
  assign op_a32 = opa[31:0];
  assign op_b32 = opb[31:0];

  // Divide operations
  assign {pa_shifted_p, pa_shifted_a} = {pa_p, pa_a} << 1;
  assign p_minus_b                    = pa_shifted_p - b;

  // Division: bit-serial. Max XLEN cycles
  // q = z/d + s
  // z: Dividend
  // d: Divisor
  // q: Quotient
  // s: Remainder
  // Advance the arithmetic operation and track completion.
  always @(posedge clk, negedge rstn) begin : p_state
    if (!rstn) begin
      state      <= ST_CHK;
      div_bubble <= 1'b1;
      div_stall  <= 1'b0;

      div_r <= 'x;

      pa_p  <= 'x;
      pa_a  <= 'x;
      b     <= 'x;
      neg_q <= 1'bx;
      neg_s <= 1'bx;
    end else begin
      div_bubble <= 1'b1;

      case (state)
        // Check for exceptions (divide by zero, signed overflow)
        // Setup dividor registers
        ST_CHK: begin
          if (!ex_stall && !id_bubble) begin
            casex ({
              xlen32, func7, func3, opcode
            })
              {
                1'b?, DIV
              } : begin
                if (~|opb) begin
                  // signed divide by zero
                  div_r      <= {XLEN{1'b1}};  // =-1
                  div_bubble <= 1'b0;
                end else if (opa == {1'b1, {XLEN - 1{1'b0}}} && &opb) begin
                  // signed overflow (Dividend=-2^(XLEN-1), Divisor=-1)
                  div_r      <= {1'b1, {XLEN - 1{1'b0}}};
                  div_bubble <= 1'b0;
                end else begin
                  cnt       <= {$bits(cnt) {1'b1}};
                  state     <= ST_DIV;
                  div_stall <= 1'b1;

                  neg_q <= opa[XLEN-1] ^ opb[XLEN-1];
                  neg_s <= opa[XLEN-1];

                  pa_p <= 'h0;
                  pa_a <= abs(opa);
                  b    <= abs(opb);
                end
              end
              {
                1'b0, DIVW
              } : begin
                if (~|op_b32) begin
                  // signed divide by zero
                  div_r      <= {XLEN{1'b1}};  // =-1
                  div_bubble <= 1'b0;
                end else if (op_a32 == {1'b1, {31{1'b0}}} && &op_b32) begin
                  // signed overflow (Dividend=-2^(XLEN-1), Divisor=-1)
                  div_r      <= sext32({1'b1, {31{1'b0}}});
                  div_bubble <= 1'b0;
                end else begin
                  cnt       <= {1'b0, {$bits(cnt) - 1{1'b1}}};
                  state     <= ST_DIV;
                  div_stall <= 1'b1;

                  neg_q <= op_a32[31] ^ op_b32[31];
                  neg_s <= op_a32[31];

                  pa_p <= 'h0;
                  pa_a <= abs(sext32(op_a32)) << (XLEN - 32);
                  b    <= abs(sext32(op_b32));
                end
              end
              {
                1'b?, DIVU
              } : begin
                if (~|opb) begin
                  // unsigned divide by zero
                  div_r      <= {XLEN{1'b1}};  // = 2^XLEN -1
                  div_bubble <= 1'b0;
                end else begin
                  cnt       <= {$bits(cnt) {1'b1}};
                  state     <= ST_DIV;
                  div_stall <= 1'b1;

                  neg_q <= 1'b0;
                  neg_s <= 1'b0;

                  pa_p <= 'h0;
                  pa_a <= opa;
                  b    <= opb;
                end
              end
              {
                1'b0, DIVUW
              } : begin
                if (~|op_b32) begin
                  // unsigned divide by zero
                  div_r      <= {XLEN{1'b1}};  // = 2^XLEN -1
                  div_bubble <= 1'b0;
                end else begin
                  cnt       <= {1'b0, {$bits(cnt) - 1{1'b1}}};
                  state     <= ST_DIV;
                  div_stall <= 1'b1;

                  neg_q <= 1'b0;
                  neg_s <= 1'b0;

                  pa_p <= 'h0;
                  pa_a <= {op_a32, {XLEN - 32{1'b0}}};
                  b    <= {{XLEN - 32{1'b0}}, op_b32};
                end
              end
              {
                1'b?, REM
              } : begin
                if (~|opb) begin
                  // signed divide by zero
                  div_r      <= opa;
                  div_bubble <= 1'b0;
                end else if (opa == {1'b1, {XLEN - 1{1'b0}}} && &opb) begin
                  // signed overflow (Dividend=-2^(XLEN-1), Divisor=-1)
                  div_r      <= 'h0;
                  div_bubble <= 1'b0;
                end else begin
                  cnt       <= {$bits(cnt) {1'b1}};
                  state     <= ST_DIV;
                  div_stall <= 1'b1;

                  neg_q <= opa[XLEN-1] ^ opb[XLEN-1];
                  neg_s <= opa[XLEN-1];

                  pa_p <= 'h0;
                  pa_a <= abs(opa);
                  b    <= abs(opb);
                end
              end
              {
                1'b0, REMW
              } : begin
                if (~|op_b32) begin
                  // signed divide by zero
                  div_r      <= sext32(op_a32);
                  div_bubble <= 1'b0;
                end else if (op_a32 == {1'b1, {31{1'b0}}} && &op_b32) begin
                  // signed overflow (Dividend=-2^(XLEN-1), Divisor=-1)
                  div_r      <= 'h0;
                  div_bubble <= 1'b0;
                end else begin
                  cnt       <= {1'b0, {$bits(cnt) - 1{1'b1}}};
                  state     <= ST_DIV;
                  div_stall <= 1'b1;

                  neg_q <= op_a32[31] ^ op_b32[31];
                  neg_s <= op_a32[31];

                  pa_p <= 'h0;
                  pa_a <= abs(sext32(op_a32)) << (XLEN - 32);
                  b    <= abs(sext32(op_b32));
                end
              end
              {
                1'b?, REMU
              } : begin
                if (~|opb) begin
                  // unsigned divide by zero
                  div_r      <= opa;
                  div_bubble <= 1'b0;
                end else begin
                  cnt       <= {$bits(cnt) {1'b1}};
                  state     <= ST_DIV;
                  div_stall <= 1'b1;

                  neg_q <= 1'b0;
                  neg_s <= 1'b0;

                  pa_p <= 'h0;
                  pa_a <= opa;
                  b    <= opb;
                end
              end
              {
                1'b0, REMUW
              } : begin
                if (~|op_b32) begin
                  div_r      <= sext32(op_a32);
                  div_bubble <= 1'b0;
                end else begin
                  cnt       <= {1'b0, {$bits(cnt) - 1{1'b1}}};
                  state     <= ST_DIV;
                  div_stall <= 1'b1;

                  neg_q <= 1'b0;
                  neg_s <= 1'b0;

                  pa_p <= 'h0;
                  pa_a <= {op_a32, {XLEN - 32{1'b0}}};
                  b    <= {{XLEN - 32{1'b0}}, op_b32};
                end
              end
              default: begin
              end
            endcase
          end
        end
        // actual division loop
        ST_DIV: begin
          cnt <= cnt - 1;
          if (~|cnt) begin
            state <= ST_RES;
          end
          // restoring divider section
          if (p_minus_b[XLEN]) begin
            // sub gave negative result
            pa_p <= pa_shifted_p;  // restore
            pa_a <= {pa_shifted_a[XLEN-1:1], 1'b0};  // shift in '0' for Q
          end else begin
            // sub gave positive result
            pa_p <= p_minus_b[XLEN-1:0];  // store sub result
            pa_a <= {pa_shifted_a[XLEN-1:1], 1'b1};  // shift in '1' for Q
          end
        end
        // Result
        ST_RES: begin
          state      <= ST_CHK;
          div_bubble <= 1'b0;
          div_stall  <= 1'b0;
          casex ({
            div_func7, div_func3, div_opcode
          })
            DIV: begin
              div_r <= neg_q ? twos(pa_a) : pa_a;
            end
            DIVW: begin
              div_r <= sext32(32'(neg_q ? twos(pa_a) : pa_a));
            end
            DIVU: begin
              div_r <= pa_a;
            end
            DIVUW: begin
              div_r <= sext32(pa_a[31:0]);
            end
            REM: begin
              div_r <= neg_s ? twos(pa_p) : pa_p;
            end
            REMW: begin
              div_r <= sext32(32'(neg_s ? twos(pa_p) : pa_p));
            end
            REMU: begin
              div_r <= pa_p;
            end
            REMUW: begin
              div_r <= sext32(pa_p[31:0]);
            end
            default: begin
              div_r <= 'x;
            end
          endcase
        end
        default: begin
          // Recover from an invalid state without retiring a spurious result.
          state     <= ST_CHK;
          div_stall <= 1'b0;
        end
      endcase
    end
  end
endmodule
