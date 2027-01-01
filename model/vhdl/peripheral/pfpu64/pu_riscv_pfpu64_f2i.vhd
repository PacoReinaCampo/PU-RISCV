--------------------------------------------------------------------------------
--                                            __ _      _     _               --
--                                           / _(_)    | |   | |              --
--                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              --
--               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              --
--              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              --
--               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              --
--                  | |                                                       --
--                  |_|                                                       --
--                                                                            --
--                                                                            --
--              MPSoC-RISCV CPU                                               --
--              Floating-point to integer conversion                          --
--              PFPU64                                                        --
--                                                                            --
--------------------------------------------------------------------------------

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
  use work.pu_riscv_pfpu32_rnd_pkg.all;

-- Round and saturate W, WU, L and LU conversions, preserving RISC-V invalid precedence.
package pu_riscv_pfpu64_f2i_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Keep guard, sticky and the carry above bit 63 for both integer widths.
  function fp_integer_align (
    -- The unpacked operand provides the exponent and normalized significand.
    operand : fp_parts_t
  ) return fp_wide_t;
  -- Saturate before truncation and apply the original sign to the result.
  function fp_integer_finish (
    -- Compare the rounded magnitude against the requested integer range.
    operand : fp_parts_t;
    kind    : std_logic_vector(1 downto 0);
    rounded : fp_wide_t;
    inexact : boolean
  ) return fp_result_t;
  -- Return the rounded integer and the applicable exception flags.
  function fp_to_integer (
    -- The conversion kind specifies integer width and signedness.
    operand : fp_parts_t;
    kind    : std_logic_vector(1 downto 0);
    mode    : fp_mode_t
  ) return fp_result_t;
end package pu_riscv_pfpu64_f2i_pkg;

-- Implement the datapath operations declared above.
package body pu_riscv_pfpu64_f2i_pkg is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Align a normalized significand and preserve all discarded bits in sticky.
  function fp_integer_align (
    -- The unpacked operand provides the exponent and normalized significand.
    operand : fp_parts_t
  ) return fp_wide_t is
  begin
    if operand.exponent >= 64 then
      return (others => '0');
    end if;
    return fp_jam(shift_left(resize(operand.mantissa, 128), 72), 122 - operand.exponent);
  end function fp_integer_align;

  -- Evaluate overflow in parallel with the final sign conversion.
  function fp_integer_finish (
    -- Compare the rounded magnitude against the requested integer range.
    operand : fp_parts_t;
    kind    : std_logic_vector(1 downto 0);
    rounded : fp_wide_t;
    inexact : boolean
  ) return fp_result_t is
    -- Place exception flags above the converted integer.
    variable result_bits : fp_result_t := (others => '0');
    variable limit       : fp_wide_t   := (others => '0');
    variable converted   : unsigned(63 downto 0);

    -- Select the sign bit for a word or a doubleword conversion.
    variable sign_index : natural range 31 to 63 := 31;
    variable negative   : boolean;
    variable invalid    : boolean;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if kind(1) = '1' then
      sign_index := 63;
    end if;
    negative := operand.polarity = '1' and not operand.nan;
    if kind(0) = '0' then
      limit(sign_index) := '1';
      if not negative then
        limit := limit - 1;
      end if;
    elsif not negative then
      limit(sign_index + 1) := '1';
      limit                 := limit - 1;
    end if;
    invalid   := operand.nan or operand.infinity or operand.exponent >= 64;
    invalid   := invalid or rounded(64 downto 0) > limit(64 downto 0);
    converted := rounded(63 downto 0);
    if negative then
      converted := (not rounded(63 downto 0)) + 1;
    end if;
    if invalid then
      result_bits(68) := '1';
      converted       := limit(63 downto 0);
      if negative then
        converted := (not limit(63 downto 0)) + 1;
      end if;
    elsif inexact then
      result_bits(64) := '1';
    end if;
    result_bits(63 downto 0) := std_logic_vector(converted);
    if kind(1) = '0' then
      result_bits(63 downto 32) := (others => converted(31));
    end if;
    return result_bits;
  end function fp_integer_finish;

  -- Round before testing integer range. Invalid conversions saturate
  -- without also raising NX. Both W and WU results sign-extend to XLEN.
  function fp_to_integer (
    -- The conversion kind specifies integer width and signedness.
    operand : fp_parts_t;
    kind    : std_logic_vector(1 downto 0);
    mode    : fp_mode_t
  ) return fp_result_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Check integer range and saturation before applying the sign.
    variable scaled : fp_wide_t;
  begin
    scaled := fp_integer_align(operand);
    return fp_integer_finish(operand, kind, fp_round(scaled, operand.polarity, mode), scaled(1 downto 0) /= 0);
  end function fp_to_integer;

end package body pu_riscv_pfpu64_f2i_pkg;
