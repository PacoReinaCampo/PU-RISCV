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

-- Connect floating-point arithmetic, comparison, conversion and rounding stages.
-- This variant keeps the source format with the sign at bit 63,
-- an eight-bit exponent at 30..23 and the fraction at 22..0.
-- Opcode bit 7 qualifies the request, bit 3 selects comparison,
-- bit 5 enables unordered comparisons and bits 2..0 select the operation.
entity pu_riscv_pfpu64_top is
  generic (
    -- Set the register width and conversion rounding convention.
    OPTION_OPERAND_WIDTH : positive := 64;
    OPTION_FTOI_ROUNDING : string := "CPP"
  );
  port (
    -- Receive the instruction and register operands and return valid results and flags.
    clk : in std_logic;
    rst : in std_logic;
    flush_i : in std_logic;
    padv_decode_i : in std_logic;
    padv_execute_i : in std_logic;
    op_fpu_i : in std_logic_vector(7 downto 0);
    round_mode_i : in std_logic_vector(1 downto 0);
    rfa_i : in std_logic_vector(OPTION_OPERAND_WIDTH - 1 downto 0);
    rfb_i : in std_logic_vector(OPTION_OPERAND_WIDTH - 1 downto 0);
    fpu_result_o : out std_logic_vector(OPTION_OPERAND_WIDTH - 1 downto 0);
    fpu_arith_valid_o : out std_logic;
    fpu_cmp_flag_o : out std_logic;
    fpu_cmp_valid_o : out std_logic;
    fpcsr_o : out std_logic_vector(11 downto 0)
  );
end entity pu_riscv_pfpu64_top;

-- Classify the register values and route work to the selected arithmetic unit.
architecture rtl of pu_riscv_pfpu64_top is
  -- Decode the operation and split each operand into sign, exponent and fraction fields.
  signal is_op_fpu : std_logic;
  signal op_fpu : std_logic_vector(7 downto 0);
  signal op_arith_conv : std_logic_vector(2 downto 0);
  signal a_cmp : std_logic;
  signal padv_fpu_units : std_logic;
  signal new_data : std_logic;
  signal new_fpu_data : std_logic;
  signal in_signa : std_logic;
  signal in_expa : std_logic_vector(7 downto 0);
  signal in_fracta : std_logic_vector(22 downto 0);
  signal in_expa_ff : std_logic;
  signal in_infa : std_logic;
  signal in_snan_a : std_logic;
  signal in_qnan_a : std_logic;
  signal in_opa_0 : std_logic;
  signal in_opa_dn : std_logic;
  signal in_signb : std_logic;
  signal in_expb : std_logic_vector(7 downto 0);
  signal in_fractb : std_logic_vector(22 downto 0);
  signal in_expb_ff : std_logic;
  signal in_infb : std_logic;
  signal in_snan_b : std_logic;
  signal in_qnan_b : std_logic;
  signal in_opb_0 : std_logic;
  signal in_opb_dn : std_logic;
  signal in_snan : std_logic;
  signal in_qnan : std_logic;
  signal in_anan_sign : std_logic;
  signal in_exp10a : std_logic_vector(9 downto 0);
  signal in_exp10b : std_logic_vector(9 downto 0);
  signal in_fract24a : std_logic_vector(23 downto 0);
  signal in_fract24b : std_logic_vector(23 downto 0);
  signal op_cmp : std_logic;
  signal addsub_agtb_o : std_logic;
  signal addsub_aeqb_o : std_logic;
  signal cmp_result : std_logic;
  signal cmp_ready : std_logic;
  signal cmp_inv : std_logic;
  signal cmp_inf : std_logic;
  signal the_sub : std_logic;
  signal op_add : std_logic;
  signal add_start : std_logic;
  signal add_rdy_o : std_logic;
  signal add_sign_o : std_logic;
  signal add_sub_0_o : std_logic;
  signal add_shl_o : std_logic_vector(4 downto 0);
  signal add_exp10shl_o : std_logic_vector(9 downto 0);
  signal add_exp10sh0_o : std_logic_vector(9 downto 0);
  signal add_fract28_o : std_logic_vector(27 downto 0);
  signal add_inv_o : std_logic;
  signal add_inf_o : std_logic;
  signal add_snan_o : std_logic;
  signal add_qnan_o : std_logic;
  signal add_anan_sign_o : std_logic;
  signal op_mul : std_logic;
  signal op_div : std_logic;
  signal mul_start : std_logic;
  signal mul_rdy_o : std_logic;
  signal mul_sign_o : std_logic;
  signal mul_shr_o : std_logic_vector(4 downto 0);
  signal mul_exp10shr_o : std_logic_vector(9 downto 0);
  signal mul_shl_o : std_logic;
  signal mul_exp10shl_o : std_logic_vector(9 downto 0);
  signal mul_exp10sh0_o : std_logic_vector(9 downto 0);
  signal mul_fract28_o : std_logic_vector(27 downto 0);
  signal mul_inv_o : std_logic;
  signal mul_inf_o : std_logic;
  signal mul_snan_o : std_logic;
  signal mul_qnan_o : std_logic;
  signal mul_anan_sign_o : std_logic;
  signal div_op_o : std_logic;
  signal div_sign_rmnd_o : std_logic;
  signal div_dbz_o : std_logic;
  signal op_i2f_cnv : std_logic;
  signal i2f_start : std_logic;
  signal i2f_rdy_o : std_logic;
  signal i2f_sign_o : std_logic;
  signal i2f_shr_o : std_logic_vector(3 downto 0);
  signal i2f_exp8shr_o : std_logic_vector(7 downto 0);
  signal i2f_shl_o : std_logic_vector(4 downto 0);
  signal i2f_exp8shl_o : std_logic_vector(7 downto 0);
  signal i2f_exp8sh0_o : std_logic_vector(7 downto 0);
  signal i2f_fract64_o : std_logic_vector(63 downto 0);
  signal op_f2i_cnv : std_logic;
  signal f2i_start : std_logic;
  signal f2i_rdy_o : std_logic;
  signal f2i_sign_o : std_logic;
  signal f2i_int24_o : std_logic_vector(23 downto 0);
  signal f2i_shr_o : std_logic_vector(4 downto 0);
  signal f2i_shl_o : std_logic_vector(3 downto 0);
  signal f2i_ovf_o : std_logic;
  signal f2i_snan_o : std_logic;
  -- Match the fixed internal conversion and rounding ports to the register file.
  signal integer_operand : std_logic_vector(63 downto 0);
  signal rounded_result : std_logic_vector(63 downto 0);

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
  integer_operand <= std_logic_vector(resize(unsigned(rfa_i), 64));
  fpu_result_o <= std_logic_vector(resize(unsigned(rounded_result), OPTION_OPERAND_WIDTH));
  is_op_fpu <= op_fpu_i(7);
  op_fpu <= ('0' & op_fpu_i(6 downto 0));
  op_arith_conv <= op_fpu_i(2 downto 0);
  a_cmp <= op_fpu_i(3);
  padv_fpu_units <= (padv_execute_i or ((not fpu_arith_valid_o) and (not fpu_cmp_valid_o)));

  -- Remember a decode event until execution can accept a new instruction.
  p_new_data : process (clk, rst)
  begin
    if rst = '1' then
      new_data <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        new_data <= '0';
      elsif padv_decode_i = '1' then
        new_data <= '1';
      elsif padv_fpu_units = '1' then
        new_data <= '0';
      end if;
    end if;
  end process p_new_data;

  new_fpu_data <= (new_data and is_op_fpu);
  in_signa <= rfa_i(63);
  in_expa <= rfa_i(30 downto 23);
  in_fracta <= rfa_i(22 downto 0);
  in_expa_ff <= (and in_expa);
  in_infa <= (in_expa_ff and (not (or in_fracta)));
  in_snan_a <= ((in_expa_ff and (not in_fracta(22))) and (or in_fracta(21 downto 0)));
  in_qnan_a <= (in_expa_ff and in_fracta(22));
  in_opa_0 <= (not (or rfa_i(30 downto 0)));
  in_opa_dn <= ((not (or in_expa)) and (or in_fracta));
  in_signb <= rfb_i(63);
  in_expb <= rfb_i(30 downto 23);
  in_fractb <= rfb_i(22 downto 0);
  in_expb_ff <= (and in_expb);
  in_infb <= (in_expb_ff and (not (or in_fractb)));
  in_snan_b <= ((in_expb_ff and (not in_fractb(22))) and (or in_fractb(21 downto 0)));
  in_qnan_b <= (in_expb_ff and in_fractb(22));
  in_opb_0 <= (not (or rfb_i(30 downto 0)));
  in_opb_dn <= ((not (or in_expb)) and (or in_fractb));
  in_snan <= (in_snan_a or in_snan_b);
  in_qnan <= (in_qnan_a or in_qnan_b);
  in_anan_sign <=
    in_signa when (in_snan_a or in_qnan_a) = '1' else
    in_signb;
  in_exp10a <= ("00" & in_expa(7 downto 1) & (in_expa(0) or in_opa_dn));
  in_exp10b <= ("00" & in_expb(7 downto 1) & (in_expb(0) or in_opb_dn));
  in_fract24a <= (((not in_opa_dn) and (not in_opa_0)) & in_fracta);
  in_fract24b <= (((not in_opb_dn) and (not in_opb_0)) & in_fractb);
  op_cmp <= (a_cmp and new_fpu_data);

  -- Compare classified operands and feed magnitude ordering to the adder.
  u_f64_cmp : entity work.pfpu64_fcmp
    port map (
      fpu_op_is_comp_i => op_cmp,
      generic_cmp_opc_i => op_fpu(2 downto 0),
      unordered_cmp_bit_i => op_fpu(5),
      signa_i => in_signa,
      exp10a_i => in_exp10a,
      fract24a_i => in_fract24a,
      snana_i => in_snan_a,
      qnana_i => in_qnan_a,
      infa_i => in_infa,
      zeroa_i => in_opa_0,
      signb_i => in_signb,
      exp10b_i => in_exp10b,
      fract24b_i => in_fract24b,
      snanb_i => in_snan_b,
      qnanb_i => in_qnan_b,
      infb_i => in_infb,
      zerob_i => in_opb_0,
      addsub_agtb_o => addsub_agtb_o,
      addsub_aeqb_o => addsub_aeqb_o,
      cmp_flag_o => cmp_result,
      inv_o => cmp_inv,
      inf_o => cmp_inf,
      ready_o => cmp_ready
    );
  the_sub <= to_logic(op_arith_conv = "001");
  op_add <= ((not a_cmp) and (to_logic(op_arith_conv = "000") or the_sub));
  add_start <= (op_add and new_fpu_data);

  -- Align significands and propagate cancellation and rounding metadata.
  u_f64_addsub : entity work.pu_riscv_pfpu64_addsub
    port map (
      clk => clk,
      rst => rst,
      flush_i => flush_i,
      adv_i => padv_fpu_units,
      start_i => add_start,
      is_sub_i => the_sub,
      signa_i => in_signa,
      exp10a_i => in_exp10a,
      fract24a_i => in_fract24a,
      infa_i => in_infa,
      signb_i => in_signb,
      exp10b_i => in_exp10b,
      fract24b_i => in_fract24b,
      infb_i => in_infb,
      snan_i => in_snan,
      qnan_i => in_qnan,
      anan_sign_i => in_anan_sign,
      addsub_agtb_i => addsub_agtb_o,
      addsub_aeqb_i => addsub_aeqb_o,
      add_rdy_o => add_rdy_o,
      add_sign_o => add_sign_o,
      add_sub_0_o => add_sub_0_o,
      add_shl_o => add_shl_o,
      add_exp10shl_o => add_exp10shl_o,
      add_exp10sh0_o => add_exp10sh0_o,
      add_fract28_o => add_fract28_o,
      add_inv_o => add_inv_o,
      add_inf_o => add_inf_o,
      add_snan_o => add_snan_o,
      add_qnan_o => add_qnan_o,
      add_anan_sign_o => add_anan_sign_o
    );
  op_mul <= ((not a_cmp) and to_logic(op_arith_conv = "010"));
  op_div <= ((not a_cmp) and to_logic(op_arith_conv = "011"));
  mul_start <= ((op_mul or op_div) and new_fpu_data);

  -- Share the partial-product pipeline between multiplication and division.
  u_f64_muldiv : entity work.pu_riscv_pfpu64_muldiv
    port map (
      clk => clk,
      rst => rst,
      flush_i => flush_i,
      adv_i => padv_fpu_units,
      start_i => mul_start,
      is_div_i => op_div,
      signa_i => in_signa,
      exp10a_i => in_exp10a,
      fract24a_i => in_fract24a,
      infa_i => in_infa,
      zeroa_i => in_opa_0,
      signb_i => in_signb,
      exp10b_i => in_exp10b,
      fract24b_i => in_fract24b,
      infb_i => in_infb,
      zerob_i => in_opb_0,
      snan_i => in_snan,
      qnan_i => in_qnan,
      anan_sign_i => in_anan_sign,
      muldiv_rdy_o => mul_rdy_o,
      muldiv_sign_o => mul_sign_o,
      muldiv_shr_o => mul_shr_o,
      muldiv_exp10shr_o => mul_exp10shr_o,
      muldiv_shl_o => mul_shl_o,
      muldiv_exp10shl_o => mul_exp10shl_o,
      muldiv_exp10sh0_o => mul_exp10sh0_o,
      muldiv_fract28_o => mul_fract28_o,
      muldiv_inv_o => mul_inv_o,
      muldiv_inf_o => mul_inf_o,
      muldiv_snan_o => mul_snan_o,
      muldiv_qnan_o => mul_qnan_o,
      muldiv_anan_sign_o => mul_anan_sign_o,
      div_op_o => div_op_o,
      div_sign_rmnd_o => div_sign_rmnd_o,
      div_dbz_o => div_dbz_o
    );
  op_i2f_cnv <= ((not a_cmp) and to_logic(op_arith_conv = "100"));
  i2f_start <= (op_i2f_cnv and new_fpu_data);

  -- Normalize the signed integer magnitude for floating-point conversion.
  u_i2f_cnv : entity work.pu_riscv_pfpu64_i2f
    port map (
      clk => clk,
      rst => rst,
      flush_i => flush_i,
      adv_i => padv_fpu_units,
      start_i => i2f_start,
      opa_i => integer_operand,
      i2f_rdy_o => i2f_rdy_o,
      i2f_sign_o => i2f_sign_o,
      i2f_shr_o => i2f_shr_o,
      i2f_exp8shr_o => i2f_exp8shr_o,
      i2f_shl_o => i2f_shl_o,
      i2f_exp8shl_o => i2f_exp8shl_o,
      i2f_exp8sh0_o => i2f_exp8sh0_o,
      i2f_fract64_o => i2f_fract64_o
    );
  op_f2i_cnv <= ((not a_cmp) and to_logic(op_arith_conv = "101"));
  f2i_start <= (op_f2i_cnv and new_fpu_data);

  -- Compute shifts and overflow for floating-point to integer conversion.
  u_f2i_cnv : entity work.pu_riscv_pfpu64_f2i
    port map (
      clk => clk,
      rst => rst,
      flush_i => flush_i,
      adv_i => padv_fpu_units,
      start_i => f2i_start,
      signa_i => in_signa,
      exp10a_i => in_exp10a,
      fract24a_i => in_fract24a,
      snan_i => in_snan,
      qnan_i => in_qnan,
      f2i_rdy_o => f2i_rdy_o,
      f2i_sign_o => f2i_sign_o,
      f2i_int24_o => f2i_int24_o,
      f2i_shr_o => f2i_shr_o,
      f2i_shl_o => f2i_shl_o,
      f2i_ovf_o => f2i_ovf_o,
      f2i_snan_o => f2i_snan_o
    );

  -- Select, align and round the completed operation and register its flags.
  u_f64_rnd : entity work.pu_riscv_pfpu64_rnd
    generic map (
      OPTION_FTOI_ROUNDING => OPTION_FTOI_ROUNDING
    )
    port map (
      clk => clk,
      rst => rst,
      flush_i => flush_i,
      adv_i => padv_fpu_units,
      rmode_i => round_mode_i,
      add_rdy_i => add_rdy_o,
      add_sign_i => add_sign_o,
      add_sub_0_i => add_sub_0_o,
      add_shl_i => add_shl_o,
      add_exp10shl_i => add_exp10shl_o,
      add_exp10sh0_i => add_exp10sh0_o,
      add_fract28_i => add_fract28_o,
      add_inv_i => add_inv_o,
      add_inf_i => add_inf_o,
      add_snan_i => add_snan_o,
      add_qnan_i => add_qnan_o,
      add_anan_sign_i => add_anan_sign_o,
      mul_rdy_i => mul_rdy_o,
      mul_sign_i => mul_sign_o,
      mul_shr_i => mul_shr_o,
      mul_exp10shr_i => mul_exp10shr_o,
      mul_shl_i => mul_shl_o,
      mul_exp10shl_i => mul_exp10shl_o,
      mul_exp10sh0_i => mul_exp10sh0_o,
      mul_fract28_i => mul_fract28_o,
      mul_inv_i => mul_inv_o,
      mul_inf_i => mul_inf_o,
      mul_snan_i => mul_snan_o,
      mul_qnan_i => mul_qnan_o,
      mul_anan_sign_i => mul_anan_sign_o,
      div_op_i => div_op_o,
      div_sign_rmnd_i => div_sign_rmnd_o,
      div_dbz_i => div_dbz_o,
      i2f_rdy_i => i2f_rdy_o,
      i2f_sign_i => i2f_sign_o,
      i2f_shr_i => i2f_shr_o,
      i2f_exp8shr_i => i2f_exp8shr_o,
      i2f_shl_i => i2f_shl_o,
      i2f_exp8shl_i => i2f_exp8shl_o,
      i2f_exp8sh0_i => i2f_exp8sh0_o,
      i2f_fract64_i => i2f_fract64_o,
      f2i_rdy_i => f2i_rdy_o,
      f2i_sign_i => f2i_sign_o,
      f2i_int24_i => f2i_int24_o,
      f2i_shr_i => f2i_shr_o,
      f2i_shl_i => f2i_shl_o,
      f2i_ovf_i => f2i_ovf_o,
      f2i_snan_i => f2i_snan_o,
      cmp_rdy_i => cmp_ready,
      cmp_res_i => cmp_result,
      cmp_inv_i => cmp_inv,
      cmp_inf_i => cmp_inf,
      fpu_result_o => rounded_result,
      fpu_arith_valid_o => fpu_arith_valid_o,
      fpu_cmp_flag_o => fpu_cmp_flag_o,
      fpu_cmp_valid_o => fpu_cmp_valid_o,
      fpcsr_o => fpcsr_o
    );
end architecture rtl;
