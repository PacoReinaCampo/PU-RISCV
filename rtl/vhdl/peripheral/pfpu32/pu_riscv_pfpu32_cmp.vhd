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
--              Half and single precision classification                      --
--              PFPU32                                                        --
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

-- Classify boxed binary16 and binary32 inputs and normalize the subnormal significand.
package pu_riscv_pfpu32_cmp_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Return a normalized significand and the special-value classification.
  function fp_decode_narrow (
    -- Inspect the register encoding using the source precision.
    bits : fp_bits_t;
    fmt  : fp_format_t
  ) return fp_parts_t;
end package pu_riscv_pfpu32_cmp_pkg;

-- Implement the datapath operations declared above.
package body pu_riscv_pfpu32_cmp_pkg is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Replace malformed narrow boxes with the canonical quiet NaN before decoding.
  function fp_decode_narrow (
    -- Inspect the register encoding using the source precision.
    bits : fp_bits_t;
    fmt  : fp_format_t
  ) return fp_parts_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Normalize subnormals by shifting the significand and reducing the exponent.
    variable parts  : fp_parts_t;
    variable biased : natural range 0 to 2047;
    variable count  : natural range 0 to 52 := 0;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    parts.raw := bits;
    if (fmt = "00" and bits(63 downto 32) /= x"ffffffff") or
       (fmt = "10" and bits(63 downto 16) /= x"ffffffffffff") then
      parts.raw := fp_canonical_nan(fmt);
    end if;
    parts.mantissa := (others => '0');
    case fmt is
      when "10" =>
        parts.polarity               := parts.raw(15);
        biased                       := to_integer(unsigned(parts.raw(14 downto 10)));
        parts.mantissa(51 downto 42) := unsigned(parts.raw(9 downto 0));
      when others =>
        parts.polarity               := parts.raw(31);
        biased                       := to_integer(unsigned(parts.raw(30 downto 23)));
        parts.mantissa(51 downto 29) := unsigned(parts.raw(22 downto 0));
    end case;
    parts.zero      := biased = 0 and parts.mantissa = 0;
    parts.subnormal := biased = 0 and not parts.zero;
    parts.infinity  := biased = fp_bias(fmt) * 2 + 1 and parts.mantissa = 0;
    parts.nan       := biased = fp_bias(fmt) * 2 + 1 and parts.mantissa /= 0;
    parts.signaling := parts.nan and parts.mantissa(51) = '0';
    parts.exponent  := biased - fp_bias(fmt);
    if parts.zero then
      parts.exponent := -2048;
    elsif parts.subnormal then
      for index in 0 to 51 loop
        if parts.mantissa(index) = '1' then
          count := 52 - index;
        end if;
      end loop;
      parts.mantissa := fp_normalize(parts.mantissa, count);
      parts.exponent := 1 - fp_bias(fmt) - count;
    else
      parts.mantissa(52) := '1';
    end if;
    return parts;
  end function fp_decode_narrow;

end package body pu_riscv_pfpu32_cmp_pkg;
