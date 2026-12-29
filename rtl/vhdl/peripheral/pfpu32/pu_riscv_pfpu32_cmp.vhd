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

-- Compare classified operands and feed magnitude ordering to the adder.
entity pfpu32_fcmp is
  port (
    -- Compare classified significands and expose magnitude ordering for the adder.
    fpu_op_is_comp_i : in std_logic;
    generic_cmp_opc_i : in std_logic_vector(2 downto 0);
    unordered_cmp_bit_i : in std_logic;
    signa_i : in std_logic;
    exp10a_i : in std_logic_vector(9 downto 0);
    fract24a_i : in std_logic_vector(23 downto 0);
    snana_i : in std_logic;
    qnana_i : in std_logic;
    infa_i : in std_logic;
    zeroa_i : in std_logic;
    signb_i : in std_logic;
    exp10b_i : in std_logic_vector(9 downto 0);
    fract24b_i : in std_logic_vector(23 downto 0);
    snanb_i : in std_logic;
    qnanb_i : in std_logic;
    infb_i : in std_logic;
    zerob_i : in std_logic;
    addsub_agtb_o : out std_logic;
    addsub_aeqb_o : out std_logic;
    cmp_flag_o : out std_logic;
    inv_o : out std_logic;
    inf_o : out std_logic;
    ready_o : out std_logic
  );
end entity pfpu32_fcmp;

-- Select ordered and unordered relations from operand classes and magnitudes.
architecture rtl of pfpu32_fcmp is
  -- Map the instruction comparison field to the six ordered relations.
  constant GENERIC_SFEQ : std_logic_vector(2 downto 0) := "000";
  constant GENERIC_SFNE : std_logic_vector(2 downto 0) := "001";
  constant GENERIC_SFGT : std_logic_vector(2 downto 0) := "010";
  constant GENERIC_SFGE : std_logic_vector(2 downto 0) := "011";
  constant GENERIC_SFLT : std_logic_vector(2 downto 0) := "100";
  constant GENERIC_SFLE : std_logic_vector(2 downto 0) := "101";
  -- Combine NaN detection and sign-aware exponent and significand comparisons.
  signal qnan : std_logic;
  signal snan : std_logic;
  signal anan : std_logic;
  signal eqne : std_logic;
  signal inv_cmp : std_logic;
  signal exp_gt : std_logic;
  signal exp_eq : std_logic;
  signal exp_lt : std_logic;
  signal fract_gt : std_logic;
  signal fract_eq : std_logic;
  signal fract_lt : std_logic;
  signal all_zero : std_logic;
  signal altb : std_logic;
  signal blta : std_logic;
  signal aeqb : std_logic;
  signal blta_fields : std_logic_vector(2 downto 0);
  signal generic_cmp_flag : std_logic;
  signal cmp_flag : std_logic;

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
  blta <= blta_fields(2);
  altb <= blta_fields(1);
  aeqb <= blta_fields(0);
  qnan <= (qnana_i or qnanb_i);
  snan <= (snana_i or snanb_i);
  anan <= (qnan or snan);
  eqne <= (to_logic(generic_cmp_opc_i = GENERIC_SFEQ) or to_logic(generic_cmp_opc_i = GENERIC_SFNE));
  inv_cmp <= ((eqne and snan) or (((not eqne) and anan) and (not unordered_cmp_bit_i)));
  exp_gt <= to_logic(unsigned(exp10a_i) > unsigned(exp10b_i));
  exp_eq <= to_logic(exp10a_i = exp10b_i);
  exp_lt <= ((not exp_gt) and (not exp_eq));
  fract_gt <= to_logic(unsigned(fract24a_i) > unsigned(fract24b_i));
  fract_eq <= to_logic(fract24a_i = fract24b_i);
  fract_lt <= ((not fract_gt) and (not fract_eq));
  all_zero <= (zeroa_i and zerob_i);

  -- Apply NaN, infinity, signed-zero and finite magnitude precedence.
  p_compare_operands : process (all)
  begin
    if qnan = '1' then
      blta_fields <= "000";
    elsif snan = '1' then
      blta_fields <= "000";
    elsif qnan = '0' and snan = '0' and infa_i = '1' and infb_i = '1' and signa_i = '0' and signb_i = '0' then
      blta_fields <= "001";
    elsif qnan = '0' and snan = '0' and infa_i = '1' and infb_i = '1' and signa_i = '0' and signb_i = '1' then
      blta_fields <= "100";
    elsif qnan = '0' and snan = '0' and infa_i = '1' and infb_i = '1' and signa_i = '1' and signb_i = '0' then
      blta_fields <= "010";
    elsif qnan = '0' and snan = '0' and infa_i = '1' and infb_i = '1' and signa_i = '1' and signb_i = '1' then
      blta_fields <= "001";
    elsif qnan = '0' and snan = '0' and infa_i = '1' and infb_i = '0' and signa_i = '0' and signb_i = '0' then
      blta_fields <= "100";
    elsif qnan = '0' and snan = '0' and infa_i = '1' and infb_i = '0' and signa_i = '0' and signb_i = '1' then
      blta_fields <= "100";
    elsif qnan = '0' and snan = '0' and infa_i = '1' and infb_i = '0' and signa_i = '1' and signb_i = '0' then
      blta_fields <= "010";
    elsif qnan = '0' and snan = '0' and infa_i = '1' and infb_i = '0' and signa_i = '1' and signb_i = '1' then
      blta_fields <= "010";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '1' and signa_i = '0' and signb_i = '0' then
      blta_fields <= "010";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '1' and signa_i = '0' and signb_i = '1' then
      blta_fields <= "100";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '1' and signa_i = '1' and signb_i = '0' then
      blta_fields <= "010";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '1' and signa_i = '1' and signb_i = '1' then
      blta_fields <= "100";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '1' and signb_i = '0' and all_zero = '0' then
      blta_fields <= "010";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '0' and signb_i = '1' and all_zero = '0' then
      blta_fields <= "100";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and all_zero = '1' then
      blta_fields <= "001";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '0' and signb_i = '0' and exp_eq = '0' and exp_gt = '1' and exp_lt = '0' then
      blta_fields <= "100";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '0' and signb_i = '0' and exp_eq = '0' and exp_gt = '0' and exp_lt = '1' then
      blta_fields <= "010";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '1' and signb_i = '1' and exp_eq = '0' and exp_gt = '1' and exp_lt = '0' then
      blta_fields <= "010";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '1' and signb_i = '1' and exp_eq = '0' and exp_gt = '0' and exp_lt = '1' then
      blta_fields <= "100";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '0' and signb_i = '0' and exp_eq = '1' and exp_gt = '0' and exp_lt = '0' and fract_eq = '0' and fract_gt = '1' and fract_lt = '0' then
      blta_fields <= "100";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '0' and signb_i = '0' and exp_eq = '1' and exp_gt = '0' and exp_lt = '0' and fract_eq = '0' and fract_gt = '0' and fract_lt = '1' then
      blta_fields <= "010";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '1' and signb_i = '1' and exp_eq = '1' and exp_gt = '0' and exp_lt = '0' and fract_eq = '0' and fract_gt = '1' and fract_lt = '0' then
      blta_fields <= "010";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '1' and signb_i = '1' and exp_eq = '1' and exp_gt = '0' and exp_lt = '0' and fract_eq = '0' and fract_gt = '0' and fract_lt = '1' then
      blta_fields <= "100";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '0' and signb_i = '0' and exp_eq = '1' and exp_gt = '0' and exp_lt = '0' and fract_eq = '1' and fract_gt = '0' and fract_lt = '0' then
      blta_fields <= "001";
    elsif qnan = '0' and snan = '0' and infa_i = '0' and infb_i = '0' and signa_i = '1' and signb_i = '1' and exp_eq = '1' and exp_gt = '0' and exp_lt = '0' and fract_eq = '1' and fract_gt = '0' and fract_lt = '0' then
      blta_fields <= "001";
    else
      blta_fields <= "000";
    end if;
  end process p_compare_operands;

  cmp_flag <= ((unordered_cmp_bit_i and anan) or generic_cmp_flag);

  -- Decode the ordered relation selected by the low three opcode bits.
  p_generic_cmp_flag : process (all)
  begin
    case generic_cmp_opc_i is
      when GENERIC_SFEQ =>
        generic_cmp_flag <= aeqb;
      when GENERIC_SFNE =>
        generic_cmp_flag <= (not aeqb);
      when GENERIC_SFGT =>
        generic_cmp_flag <= (blta and (not aeqb));
      when GENERIC_SFGE =>
        generic_cmp_flag <= (blta or aeqb);
      when GENERIC_SFLT =>
        generic_cmp_flag <= (altb and (not aeqb));
      when GENERIC_SFLE =>
        generic_cmp_flag <= (altb or aeqb);
      when others =>
        generic_cmp_flag <= '0';
    end case;
  end process p_generic_cmp_flag;

  addsub_agtb_o <= (exp_gt or (exp_eq and fract_gt));
  addsub_aeqb_o <= (exp_eq and fract_eq);
  cmp_flag_o <= cmp_flag;
  inv_o <= inv_cmp;
  inf_o <= (infa_i or infb_i);
  ready_o <= fpu_op_is_comp_i;
end architecture rtl;
