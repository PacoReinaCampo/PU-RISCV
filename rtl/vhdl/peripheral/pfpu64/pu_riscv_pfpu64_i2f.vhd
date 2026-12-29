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

-- Normalize the signed integer magnitude for floating-point conversion.
entity pu_riscv_pfpu64_i2f is
  port (
    -- Pass the integer operand and pipeline controls to the normalization stage.
    clk : in std_logic;
    rst : in std_logic;
    flush_i : in std_logic;
    adv_i : in std_logic;
    start_i : in std_logic;
    opa_i : in std_logic_vector(63 downto 0);
    i2f_rdy_o : out std_logic;
    i2f_sign_o : out std_logic;
    i2f_shr_o : out std_logic_vector(3 downto 0);
    i2f_exp8shr_o : out std_logic_vector(7 downto 0);
    i2f_shl_o : out std_logic_vector(4 downto 0);
    i2f_exp8shl_o : out std_logic_vector(7 downto 0);
    i2f_exp8sh0_o : out std_logic_vector(7 downto 0);
    i2f_fract64_o : out std_logic_vector(63 downto 0)
  );
end entity pu_riscv_pfpu64_i2f;

-- Extract the sign and normalize the unsigned magnitude for rounding.
architecture rtl of pu_riscv_pfpu64_i2f is
  -- Represent the signed input as a sign bit and an unsigned magnitude.
  signal s1t_signa : std_logic;
  signal s1t_fract64 : std_logic_vector(63 downto 0);
  signal s1t_shrx : std_logic_vector(3 downto 0);
  signal s1t_shlx : std_logic_vector(4 downto 0);
begin
  s1t_signa <= opa_i(63);
  s1t_fract64 <= std_logic_vector(unsigned(std_logic_vector'((opa_i xor std_logic_vector'(0 to 63 => s1t_signa)))) + unsigned(std_logic_vector'(("000000000000000000000000000000000000000000000000000000000000000" & s1t_signa))));

  -- Determine the right shift needed to align the hidden bit.
  -- The source covers only magnitudes below 2**32. Larger magnitudes
  -- retain the prior shift count because no source case item matches.
  p_s1t_shrx : process (all)
  begin
    if std_match(s1t_fract64(63 downto 24), "000000000000000000000000000000001-------") then
      s1t_shrx <= "1000";
    elsif std_match(s1t_fract64(63 downto 24), "0000000000000000000000000000000001------") then
      s1t_shrx <= "0111";
    elsif std_match(s1t_fract64(63 downto 24), "00000000000000000000000000000000001-----") then
      s1t_shrx <= "0110";
    elsif std_match(s1t_fract64(63 downto 24), "000000000000000000000000000000000001----") then
      s1t_shrx <= "0101";
    elsif std_match(s1t_fract64(63 downto 24), "0000000000000000000000000000000000001---") then
      s1t_shrx <= "0100";
    elsif std_match(s1t_fract64(63 downto 24), "00000000000000000000000000000000000001--") then
      s1t_shrx <= "0011";
    elsif std_match(s1t_fract64(63 downto 24), "000000000000000000000000000000000000001-") then
      s1t_shrx <= "0010";
    elsif std_match(s1t_fract64(63 downto 24), "0000000000000000000000000000000000000001") then
      s1t_shrx <= "0001";
    elsif std_match(s1t_fract64(63 downto 24), "0000000000000000000000000000000000000000") then
      s1t_shrx <= "0000";
    end if;
  end process p_s1t_shrx;

  -- Determine the left shift needed to normalize small magnitudes.
  p_s1t_shlx : process (all)
  begin
    if std_match(s1t_fract64(23 downto 0), "1-----------------------") then
      s1t_shlx <= "00000";
    elsif std_match(s1t_fract64(23 downto 0), "01----------------------") then
      s1t_shlx <= "00001";
    elsif std_match(s1t_fract64(23 downto 0), "001---------------------") then
      s1t_shlx <= "00010";
    elsif std_match(s1t_fract64(23 downto 0), "0001--------------------") then
      s1t_shlx <= "00011";
    elsif std_match(s1t_fract64(23 downto 0), "00001-------------------") then
      s1t_shlx <= "00100";
    elsif std_match(s1t_fract64(23 downto 0), "000001------------------") then
      s1t_shlx <= "00101";
    elsif std_match(s1t_fract64(23 downto 0), "0000001-----------------") then
      s1t_shlx <= "00110";
    elsif std_match(s1t_fract64(23 downto 0), "00000001----------------") then
      s1t_shlx <= "00111";
    elsif std_match(s1t_fract64(23 downto 0), "000000001---------------") then
      s1t_shlx <= "01000";
    elsif std_match(s1t_fract64(23 downto 0), "0000000001--------------") then
      s1t_shlx <= "01001";
    elsif std_match(s1t_fract64(23 downto 0), "00000000001-------------") then
      s1t_shlx <= "01010";
    elsif std_match(s1t_fract64(23 downto 0), "000000000001------------") then
      s1t_shlx <= "01011";
    elsif std_match(s1t_fract64(23 downto 0), "0000000000001-----------") then
      s1t_shlx <= "01100";
    elsif std_match(s1t_fract64(23 downto 0), "00000000000001----------") then
      s1t_shlx <= "01101";
    elsif std_match(s1t_fract64(23 downto 0), "000000000000001---------") then
      s1t_shlx <= "01110";
    elsif std_match(s1t_fract64(23 downto 0), "0000000000000001--------") then
      s1t_shlx <= "01111";
    elsif std_match(s1t_fract64(23 downto 0), "00000000000000001-------") then
      s1t_shlx <= "10000";
    elsif std_match(s1t_fract64(23 downto 0), "000000000000000001------") then
      s1t_shlx <= "10001";
    elsif std_match(s1t_fract64(23 downto 0), "0000000000000000001-----") then
      s1t_shlx <= "10010";
    elsif std_match(s1t_fract64(23 downto 0), "00000000000000000001----") then
      s1t_shlx <= "10011";
    elsif std_match(s1t_fract64(23 downto 0), "000000000000000000001---") then
      s1t_shlx <= "10100";
    elsif std_match(s1t_fract64(23 downto 0), "0000000000000000000001--") then
      s1t_shlx <= "10101";
    elsif std_match(s1t_fract64(23 downto 0), "00000000000000000000001-") then
      s1t_shlx <= "10110";
    elsif std_match(s1t_fract64(23 downto 0), "000000000000000000000001") then
      s1t_shlx <= "10111";
    elsif std_match(s1t_fract64(23 downto 0), "000000000000000000000000") then
      s1t_shlx <= "00000";
    end if;
  end process p_s1t_shlx;

  -- Capture the sign, magnitude and candidate biased exponents.
  p_i2f_sign_o : process (clk)
  begin
    if rising_edge(clk) then
      if adv_i = '1' then
        i2f_sign_o <= s1t_signa;
        i2f_shr_o <= s1t_shrx;
        i2f_exp8shr_o <= std_logic_vector(unsigned'("10010110") + unsigned(std_logic_vector'(("0000" & s1t_shrx))));
        i2f_shl_o <= s1t_shlx;
        i2f_exp8shl_o <= std_logic_vector(unsigned'("10010110") - unsigned(std_logic_vector'(("000" & s1t_shlx))));
        i2f_exp8sh0_o <= (std_logic_vector'(0 to 7 => s1t_fract64(23)) and "10010110");
        i2f_fract64_o <= s1t_fract64;
      end if;
    end if;
  end process p_i2f_sign_o;

  -- Invalidate pending conversion work on a pipeline flush.
  p_i2f_rdy_o : process (clk, rst)
  begin
    if rst = '1' then
      i2f_rdy_o <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        i2f_rdy_o <= '0';
      elsif adv_i = '1' then
        i2f_rdy_o <= start_i;
      end if;
    end if;
  end process p_i2f_rdy_o;

end architecture rtl;
