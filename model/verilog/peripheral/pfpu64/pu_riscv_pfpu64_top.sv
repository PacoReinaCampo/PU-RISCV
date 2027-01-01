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
//              PFPU64 instruction execution                                  //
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

// Decode binary64 and share the widened arithmetic and rounding stages with PFPU32.
module pu_riscv_pfpu64_top (
  // Capture operands and dynamic rounding mode on issue. Busy delays retirement.
  input         clk,
  input         rstn,
  input         issue_i,
  input  [31:0] instruction_i,
  input  [63:0] a_i,
  input  [63:0] b_i,
  input  [63:0] c_i,
  input  [63:0] integer_i,
  input  [ 2:0] frm_i,
  output        busy_o,
  output [68:0] result_o
);
  import pu_riscv_pfpu32_rnd_pkg::*;
  import pu_riscv_pfpu32_f2i_pkg::*;
  import pu_riscv_pfpu32_i2f_pkg::*;
  import pu_riscv_pfpu64_rnd_pkg::*;
  import pu_riscv_pfpu64_f2i_pkg::*;
  import pu_riscv_pfpu64_i2f_pkg::*;
  import pu_riscv_pfpu64_cmp_pkg::*;
  import pu_riscv_pfpu64_addsub_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Accept one serialized operation and retain all controls until completion.
  wire [4:0] operation = instruction_i[31:27];
  wire [1:0] fmt = instruction_i[26:25];
  wire arithmetic = instruction_i[6:0] == 7'h53;
  wire [1:0] source_fmt = arithmetic && operation == 8 ? instruction_i[21:20] : fmt;
  // Hold a single decoded request through multiplication and alignment.
  logic decoded_valid;
  logic product_valid;
  logic [105:0] full_product;
  logic [31:0] saved_instruction;
  logic [63:0] saved_raw;
  logic [63:0] saved_integer;
  logic [2:0] saved_mode;
  // Issue one transaction and reserve the iterative engine for FDIV or FSQRT.
  wire restore_busy;
  wire accept = issue_i && !busy_o;
  wire iterative = saved_instruction[6:0] == 7'h53 && (saved_instruction[31:27] == 3 || saved_instruction[31:27] == 11);
  // Check NaN boxing before decoding the operand fields.
  wire [63:0] unboxed_a;
  wire [63:0] unboxed_b;
  wire [63:0] unboxed_c;
  // Restoring digits feed the common result and exception packer.
  wire [61:0] digits;
  wire [127:0] magnitude;
  wire [68:0] rounded;
  // Normalized operand fields and the pending unrounded result.
  fp_parts_t operand_a;
  fp_parts_t operand_b;
  fp_parts_t operand_c;
  fp_pending_t pending;
  // Conversion follows the product, preparation and alignment registers.
  logic [66:0] integer_scaled;
  logic [64:0] integer_rounded;
  logic [68:0] integer_result;
  // Hold the addends before and after exponent alignment.
  fp_pending_t terms;
  fp_pending_t aligned_terms;
  // Occupancy tracks the serialized request until rounding and flag delivery.
  logic terms_valid;
  logic aligned_valid;
  logic sum_valid;
  logic exponent_valid;
  logic result_valid;
  // Keep the exponent and magnitude aligned across the positioning shift.
  logic signed [13:0] normalized_exp;
  logic [127:0] normalized_value;
  logic [127:0] positioned_value;
  // Retain the format and rounding controls until the iterative digits are ready.
  logic [1:0] result_fmt;
  logic [2:0] result_mode;
  logic use_digits;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Normalize all three encodings with a common hidden bit at position 52.
  function automatic fp_parts_t fp_decode(
  // Read the encoded value at the instruction precision.
                                          input logic [63:0] raw,  // Register contents before NaN-box validation.
                                          input logic [1:0] fmt);
    // Normalize subnormal inputs before arithmetic.
    fp_parts_t        decoded;
    logic      [63:0] value;
    logic      [51:0] fraction;
    logic      [52:0] mantissa;
    integer           encoded_exp;
    integer           bias;
    integer           offset;
    integer           pos;
    begin
      value = raw;
      case (fmt)
        2'b01: begin
          decoded.sign_bit = value[63];
          fraction         = value[51:0];
          encoded_exp      = {21'b0, value[62:52]};
          bias             = 1023;
        end
        2'b10: begin
          decoded.sign_bit = value[15];
          fraction         = {value[9:0], 42'b0};
          encoded_exp      = {27'b0, value[14:10]};
          bias             = 15;
        end
        default: begin
          decoded.sign_bit = value[31];
          fraction         = {value[22:0], 29'b0};
          encoded_exp      = {24'b0, value[30:23]};
          bias             = 127;
        end
      endcase
      decoded.bits      = value;
      decoded.zero      = (encoded_exp == 0) && (fraction == 0);
      decoded.subnormal = (encoded_exp == 0) && (fraction != 0);
      decoded.infinity  = (encoded_exp == 2 * bias + 1) && (fraction == 0);
      decoded.nan       = (encoded_exp == 2 * bias + 1) && (fraction != 0);
      decoded.signaling = decoded.nan && !fraction[51];
      mantissa          = {encoded_exp != 0, fraction};
      offset            = 0;
      if (decoded.subnormal) begin
        for (pos = 0; pos < 52; pos = pos + 1) begin
          if (fraction[pos]) begin
            offset = 52 - pos;
          end
        end
      end
      decoded.exponent    = 13'((encoded_exp == 0 ? 1 : encoded_exp) - bias - offset);
      decoded.significand = mantissa << offset;
      fp_decode           = decoded;
    end
  endfunction


  // Forward exact bit patterns or an unrounded magnitude into the EX register.
  // Decode rejects reserved formats, modes and register widths before issue.
  function automatic fp_pending_t fp_compute(
    // The instruction selects the operand classes and the source of the rounding mode.
    input logic [31:0] insn,  // Instruction encoding including the static rounding field.
    input logic [63:0] a,  // First floating-point register value.
    input fp_parts_t x,  // First decoded source.
    input fp_parts_t y,  // Second decoded source.
    input fp_parts_t z,  // Third source for fused multiply-add.
    input logic [105:0] product,  // Unrounded significand product.
    input logic [63:0] int_a,  // Integer source for moves and conversions.
    input logic [2:0] frm);
    // Track format, sign, exceptional classes and comparison results.
    logic   [ 1:0] fmt;
    logic   [ 4:0] op;
    logic   [ 2:0] mode;
    logic   [63:0] canonical;
    logic   [63:0] sign_mask;
    logic   [63:0] signed_zero;
    logic   [63:0] signed_inf;
    logic   [63:0] int_value;
    logic   [63:0] selected;
    logic          negative;
    logic          fused;
    logic          equal;
    logic          less;
    logic          unordered;
    logic          invalid;
    integer        exponent;
    begin
      fmt   = insn[26:25];
      op    = insn[31:27];
      mode  = insn[14:12] == 3'd7 ? frm : insn[14:12];
      fused = insn[6:0] != 7'h53;
      case (fmt)
        2'b01: begin
          canonical = 64'h7ff8000000000000;
          sign_mask = 64'h8000000000000000;
        end
        2'b10: begin
          canonical = 64'hffffffffffff7e00;
          sign_mask = 64'h0000000000008000;
        end
        default: begin
          canonical = 64'hffffffff7fc00000;
          sign_mask = 64'h0000000080000000;
        end
      endcase
      negative    = x.sign_bit ^ y.sign_bit;
      signed_zero = fp_box(negative ? sign_mask : 64'b0, fmt);
      signed_inf  = signed_zero | fp_infinity(fmt);
      equal       = (x.bits == y.bits) || (x.zero && y.zero);
      less        = fp_less(x, y, fmt);
      unordered   = x.nan || y.nan;
      invalid     = x.signaling || y.signaling;
      fp_compute  = '0;
      if (fused || op <= 2) begin
        fp_compute = fp_multiply_add(
          x,
          y,
          fused ? z : y,
          product,
          fused || op == 2,
          fused || op != 2,
          fused && insn[3],
          fused ? insn[2] : op == 1,
          fmt,
          mode,
          canonical,
          sign_mask
        );
      end else begin
        case (op)
          5'd3: begin
            // FDIV retains the remainder to disambiguate exact halfway cases.
            invalid = invalid || (x.zero && y.zero) || (x.infinity && y.infinity);
            if (invalid || unordered) begin
              fp_compute = fp_exact({invalid, 4'b0, canonical});
            end else if (x.infinity || y.zero) begin
              fp_compute = fp_exact({1'b0, y.zero && !x.infinity, 3'b0, signed_inf});
            end else if (x.zero || y.infinity) begin
              fp_compute = fp_exact({5'b0, signed_zero});
            end else begin
              exponent   = 32'($signed(x.exponent)) - 32'($signed(y.exponent)) - 61;
              fp_compute = fp_pending('0, exponent, negative);
            end
          end
          5'd4: begin
            // Sign injection is a bitwise operation after NaN-box validation.
            case (insn[14:12])
              3'd0: begin
                negative = y.sign_bit;
              end
              3'd1: begin
                negative = !y.sign_bit;
              end
              default: begin
                negative = x.sign_bit ^ y.sign_bit;
              end
            endcase
            selected   = (x.bits & ~sign_mask) | (negative ? sign_mask : 64'b0);
            fp_compute = fp_exact({5'b0, fp_box(selected, fmt)});
          end
          5'd5: begin
            // FMIN and FMAX order negative zero below positive zero.
            if (x.nan && y.nan) begin
              selected = canonical;
            end else if (x.nan) begin
              selected = y.bits;
            end else if (y.nan) begin
              selected = x.bits;
            end else begin
              selected = (less ^ insn[12]) ? x.bits : y.bits;
            end
            fp_compute = fp_exact({invalid, 4'b0, fp_box(selected, fmt)});
          end
          5'd8: begin
            // Convert between floating formats without an intermediate rounding.
            if (x.nan) begin
              fp_compute = fp_exact({x.signaling, 4'b0, canonical});
            end else if (x.infinity) begin
              selected   = fp_infinity(fmt) | (x.sign_bit ? sign_mask : 64'b0);
              fp_compute = fp_exact({5'b0, fp_box(selected, fmt)});
            end else begin
              fp_compute = fp_pending({75'b0, x.significand}, 32'($signed(x.exponent)) - 52, x.sign_bit);
            end
          end
          5'd11: begin
            // Both signs of zero are preserved by FSQRT.
            invalid = x.signaling || (x.sign_bit && !x.zero && !x.nan);
            if (invalid || x.nan) begin
              fp_compute = fp_exact({invalid, 4'b0, canonical});
            end else if (x.zero || x.infinity) begin
              fp_compute = fp_exact({5'b0, fp_box(x.bits, fmt)});
            end else begin
              exponent   = (32'($signed(x.exponent)) >>> 1) - 61;
              fp_compute = fp_pending('0, exponent, 1'b0);
            end
          end
          5'd20: begin
            fp_compute = fp_exact(fp_compare(insn[14:12], less, equal, unordered, invalid));
          end
          5'd24: begin
            // Integer conversion bypasses the arithmetic shifters.
            fp_compute = '0;
          end
          5'd26: begin
            // Normalize an unsigned magnitude even for the most negative integer.
            int_value = '0;
            if (insn[21]) begin
              {negative, int_value} = fp_int64(int_a, insn[20]);
            end else begin
              {negative, int_value[31:0]} = fp_int32(int_a[31:0], insn[20]);
            end
            fp_compute = fp_pending({64'b0, int_value}, 0, negative);
          end
          5'd28: begin
            if (insn[12]) begin
              fp_compute = fp_exact(
                {
                  59'b0,
                  x.nan && !x.signaling,
                  x.signaling,
                  x.infinity && !x.sign_bit,
                  !x.sign_bit && !(x.infinity || x.nan || x.zero || x.subnormal),
                  x.subnormal && !x.sign_bit,
                  x.zero && !x.sign_bit,
                  x.zero && x.sign_bit,
                  x.subnormal && x.sign_bit,
                  x.sign_bit && !(x.infinity || x.nan || x.zero || x.subnormal),
                  x.infinity && x.sign_bit
                }
              );
            end else begin
              // Raw moves preserve all payload bits, even for an invalid box.
              case (fmt)
                2'd1: begin
                  fp_compute = fp_exact({5'b0, a});
                end
                default: begin
                  fp_compute = fp_exact({5'b0, fp_move_narrow(a[31:0], fmt == 2)});
                end
              endcase
            end
          end
          5'd30: begin
            fp_compute = fp_exact({5'b0, fp_box(int_a, fmt)});
          end
          default: begin
            fp_compute = fp_exact({5'b10000, canonical});
          end
        endcase
      end
    end
  endfunction


  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Narrow values pass through the PFPU32 boxing stage. The raw first source
  // is retained separately for FMV.X operations on noncanonical NaN payloads.
  pu_riscv_pfpu32_top u_narrow (
    .a_i         (a_i),
    .b_i         (b_i),
    .c_i         (c_i),
    .source_fmt_i(source_fmt),
    .fmt_i       (fmt),
    .a_o         (unboxed_a),
    .b_o         (unboxed_b),
    .c_o         (unboxed_c)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // No second request can replace the operands until the plan and all
  // restoring digits have reached their registers. Only validity needs reset.
  assign busy_o = decoded_valid || product_valid || terms_valid || aligned_valid || sum_valid || exponent_valid ||
    restore_busy;

  // Clear pipeline occupancy asynchronously and advance the valid bits on each cycle.
  always @(posedge clk or negedge rstn) begin : p_pipeline
    if (!rstn) begin
      decoded_valid  <= 1'b0;
      product_valid  <= 1'b0;
      terms_valid    <= 1'b0;
      aligned_valid  <= 1'b0;
      sum_valid      <= 1'b0;
      exponent_valid <= 1'b0;
      result_valid   <= 1'b0;
    end else begin
      decoded_valid  <= accept;
      product_valid  <= decoded_valid;
      terms_valid    <= product_valid;
      aligned_valid  <= terms_valid;
      sum_valid      <= aligned_valid || (sum_valid && restore_busy);
      exponent_valid <= sum_valid && !restore_busy;
      result_valid   <= exponent_valid || (result_valid && !accept);
    end
  end

  // Keep raw data for bitwise moves and a separate normalized representation.
  always @(posedge clk) begin : p_sources
    if (accept) begin
      operand_a         <= fp_decode(unboxed_a, source_fmt);
      operand_b         <= fp_decode(unboxed_b, fmt);
      operand_c         <= fp_decode(unboxed_c, fmt);
      saved_instruction <= instruction_i;
      saved_integer     <= integer_i;
      saved_raw         <= a_i;
      saved_mode        <= frm_i;
    end
    if (decoded_valid) begin
      integer_scaled <= fp_integer_align(operand_a);
      full_product   <= fp_product(operand_a, operand_b);
    end
  end

  // Launch the restoring engine on the same edge that registers its plan.
  pu_riscv_pfpu64_muldiv u_restore (
    .clk        (clk),
    .rstn       (rstn),
    .start_i    (aligned_valid && iterative),
    .root_i     (saved_instruction[31:27] == 11),
    .odd_i      (operand_a.exponent[0]),
    .numerator_i(operand_a.significand),
    .divisor_i  (operand_b.significand),
    .busy_o     (restore_busy),
    .result_o   (digits)
  );

  // Split arithmetic from rounding to avoid a second full-width normalization path.
  always @(posedge clk or negedge rstn) begin : p_accept
    if (!rstn) begin
      terms       <= '0;
      result_fmt  <= '0;
      result_mode <= '0;
      use_digits  <= 1'b0;
    end else if (product_valid) begin
      terms <= fp_compute(
        saved_instruction, saved_raw, operand_a, operand_b, operand_c, full_product, saved_integer, saved_mode
      );
      result_fmt <= saved_instruction[26:25];
      result_mode <= saved_instruction[14:12] == 7 ? saved_mode : saved_instruction[14:12];
      use_digits <= iterative;
    end
  end

  // Delay normalization until the restoring unit has deposited its last sticky bit.
  assign magnitude = use_digits ? {66'b0, digits} : pending.magnitude;

  // Separate sticky alignment, carry propagation and final positioning by clock edges.
  always @(posedge clk) begin : p_accumulate
    if (product_valid) begin
      integer_rounded <= fp_integer_round(integer_scaled, operand_a.sign_bit,
                                          saved_instruction[14:12] == 7 ? saved_mode : saved_instruction[14:12]);
    end
    if (terms_valid) begin
      integer_result <= fp_integer_finish(operand_a, saved_instruction[21:20], integer_rounded, |integer_scaled[1:0]);
      aligned_terms  <= fp_align_terms(terms);
    end
    if (aligned_valid) begin
      if (saved_instruction[6:0] == 7'h53 && saved_instruction[31:27] == 24) begin
        pending <= fp_exact(integer_result);
      end else begin
        pending <= fp_sum_terms(aligned_terms, result_mode);
      end
    end
    if (sum_valid && !restore_busy) begin
      normalized_value <= magnitude;
      normalized_exp   <= fp_exponent(magnitude, pending.scale, result_fmt);
    end
    if (exponent_valid) begin
      positioned_value <=
        fp_position(normalized_value, 32'($signed(normalized_exp)), 32'($signed(pending.scale)), result_fmt);
    end
  end

  assign rounded  = fp_pack(positioned_value, 32'($signed(normalized_exp)), pending.negative, result_fmt, result_mode);
  assign result_o = !result_valid ? 69'b0 : (pending.round_result ? rounded : pending.magnitude[68:0]);
endmodule
