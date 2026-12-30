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
--              Double precision classification                               --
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
  use work.pu_riscv_pfpu32_cmp_pkg.all;

-- Use all eleven exponent bits and 52 fraction bits when classifying binary64.
package pu_riscv_pfpu64_cmp_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Decode a binary64 operand or dispatch a smaller format to the narrow decoder.
  function fp_decode (
    -- Inspect the register encoding using the source precision.
    bits : fp_bits_t;
    fmt  : fp_format_t
  ) return fp_parts_t;
end package pu_riscv_pfpu64_cmp_pkg;

-- Implement the datapath operations declared above.
package body pu_riscv_pfpu64_cmp_pkg is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Normalize finite magnitudes and retain the original special-value class.
  function fp_decode (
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
    if fmt /= "01" then
      return fp_decode_narrow(bits, fmt);
    end if;
    parts.raw       := bits;
    parts.polarity  := parts.raw(63);
    biased          := to_integer(unsigned(parts.raw(62 downto 52)));
    parts.mantissa  := '0' & unsigned(parts.raw(51 downto 0));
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
  end function fp_decode;

end package body pu_riscv_pfpu64_cmp_pkg;
