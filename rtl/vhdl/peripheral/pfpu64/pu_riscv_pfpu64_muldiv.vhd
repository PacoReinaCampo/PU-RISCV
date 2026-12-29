-- Copyright (c) 2015-2016 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Share the partial-product pipeline between multiplication and division.
entity pu_riscv_pfpu64_muldiv is
  port (
    -- Supply normalized operands, exceptional input classes and pipeline controls.
    clk : in std_logic;
    rst : in std_logic;
    flush_i : in std_logic;
    adv_i : in std_logic;
    start_i : in std_logic;
    is_div_i : in std_logic;
    signa_i : in std_logic;
    exp10a_i : in std_logic_vector(9 downto 0);
    fract24a_i : in std_logic_vector(23 downto 0);
    infa_i : in std_logic;
    zeroa_i : in std_logic;
    signb_i : in std_logic;
    exp10b_i : in std_logic_vector(9 downto 0);
    fract24b_i : in std_logic_vector(23 downto 0);
    infb_i : in std_logic;
    zerob_i : in std_logic;
    snan_i : in std_logic;
    qnan_i : in std_logic;
    anan_sign_i : in std_logic;
    muldiv_rdy_o : out std_logic;
    muldiv_sign_o : out std_logic;
    muldiv_shr_o : out std_logic_vector(4 downto 0);
    muldiv_exp10shr_o : out std_logic_vector(9 downto 0);
    muldiv_shl_o : out std_logic;
    muldiv_exp10shl_o : out std_logic_vector(9 downto 0);
    muldiv_exp10sh0_o : out std_logic_vector(9 downto 0);
    muldiv_fract28_o : out std_logic_vector(27 downto 0);
    muldiv_inv_o : out std_logic;
    muldiv_inf_o : out std_logic;
    muldiv_snan_o : out std_logic;
    muldiv_qnan_o : out std_logic;
    muldiv_anan_sign_o : out std_logic;
    div_op_o : out std_logic;
    div_sign_rmnd_o : out std_logic;
    div_dbz_o : out std_logic
  );
end entity pu_riscv_pfpu64_muldiv;

-- Reuse partial products for multiplication and iterative quotient refinement.
architecture rtl of pu_riscv_pfpu64_muldiv is
  -- Retain both operands and their exception metadata across arithmetic iterations.
  signal s0t_inv : std_logic;
  signal s0t_dbz : std_logic;
  signal s0t_inf_i : std_logic;
  signal s0t_opc_0 : std_logic;
  signal s0t_nlza : std_logic_vector(4 downto 0);
  signal s0t_nlzb : std_logic_vector(4 downto 0);
  signal s0o_inv : std_logic;
  signal s0o_inf_i : std_logic;
  signal s0o_snan_i : std_logic;
  signal s0o_qnan_i : std_logic;
  signal s0o_anan_i_sign : std_logic;
  signal s0o_is_div : std_logic;
  signal s0o_opc_0 : std_logic;
  signal s0o_signc : std_logic;
  signal s0o_exp10a : std_logic_vector(9 downto 0);
  signal s0o_fract24a : std_logic_vector(23 downto 0);
  signal s0o_shla : std_logic_vector(4 downto 0);
  signal s0o_exp10b : std_logic_vector(9 downto 0);
  signal s0o_fract24b : std_logic_vector(23 downto 0);
  signal s0o_shlb : std_logic_vector(4 downto 0);
  signal s0o_dbz : std_logic;
  signal s0o_ready : std_logic;
  signal s1t_fract24a_shl : std_logic_vector(23 downto 0);
  signal s1t_fract24b_shl : std_logic_vector(23 downto 0);
  signal s1t_fract24a : std_logic_vector(23 downto 0);
  signal s1t_fract24b : std_logic_vector(23 downto 0);
  signal s1t_exp10mux : std_logic_vector(9 downto 0);
  signal s1t_exp10c : std_logic_vector(9 downto 0);
  signal itr_state : std_logic_vector(10 downto 0);
  signal itr_rnd_q : std_logic;
  signal itr_proc : std_logic;
  signal s1t_is_mul : std_logic;
  signal s1o_inv : std_logic;
  signal s1o_inf_i : std_logic;
  signal s1o_snan_i : std_logic;
  signal s1o_qnan_i : std_logic;
  signal s1o_anan_i_sign : std_logic;
  signal s1o_opc_0 : std_logic;
  signal s1o_signc : std_logic;
  signal s1o_exp10c : std_logic_vector(9 downto 0);
  signal s1o_fract24a : std_logic_vector(23 downto 0);
  signal s1o_fract24b : std_logic_vector(23 downto 0);
  signal s1o_dbz : std_logic;
  signal s1o_mul_ready : std_logic;
  signal s1o_div_ready : std_logic;
  signal s1o_exp10c_0 : std_logic;
  signal s2t_shr_of_neg_exp : std_logic_vector(9 downto 0);
  signal s2t_shr_t : std_logic_vector(9 downto 0);
  signal s2t_exp10rx : std_logic_vector(9 downto 0);
  signal s2t_shr_t_fields : std_logic_vector(19 downto 0);
  signal s2t_shrx : std_logic_vector(4 downto 0);
  signal itr_recip9b : std_logic_vector(8 downto 0);
  signal b_eq_1 : std_logic;
  signal itr_recip11b : std_logic_vector(10 downto 0);
  signal itr_rnd_d : std_logic;
  signal itr_rnd_dvsr : std_logic;
  signal itr_res_qtnt26 : std_logic_vector(25 downto 0);
  signal itr_qtnt33 : std_logic_vector(64 downto 0);
  signal itr_rmnd33 : std_logic_vector(64 downto 0);
  signal itr_uin_a : std_logic;
  signal itr_mul64a : std_logic_vector(63 downto 0);
  signal s1o_mul16_al : std_logic_vector(15 downto 0);
  signal s1o_mul16_ah : std_logic_vector(15 downto 0);
  signal itr_uin_b : std_logic;
  signal itr_mul64b : std_logic_vector(63 downto 0);
  signal s1o_mul16_bl : std_logic_vector(15 downto 0);
  signal s1o_mul16_bh : std_logic_vector(15 downto 0);
  signal s2o_inv : std_logic;
  signal s2o_inf_i : std_logic;
  signal s2o_snan_i : std_logic;
  signal s2o_qnan_i : std_logic;
  signal s2o_anan_i_sign : std_logic;
  signal s2o_dbz : std_logic;
  signal s2o_fract24a : std_logic_vector(23 downto 0);
  signal s2o_opc_0 : std_logic;
  signal s2o_signc : std_logic;
  signal s2o_exp10c : std_logic_vector(9 downto 0);
  signal s2o_shrx : std_logic_vector(4 downto 0);
  signal s2o_is_shrx : std_logic;
  signal s2o_exp10rx : std_logic_vector(9 downto 0);
  signal s2o_fract64_albl : std_logic_vector(63 downto 0);
  signal s2o_fract64_albh : std_logic_vector(63 downto 0);
  signal s2o_fract64_ahbl : std_logic_vector(63 downto 0);
  signal s2o_fract64_ahbh : std_logic_vector(63 downto 0);
  signal s2o_mul_ready : std_logic;
  signal s2o_div_ready : std_logic;
  signal s3t_fract48 : std_logic_vector(47 downto 0);
  signal s3o_mul33o : std_logic_vector(64 downto 0);
  signal s3o_mul33s : std_logic;
  signal s3o_inv : std_logic;
  signal s3o_inf_i : std_logic;
  signal s3o_snan_i : std_logic;
  signal s3o_qnan_i : std_logic;
  signal s3o_anan_i_sign : std_logic;
  signal s3o_dbz : std_logic;
  signal s3o_fract24a : std_logic_vector(23 downto 0);
  signal s3o_opc_0 : std_logic;
  signal s3o_signc : std_logic;
  signal s3o_exp10c : std_logic_vector(9 downto 0);
  signal s3o_shrx : std_logic_vector(4 downto 0);
  signal s3o_is_shrx : std_logic;
  signal s3o_exp10rx : std_logic_vector(9 downto 0);
  signal s3o_div_ready : std_logic;
  signal itr_rnd_q1xx : std_logic;
  signal itr_rnd_q01x : std_logic;
  signal itr_rnd_m33 : std_logic_vector(64 downto 0);
  signal itr_a_or_t33 : std_logic_vector(64 downto 0);
  signal s4t_rmnd33_n0 : std_logic;
  signal s4t_qtnt_exact : std_logic;
  signal s4t_sign_rmnd : std_logic;
  signal s3o_raw_qtnt26 : std_logic_vector(25 downto 0);
  signal s3o_res_qtnt26 : std_logic_vector(25 downto 0);
  signal s4t_nlz : std_logic;
  signal s4t_exp10_m1 : std_logic_vector(9 downto 0);
  signal s4t_shlx : std_logic;
  signal s4t_exp10lx : std_logic_vector(9 downto 0);
  signal s4t_shlx_fields : std_logic_vector(10 downto 0);
  signal s4t_denorm : std_logic;
  signal s4t_qtnt26 : std_logic_vector(25 downto 0);

  -- Convert a Boolean relation to a control bit in the datapath.
  function to_logic(
    -- Boolean comparison to convert into a logic value.
    condition : boolean
  ) return std_logic is
  begin
    if condition then
      return '1';
    end if;
    return '0';
  end function to_logic;

begin
  s2t_shr_t <= s2t_shr_t_fields(19 downto 10);
  s2t_exp10rx <= s2t_shr_t_fields(9 downto 0);
  s4t_shlx <= s4t_shlx_fields(10);
  s4t_exp10lx <= s4t_shlx_fields(9 downto 0);
  s0t_inv <=
    ((zeroa_i and zerob_i) or (infa_i and infb_i)) when is_div_i = '1' else
    ((zeroa_i and infb_i) or (zerob_i and infa_i));
  s0t_dbz <= (((is_div_i and (not zeroa_i)) and (not infa_i)) and zerob_i);
  s0t_inf_i <= (infa_i or (infb_i and (not is_div_i)));
  s0t_opc_0 <= ((zeroa_i or zerob_i) or (is_div_i and (infa_i or infb_i)));

  -- Count leading zeros in the dividend or multiplicand significand.
  p_s0t_nlza : process (all)
  begin
    if std_match(fract24a_i, "1-----------------------") then
      s0t_nlza <= "00000";
    elsif std_match(fract24a_i, "01----------------------") then
      s0t_nlza <= "00001";
    elsif std_match(fract24a_i, "001---------------------") then
      s0t_nlza <= "00010";
    elsif std_match(fract24a_i, "0001--------------------") then
      s0t_nlza <= "00011";
    elsif std_match(fract24a_i, "00001-------------------") then
      s0t_nlza <= "00100";
    elsif std_match(fract24a_i, "000001------------------") then
      s0t_nlza <= "00101";
    elsif std_match(fract24a_i, "0000001-----------------") then
      s0t_nlza <= "00110";
    elsif std_match(fract24a_i, "00000001----------------") then
      s0t_nlza <= "00111";
    elsif std_match(fract24a_i, "000000001---------------") then
      s0t_nlza <= "01000";
    elsif std_match(fract24a_i, "0000000001--------------") then
      s0t_nlza <= "01001";
    elsif std_match(fract24a_i, "00000000001-------------") then
      s0t_nlza <= "01010";
    elsif std_match(fract24a_i, "000000000001------------") then
      s0t_nlza <= "01011";
    elsif std_match(fract24a_i, "0000000000001-----------") then
      s0t_nlza <= "01100";
    elsif std_match(fract24a_i, "00000000000001----------") then
      s0t_nlza <= "01101";
    elsif std_match(fract24a_i, "000000000000001---------") then
      s0t_nlza <= "01110";
    elsif std_match(fract24a_i, "0000000000000001--------") then
      s0t_nlza <= "01111";
    elsif std_match(fract24a_i, "00000000000000001-------") then
      s0t_nlza <= "10000";
    elsif std_match(fract24a_i, "000000000000000001------") then
      s0t_nlza <= "10001";
    elsif std_match(fract24a_i, "0000000000000000001-----") then
      s0t_nlza <= "10010";
    elsif std_match(fract24a_i, "00000000000000000001----") then
      s0t_nlza <= "10011";
    elsif std_match(fract24a_i, "000000000000000000001---") then
      s0t_nlza <= "10100";
    elsif std_match(fract24a_i, "0000000000000000000001--") then
      s0t_nlza <= "10101";
    elsif std_match(fract24a_i, "00000000000000000000001-") then
      s0t_nlza <= "10110";
    elsif std_match(fract24a_i, "000000000000000000000001") then
      s0t_nlza <= "10111";
    elsif std_match(fract24a_i, "000000000000000000000000") then
      s0t_nlza <= "00000";
    end if;
  end process p_s0t_nlza;

  -- Count leading zeros in the divisor or multiplier significand.
  p_s0t_nlzb : process (all)
  begin
    if std_match(fract24b_i, "1-----------------------") then
      s0t_nlzb <= "00000";
    elsif std_match(fract24b_i, "01----------------------") then
      s0t_nlzb <= "00001";
    elsif std_match(fract24b_i, "001---------------------") then
      s0t_nlzb <= "00010";
    elsif std_match(fract24b_i, "0001--------------------") then
      s0t_nlzb <= "00011";
    elsif std_match(fract24b_i, "00001-------------------") then
      s0t_nlzb <= "00100";
    elsif std_match(fract24b_i, "000001------------------") then
      s0t_nlzb <= "00101";
    elsif std_match(fract24b_i, "0000001-----------------") then
      s0t_nlzb <= "00110";
    elsif std_match(fract24b_i, "00000001----------------") then
      s0t_nlzb <= "00111";
    elsif std_match(fract24b_i, "000000001---------------") then
      s0t_nlzb <= "01000";
    elsif std_match(fract24b_i, "0000000001--------------") then
      s0t_nlzb <= "01001";
    elsif std_match(fract24b_i, "00000000001-------------") then
      s0t_nlzb <= "01010";
    elsif std_match(fract24b_i, "000000000001------------") then
      s0t_nlzb <= "01011";
    elsif std_match(fract24b_i, "0000000000001-----------") then
      s0t_nlzb <= "01100";
    elsif std_match(fract24b_i, "00000000000001----------") then
      s0t_nlzb <= "01101";
    elsif std_match(fract24b_i, "000000000000001---------") then
      s0t_nlzb <= "01110";
    elsif std_match(fract24b_i, "0000000000000001--------") then
      s0t_nlzb <= "01111";
    elsif std_match(fract24b_i, "00000000000000001-------") then
      s0t_nlzb <= "10000";
    elsif std_match(fract24b_i, "000000000000000001------") then
      s0t_nlzb <= "10001";
    elsif std_match(fract24b_i, "0000000000000000001-----") then
      s0t_nlzb <= "10010";
    elsif std_match(fract24b_i, "00000000000000000001----") then
      s0t_nlzb <= "10011";
    elsif std_match(fract24b_i, "000000000000000000001---") then
      s0t_nlzb <= "10100";
    elsif std_match(fract24b_i, "0000000000000000000001--") then
      s0t_nlzb <= "10101";
    elsif std_match(fract24b_i, "00000000000000000000001-") then
      s0t_nlzb <= "10110";
    elsif std_match(fract24b_i, "000000000000000000000001") then
      s0t_nlzb <= "10111";
    elsif std_match(fract24b_i, "000000000000000000000000") then
      s0t_nlzb <= "00000";
    end if;
  end process p_s0t_nlzb;

  -- Capture classifications and leading-zero counts for normalization.
  p_stage_zero_flags : process (clk)
  begin
    if rising_edge(clk) then
      if adv_i = '1' then
        s0o_inv <= s0t_inv;
        s0o_inf_i <= s0t_inf_i;
        s0o_snan_i <= snan_i;
        s0o_qnan_i <= qnan_i;
        s0o_anan_i_sign <= anan_sign_i;
        s0o_is_div <= is_div_i;
        s0o_opc_0 <= s0t_opc_0;
        s0o_signc <= (signa_i xor signb_i);
        s0o_exp10a <= exp10a_i;
        s0o_fract24a <= fract24a_i;
        s0o_shla <= s0t_nlza;
        s0o_exp10b <= exp10b_i;
        s0o_fract24b <= fract24b_i;
        s0o_shlb <= s0t_nlzb;
        s0o_dbz <= s0t_dbz;
      end if;
    end if;
  end process p_stage_zero_flags;

  -- Record acceptance of the normalized operands.
  p_s0o_ready : process (clk, rst)
  begin
    if rst = '1' then
      s0o_ready <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        s0o_ready <= '0';
      elsif adv_i = '1' then
        s0o_ready <= start_i;
      end if;
    end if;
  end process p_s0o_ready;

  s1t_fract24a_shl <= std_logic_vector(shift_left(unsigned(s0o_fract24a), to_integer(unsigned(s0o_shla))));
  s1t_fract24b_shl <= std_logic_vector(shift_left(unsigned(s0o_fract24b), to_integer(unsigned(s0o_shlb))));
  s1t_fract24a <= (s1t_fract24a_shl and std_logic_vector'(0 to 23 => (not s0o_opc_0)));
  s1t_fract24b <= (s1t_fract24b_shl and std_logic_vector'(0 to 23 => (not s0o_opc_0)));
  s1t_exp10mux <=
    std_logic_vector((((unsigned(s0o_exp10a) - unsigned(std_logic_vector'(("00000" & s0o_shla)))) - unsigned(s0o_exp10b)) + unsigned(std_logic_vector'(("00000" & s0o_shlb)))) + unsigned'("0001111111")) when s0o_is_div = '1' else
    std_logic_vector((((unsigned(s0o_exp10a) - unsigned(std_logic_vector'(("00000" & s0o_shla)))) + unsigned(s0o_exp10b)) - unsigned(std_logic_vector'(("00000" & s0o_shlb)))) - unsigned'("0001111111"));
  s1t_exp10c <= (s1t_exp10mux and std_logic_vector'(0 to 9 => (not s0o_opc_0)));
  itr_rnd_q <= itr_state(10);
  itr_proc <= (or itr_state);

  -- Shift the one-hot division schedule on enabled cycles.
  p_iteration_state : process (clk, rst)
  begin
    if rst = '1' then
      itr_state <= "00000000000";
    elsif rising_edge(clk) then
      if flush_i = '1' then
        itr_state <= "00000000000";
      elsif ((adv_i and s0o_ready) and s0o_is_div) = '1' then
        itr_state <= "00000000001";
      elsif adv_i = '1' then
        itr_state <= (itr_state(9 downto 0) & '0');
      end if;
    end if;
  end process p_iteration_state;

  s1t_is_mul <= (s0o_ready and (not s0o_is_div));

  -- Advance operand classifications together with the first-stage data.
  p_stage_one_flags : process (clk)
  begin
    if rising_edge(clk) then
      if (adv_i and (not itr_proc)) = '1' then
        s1o_inv <= s0o_inv;
        s1o_inf_i <= s0o_inf_i;
        s1o_snan_i <= s0o_snan_i;
        s1o_qnan_i <= s0o_qnan_i;
        s1o_anan_i_sign <= s0o_anan_i_sign;
        s1o_opc_0 <= s0o_opc_0;
        s1o_signc <= s0o_signc;
        s1o_exp10c <= s1t_exp10c;
        s1o_fract24a <= s1t_fract24a;
        s1o_fract24b <= s1t_fract24b;
        s1o_dbz <= s0o_dbz;
      end if;
    end if;
  end process p_stage_one_flags;

  -- Delay the multiplication request alongside the operand halves.
  p_s1o_mul_ready : process (clk, rst)
  begin
    if rst = '1' then
      s1o_mul_ready <= '0';
      s1o_div_ready <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        s1o_mul_ready <= '0';
        s1o_div_ready <= '0';
      elsif adv_i = '1' then
        s1o_mul_ready <= s1t_is_mul;
        s1o_div_ready <= itr_rnd_q;
      end if;
    end if;
  end process p_s1o_mul_ready;

  s1o_exp10c_0 <= (not (or s1o_exp10c));
  s2t_shr_of_neg_exp <= std_logic_vector(resize((unsigned'("10000000001") - unsigned(std_logic_vector'(('0' & s1o_exp10c)))), 10));
  s2t_shr_t_fields <=
    ("0000000000" & "0000000000") when s1o_opc_0 = '1' else
    (s2t_shr_of_neg_exp & "0000000001") when s1o_exp10c(9) = '1' else
    (("000000000" & s1o_exp10c_0) & (s1o_exp10c or ("000000000" & s1o_exp10c_0)));
  s2t_shrx <= (s2t_shr_t(4 downto 0) or std_logic_vector'(0 to 4 => (or s2t_shr_t(9 downto 5))));

  -- Look up the initial reciprocal from the seven high fraction bits.
  p_itr_recip9b : process (all)
  begin
    case s1o_fract24b(22 downto 16) is
      when "0000000" =>
        itr_recip9b <= "111111100";
      when "0000001" =>
        itr_recip9b <= "111110100";
      when "0000010" =>
        itr_recip9b <= "111101100";
      when "0000011" =>
        itr_recip9b <= "111100101";
      when "0000100" =>
        itr_recip9b <= "111011101";
      when "0000101" =>
        itr_recip9b <= "111010110";
      when "0000110" =>
        itr_recip9b <= "111001111";
      when "0000111" =>
        itr_recip9b <= "111000111";
      when "0001000" =>
        itr_recip9b <= "111000000";
      when "0001001" =>
        itr_recip9b <= "110111001";
      when "0001010" =>
        itr_recip9b <= "110110010";
      when "0001011" =>
        itr_recip9b <= "110101100";
      when "0001100" =>
        itr_recip9b <= "110100101";
      when "0001101" =>
        itr_recip9b <= "110011110";
      when "0001110" =>
        itr_recip9b <= "110011000";
      when "0001111" =>
        itr_recip9b <= "110010001";
      when "0010000" =>
        itr_recip9b <= "110001011";
      when "0010001" =>
        itr_recip9b <= "110000101";
      when "0010010" =>
        itr_recip9b <= "101111111";
      when "0010011" =>
        itr_recip9b <= "101111001";
      when "0010100" =>
        itr_recip9b <= "101110011";
      when "0010101" =>
        itr_recip9b <= "101101101";
      when "0010110" =>
        itr_recip9b <= "101100111";
      when "0010111" =>
        itr_recip9b <= "101100001";
      when "0011000" =>
        itr_recip9b <= "101011011";
      when "0011001" =>
        itr_recip9b <= "101010110";
      when "0011010" =>
        itr_recip9b <= "101010000";
      when "0011011" =>
        itr_recip9b <= "101001011";
      when "0011100" =>
        itr_recip9b <= "101000110";
      when "0011101" =>
        itr_recip9b <= "101000000";
      when "0011110" =>
        itr_recip9b <= "100111011";
      when "0011111" =>
        itr_recip9b <= "100110110";
      when "0100000" =>
        itr_recip9b <= "100110001";
      when "0100001" =>
        itr_recip9b <= "100101100";
      when "0100010" =>
        itr_recip9b <= "100100111";
      when "0100011" =>
        itr_recip9b <= "100100010";
      when "0100100" =>
        itr_recip9b <= "100011101";
      when "0100101" =>
        itr_recip9b <= "100011000";
      when "0100110" =>
        itr_recip9b <= "100010011";
      when "0100111" =>
        itr_recip9b <= "100001111";
      when "0101000" =>
        itr_recip9b <= "100001010";
      when "0101001" =>
        itr_recip9b <= "100000101";
      when "0101010" =>
        itr_recip9b <= "100000001";
      when "0101011" =>
        itr_recip9b <= "011111100";
      when "0101100" =>
        itr_recip9b <= "011111000";
      when "0101101" =>
        itr_recip9b <= "011110011";
      when "0101110" =>
        itr_recip9b <= "011101111";
      when "0101111" =>
        itr_recip9b <= "011101011";
      when "0110000" =>
        itr_recip9b <= "011100111";
      when "0110001" =>
        itr_recip9b <= "011100010";
      when "0110010" =>
        itr_recip9b <= "011011110";
      when "0110011" =>
        itr_recip9b <= "011011010";
      when "0110100" =>
        itr_recip9b <= "011010110";
      when "0110101" =>
        itr_recip9b <= "011010010";
      when "0110110" =>
        itr_recip9b <= "011001110";
      when "0110111" =>
        itr_recip9b <= "011001010";
      when "0111000" =>
        itr_recip9b <= "011000110";
      when "0111001" =>
        itr_recip9b <= "011000011";
      when "0111010" =>
        itr_recip9b <= "010111111";
      when "0111011" =>
        itr_recip9b <= "010111011";
      when "0111100" =>
        itr_recip9b <= "010110111";
      when "0111101" =>
        itr_recip9b <= "010110100";
      when "0111110" =>
        itr_recip9b <= "010110000";
      when "0111111" =>
        itr_recip9b <= "010101100";
      when "1000000" =>
        itr_recip9b <= "010101001";
      when "1000001" =>
        itr_recip9b <= "010100101";
      when "1000010" =>
        itr_recip9b <= "010100010";
      when "1000011" =>
        itr_recip9b <= "010011110";
      when "1000100" =>
        itr_recip9b <= "010011011";
      when "1000101" =>
        itr_recip9b <= "010011000";
      when "1000110" =>
        itr_recip9b <= "010010100";
      when "1000111" =>
        itr_recip9b <= "010010001";
      when "1001000" =>
        itr_recip9b <= "010001110";
      when "1001001" =>
        itr_recip9b <= "010001010";
      when "1001010" =>
        itr_recip9b <= "010000111";
      when "1001011" =>
        itr_recip9b <= "010000100";
      when "1001100" =>
        itr_recip9b <= "010000001";
      when "1001101" =>
        itr_recip9b <= "001111110";
      when "1001110" =>
        itr_recip9b <= "001111011";
      when "1001111" =>
        itr_recip9b <= "001111000";
      when "1010000" =>
        itr_recip9b <= "001110101";
      when "1010001" =>
        itr_recip9b <= "001110010";
      when "1010010" =>
        itr_recip9b <= "001101111";
      when "1010011" =>
        itr_recip9b <= "001101100";
      when "1010100" =>
        itr_recip9b <= "001101001";
      when "1010101" =>
        itr_recip9b <= "001100110";
      when "1010110" =>
        itr_recip9b <= "001100011";
      when "1010111" =>
        itr_recip9b <= "001100000";
      when "1011000" =>
        itr_recip9b <= "001011101";
      when "1011001" =>
        itr_recip9b <= "001011011";
      when "1011010" =>
        itr_recip9b <= "001011000";
      when "1011011" =>
        itr_recip9b <= "001010101";
      when "1011100" =>
        itr_recip9b <= "001010010";
      when "1011101" =>
        itr_recip9b <= "001010000";
      when "1011110" =>
        itr_recip9b <= "001001101";
      when "1011111" =>
        itr_recip9b <= "001001010";
      when "1100000" =>
        itr_recip9b <= "001001000";
      when "1100001" =>
        itr_recip9b <= "001000101";
      when "1100010" =>
        itr_recip9b <= "001000011";
      when "1100011" =>
        itr_recip9b <= "001000000";
      when "1100100" =>
        itr_recip9b <= "000111110";
      when "1100101" =>
        itr_recip9b <= "000111011";
      when "1100110" =>
        itr_recip9b <= "000111001";
      when "1100111" =>
        itr_recip9b <= "000110110";
      when "1101000" =>
        itr_recip9b <= "000110100";
      when "1101001" =>
        itr_recip9b <= "000110001";
      when "1101010" =>
        itr_recip9b <= "000101111";
      when "1101011" =>
        itr_recip9b <= "000101101";
      when "1101100" =>
        itr_recip9b <= "000101010";
      when "1101101" =>
        itr_recip9b <= "000101000";
      when "1101110" =>
        itr_recip9b <= "000100110";
      when "1101111" =>
        itr_recip9b <= "000100011";
      when "1110000" =>
        itr_recip9b <= "000100001";
      when "1110001" =>
        itr_recip9b <= "000011111";
      when "1110010" =>
        itr_recip9b <= "000011101";
      when "1110011" =>
        itr_recip9b <= "000011010";
      when "1110100" =>
        itr_recip9b <= "000011000";
      when "1110101" =>
        itr_recip9b <= "000010110";
      when "1110110" =>
        itr_recip9b <= "000010100";
      when "1110111" =>
        itr_recip9b <= "000010010";
      when "1111000" =>
        itr_recip9b <= "000001111";
      when "1111001" =>
        itr_recip9b <= "000001101";
      when "1111010" =>
        itr_recip9b <= "000001011";
      when "1111011" =>
        itr_recip9b <= "000001001";
      when "1111100" =>
        itr_recip9b <= "000000111";
      when "1111101" =>
        itr_recip9b <= "000000101";
      when "1111110" =>
        itr_recip9b <= "000000011";
      when others =>
        itr_recip9b <= "000000001";
    end case;
  end process p_itr_recip9b;

  b_eq_1 <= (s1o_fract24b(23) and (not (or s1o_fract24b(22 downto 0))));
  itr_recip11b <=
    "10000000000" when b_eq_1 = '1' else
    ("01" & itr_recip9b);
  itr_rnd_d <= (itr_state(3) or itr_state(6));
  itr_uin_a <= ((((s1t_is_mul or itr_state(0)) or itr_state(3)) or itr_state(6)) or itr_rnd_q);
  itr_mul64a <=
    std_logic_vector(resize(unsigned(std_logic_vector'((s1t_fract24a & "00000000"))), 64)) when s1t_is_mul = '1' else
    std_logic_vector(resize(unsigned(std_logic_vector'((itr_recip11b & "000000000000000000000"))), 64)) when itr_state(0) = '1' else
    std_logic_vector(resize(unsigned(std_logic_vector'((itr_res_qtnt26 & "000000"))), 64)) when itr_rnd_q = '1' else
    itr_rmnd33(63 downto 0);

  -- Latch operand A halves on iterations that update the multiplicand.
  p_s1o_mul16_al : process (clk)
  begin
    if rising_edge(clk) then
      if (adv_i and itr_uin_a) = '1' then
        s1o_mul16_al <= itr_mul64a(15 downto 0);
        s1o_mul16_ah <= std_logic_vector(resize(unsigned(itr_mul64a(63 downto 16)), 16));
      end if;
    end if;
  end process p_s1o_mul16_al;

  itr_uin_b <= (((((((s1t_is_mul or itr_state(0)) or itr_state(1)) or itr_state(3)) or itr_state(4)) or itr_state(6)) or itr_state(7)) or itr_rnd_q);
  itr_mul64b <=
    std_logic_vector(resize(unsigned(std_logic_vector'((s1t_fract24b & "00000000"))), 64)) when s1t_is_mul = '1' else
    std_logic_vector(resize(unsigned(std_logic_vector'((s1o_fract24b & "00000000"))), 64)) when (itr_state(0) or itr_rnd_q) = '1' else
    std_logic_vector(resize(unsigned(std_logic_vector'((s1o_fract24a & "00000000"))), 64)) when itr_state(1) = '1' else
    itr_qtnt33(63 downto 0);

  -- Latch operand B halves on iterations that update the multiplier.
  p_s1o_mul16_bl : process (clk)
  begin
    if rising_edge(clk) then
      if (adv_i and itr_uin_b) = '1' then
        s1o_mul16_bl <= itr_mul64b(15 downto 0);
        s1o_mul16_bh <= std_logic_vector(resize(unsigned(itr_mul64b(63 downto 16)), 16));
      end if;
    end if;
  end process p_s1o_mul16_bl;

  -- Keep exception metadata synchronized with the second-stage data.
  p_stage_two_flags : process (clk)
  begin
    if rising_edge(clk) then
      if adv_i = '1' then
        s2o_inv <= s1o_inv;
        s2o_inf_i <= s1o_inf_i;
        s2o_snan_i <= s1o_snan_i;
        s2o_qnan_i <= s1o_qnan_i;
        s2o_anan_i_sign <= s1o_anan_i_sign;
        s2o_dbz <= s1o_dbz;
        s2o_fract24a <= s1o_fract24a;
        s2o_opc_0 <= s1o_opc_0;
        s2o_signc <= s1o_signc;
        s2o_exp10c <= s1o_exp10c;
        s2o_shrx <= s2t_shrx;
        s2o_is_shrx <= (or s2t_shrx);
        s2o_exp10rx <= s2t_exp10rx;
        s2o_fract64_albl <= std_logic_vector(resize((unsigned(s1o_mul16_al) * unsigned(s1o_mul16_bl)), 64));
        s2o_fract64_albh <= std_logic_vector(resize((unsigned(s1o_mul16_al) * unsigned(s1o_mul16_bh)), 64));
        s2o_fract64_ahbl <= std_logic_vector(resize((unsigned(s1o_mul16_ah) * unsigned(s1o_mul16_bl)), 64));
        s2o_fract64_ahbh <= std_logic_vector(resize((unsigned(s1o_mul16_ah) * unsigned(s1o_mul16_bh)), 64));
      end if;
    end if;
  end process p_stage_two_flags;

  -- Align multiplication validity with the partial products.
  p_s2o_mul_ready : process (clk, rst)
  begin
    if rst = '1' then
      s2o_mul_ready <= '0';
      s2o_div_ready <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        s2o_mul_ready <= '0';
        s2o_div_ready <= '0';
      elsif adv_i = '1' then
        s2o_mul_ready <= s1o_mul_ready;
        s2o_div_ready <= s1o_div_ready;
      end if;
    end if;
  end process p_s2o_mul_ready;

  s3t_fract48 <= std_logic_vector(resize(((((resize(unsigned(std_logic_vector'((s2o_fract64_ahbh & x"0000"))), 112)) + (resize(unsigned(std_logic_vector'((x"0000" & s2o_fract64_ahbl))), 112))) + (resize(unsigned(std_logic_vector'((x"0000" & s2o_fract64_albh))), 112))) + unsigned(std_logic_vector'((x"0000000000000000" & s2o_fract64_albl(63 downto 16))))), 48));

  -- Retain the product bits needed for quotient refinement and rounding.
  p_s3o_mul33o : process (clk)
  begin
    if rising_edge(clk) then
      if adv_i = '1' then
        s3o_mul33o <= std_logic_vector(resize(unsigned(s3t_fract48(47 downto 15)), 65));
        s3o_mul33s <= ((or s3t_fract48(14 downto 0)) or (or s2o_fract64_albl(15 downto 0)));
      end if;
    end if;
  end process p_s3o_mul33o;

  -- Advance operation and exception metadata through the division pipeline.
  p_stage_three_flags : process (clk)
  begin
    if rising_edge(clk) then
      if adv_i = '1' then
        s3o_inv <= s2o_inv;
        s3o_inf_i <= s2o_inf_i;
        s3o_snan_i <= s2o_snan_i;
        s3o_qnan_i <= s2o_qnan_i;
        s3o_anan_i_sign <= s2o_anan_i_sign;
        s3o_dbz <= s2o_dbz;
        s3o_fract24a <= s2o_fract24a;
        s3o_opc_0 <= s2o_opc_0;
        s3o_signc <= s2o_signc;
        s3o_exp10c <= s2o_exp10c;
        s3o_shrx <= s2o_shrx;
        s3o_is_shrx <= s2o_is_shrx;
        s3o_exp10rx <= s2o_exp10rx;
      end if;
    end if;
  end process p_stage_three_flags;

  -- Indicate that the remainder can be examined for final rounding.
  p_s3o_div_ready : process (clk, rst)
  begin
    if rst = '1' then
      s3o_div_ready <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        s3o_div_ready <= '0';
      elsif adv_i = '1' then
        s3o_div_ready <= s2o_div_ready;
      end if;
    end if;
  end process p_s3o_div_ready;

  itr_rnd_q1xx <= s3o_mul33o(63);
  itr_rnd_q01x <= (not s3o_mul33o(63));
  itr_rnd_m33 <= std_logic_vector(resize(unsigned(std_logic_vector'(("00000000000000000000000000" & (itr_rnd_q and itr_rnd_q1xx) & (itr_rnd_q and itr_rnd_q01x) & "0000" & (itr_rnd_d and s3o_mul33s)))), 65));
  itr_qtnt33 <= std_logic_vector(unsigned(s3o_mul33o) + unsigned(itr_rnd_m33));
  itr_a_or_t33 <=
    std_logic_vector(resize(unsigned(std_logic_vector'(('0' & s3o_fract24a & "00000000"))), 65)) when s3o_div_ready = '1' else
    (x"0000000080000000" & '0');
  itr_rmnd33 <= std_logic_vector(unsigned(itr_a_or_t33) - unsigned(itr_qtnt33));
  s4t_rmnd33_n0 <= (or itr_rmnd33);
  s4t_qtnt_exact <= (not (s4t_rmnd33_n0 or s3o_mul33s));
  s4t_sign_rmnd <= (itr_rmnd33(64) or ((not s4t_rmnd33_n0) and s3o_mul33s));
  itr_res_qtnt26 <= std_logic_vector(resize(unsigned(std_logic_vector'((itr_qtnt33(63 downto 7) & (itr_qtnt33(6) and itr_rnd_q01x)))), 26));

  -- Preserve raw and rounded quotients for subnormal correction.
  p_s3o_raw_qtnt26 : process (clk)
  begin
    if rising_edge(clk) then
      if itr_rnd_q = '1' then
        s3o_raw_qtnt26 <= std_logic_vector(resize(unsigned(s3o_mul33o(63 downto 6)), 26));
        s3o_res_qtnt26 <= itr_res_qtnt26;
      end if;
    end if;
  end process p_s3o_raw_qtnt26;

  s4t_nlz <= (not s3o_res_qtnt26(25));
  s4t_exp10_m1 <= std_logic_vector(unsigned(s3o_exp10c) - unsigned'("0000000001"));
  s4t_shlx_fields <=
    ('0' & s3o_exp10c) when (not s4t_nlz) = '1' else
    ('1' & s4t_exp10_m1) when to_logic(unsigned(s3o_exp10c) > unsigned'("0000000001")) = '1' else
    ('0' & ("000000000" & (not s3o_opc_0)));
  s4t_denorm <= (s3o_is_shrx or (((not s3o_is_shrx) and (not s4t_shlx)) and s4t_nlz));
  s4t_qtnt26 <=
    s3o_res_qtnt26 when (((not s4t_denorm) or s4t_qtnt_exact) or ((not s4t_qtnt_exact) and (not s4t_sign_rmnd))) = '1' else
    s3o_raw_qtnt26;

  -- Select the final quotient or product along with its exception flags.
  p_muldiv_inv_o : process (clk)
  begin
    if rising_edge(clk) then
      if adv_i = '1' then
        if s3o_div_ready = '1' then
          muldiv_inv_o <= s3o_inv;
        else
          muldiv_inv_o <= s2o_inv;
        end if;
        if s3o_div_ready = '1' then
          muldiv_inf_o <= s3o_inf_i;
        else
          muldiv_inf_o <= s2o_inf_i;
        end if;
        if s3o_div_ready = '1' then
          muldiv_snan_o <= s3o_snan_i;
        else
          muldiv_snan_o <= s2o_snan_i;
        end if;
        if s3o_div_ready = '1' then
          muldiv_qnan_o <= s3o_qnan_i;
        else
          muldiv_qnan_o <= s2o_qnan_i;
        end if;
        if s3o_div_ready = '1' then
          muldiv_anan_sign_o <= s3o_anan_i_sign;
        else
          muldiv_anan_sign_o <= s2o_anan_i_sign;
        end if;
        if s3o_div_ready = '1' then
          muldiv_sign_o <= s3o_signc;
        else
          muldiv_sign_o <= s2o_signc;
        end if;
        if s3o_div_ready = '1' then
          muldiv_shr_o <= s3o_shrx;
        else
          muldiv_shr_o <= s2o_shrx;
        end if;
        if s3o_div_ready = '1' then
          muldiv_exp10shr_o <= s3o_exp10rx;
        else
          muldiv_exp10shr_o <= s2o_exp10rx;
        end if;
        muldiv_shl_o <= (s3o_div_ready and s4t_shlx);
        muldiv_exp10shl_o <= (std_logic_vector'(0 to 9 => s3o_div_ready) and s4t_exp10lx);
        if s3o_div_ready = '1' then
          muldiv_exp10sh0_o <= s3o_exp10c;
        else
          muldiv_exp10sh0_o <= s2o_exp10c;
        end if;
        if s3o_div_ready = '1' then
          muldiv_fract28_o <= ('0' & s4t_qtnt26 & (not s4t_qtnt_exact));
        else
          muldiv_fract28_o <= (s3t_fract48(47 downto 21) & (or s3t_fract48(20 downto 0)));
        end if;
        div_op_o <= s3o_div_ready;
        div_sign_rmnd_o <= (s3o_div_ready and s4t_sign_rmnd);
        div_dbz_o <= (s3o_div_ready and s3o_dbz);
      end if;
    end if;
  end process p_muldiv_inv_o;

  -- Merge the multiply and divide completion strobes.
  p_muldiv_rdy_o : process (clk, rst)
  begin
    if rst = '1' then
      muldiv_rdy_o <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        muldiv_rdy_o <= '0';
      elsif adv_i = '1' then
        muldiv_rdy_o <= (s2o_mul_ready or s3o_div_ready);
      end if;
    end if;
  end process p_muldiv_rdy_o;

end architecture rtl;
