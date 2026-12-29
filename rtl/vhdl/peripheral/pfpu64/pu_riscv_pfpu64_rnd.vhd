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

-- Select, align and round the completed operation and register its flags.
entity pu_riscv_pfpu64_rnd is
  generic (
    -- Choose the float-to-integer rounding convention.
    OPTION_FTOI_ROUNDING : string := "CPP"
  );
  port (
    -- Round the selected arithmetic or conversion result and report exception flags.
    clk : in std_logic;
    rst : in std_logic;
    flush_i : in std_logic;
    adv_i : in std_logic;
    rmode_i : in std_logic_vector(1 downto 0);
    add_rdy_i : in std_logic;
    add_sign_i : in std_logic;
    add_sub_0_i : in std_logic;
    add_shl_i : in std_logic_vector(4 downto 0);
    add_exp10shl_i : in std_logic_vector(9 downto 0);
    add_exp10sh0_i : in std_logic_vector(9 downto 0);
    add_fract28_i : in std_logic_vector(27 downto 0);
    add_inv_i : in std_logic;
    add_inf_i : in std_logic;
    add_snan_i : in std_logic;
    add_qnan_i : in std_logic;
    add_anan_sign_i : in std_logic;
    mul_rdy_i : in std_logic;
    mul_sign_i : in std_logic;
    mul_shr_i : in std_logic_vector(4 downto 0);
    mul_exp10shr_i : in std_logic_vector(9 downto 0);
    mul_shl_i : in std_logic;
    mul_exp10shl_i : in std_logic_vector(9 downto 0);
    mul_exp10sh0_i : in std_logic_vector(9 downto 0);
    mul_fract28_i : in std_logic_vector(27 downto 0);
    mul_inv_i : in std_logic;
    mul_inf_i : in std_logic;
    mul_snan_i : in std_logic;
    mul_qnan_i : in std_logic;
    mul_anan_sign_i : in std_logic;
    div_op_i : in std_logic;
    div_sign_rmnd_i : in std_logic;
    div_dbz_i : in std_logic;
    i2f_rdy_i : in std_logic;
    i2f_sign_i : in std_logic;
    i2f_shr_i : in std_logic_vector(3 downto 0);
    i2f_exp8shr_i : in std_logic_vector(7 downto 0);
    i2f_shl_i : in std_logic_vector(4 downto 0);
    i2f_exp8shl_i : in std_logic_vector(7 downto 0);
    i2f_exp8sh0_i : in std_logic_vector(7 downto 0);
    i2f_fract64_i : in std_logic_vector(63 downto 0);
    f2i_rdy_i : in std_logic;
    f2i_sign_i : in std_logic;
    f2i_int24_i : in std_logic_vector(23 downto 0);
    f2i_shr_i : in std_logic_vector(4 downto 0);
    f2i_shl_i : in std_logic_vector(3 downto 0);
    f2i_ovf_i : in std_logic;
    f2i_snan_i : in std_logic;
    cmp_rdy_i : in std_logic;
    cmp_res_i : in std_logic;
    cmp_inv_i : in std_logic;
    cmp_inf_i : in std_logic;
    fpu_result_o : out std_logic_vector(63 downto 0);
    fpu_arith_valid_o : out std_logic;
    fpu_cmp_flag_o : out std_logic;
    fpu_cmp_valid_o : out std_logic;
    fpcsr_o : out std_logic_vector(11 downto 0)
  );
end entity pu_riscv_pfpu64_rnd;

-- Align the completed result and apply the selected rounding rule.
architecture rtl of pu_riscv_pfpu64_rnd is
  -- Reserve the exponent and fraction patterns for infinity and NaNs.
  constant INF : std_logic_vector(62 downto 0) := "000000000000000000000000000000001111111100000000000000000000000";
  constant QNAN : std_logic_vector(62 downto 0) := "000000000000000000000000000000001111111110000000000000000000000";
  constant SNAN : std_logic_vector(62 downto 0) := "000000000000000000000000000000001111111101111111111111111111111";
  -- Decode the rounding direction and retain the discarded bits needed to round.
  signal rm_nearest : std_logic;
  signal rm_to_zero : std_logic;
  signal rm_to_infp : std_logic;
  signal rm_to_infm : std_logic;
  signal s1t_sign : std_logic;
  signal s1t_fract35 : std_logic_vector(34 downto 0);
  signal s1t_inv : std_logic;
  signal s1t_inf : std_logic;
  signal s1t_snan : std_logic;
  signal s1t_qnan : std_logic;
  signal s1t_anan_sign : std_logic;
  signal s1t_shr : std_logic_vector(4 downto 0);
  signal s1t_shl : std_logic_vector(4 downto 0);
  signal s1t_add_sign : std_logic;
  signal s1t_sign_fields : std_logic_vector(5 downto 0);
  signal s1t_addmul_carry : std_logic;
  signal s1t_shr_t : std_logic_vector(4 downto 0);
  signal s1t_shr_t_fields : std_logic_vector(9 downto 0);
  signal s1t_fract35sh : std_logic_vector(34 downto 0);
  signal s1r_sticky : std_logic;
  signal s1l_sticky : std_logic;
  signal s1t_sticky : std_logic;
  signal s1t_exp10shr : std_logic_vector(9 downto 0);
  signal s1t_exp10shl : std_logic_vector(9 downto 0);
  signal s1t_exp10sh0 : std_logic_vector(9 downto 0);
  signal s1t_exp10shr_fields : std_logic_vector(29 downto 0);
  signal s1t_exp10 : std_logic_vector(9 downto 0);
  signal s1o_sign : std_logic;
  signal s1o_exp10 : std_logic_vector(9 downto 0);
  signal s1o_fract64 : std_logic_vector(63 downto 0);
  signal s1o_rs : std_logic_vector(1 downto 0);
  signal s1o_inv : std_logic;
  signal s1o_inf : std_logic;
  signal s1o_snan_i : std_logic;
  signal s1o_qnan_i : std_logic;
  signal s1o_anan_sign_i : std_logic;
  signal s1o_div_op : std_logic;
  signal s1o_div_sign_rmnd : std_logic;
  signal s1o_div_dbz : std_logic;
  signal s1o_f2i_ovf : std_logic;
  signal s1o_f2i : std_logic;
  signal s1o_ready : std_logic;
  signal s2t_dbz : std_logic;
  signal s2t_g : std_logic;
  signal s2t_r : std_logic;
  signal s2t_s : std_logic;
  signal s2t_lost : std_logic;
  signal s2t_rnd_up : std_logic;
  signal s2t_div_rnd_up : std_logic;
  signal s2t_div_rnd_dn : std_logic;
  signal s2t_rnd_n_qtnt : std_logic;
  signal s2t_set_rnd_up : std_logic;
  signal s2t_set_rnd_dn : std_logic;
  signal s2t_rnd_v64 : std_logic_vector(63 downto 0);
  signal s2t_fract64_rnd : std_logic_vector(63 downto 0);
  signal s2t_f64_shr : std_logic;
  signal s2t_f64_exp10 : std_logic_vector(9 downto 0);
  signal s2t_f64_fract24 : std_logic_vector(23 downto 0);
  signal s2t_f64_fract24_dn : std_logic;
  signal s2t_i64_carry_rnd : std_logic;
  signal s2t_i64_inv : std_logic;
  signal s2t_i64_int64 : std_logic_vector(63 downto 0);
  signal s2t_i64_int64_00 : std_logic;
  signal s2t_i64_opc : std_logic_vector(63 downto 0);
  signal s2t_ine : std_logic;
  signal s2t_ovf : std_logic;
  signal s2t_inf : std_logic;
  signal s2t_unf : std_logic;
  signal s2t_zer : std_logic;
  signal s2t_opc : std_logic_vector(63 downto 0);
  signal s2t_opc_fields : std_logic_vector(68 downto 0);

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
  s1t_sign <= s1t_sign_fields(5);
  s1t_inv <= s1t_sign_fields(4);
  s1t_inf <= s1t_sign_fields(3);
  s1t_snan <= s1t_sign_fields(2);
  s1t_qnan <= s1t_sign_fields(1);
  s1t_anan_sign <= s1t_sign_fields(0);
  s1t_shr_t <= s1t_shr_t_fields(9 downto 5);
  s1t_shl <= s1t_shr_t_fields(4 downto 0);
  s1t_exp10shr <= s1t_exp10shr_fields(29 downto 20);
  s1t_exp10shl <= s1t_exp10shr_fields(19 downto 10);
  s1t_exp10sh0 <= s1t_exp10shr_fields(9 downto 0);
  s2t_opc <= s2t_opc_fields(68 downto 5);
  s2t_ine <= s2t_opc_fields(4);
  s2t_ovf <= s2t_opc_fields(3);
  s2t_inf <= s2t_opc_fields(2);
  s2t_unf <= s2t_opc_fields(1);
  s2t_zer <= s2t_opc_fields(0);
  rm_nearest <= to_logic(rmode_i = "00");
  rm_to_zero <= to_logic(rmode_i = "01");
  rm_to_infp <= to_logic(rmode_i = "10");
  rm_to_infm <= to_logic(rmode_i = "11");
  s1t_add_sign <=
    rm_to_infm when add_sub_0_i = '1' else
    add_sign_i;
  s1t_sign_fields <=
    (std_logic_vector'(0 to 5 => add_rdy_i) and (s1t_add_sign & add_inv_i & add_inf_i & add_snan_i & add_qnan_i & add_anan_sign_i)) or
    (std_logic_vector'(0 to 5 => mul_rdy_i) and (mul_sign_i & mul_inv_i & mul_inf_i & mul_snan_i & mul_qnan_i & mul_anan_sign_i)) or
    (std_logic_vector'(0 to 5 => f2i_rdy_i) and (f2i_sign_i & '0' & '0' & f2i_snan_i & '0' & f2i_sign_i)) or
    (std_logic_vector'(0 to 5 => i2f_rdy_i) and (i2f_sign_i & '0' & '0' & '0' & '0' & '0'));
  -- The source alignment path accepts only the low 32 integer bits.
  s1t_fract35 <=
    (std_logic_vector'(0 to 34 => add_rdy_i) and ("0000000" & add_fract28_i)) or
    (std_logic_vector'(0 to 34 => mul_rdy_i) and ("0000000" & mul_fract28_i)) or
    (std_logic_vector'(0 to 34 => f2i_rdy_i) and ("00000000" & f2i_int24_i & "000")) or
    (std_logic_vector'(0 to 34 => i2f_rdy_i) and (i2f_fract64_i(31 downto 0) & "000"));
  s1t_addmul_carry <= ((add_rdy_i and add_fract28_i(27)) or (mul_rdy_i and mul_fract28_i(27)));
  s1t_shr_t_fields <=
    (std_logic_vector'(0 to 9 => add_rdy_i) and ("00000" & add_shl_i)) or
    (std_logic_vector'(0 to 9 => mul_rdy_i) and (mul_shr_i & ("0000" & mul_shl_i))) or
    (std_logic_vector'(0 to 9 => f2i_rdy_i) and (f2i_shr_i & ('0' & f2i_shl_i))) or
    (std_logic_vector'(0 to 9 => i2f_rdy_i) and (('0' & i2f_shr_i) & i2f_shl_i));
  s1t_shr <=
    s1t_shr_t when (or s1t_shr_t) = '1' else
    ("0000" & s1t_addmul_carry);
  s1t_fract35sh <=
    std_logic_vector(shift_right(unsigned(s1t_fract35), to_integer(unsigned(s1t_shr)))) when (or s1t_shr) = '1' else
    std_logic_vector(shift_left(unsigned(s1t_fract35), to_integer(unsigned(s1t_shl))));

  -- Detect discarded low bits after right alignment.
  p_s1r_sticky : process (all)
  begin
    case s1t_shr is
      when "00000" =>
        s1r_sticky <= (or s1t_fract35(1 downto 0));
      when "00001" =>
        s1r_sticky <= (or s1t_fract35(2 downto 0));
      when "00010" =>
        s1r_sticky <= (or s1t_fract35(3 downto 0));
      when "00011" =>
        s1r_sticky <= (or s1t_fract35(4 downto 0));
      when "00100" =>
        s1r_sticky <= (or s1t_fract35(5 downto 0));
      when "00101" =>
        s1r_sticky <= (or s1t_fract35(6 downto 0));
      when "00110" =>
        s1r_sticky <= (or s1t_fract35(7 downto 0));
      when "00111" =>
        s1r_sticky <= (or s1t_fract35(8 downto 0));
      when "01000" =>
        s1r_sticky <= (or s1t_fract35(9 downto 0));
      when "01001" =>
        s1r_sticky <= (or s1t_fract35(10 downto 0));
      when "01010" =>
        s1r_sticky <= (or s1t_fract35(11 downto 0));
      when "01011" =>
        s1r_sticky <= (or s1t_fract35(12 downto 0));
      when "01100" =>
        s1r_sticky <= (or s1t_fract35(13 downto 0));
      when "01101" =>
        s1r_sticky <= (or s1t_fract35(14 downto 0));
      when "01110" =>
        s1r_sticky <= (or s1t_fract35(15 downto 0));
      when "01111" =>
        s1r_sticky <= (or s1t_fract35(16 downto 0));
      when "10000" =>
        s1r_sticky <= (or s1t_fract35(17 downto 0));
      when "10001" =>
        s1r_sticky <= (or s1t_fract35(18 downto 0));
      when "10010" =>
        s1r_sticky <= (or s1t_fract35(19 downto 0));
      when "10011" =>
        s1r_sticky <= (or s1t_fract35(20 downto 0));
      when "10100" =>
        s1r_sticky <= (or s1t_fract35(21 downto 0));
      when "10101" =>
        s1r_sticky <= (or s1t_fract35(22 downto 0));
      when "10110" =>
        s1r_sticky <= (or s1t_fract35(23 downto 0));
      when "10111" =>
        s1r_sticky <= (or s1t_fract35(24 downto 0));
      when "11000" =>
        s1r_sticky <= (or s1t_fract35(25 downto 0));
      when "11001" =>
        s1r_sticky <= (or s1t_fract35(26 downto 0));
      when others =>
        s1r_sticky <= (or s1t_fract35(27 downto 0));
    end case;
  end process p_s1r_sticky;

  -- Detect discarded low bits after left alignment.
  p_s1l_sticky : process (all)
  begin
    case s1t_shl is
      when "00000" =>
        s1l_sticky <= (or s1t_fract35(1 downto 0));
      when "00001" =>
        s1l_sticky <= s1t_fract35(0);
      when others =>
        s1l_sticky <= '0';
    end case;
  end process p_s1l_sticky;

  s1t_sticky <=
    s1r_sticky when (or s1t_shr) = '1' else
    s1l_sticky;
  s1t_exp10shr_fields <=
    (std_logic_vector'(0 to 29 => add_rdy_i) and (add_exp10sh0_i & add_exp10shl_i & add_exp10sh0_i)) or
    (std_logic_vector'(0 to 29 => mul_rdy_i) and (mul_exp10shr_i & mul_exp10shl_i & mul_exp10sh0_i)) or
    (std_logic_vector'(0 to 29 => f2i_rdy_i) and ("0000000000" & "0000000000" & "0000000000")) or
    (std_logic_vector'(0 to 29 => i2f_rdy_i) and (("00" & i2f_exp8shr_i) & ("00" & i2f_exp8shl_i) & ("00" & i2f_exp8sh0_i)));
  s1t_exp10 <=
    s1t_exp10shr when (or s1t_shr_t) = '1' else
    std_logic_vector(unsigned(s1t_exp10sh0) + unsigned(std_logic_vector'(("000000000" & s1t_addmul_carry)))) when (not (or s1t_shl)) = '1' else
    s1t_exp10shl;

  -- Capture the alignment result and all inputs to the rounding decision.
  p_s1o_sign : process (clk)
  begin
    if rising_edge(clk) then
      if adv_i = '1' then
        s1o_sign <= s1t_sign;
        s1o_exp10 <= s1t_exp10;
        s1o_fract64 <= std_logic_vector(resize(unsigned(s1t_fract35sh(34 downto 3)), 64));
        s1o_rs <= (s1t_fract35sh(2) & s1t_sticky);
        s1o_inv <= s1t_inv;
        s1o_inf <= s1t_inf;
        s1o_snan_i <= s1t_snan;
        s1o_qnan_i <= s1t_qnan;
        s1o_anan_sign_i <= s1t_anan_sign;
        s1o_div_op <= (mul_rdy_i and div_op_i);
        s1o_div_sign_rmnd <= div_sign_rmnd_i;
        s1o_div_dbz <= div_dbz_i;
        s1o_f2i_ovf <= f2i_ovf_i;
        s1o_f2i <= f2i_rdy_i;
      end if;
    end if;
  end process p_s1o_sign;

  -- Track validity through the first pipeline register.
  p_s1o_ready : process (clk, rst)
  begin
    if rst = '1' then
      s1o_ready <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        s1o_ready <= '0';
      elsif adv_i = '1' then
        s1o_ready <= (((add_rdy_i or mul_rdy_i) or f2i_rdy_i) or i2f_rdy_i);
      end if;
    end if;
  end process p_s1o_ready;

  s2t_dbz <= s1o_div_dbz;
  s2t_g <= s1o_fract64(0);
  s2t_r <= s1o_rs(1);
  s2t_s <= s1o_rs(0);
  s2t_lost <= (s2t_r or s2t_s);
  s2t_rnd_up <= (((((rm_nearest and s2t_r) and s2t_s) or (((rm_nearest and s2t_g) and s2t_r) and (not s2t_s))) or ((rm_to_infp and (not s1o_sign)) and s2t_lost)) or ((rm_to_infm and s1o_sign) and s2t_lost));
  s2t_div_rnd_up <= ((((rm_nearest and s2t_r) and s2t_s) and (not s1o_div_sign_rmnd)) or (((rm_to_infp and (not s1o_sign)) or (rm_to_infm and s1o_sign)) and ((s2t_r and s2t_s) or (((not s2t_r) and s2t_s) and (not s1o_div_sign_rmnd)))));
  s2t_div_rnd_dn <= ((((not s2t_r) and s2t_s) and s1o_div_sign_rmnd) and (((rm_to_infp and s1o_sign) or (rm_to_infm and (not s1o_sign))) or rm_to_zero));
  s2t_rnd_n_qtnt <= (s1o_div_op and s1o_fract64(23));
  s2t_set_rnd_up <=
    s2t_div_rnd_up when s2t_rnd_n_qtnt = '1' else
    s2t_rnd_up;
  s2t_set_rnd_dn <=
    s2t_div_rnd_dn when s2t_rnd_n_qtnt = '1' else
    '0';
  s2t_rnd_v64 <=
    x"0000000000000001" when s2t_set_rnd_up = '1' else
    x"00000000FFFFFFFF" when s2t_set_rnd_dn = '1' else
    x"0000000000000000";
  s2t_fract64_rnd <= std_logic_vector(unsigned(s1o_fract64) + unsigned(s2t_rnd_v64));
  s2t_f64_shr <= s2t_fract64_rnd(24);
  s2t_f64_exp10 <= std_logic_vector(unsigned(s1o_exp10) + unsigned(std_logic_vector'(("000000000" & s2t_f64_shr))));
  s2t_f64_fract24 <=
    s2t_fract64_rnd(24 downto 1) when s2t_f64_shr = '1' else
    s2t_fract64_rnd(23 downto 0);
  s2t_f64_fract24_dn <= (not s2t_f64_fract24(23));

  -- Use truncated magnitude in C-compatible mode.
  gen_ftoi_cpp_truncate : if OPTION_FTOI_ROUNDING = "CPP" generate
    s2t_i64_carry_rnd <= s1o_fract64(63);
    s2t_i64_inv <= (((not s1o_sign) and s2t_i64_carry_rnd) or s1o_f2i_ovf);
    s2t_i64_int64 <= std_logic_vector(unsigned(std_logic_vector'((s1o_fract64 xor std_logic_vector'(0 to 63 => s1o_sign)))) + unsigned(std_logic_vector'(("000000000000000000000000000000000000000000000000000000000000000" & s1o_sign))));
  end generate gen_ftoi_cpp_truncate;

  -- Use the rounded magnitude in IEEE mode.
  gen_ftoi_ieee_rounding : if OPTION_FTOI_ROUNDING /= "CPP" generate
    s2t_i64_carry_rnd <= s2t_fract64_rnd(63);
    s2t_i64_inv <= (((not s1o_sign) and s2t_i64_carry_rnd) or s1o_f2i_ovf);
    s2t_i64_int64 <= std_logic_vector(unsigned(std_logic_vector'((s2t_fract64_rnd xor std_logic_vector'(0 to 63 => s1o_sign)))) + unsigned(std_logic_vector'(("000000000000000000000000000000000000000000000000000000000000000" & s1o_sign))));
  end generate gen_ftoi_ieee_rounding;
  s2t_i64_int64_00 <= ((not s2t_i64_inv) and (not (or s2t_i64_int64)));
  s2t_i64_opc <=
    (x"000000007FFFFFFF" xor std_logic_vector'(0 to 63 => s1o_sign)) when s2t_i64_inv = '1' else
    s2t_i64_int64;
  s2t_opc_fields <=
    (s2t_i64_opc & s2t_lost & '0' & '0' & '0' & s2t_i64_int64_00) when s1o_f2i = '1' else
    ((s1o_anan_sign_i & QNAN) & '0' & '0' & '0' & '0' & '0') when (s1o_snan_i or s1o_qnan_i) = '1' else
    ((s1o_sign & SNAN) & '0' & '0' & '0' & '0' & '0') when s1o_inv = '1' else
    ((s1o_sign & INF) & ((s2t_lost or (not s1o_inf)) and (not s2t_dbz)) & ((not s1o_inf) and (not s2t_dbz)) & '1' & '0' & '0') when ((to_logic(unsigned(s2t_f64_exp10) > unsigned'("0011111110")) or s1o_inf) or s2t_dbz) = '1' else
    std_logic_vector(resize(unsigned(std_logic_vector'(((s1o_sign & "00000000" & s2t_f64_fract24(22 downto 0)) & s2t_lost & '0' & '0' & (s2t_lost and s2t_f64_fract24_dn) & (not (or s2t_f64_fract24))))), 69)) when s2t_f64_fract24_dn = '1' else
    std_logic_vector(resize(unsigned(std_logic_vector'(((s1o_sign & s2t_f64_exp10(7 downto 0) & s2t_f64_fract24(22 downto 0)) & s2t_lost & '0' & '0' & '0' & '0'))), 69));

  -- Update result, comparison and exception fields together on advance.
  p_fpu_result_o : process (clk, rst)
  begin
    if rst = '1' then
      fpu_result_o <= x"0000000000000000";
      fpu_arith_valid_o <= '0';
      fpu_cmp_flag_o <= '0';
      fpu_cmp_valid_o <= '0';
      fpcsr_o <= x"000";
    elsif rising_edge(clk) then
      if flush_i = '1' then
        fpu_result_o <= x"0000000000000000";
        fpu_arith_valid_o <= '0';
        fpu_cmp_flag_o <= '0';
        fpu_cmp_valid_o <= '0';
        fpcsr_o <= x"000";
      elsif adv_i = '1' then
        fpu_result_o <= s2t_opc;
        fpu_arith_valid_o <= s1o_ready;
        fpu_cmp_flag_o <= cmp_res_i;
        fpu_cmp_valid_o <= cmp_rdy_i;
        -- Bits 3 through 11 carry overflow, underflow, NaN and exception flags.
      fpcsr_o(3) <= s2t_ovf;
        fpcsr_o(4) <= s2t_unf;
        fpcsr_o(5) <= (s1o_inv or (s1o_snan_i and s1o_f2i));
        fpcsr_o(6) <= s1o_qnan_i;
        fpcsr_o(7) <= s2t_zer;
        fpcsr_o(8) <= s2t_ine;
        fpcsr_o(9) <= (((s1o_inv or (s2t_i64_inv and s1o_f2i)) or s1o_snan_i) or (cmp_inv_i and cmp_rdy_i));
        fpcsr_o(10) <= (s2t_inf or (cmp_inf_i and cmp_rdy_i));
        fpcsr_o(11) <= s2t_dbz;
      end if;
    end if;
  end process p_fpu_result_o;

end architecture rtl;
