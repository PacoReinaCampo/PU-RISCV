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
//              MPSoC-OR1K CPU                                                //
//              Processing Unit                                               //
//              Wishbone Bus Interface                                        //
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

`include "pu_riscv_defines.sv"

// Stage significand multiplication and iterative division.
module pu_riscv_pfpu64_muldiv (
  // Clock, reset and interface controls.
  input clk,
  input rst,
  input flush_i,  // flushe pipe
  input adv_i,    // advance pipe
  input start_i,  // start
  input is_div_i, // 1: division, 0: multiplication

  // input 'a' related values
  input        signa_i,
  input [ 9:0] exp10a_i,
  input [23:0] fract24a_i,
  input        infa_i,
  input        zeroa_i,

  // input 'b' related values
  input        signb_i,
  input [ 9:0] exp10b_i,
  input [23:0] fract24b_i,
  input        infb_i,
  input        zerob_i,

  // 'a'/'b' related
  // Floating-point operand classifications.
  input snan_i,
  input qnan_i,
  input anan_sign_i,

  // MUL/DIV common outputs
  output reg        muldiv_rdy_o,       // ready
  output reg        muldiv_sign_o,      // Sign of the arithmetic result
  output reg [ 4:0] muldiv_shr_o,       // do right shift in align stage
  output reg [ 9:0] muldiv_exp10shr_o,  // exponent for right shift align
  output reg        muldiv_shl_o,       // do left shift in align stage
  output reg [ 9:0] muldiv_exp10shl_o,  // exponent for left shift align
  output reg [ 9:0] muldiv_exp10sh0_o,  // exponent for no shift in align
  output reg [27:0] muldiv_fract28_o,   // fractional with appended {r,s} bits
  output reg        muldiv_inv_o,       // invalid operation flag
  output reg        muldiv_inf_o,       // infinity output reg
  output reg        muldiv_snan_o,      // signaling NaN output reg
  output reg        muldiv_qnan_o,      // quiet NaN output reg
  output reg        muldiv_anan_sign_o, // signum for output nan

  // DIV additional outputs
  output reg div_op_o,         // operation is division
  output reg div_sign_rmnd_o,  // signum of reminder for IEEE compliant rounding
  output reg div_dbz_o         // div division by zero flag
);

  // Any stage's output is registered.
  // Definitions:
  //  s??o_name - "S"tage number "??", "O"utput
  //  s??t_name - "S"tage number "??", "T"emporary (internally)

  // Stage #1: pre-operation stage

  // detection of some exceptions
  wire s0t_inv;
  assign s0t_inv = is_div_i ?
    ((zeroa_i & zerob_i) | (infa_i & infb_i)) :  // div: 0/0, inf/inf -> invalid operation; snan output
    ((zeroa_i & infb_i) | (zerob_i & infa_i));  // mul: 0 * inf -> invalid operation; snan output
  // division by zero
  wire s0t_dbz = is_div_i & (~zeroa_i) & (~infa_i) & zerob_i;

  //   inf input
  wire s0t_inf_i = infa_i | (infb_i & (~is_div_i));  // for DIV only infA is used

  // force intermediate results to zero
  wire s0t_opc_0 = zeroa_i | zerob_i | (is_div_i & (infa_i | infb_i));

  // count leading zeros
  reg [4:0] s0t_nlza;
  // Count leading zeros in the first significand.
  always @(fract24a_i) begin : p_s0t_nlza
    casez (fract24a_i)  // synopsys full_case parallel_case
      24'b1???????????????????????: begin
        s0t_nlza = 0;
      end
      24'b01??????????????????????: begin
        s0t_nlza = 1;
      end
      24'b001?????????????????????: begin
        s0t_nlza = 2;
      end
      24'b0001????????????????????: begin
        s0t_nlza = 3;
      end
      24'b00001???????????????????: begin
        s0t_nlza = 4;
      end
      24'b000001??????????????????: begin
        s0t_nlza = 5;
      end
      24'b0000001?????????????????: begin
        s0t_nlza = 6;
      end
      24'b00000001????????????????: begin
        s0t_nlza = 7;
      end
      24'b000000001???????????????: begin
        s0t_nlza = 8;
      end
      24'b0000000001??????????????: begin
        s0t_nlza = 9;
      end
      24'b00000000001?????????????: begin
        s0t_nlza = 10;
      end
      24'b000000000001????????????: begin
        s0t_nlza = 11;
      end
      24'b0000000000001???????????: begin
        s0t_nlza = 12;
      end
      24'b00000000000001??????????: begin
        s0t_nlza = 13;
      end
      24'b000000000000001?????????: begin
        s0t_nlza = 14;
      end
      24'b0000000000000001????????: begin
        s0t_nlza = 15;
      end
      24'b00000000000000001???????: begin
        s0t_nlza = 16;
      end
      24'b000000000000000001??????: begin
        s0t_nlza = 17;
      end
      24'b0000000000000000001?????: begin
        s0t_nlza = 18;
      end
      24'b00000000000000000001????: begin
        s0t_nlza = 19;
      end
      24'b000000000000000000001???: begin
        s0t_nlza = 20;
      end
      24'b0000000000000000000001??: begin
        s0t_nlza = 21;
      end
      24'b00000000000000000000001?: begin
        s0t_nlza = 22;
      end
      24'b000000000000000000000001: begin
        s0t_nlza = 23;
      end
      24'b000000000000000000000000: begin
        s0t_nlza = 0;
      end  // zero rezult
    endcase
  end

  // count leading zeros
  reg [4:0] s0t_nlzb;
  // Count leading zeros in the second significand.
  always @(fract24b_i) begin : p_s0t_nlzb
    casez (fract24b_i)  // synopsys full_case parallel_case
      24'b1???????????????????????: begin
        s0t_nlzb = 0;
      end
      24'b01??????????????????????: begin
        s0t_nlzb = 1;
      end
      24'b001?????????????????????: begin
        s0t_nlzb = 2;
      end
      24'b0001????????????????????: begin
        s0t_nlzb = 3;
      end
      24'b00001???????????????????: begin
        s0t_nlzb = 4;
      end
      24'b000001??????????????????: begin
        s0t_nlzb = 5;
      end
      24'b0000001?????????????????: begin
        s0t_nlzb = 6;
      end
      24'b00000001????????????????: begin
        s0t_nlzb = 7;
      end
      24'b000000001???????????????: begin
        s0t_nlzb = 8;
      end
      24'b0000000001??????????????: begin
        s0t_nlzb = 9;
      end
      24'b00000000001?????????????: begin
        s0t_nlzb = 10;
      end
      24'b000000000001????????????: begin
        s0t_nlzb = 11;
      end
      24'b0000000000001???????????: begin
        s0t_nlzb = 12;
      end
      24'b00000000000001??????????: begin
        s0t_nlzb = 13;
      end
      24'b000000000000001?????????: begin
        s0t_nlzb = 14;
      end
      24'b0000000000000001????????: begin
        s0t_nlzb = 15;
      end
      24'b00000000000000001???????: begin
        s0t_nlzb = 16;
      end
      24'b000000000000000001??????: begin
        s0t_nlzb = 17;
      end
      24'b0000000000000000001?????: begin
        s0t_nlzb = 18;
      end
      24'b00000000000000000001????: begin
        s0t_nlzb = 19;
      end
      24'b000000000000000000001???: begin
        s0t_nlzb = 20;
      end
      24'b0000000000000000000001??: begin
        s0t_nlzb = 21;
      end
      24'b00000000000000000000001?: begin
        s0t_nlzb = 22;
      end
      24'b000000000000000000000001: begin
        s0t_nlzb = 23;
      end
      24'b000000000000000000000000: begin
        s0t_nlzb = 0;
      end  // zero result
    endcase
  end

  // pre-norm stage outputs
  //   input related
  reg s0o_inv;
  reg s0o_inf_i;
  reg s0o_snan_i;
  reg s0o_qnan_i;
  reg s0o_anan_i_sign;

  //   computation related
  reg        s0o_is_div;
  reg        s0o_opc_0;
  reg        s0o_signc;
  reg [ 9:0] s0o_exp10a;
  reg [23:0] s0o_fract24a;
  reg [ 4:0] s0o_shla;
  reg [ 9:0] s0o_exp10b;
  reg [23:0] s0o_fract24b;
  reg [ 4:0] s0o_shlb;

  // DIV additional outputs
  reg s0o_dbz;

  // Record exceptional operand classifications.
  always @(posedge clk) begin : p_stage_zero_flags
    if (adv_i) begin
      // input related
      s0o_inv         <= s0t_inv;
      s0o_inf_i       <= s0t_inf_i;
      s0o_snan_i      <= snan_i;
      s0o_qnan_i      <= qnan_i;
      s0o_anan_i_sign <= anan_sign_i;

      // computation related
      s0o_is_div   <= is_div_i;
      s0o_opc_0    <= s0t_opc_0;
      s0o_signc    <= signa_i ^ signb_i;
      s0o_exp10a   <= exp10a_i;
      s0o_fract24a <= fract24a_i;
      s0o_shla     <= s0t_nlza;
      s0o_exp10b   <= exp10b_i;
      s0o_fract24b <= fract24b_i;
      s0o_shlb     <= s0t_nlzb;

      // DIV additional outputs
      s0o_dbz <= s0t_dbz;
    end
  end

  // route ready through side back
  reg s0o_ready;
  // Track validity of the input stage.
  always @(posedge clk or posedge rst) begin : p_s0o_ready
    if (rst) begin
      s0o_ready <= 0;
    end else if (flush_i) begin
      s0o_ready <= 0;
    end else if (adv_i) begin
      s0o_ready <= start_i;
    end
  end

  // left-shift the dividend and divisor
  wire [23:0] s1t_fract24a_shl = s0o_fract24a << s0o_shla;
  wire [23:0] s1t_fract24b_shl = s0o_fract24b << s0o_shlb;

  // force result to zero
  wire [23:0] s1t_fract24a = s1t_fract24a_shl & {24{~s0o_opc_0}};
  wire [23:0] s1t_fract24b = s1t_fract24b_shl & {24{~s0o_opc_0}};

  // Exponent selected for multiplication or division.
  wire [9:0] s1t_exp10mux;
  assign s1t_exp10mux = s0o_is_div ? (s0o_exp10a - {5'd0, s0o_shla} - s0o_exp10b + {5'd0, s0o_shlb} + 10'd127) :
    (s0o_exp10a - {5'd0, s0o_shla} + s0o_exp10b - {5'd0, s0o_shlb} - 10'd127);

  // force result to zero
  wire [9:0] s1t_exp10c = s1t_exp10mux & {10{~s0o_opc_0}};

  // Goldshmidt division iterations control
  reg  [10:0] itr_state;  // iteration state indicator
  // iteration characteristic points:
  //   quotient is computed
  wire        itr_rnd_q = itr_state[10];

  //   iteration in progress
  wire itr_proc = |itr_state;

  // iteration control state machine
  always @(posedge clk or posedge rst) begin : p_iteration_state
    if (rst) begin
      itr_state <= 11'd0;
    end else if (flush_i) begin
      itr_state <= 11'd0;
    end else if (adv_i & s0o_ready & s0o_is_div) begin
      itr_state <= 11'd1;
    end else if (adv_i) begin
      itr_state <= {itr_state[9:0], 1'b0};
    end
  end

  // Multiplication operation flag
  wire s1t_is_mul = s0o_ready & (~s0o_is_div);

  // stage #1 outputs
  //   input related
  reg s1o_inv;
  reg s1o_inf_i;
  reg s1o_snan_i;
  reg s1o_qnan_i;
  reg s1o_anan_i_sign;

  //   computation related
  reg        s1o_opc_0;
  reg        s1o_signc;
  reg [ 9:0] s1o_exp10c;
  reg [23:0] s1o_fract24a;
  reg [23:0] s1o_fract24b;

  // DIV additional outputs
  reg s1o_dbz;

  // Propagate special operand flags into stage one.
  always @(posedge clk) begin : p_stage_one_flags
    if (adv_i & ~itr_proc) begin
      // input related
      s1o_inv         <= s0o_inv;
      s1o_inf_i       <= s0o_inf_i;
      s1o_snan_i      <= s0o_snan_i;
      s1o_qnan_i      <= s0o_qnan_i;
      s1o_anan_i_sign <= s0o_anan_i_sign;

      // computation related
      s1o_opc_0    <= s0o_opc_0;
      s1o_signc    <= s0o_signc;
      s1o_exp10c   <= s1t_exp10c;
      s1o_fract24a <= s1t_fract24a;
      s1o_fract24b <= s1t_fract24b;

      // DIV additional outputs
      s1o_dbz <= s0o_dbz;
    end
  end

  // ready is special case
  reg s1o_mul_ready;
  reg s1o_div_ready;
  // Propagate multiply and divide validity.
  always @(posedge clk or posedge rst) begin : p_s1o_mul_ready
    if (rst) begin
      s1o_mul_ready <= 1'b0;
      s1o_div_ready <= 1'b0;
    end else if (flush_i) begin
      s1o_mul_ready <= 1'b0;
      s1o_div_ready <= 1'b0;
    end else if (adv_i) begin
      s1o_mul_ready <= s1t_is_mul;
      s1o_div_ready <= itr_rnd_q;
    end
  end

  // Stage #2: 1st part of multiplier

  // rigt shift value
  // and appropriatelly corrected exponent
  wire       s1o_exp10c_0 = ~(|s1o_exp10c);
  wire [9:0] s2t_shr_of_neg_exp = 11'h401 - {1'b0, s1o_exp10c};  // 1024-v+1
  // variants:
  // Shift control for significand alignment.
  wire [9:0] s2t_shr_t;
  wire [9:0] s2t_exp10rx;

  assign {s2t_shr_t, s2t_exp10rx} =
    // force zero result
    s1o_opc_0 ? {10'd0, 10'd0} :
    // negative exponent sum
    //   (!) takes 1x.xx case into account automatically
    s1o_exp10c[9] ? {s2t_shr_of_neg_exp, 10'd1} :
    // (a) zero exponent sum (denorm. result potentially)
    //   (!) takes 1x.xx case into account automatically
    // (b) normal case
    //   (!) 1x.xx case is processed in next stage
    {{9'd0, s1o_exp10c_0}, (s1o_exp10c | {9'd0, s1o_exp10c_0})};

  // limited by 63 and forced result to zero
  wire [4:0] s2t_shrx = s2t_shr_t[4:0] | {5{|s2t_shr_t[9:5]}};

  // Support Goldshmidt iteration
  // initial estimation of reciprocal
  wire [8:0] itr_recip9b;

  // initial reciprocal approximation
  always @(s1o_fract24b[22:16]) begin : p_itr_recip9b
    case (s1o_fract24b[22:16])  // synopsys full_case parallel_case
      7'd0: begin
        itr_recip9b = 9'd508;
      end
      7'd1: begin
        itr_recip9b = 9'd500;
      end
      7'd2: begin
        itr_recip9b = 9'd492;
      end
      7'd3: begin
        itr_recip9b = 9'd485;
      end
      7'd4: begin
        itr_recip9b = 9'd477;
      end
      7'd5: begin
        itr_recip9b = 9'd470;
      end
      7'd6: begin
        itr_recip9b = 9'd463;
      end
      7'd7: begin
        itr_recip9b = 9'd455;
      end
      7'd8: begin
        itr_recip9b = 9'd448;
      end
      7'd9: begin
        itr_recip9b = 9'd441;
      end
      7'd10: begin
        itr_recip9b = 9'd434;
      end
      7'd11: begin
        itr_recip9b = 9'd428;
      end
      7'd12: begin
        itr_recip9b = 9'd421;
      end
      7'd13: begin
        itr_recip9b = 9'd414;
      end
      7'd14: begin
        itr_recip9b = 9'd408;
      end
      7'd15: begin
        itr_recip9b = 9'd401;
      end
      7'd16: begin
        itr_recip9b = 9'd395;
      end
      7'd17: begin
        itr_recip9b = 9'd389;
      end
      7'd18: begin
        itr_recip9b = 9'd383;
      end
      7'd19: begin
        itr_recip9b = 9'd377;
      end
      7'd20: begin
        itr_recip9b = 9'd371;
      end
      7'd21: begin
        itr_recip9b = 9'd365;
      end
      7'd22: begin
        itr_recip9b = 9'd359;
      end
      7'd23: begin
        itr_recip9b = 9'd353;
      end
      7'd24: begin
        itr_recip9b = 9'd347;
      end
      7'd25: begin
        itr_recip9b = 9'd342;
      end
      7'd26: begin
        itr_recip9b = 9'd336;
      end
      7'd27: begin
        itr_recip9b = 9'd331;
      end
      7'd28: begin
        itr_recip9b = 9'd326;
      end
      7'd29: begin
        itr_recip9b = 9'd320;
      end
      7'd30: begin
        itr_recip9b = 9'd315;
      end
      7'd31: begin
        itr_recip9b = 9'd310;
      end
      7'd32: begin
        itr_recip9b = 9'd305;
      end
      7'd33: begin
        itr_recip9b = 9'd300;
      end
      7'd34: begin
        itr_recip9b = 9'd295;
      end
      7'd35: begin
        itr_recip9b = 9'd290;
      end
      7'd36: begin
        itr_recip9b = 9'd285;
      end
      7'd37: begin
        itr_recip9b = 9'd280;
      end
      7'd38: begin
        itr_recip9b = 9'd275;
      end
      7'd39: begin
        itr_recip9b = 9'd271;
      end
      7'd40: begin
        itr_recip9b = 9'd266;
      end
      7'd41: begin
        itr_recip9b = 9'd261;
      end
      7'd42: begin
        itr_recip9b = 9'd257;
      end
      7'd43: begin
        itr_recip9b = 9'd252;
      end
      7'd44: begin
        itr_recip9b = 9'd248;
      end
      7'd45: begin
        itr_recip9b = 9'd243;
      end
      7'd46: begin
        itr_recip9b = 9'd239;
      end
      7'd47: begin
        itr_recip9b = 9'd235;
      end
      7'd48: begin
        itr_recip9b = 9'd231;
      end
      7'd49: begin
        itr_recip9b = 9'd226;
      end
      7'd50: begin
        itr_recip9b = 9'd222;
      end
      7'd51: begin
        itr_recip9b = 9'd218;
      end
      7'd52: begin
        itr_recip9b = 9'd214;
      end
      7'd53: begin
        itr_recip9b = 9'd210;
      end
      7'd54: begin
        itr_recip9b = 9'd206;
      end
      7'd55: begin
        itr_recip9b = 9'd202;
      end
      7'd56: begin
        itr_recip9b = 9'd198;
      end
      7'd57: begin
        itr_recip9b = 9'd195;
      end
      7'd58: begin
        itr_recip9b = 9'd191;
      end
      7'd59: begin
        itr_recip9b = 9'd187;
      end
      7'd60: begin
        itr_recip9b = 9'd183;
      end
      7'd61: begin
        itr_recip9b = 9'd180;
      end
      7'd62: begin
        itr_recip9b = 9'd176;
      end
      7'd63: begin
        itr_recip9b = 9'd172;
      end
      7'd64: begin
        itr_recip9b = 9'd169;
      end
      7'd65: begin
        itr_recip9b = 9'd165;
      end
      7'd66: begin
        itr_recip9b = 9'd162;
      end
      7'd67: begin
        itr_recip9b = 9'd158;
      end
      7'd68: begin
        itr_recip9b = 9'd155;
      end
      7'd69: begin
        itr_recip9b = 9'd152;
      end
      7'd70: begin
        itr_recip9b = 9'd148;
      end
      7'd71: begin
        itr_recip9b = 9'd145;
      end
      7'd72: begin
        itr_recip9b = 9'd142;
      end
      7'd73: begin
        itr_recip9b = 9'd138;
      end
      7'd74: begin
        itr_recip9b = 9'd135;
      end
      7'd75: begin
        itr_recip9b = 9'd132;
      end
      7'd76: begin
        itr_recip9b = 9'd129;
      end
      7'd77: begin
        itr_recip9b = 9'd126;
      end
      7'd78: begin
        itr_recip9b = 9'd123;
      end
      7'd79: begin
        itr_recip9b = 9'd120;
      end
      7'd80: begin
        itr_recip9b = 9'd117;
      end
      7'd81: begin
        itr_recip9b = 9'd114;
      end
      7'd82: begin
        itr_recip9b = 9'd111;
      end
      7'd83: begin
        itr_recip9b = 9'd108;
      end
      7'd84: begin
        itr_recip9b = 9'd105;
      end
      7'd85: begin
        itr_recip9b = 9'd102;
      end
      7'd86: begin
        itr_recip9b = 9'd99;
      end
      7'd87: begin
        itr_recip9b = 9'd96;
      end
      7'd88: begin
        itr_recip9b = 9'd93;
      end
      7'd89: begin
        itr_recip9b = 9'd91;
      end
      7'd90: begin
        itr_recip9b = 9'd88;
      end
      7'd91: begin
        itr_recip9b = 9'd85;
      end
      7'd92: begin
        itr_recip9b = 9'd82;
      end
      7'd93: begin
        itr_recip9b = 9'd80;
      end
      7'd94: begin
        itr_recip9b = 9'd77;
      end
      7'd95: begin
        itr_recip9b = 9'd74;
      end
      7'd96: begin
        itr_recip9b = 9'd72;
      end
      7'd97: begin
        itr_recip9b = 9'd69;
      end
      7'd98: begin
        itr_recip9b = 9'd67;
      end
      7'd99: begin
        itr_recip9b = 9'd64;
      end
      7'd100: begin
        itr_recip9b = 9'd62;
      end
      7'd101: begin
        itr_recip9b = 9'd59;
      end
      7'd102: begin
        itr_recip9b = 9'd57;
      end
      7'd103: begin
        itr_recip9b = 9'd54;
      end
      7'd104: begin
        itr_recip9b = 9'd52;
      end
      7'd105: begin
        itr_recip9b = 9'd49;
      end
      7'd106: begin
        itr_recip9b = 9'd47;
      end
      7'd107: begin
        itr_recip9b = 9'd45;
      end
      7'd108: begin
        itr_recip9b = 9'd42;
      end
      7'd109: begin
        itr_recip9b = 9'd40;
      end
      7'd110: begin
        itr_recip9b = 9'd38;
      end
      7'd111: begin
        itr_recip9b = 9'd35;
      end
      7'd112: begin
        itr_recip9b = 9'd33;
      end
      7'd113: begin
        itr_recip9b = 9'd31;
      end
      7'd114: begin
        itr_recip9b = 9'd29;
      end
      7'd115: begin
        itr_recip9b = 9'd26;
      end
      7'd116: begin
        itr_recip9b = 9'd24;
      end
      7'd117: begin
        itr_recip9b = 9'd22;
      end
      7'd118: begin
        itr_recip9b = 9'd20;
      end
      7'd119: begin
        itr_recip9b = 9'd18;
      end
      7'd120: begin
        itr_recip9b = 9'd15;
      end
      7'd121: begin
        itr_recip9b = 9'd13;
      end
      7'd122: begin
        itr_recip9b = 9'd11;
      end
      7'd123: begin
        itr_recip9b = 9'd9;
      end
      7'd124: begin
        itr_recip9b = 9'd7;
      end
      7'd125: begin
        itr_recip9b = 9'd5;
      end
      7'd126: begin
        itr_recip9b = 9'd3;
      end
      default: begin
        itr_recip9b = 9'd1;
      end
    endcase
  end

  // support case: b==1
  wire b_eq_1 = s1o_fract24b[23] & (~(|s1o_fract24b[22:0]));

  // reciprocal with restored leading 01
  wire [10:0] itr_recip11b = b_eq_1 ? 11'b10000000000 : {2'b01, itr_recip9b};

  // the subsequent two stages multiplier operates with 64-bit inputs
  // 25-bits: fractionals (quotient is in range 0.5 to 1)
  //  1-bit : rounding bit
  //  6-bits: guard (due to truncations of intermediate results)

  // intermediate results:
  //   updated divisor (D) is rounded up while all other intermediate values
  //   are just truncated in according with directed rounding analysed in:
  //     Guy Even, Peter-M.Seidel, Warren E.Ferguson
  //     "A parametric error analysis of Goldschmidt’s division algorithm"
  wire itr_rnd_d = itr_state[3] | itr_state[6];
  wire itr_rnd_dvsr;

  //   align resulting quotient to support subsequent IEEE-compliant rounding
  wire [25:0] itr_res_qtnt26;  // rounded quotient
  //   Updated quotient or divisor
  wire [64:0] itr_qtnt33;

  //   'F' (2-D) or 'Reminder'
  wire [64:0] itr_rmnd33;

  // control for multiplier's input 'A'
  //   the register also contains quotient to output
  wire itr_uin_a;
  assign itr_uin_a = s1t_is_mul | itr_state[0] | itr_state[3] | itr_state[6] | itr_rnd_q;

  // multiplexer for multiplier's input 'A'
  wire [63:0] itr_mul64a;
  assign itr_mul64a = s1t_is_mul ? {s1t_fract24a, 8'd0} :
    itr_state[0] ? {itr_recip11b, 21'd0} : itr_rnd_q ? {itr_res_qtnt26, 6'd0} :  // truncate by 2^(-n-1)
    itr_rmnd33[63:0];

  // register of multiplier's input 'A'
  reg [15:0] s1o_mul16_al;
  reg [15:0] s1o_mul16_ah;

  // Select the partial product inputs for the first operand.
  always @(posedge clk) begin : p_s1o_mul16_al
    if (adv_i & itr_uin_a) begin
      s1o_mul16_al <= itr_mul64a[15:0];
      s1o_mul16_ah <= itr_mul64a[63:16];
    end
  end

  // control for multiplier's input 'B'
  wire itr_uin_b;
  assign itr_uin_b = s1t_is_mul | itr_state[0] | itr_state[1] | itr_state[3] | itr_state[4] | itr_state[6] |
    itr_state[7] | itr_rnd_q;

  // multiplexer for multiplier's input 'B'
  wire [63:0] itr_mul64b;
  assign itr_mul64b = s1t_is_mul ? {s1t_fract24b, 8'd0} : (itr_state[0] | itr_rnd_q) ? {s1o_fract24b, 8'd0} :
    itr_state[1] ? {s1o_fract24a, 8'd0} : itr_qtnt33[63:0];

  // register of multiplier's input 'B'
  reg [15:0] s1o_mul16_bl;
  reg [15:0] s1o_mul16_bh;

  // Select the partial product inputs for the second operand.
  always @(posedge clk) begin : p_s1o_mul16_bl
    if (adv_i & itr_uin_b) begin
      s1o_mul16_bl <= itr_mul64b[15:0];
      s1o_mul16_bh <= itr_mul64b[63:16];
    end
  end

  // stage #2 outputs
  //   input related
  reg s2o_inv;
  reg s2o_inf_i;
  reg s2o_snan_i;
  reg s2o_qnan_i;
  reg s2o_anan_i_sign;

  // DIV additional outputs
  reg        s2o_dbz;
  reg [23:0] s2o_fract24a;

  //   computation related
  reg       s2o_opc_0;
  reg       s2o_signc;
  reg [9:0] s2o_exp10c;
  reg [4:0] s2o_shrx;
  reg       s2o_is_shrx;
  reg [9:0] s2o_exp10rx;

  //   multipliers
  // Partial significand products.
  reg [63:0] s2o_fract64_albl;
  reg [63:0] s2o_fract64_albh;
  reg [63:0] s2o_fract64_ahbl;
  reg [63:0] s2o_fract64_ahbh;

  // Propagate special operand flags into stage two.
  always @(posedge clk) begin : p_stage_two_flags
    if (adv_i) begin
      // input related
      s2o_inv         <= s1o_inv;
      s2o_inf_i       <= s1o_inf_i;
      s2o_snan_i      <= s1o_snan_i;
      s2o_qnan_i      <= s1o_qnan_i;
      s2o_anan_i_sign <= s1o_anan_i_sign;

      // DIV additional outputs
      s2o_dbz      <= s1o_dbz;
      s2o_fract24a <= s1o_fract24a;

      // computation related
      s2o_opc_0   <= s1o_opc_0;
      s2o_signc   <= s1o_signc;
      s2o_exp10c  <= s1o_exp10c;
      s2o_shrx    <= s2t_shrx;
      s2o_is_shrx <= (|s2t_shrx);
      s2o_exp10rx <= s2t_exp10rx;

      // multipliers
      s2o_fract64_albl <= s1o_mul16_al * s1o_mul16_bl;
      s2o_fract64_albh <= s1o_mul16_al * s1o_mul16_bh;
      s2o_fract64_ahbl <= s1o_mul16_ah * s1o_mul16_bl;
      s2o_fract64_ahbh <= s1o_mul16_ah * s1o_mul16_bh;
    end
  end

  // ready is special case
  reg s2o_mul_ready;
  reg s2o_div_ready;

  // Track multiply and divide results in stage two.
  always @(posedge clk or posedge rst) begin : p_s2o_mul_ready
    if (rst) begin
      s2o_mul_ready <= 1'b0;
      s2o_div_ready <= 1'b0;
    end else if (flush_i) begin
      s2o_mul_ready <= 1'b0;
      s2o_div_ready <= 1'b0;
    end else if (adv_i) begin
      s2o_mul_ready <= s1o_mul_ready;
      s2o_div_ready <= s1o_div_ready;
    end
  end

  // Stage #3: 2nd part of multiplier

  // 2nd stage of multiplier
  wire [47:0] s3t_fract48;

  assign s3t_fract48 = {s2o_fract64_ahbh, 16'd0} + {16'd0, s2o_fract64_ahbl} + {16'd0, s2o_fract64_albh} +
    {64'd0, s2o_fract64_albl[63:16]};

  // stage #3 outputs (for division support)

  // full product
  reg [64:0] s3o_mul33o;  // output
  reg        s3o_mul33s;  // Sticky bit for rounding
  // Capture intermediate multiplication terms.
  always @(posedge clk) begin : p_s3o_mul33o
    if (adv_i) begin
      s3o_mul33o <= s3t_fract48[47:15];
      s3o_mul33s <= (|s3t_fract48[14:0]) | (|s2o_fract64_albl[15:0]);
    end
  end

  // For pipelinization of division final stage
  //   input related
  reg s3o_inv;
  reg s3o_inf_i;
  reg s3o_snan_i;
  reg s3o_qnan_i;
  reg s3o_anan_i_sign;

  //   DIV computation related
  reg        s3o_dbz;
  reg [23:0] s3o_fract24a;
  reg        s3o_opc_0;
  reg        s3o_signc;
  reg [ 9:0] s3o_exp10c;
  reg [ 4:0] s3o_shrx;
  reg        s3o_is_shrx;
  reg [ 9:0] s3o_exp10rx;

  // Propagate special operand flags into stage three.
  always @(posedge clk) begin : p_stage_three_flags
    if (adv_i) begin
      // input related
      s3o_inv         <= s2o_inv;
      s3o_inf_i       <= s2o_inf_i;
      s3o_snan_i      <= s2o_snan_i;
      s3o_qnan_i      <= s2o_qnan_i;
      s3o_anan_i_sign <= s2o_anan_i_sign;

      // DIV computation related
      s3o_dbz      <= s2o_dbz;
      s3o_fract24a <= s2o_fract24a;
      s3o_opc_0    <= s2o_opc_0;
      s3o_signc    <= s2o_signc;
      s3o_exp10c   <= s2o_exp10c;
      s3o_shrx     <= s2o_shrx;
      s3o_is_shrx  <= s2o_is_shrx;
      s3o_exp10rx  <= s2o_exp10rx;
    end
  end

  // stage 3 ready makes sense for division only
  reg s3o_div_ready;
  // Indicate when the division result reaches stage three.
  always @(posedge clk or posedge rst) begin : p_s3o_div_ready
    if (rst) begin
      s3o_div_ready <= 1'b0;
    end else if (flush_i) begin
      s3o_div_ready <= 1'b0;
    end else if (adv_i) begin
      s3o_div_ready <= s2o_div_ready;
    end
  end

  // Feedback from multiplier's output with various rounding tecqs.
  //   +2^(-n-2) in case of rounding 1.xxx qutient
  wire itr_rnd_q1xx = s3o_mul33o[63];

  //   +2^(-n-2) in case of rounding 0.1xx qutient
  wire itr_rnd_q01x = (~s3o_mul33o[63]);

  //   rounding mask:
  wire [64:0] itr_rnd_m33;
  assign itr_rnd_m33 =  // bits [6],[5] ... [0]
    {
      26'd0,
      (itr_rnd_q & itr_rnd_q1xx),
      (itr_rnd_q & itr_rnd_q01x),  // round resulting quotient
      4'd0,
      (itr_rnd_d & s3o_mul33s)
    };  // round intermediate divisor
        // rounding
  assign itr_qtnt33 = s3o_mul33o + itr_rnd_m33;

  // compute 2's complement or reminder (for sticky bit detection)
  // binary point position is located just after bit [30]
  wire [64:0] itr_a_or_t33;
  assign itr_a_or_t33 = s3o_div_ready ? {1'b0, s3o_fract24a, 8'd0} :  // for reminder
    {64'h80000000, 1'b0};  // for two's complement

  // 'Reminder' / Two's complement
  assign itr_rmnd33 = itr_a_or_t33 - itr_qtnt33;

  // Auxiliary flags:
  //  - truncated reminder isn't zero
  wire s4t_rmnd33_n0 = |itr_rmnd33;

  //  - rounded quotient is exact
  wire s4t_qtnt_exact = ~(s4t_rmnd33_n0 | s3o_mul33s);

  //  - signum of final reminder
  wire s4t_sign_rmnd = itr_rmnd33[64] | ((~s4t_rmnd33_n0) & s3o_mul33s);

  // Additionally store 26-bit of non-rounded (_raw_) and rounded (_res_) quotients.
  // It is used for rounding in cases of denormalized result.
  // Stiky bit is forced to be zero.
  // The value are marked by stage #2 output
  // Quotient before correction.
  reg [25:0] s3o_raw_qtnt26;

  // Corrected quotient for rounding.
  reg [25:0] s3o_res_qtnt26;

  assign itr_res_qtnt26 = {itr_qtnt33[63:7], itr_qtnt33[6] & itr_rnd_q01x};

  // Register the quotient and correction terms.
  always @(posedge clk) begin : p_s3o_raw_qtnt26
    if (itr_rnd_q) begin
      s3o_raw_qtnt26 <= s3o_mul33o[63:6];
      s3o_res_qtnt26 <= itr_res_qtnt26;
    end
  end

  // Possible left shift computation.
  // In fact, as the dividend and divisor was normalized
  //   and the result is non-zero
  //   the '1' is maximum number of leading zeros in the quotient.
  wire       s4t_nlz = ~s3o_res_qtnt26[25];
  wire [9:0] s4t_exp10_m1 = s3o_exp10c - 10'd1;

  // left shift flag and corrected exponent
  wire       s4t_shlx;
  wire [9:0] s4t_exp10lx;

  assign {s4t_shlx, s4t_exp10lx} =
    // shift isn't needed (includes zero result)
    (~s4t_nlz) ? {1'b0, s3o_exp10c} :
    // normalization is possible
    (s3o_exp10c > 10'd1) ? {1'b1, s4t_exp10_m1} :
    // denormalized and zero cases
    {1'b0, {9'd0, ~s3o_opc_0}};

  // check if quotient is denormalized
  wire s4t_denorm;
  assign s4t_denorm = s3o_is_shrx | ((~s3o_is_shrx) & (~s4t_shlx) & s4t_nlz);

  // Select quotient for subsequent align and rounding
  // The rounded (_res_) quotient is used:
  //   - for normalized result
  //   - exact result
  //   - non-exact but lesser than infinity precision result
  wire [25:0] s4t_qtnt26;
  assign s4t_qtnt26 = ((~s4t_denorm) | s4t_qtnt_exact | ((~s4t_qtnt_exact) & (~s4t_sign_rmnd))) ? s3o_res_qtnt26 :
    s3o_raw_qtnt26;

  // Forward result flags to the rounding stage.
  always @(posedge clk) begin : p_muldiv_inv_o
    if (adv_i) begin
      // input related
      muldiv_inv_o       <= s3o_div_ready ? s3o_inv : s2o_inv;
      muldiv_inf_o       <= s3o_div_ready ? s3o_inf_i : s2o_inf_i;
      muldiv_snan_o      <= s3o_div_ready ? s3o_snan_i : s2o_snan_i;
      muldiv_qnan_o      <= s3o_div_ready ? s3o_qnan_i : s2o_qnan_i;
      muldiv_anan_sign_o <= s3o_div_ready ? s3o_anan_i_sign : s2o_anan_i_sign;

      // computation related
      muldiv_sign_o <= s3o_div_ready ? s3o_signc : s2o_signc;
      muldiv_shr_o <= s3o_div_ready ? s3o_shrx : s2o_shrx;
      muldiv_exp10shr_o <= s3o_div_ready ? s3o_exp10rx : s2o_exp10rx;
      muldiv_shl_o <= s3o_div_ready & s4t_shlx;  // makes sense for DIV only
      muldiv_exp10shl_o <= {10{s3o_div_ready}} & s4t_exp10lx;  // makes sense for DIV only
      muldiv_exp10sh0_o <= s3o_div_ready ? s3o_exp10c : s2o_exp10c;
      muldiv_fract28_o <= s3o_div_ready ? {1'b0, s4t_qtnt26, ~s4t_qtnt_exact} :  // quotient
      {s3t_fract48[47:21], |s3t_fract48[20:0]};  // product
      // DIV additional outputs
      div_op_o <= s3o_div_ready;
      div_sign_rmnd_o <= s3o_div_ready & s4t_sign_rmnd;
      div_dbz_o <= s3o_div_ready & s3o_dbz;
    end
  end

  // ready is special case
  always @(posedge clk or posedge rst) begin : p_muldiv_rdy_o
    if (rst) begin
      muldiv_rdy_o <= 0;
    end else if (flush_i) begin
      muldiv_rdy_o <= 0;
    end else if (adv_i) begin
      muldiv_rdy_o <= s2o_mul_ready | s3o_div_ready;
    end
  end
endmodule
