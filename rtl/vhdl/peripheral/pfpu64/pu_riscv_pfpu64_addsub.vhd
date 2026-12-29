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

-- Align significands and propagate cancellation and rounding metadata.
entity pu_riscv_pfpu64_addsub is
  port (
    -- Pass classified operands and pipeline controls to the alignment and addition stages.
    clk : in std_logic;
    rst : in std_logic;
    flush_i : in std_logic;
    adv_i : in std_logic;
    start_i : in std_logic;
    is_sub_i : in std_logic;
    signa_i : in std_logic;
    exp10a_i : in std_logic_vector(9 downto 0);
    fract24a_i : in std_logic_vector(23 downto 0);
    infa_i : in std_logic;
    signb_i : in std_logic;
    exp10b_i : in std_logic_vector(9 downto 0);
    fract24b_i : in std_logic_vector(23 downto 0);
    infb_i : in std_logic;
    snan_i : in std_logic;
    qnan_i : in std_logic;
    anan_sign_i : in std_logic;
    addsub_agtb_i : in std_logic;
    addsub_aeqb_i : in std_logic;
    add_rdy_o : out std_logic;
    add_sign_o : out std_logic;
    add_sub_0_o : out std_logic;
    add_shl_o : out std_logic_vector(4 downto 0);
    add_exp10shl_o : out std_logic_vector(9 downto 0);
    add_exp10sh0_o : out std_logic_vector(9 downto 0);
    add_fract28_o : out std_logic_vector(27 downto 0);
    add_inv_o : out std_logic;
    add_inf_o : out std_logic;
    add_snan_o : out std_logic;
    add_qnan_o : out std_logic;
    add_anan_sign_o : out std_logic
  );
end entity pu_riscv_pfpu64_addsub;

-- Align the smaller significand before addition or subtraction.
architecture rtl of pu_riscv_pfpu64_addsub is
  -- Carry significands, exponents and exceptional input classes through the pipeline.
  signal s1t_inv : std_logic;
  signal s1t_inf_i : std_logic;
  signal s1t_calc_signa : std_logic;
  signal s1t_calc_signb : std_logic;
  signal s1t_fract24_nsh : std_logic_vector(23 downto 0);
  signal s1t_fract24_fsh : std_logic_vector(23 downto 0);
  signal s1t_exp_diff : std_logic_vector(9 downto 0);
  signal s1t_shr : std_logic_vector(4 downto 0);
  signal s1o_inv : std_logic;
  signal s1o_inf_i : std_logic;
  signal s1o_snan_i : std_logic;
  signal s1o_qnan_i : std_logic;
  signal s1o_anan_i_sign : std_logic;
  signal s1o_aeqb : std_logic;
  signal s1o_shr : std_logic_vector(4 downto 0);
  signal s1o_sign_nsh : std_logic;
  signal s1o_op_sub : std_logic;
  signal s1o_exp10c : std_logic_vector(9 downto 0);
  signal s1o_fract24_nsh : std_logic_vector(23 downto 0);
  signal s1o_fract24_fsh : std_logic_vector(23 downto 0);
  signal s1o_ready : std_logic;
  signal s2t_fract26_fsh : std_logic_vector(25 downto 0);
  signal s2t_fract26_shr : std_logic_vector(25 downto 0);
  signal s2t_sticky : std_logic;
  signal s2t_fract28_shr : std_logic_vector(27 downto 0);
  signal s2t_fract28_add : std_logic_vector(27 downto 0);
  signal s2o_inv : std_logic;
  signal s2o_inf_i : std_logic;
  signal s2o_snan_i : std_logic;
  signal s2o_qnan_i : std_logic;
  signal s2o_anan_i_sign : std_logic;
  signal s2o_signc : std_logic;
  signal s2o_exp10c : std_logic_vector(9 downto 0);
  signal s2o_fract27 : std_logic_vector(26 downto 0);
  signal s2o_sub_0 : std_logic;
  signal s2o_sticky : std_logic;
  signal s2o_ready : std_logic;
  signal s3t_nlz : std_logic_vector(4 downto 0);
  signal s3t_nlz_m1 : std_logic_vector(4 downto 0);
  signal s3t_exp10c_m1 : std_logic_vector(9 downto 0);
  signal s3t_exp10c_mz : std_logic_vector(9 downto 0);
  signal s3t_shl : std_logic_vector(4 downto 0);
  signal s3t_exp10shl : std_logic_vector(9 downto 0);
  signal s3t_shl_fields : std_logic_vector(14 downto 0);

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
  s3t_shl <= s3t_shl_fields(14 downto 10);
  s3t_exp10shl <= s3t_shl_fields(9 downto 0);
  s1t_inv <= ((infa_i and infb_i) and (signa_i xor (is_sub_i xor signb_i)));
  s1t_inf_i <= (infa_i or infb_i);
  s1t_calc_signa <= signa_i;
  s1t_calc_signb <= (signb_i xor is_sub_i);
  s1t_fract24_nsh <=
    fract24a_i when addsub_agtb_i = '1' else
    fract24b_i;
  s1t_fract24_fsh <=
    fract24b_i when addsub_agtb_i = '1' else
    fract24a_i;
  s1t_exp_diff <=
    std_logic_vector(unsigned(exp10a_i) - unsigned(exp10b_i)) when addsub_agtb_i = '1' else
    std_logic_vector(unsigned(exp10b_i) - unsigned(exp10a_i));
  s1t_shr <= (s1t_exp_diff(4 downto 0) or std_logic_vector'(0 to 4 => (or s1t_exp_diff(9 downto 5))));

  -- Advance operand classifications together with the first-stage data.
  p_stage_one_flags : process (clk)
  begin
    if rising_edge(clk) then
      if adv_i = '1' then
        s1o_inv <= s1t_inv;
        s1o_inf_i <= s1t_inf_i;
        s1o_snan_i <= snan_i;
        s1o_qnan_i <= qnan_i;
        s1o_anan_i_sign <= anan_sign_i;
        s1o_aeqb <= addsub_aeqb_i;
        s1o_shr <= (s1t_shr and std_logic_vector'(0 to 4 => (not s1t_inf_i)));
        if addsub_agtb_i = '1' then
          s1o_sign_nsh <= s1t_calc_signa;
        else
          s1o_sign_nsh <= s1t_calc_signb;
        end if;
        s1o_op_sub <= (s1t_calc_signa xor s1t_calc_signb);
        if addsub_agtb_i = '1' then
          s1o_exp10c <= exp10a_i;
        else
          s1o_exp10c <= exp10b_i;
        end if;
        s1o_fract24_nsh <= (s1t_fract24_nsh and std_logic_vector'(0 to 23 => (not s1t_inf_i)));
        s1o_fract24_fsh <= (s1t_fract24_fsh and std_logic_vector'(0 to 23 => (not s1t_inf_i)));
      end if;
    end if;
  end process p_stage_one_flags;

  -- Track validity through the first pipeline register.
  p_s1o_ready : process (clk, rst)
  begin
    if rst = '1' then
      s1o_ready <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        s1o_ready <= '0';
      elsif adv_i = '1' then
        s1o_ready <= start_i;
      end if;
    end if;
  end process p_s1o_ready;

  s2t_fract26_fsh <= (s1o_fract24_fsh & "00");
  s2t_fract26_shr <= std_logic_vector(shift_right(unsigned(s2t_fract26_fsh), to_integer(unsigned(s1o_shr))));

  -- Collect all low bits discarded during alignment.
  p_s2t_sticky : process (all)
  begin
    case s1o_shr is
      when "00000" | "00001" | "00010" =>
        s2t_sticky <= '0';
      when "00011" =>
        s2t_sticky <= s1o_fract24_fsh(0);
      when "00100" =>
        s2t_sticky <= (or s1o_fract24_fsh(1 downto 0));
      when "00101" =>
        s2t_sticky <= (or s1o_fract24_fsh(2 downto 0));
      when "00110" =>
        s2t_sticky <= (or s1o_fract24_fsh(3 downto 0));
      when "00111" =>
        s2t_sticky <= (or s1o_fract24_fsh(4 downto 0));
      when "01000" =>
        s2t_sticky <= (or s1o_fract24_fsh(5 downto 0));
      when "01001" =>
        s2t_sticky <= (or s1o_fract24_fsh(6 downto 0));
      when "01010" =>
        s2t_sticky <= (or s1o_fract24_fsh(7 downto 0));
      when "01011" =>
        s2t_sticky <= (or s1o_fract24_fsh(8 downto 0));
      when "01100" =>
        s2t_sticky <= (or s1o_fract24_fsh(9 downto 0));
      when "01101" =>
        s2t_sticky <= (or s1o_fract24_fsh(10 downto 0));
      when "01110" =>
        s2t_sticky <= (or s1o_fract24_fsh(11 downto 0));
      when "01111" =>
        s2t_sticky <= (or s1o_fract24_fsh(12 downto 0));
      when "10000" =>
        s2t_sticky <= (or s1o_fract24_fsh(13 downto 0));
      when "10001" =>
        s2t_sticky <= (or s1o_fract24_fsh(14 downto 0));
      when "10010" =>
        s2t_sticky <= (or s1o_fract24_fsh(15 downto 0));
      when "10011" =>
        s2t_sticky <= (or s1o_fract24_fsh(16 downto 0));
      when "10100" =>
        s2t_sticky <= (or s1o_fract24_fsh(17 downto 0));
      when "10101" =>
        s2t_sticky <= (or s1o_fract24_fsh(18 downto 0));
      when "10110" =>
        s2t_sticky <= (or s1o_fract24_fsh(19 downto 0));
      when "10111" =>
        s2t_sticky <= (or s1o_fract24_fsh(20 downto 0));
      when "11000" =>
        s2t_sticky <= (or s1o_fract24_fsh(21 downto 0));
      when "11001" =>
        s2t_sticky <= (or s1o_fract24_fsh(22 downto 0));
      when others =>
        s2t_sticky <= (or s1o_fract24_fsh(23 downto 0));
    end case;
  end process p_s2t_sticky;

  s2t_fract28_shr <= ('0' & s2t_fract26_shr & s2t_sticky);
  s2t_fract28_add <= std_logic_vector((unsigned(std_logic_vector'(('0' & s1o_fract24_nsh & "000"))) + unsigned(std_logic_vector'((s2t_fract28_shr xor std_logic_vector'(0 to 27 => s1o_op_sub))))) + unsigned(std_logic_vector'(("000000000000000000000000000" & s1o_op_sub))));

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
        s2o_signc <= s1o_sign_nsh;
        s2o_exp10c <= s1o_exp10c;
        s2o_fract27 <= s2t_fract28_add(27 downto 1);
        s2o_sub_0 <= (s1o_aeqb and s1o_op_sub);
        s2o_sticky <= s2t_sticky;
      end if;
    end if;
  end process p_stage_two_flags;

  -- Advance validity alongside the arithmetic result.
  p_s2o_ready : process (clk, rst)
  begin
    if rst = '1' then
      s2o_ready <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        s2o_ready <= '0';
      elsif adv_i = '1' then
        s2o_ready <= s1o_ready;
      end if;
    end if;
  end process p_s2o_ready;

  -- Count leading zeros while accounting for a possible carry bit.
  p_s3t_nlz : process (all)
  begin
    if std_match(s2o_fract27, "1--------------------------") then
      s3t_nlz <= "00000";
    elsif std_match(s2o_fract27, "01-------------------------") then
      s3t_nlz <= "00000";
    elsif std_match(s2o_fract27, "001------------------------") then
      s3t_nlz <= "00001";
    elsif std_match(s2o_fract27, "0001-----------------------") then
      s3t_nlz <= "00010";
    elsif std_match(s2o_fract27, "00001----------------------") then
      s3t_nlz <= "00011";
    elsif std_match(s2o_fract27, "000001---------------------") then
      s3t_nlz <= "00100";
    elsif std_match(s2o_fract27, "0000001--------------------") then
      s3t_nlz <= "00101";
    elsif std_match(s2o_fract27, "00000001-------------------") then
      s3t_nlz <= "00110";
    elsif std_match(s2o_fract27, "000000001------------------") then
      s3t_nlz <= "00111";
    elsif std_match(s2o_fract27, "0000000001-----------------") then
      s3t_nlz <= "01000";
    elsif std_match(s2o_fract27, "00000000001----------------") then
      s3t_nlz <= "01001";
    elsif std_match(s2o_fract27, "000000000001---------------") then
      s3t_nlz <= "01010";
    elsif std_match(s2o_fract27, "0000000000001--------------") then
      s3t_nlz <= "01011";
    elsif std_match(s2o_fract27, "00000000000001-------------") then
      s3t_nlz <= "01100";
    elsif std_match(s2o_fract27, "000000000000001------------") then
      s3t_nlz <= "01101";
    elsif std_match(s2o_fract27, "0000000000000001-----------") then
      s3t_nlz <= "01110";
    elsif std_match(s2o_fract27, "00000000000000001----------") then
      s3t_nlz <= "01111";
    elsif std_match(s2o_fract27, "000000000000000001---------") then
      s3t_nlz <= "10000";
    elsif std_match(s2o_fract27, "0000000000000000001--------") then
      s3t_nlz <= "10001";
    elsif std_match(s2o_fract27, "00000000000000000001-------") then
      s3t_nlz <= "10010";
    elsif std_match(s2o_fract27, "000000000000000000001------") then
      s3t_nlz <= "10011";
    elsif std_match(s2o_fract27, "0000000000000000000001-----") then
      s3t_nlz <= "10100";
    elsif std_match(s2o_fract27, "00000000000000000000001----") then
      s3t_nlz <= "10101";
    elsif std_match(s2o_fract27, "000000000000000000000001---") then
      s3t_nlz <= "10110";
    elsif std_match(s2o_fract27, "0000000000000000000000001--") then
      s3t_nlz <= "10111";
    elsif std_match(s2o_fract27, "00000000000000000000000001-") then
      s3t_nlz <= "11000";
    elsif std_match(s2o_fract27, "000000000000000000000000001") then
      s3t_nlz <= "11001";
    elsif std_match(s2o_fract27, "000000000000000000000000000") then
      s3t_nlz <= "00000";
    end if;
  end process p_s3t_nlz;

  s3t_nlz_m1 <= std_logic_vector(unsigned(s3t_nlz) - unsigned'("00001"));
  s3t_exp10c_m1 <= std_logic_vector(unsigned(s2o_exp10c) - unsigned'("0000000001"));
  s3t_exp10c_mz <= std_logic_vector(unsigned(s2o_exp10c) - unsigned(std_logic_vector'(("00000" & s3t_nlz))));
  s3t_shl_fields <=
    ("00000" & s2o_exp10c) when ((not (or s3t_nlz)) or to_logic(s2o_exp10c = "0000000001")) = '1' else
    (s3t_nlz & s3t_exp10c_mz) when to_logic(unsigned(s2o_exp10c) > (resize(unsigned(s3t_nlz), 10))) = '1' else
    (s3t_nlz_m1 & "0000000001") when to_logic(s2o_exp10c = std_logic_vector(resize(unsigned(s3t_nlz), 10))) = '1' else
    (s3t_exp10c_m1(4 downto 0) & "0000000001");

  -- Capture the result, shift count and exception metadata on advance.
  p_add_inv_o : process (clk)
  begin
    if rising_edge(clk) then
      if adv_i = '1' then
        add_inv_o <= s2o_inv;
        add_inf_o <= s2o_inf_i;
        add_snan_o <= s2o_snan_i;
        add_qnan_o <= s2o_qnan_i;
        add_anan_sign_o <= s2o_anan_i_sign;
        add_sign_o <= s2o_signc;
        add_sub_0_o <= s2o_sub_0;
        add_shl_o <= s3t_shl;
        add_exp10shl_o <= s3t_exp10shl;
        add_exp10sh0_o <= s2o_exp10c;
        add_fract28_o <= (s2o_fract27 & s2o_sticky);
      end if;
    end if;
  end process p_add_inv_o;

  -- Flush invalidates the final adder stage without clearing its payload.
  p_add_rdy_o : process (clk, rst)
  begin
    if rst = '1' then
      add_rdy_o <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        add_rdy_o <= '0';
      elsif adv_i = '1' then
        add_rdy_o <= s2o_ready;
      end if;
    end if;
  end process p_add_rdy_o;

end architecture rtl;
