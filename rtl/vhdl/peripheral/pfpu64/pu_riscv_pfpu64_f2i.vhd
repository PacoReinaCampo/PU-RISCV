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

-- Compute shifts and overflow for floating-point to integer conversion.
entity pu_riscv_pfpu64_f2i is
  port (
    -- Pass the floating-point input and conversion controls to the integer alignment stage.
    clk : in std_logic;
    rst : in std_logic;
    flush_i : in std_logic;
    adv_i : in std_logic;
    start_i : in std_logic;
    signa_i : in std_logic;
    exp10a_i : in std_logic_vector(9 downto 0);
    fract24a_i : in std_logic_vector(23 downto 0);
    snan_i : in std_logic;
    qnan_i : in std_logic;
    f2i_rdy_o : out std_logic;
    f2i_sign_o : out std_logic;
    f2i_int24_o : out std_logic_vector(23 downto 0);
    f2i_shr_o : out std_logic_vector(4 downto 0);
    f2i_shl_o : out std_logic_vector(3 downto 0);
    f2i_ovf_o : out std_logic;
    f2i_snan_o : out std_logic
  );
end entity pu_riscv_pfpu64_f2i;

-- Calculate the shift distance and overflow condition for integer conversion.
architecture rtl of pu_riscv_pfpu64_f2i is
  -- Track the exponent offset and derive candidate shifts.
  signal s1t_exp10m : std_logic_vector(9 downto 0);
  signal s1t_shr_t : std_logic_vector(9 downto 0);
  signal s1t_shr : std_logic_vector(4 downto 0);
  signal s1t_shl : std_logic_vector(3 downto 0);
  signal s1t_is_shl_gt8 : std_logic;
  signal s1t_is_shl_eq8 : std_logic;
  signal s1t_is_shl_ovf : std_logic;
begin
  s1t_exp10m <= std_logic_vector(unsigned(exp10a_i) - unsigned'("0010010110"));
  s1t_shr_t <= (std_logic_vector'(0 to 9 => s1t_exp10m(9)) and std_logic_vector(unsigned'("0010010110") - unsigned(exp10a_i)));
  s1t_shr <= (s1t_shr_t(4 downto 0) or std_logic_vector'(0 to 4 => (or s1t_shr_t(9 downto 5))));
  s1t_shl <= (std_logic_vector'(0 to 3 => (not s1t_exp10m(9))) and (s1t_exp10m(3 downto 0) or std_logic_vector'(0 to 3 => (or s1t_exp10m(9 downto 4)))));
  s1t_is_shl_gt8 <= (s1t_shl(3) and (or s1t_shl(2 downto 0)));
  s1t_is_shl_eq8 <= (s1t_shl(3) and (not (or s1t_shl(2 downto 0))));
  s1t_is_shl_ovf <= ((s1t_is_shl_gt8 or (s1t_is_shl_eq8 and (not signa_i))) or ((s1t_is_shl_eq8 and signa_i) and (or fract24a_i(22 downto 0))));

  -- Register the magnitude, shift counts and conversion exceptions.
  p_f2i_snan_o : process (clk)
  begin
    if rising_edge(clk) then
      if adv_i = '1' then
        f2i_snan_o <= snan_i;
        f2i_sign_o <= (signa_i and (not (qnan_i or snan_i)));
        f2i_int24_o <= fract24a_i;
        f2i_shr_o <= s1t_shr;
        f2i_shl_o <= s1t_shl;
        f2i_ovf_o <= s1t_is_shl_ovf;
      end if;
    end if;
  end process p_f2i_snan_o;

  -- Advance validity only when the conversion stage can progress.
  p_f2i_rdy_o : process (clk, rst)
  begin
    if rst = '1' then
      f2i_rdy_o <= '0';
    elsif rising_edge(clk) then
      if flush_i = '1' then
        f2i_rdy_o <= '0';
      elsif adv_i = '1' then
        f2i_rdy_o <= start_i;
      end if;
    end if;
  end process p_f2i_rdy_o;

end architecture rtl;
