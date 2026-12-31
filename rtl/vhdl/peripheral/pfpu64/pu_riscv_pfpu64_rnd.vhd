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
--              Final rounding and exception flags                            --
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

-- Round a normalized product or quotient once, including underflow at the normal boundary.
package pu_riscv_pfpu64_rnd_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Pack binary64 fields or select the narrow result encoder.
  function fp_encode (
    -- The exponent is already biased and the fraction excludes the implicit bit.
    fmt      : fp_format_t;
    polarity : std_logic;
    biased   : natural;
    fraction : unsigned(51 downto 0)
  ) return fp_bits_t;

  -- Round the aligned magnitude to the requested format.
  function fp_pack (
    -- Retain the signed scale and effective rounding mode until the final encoding.
    aligned  : fp_wide_t;
    adjusted : integer;
    tiny     : boolean;
    polarity : std_logic;
    mode     : fp_mode_t;
    fmt      : fp_format_t
  ) return fp_result_t;
  -- Normalize and round the retained magnitude to the requested format.
  function fp_pack (
    -- Retain the signed scale and effective rounding mode until the final encoding.
    value    : fp_wide_t;
    exponent : integer;
    polarity : std_logic;
    mode     : fp_mode_t;
    fmt      : fp_format_t
  ) return fp_result_t;
end package pu_riscv_pfpu64_rnd_pkg;

-- Implement the datapath operations declared above.
package body pu_riscv_pfpu64_rnd_pkg is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Assemble the sign, exponent and stored fraction into a register payload.
  function fp_encode (
    -- The exponent is already biased and the fraction excludes the implicit bit.
    fmt      : fp_format_t;
    polarity : std_logic;
    biased   : natural;
    fraction : unsigned(51 downto 0)
  ) return fp_bits_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Only the fields occupied by the target format replace these ones.
    variable bits : fp_bits_t := (others => '1');
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if fmt = "01" then
      bits := polarity & std_logic_vector(to_unsigned(biased, 11)) & std_logic_vector(fraction);
    else
      bits := fp_encode_narrow(fmt, polarity, biased, fraction);
    end if;
    return bits;
  end function fp_encode;

  -- The exponent describes bit 124. Normalize once after cancellation or
  -- product carry, then round the exact value directly to the target format.
  function fp_pack (
    -- Retain the signed scale and effective rounding mode until the final encoding.
    aligned  : fp_wide_t;
    adjusted : integer;
    tiny     : boolean;
    polarity : std_logic;
    mode     : fp_mode_t;
    fmt      : fp_format_t
  ) return fp_result_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Track normalization, rounding carry and tininess after rounding.
    variable result_bits   : fp_result_t                 := (others => '0');
    variable unbiased      : integer range -8192 to 8191 := adjusted;
    variable biased        : integer range 0 to 2047     := 0;
    variable fraction_bits : natural range 10 to 52;
    variable bias          : natural range 15 to 1023;
    -- Keep the carry above the destination fraction until encoding.
    variable rounded : fp_wide_t;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    bias          := fp_bias(fmt);
    fraction_bits := fp_fraction_bits(fmt);
    if aligned = 0 then
      result_bits(63 downto 0) := fp_encode(fmt, polarity, 0, (others => '0'));
      return result_bits;
    end if;
    rounded := fp_round(aligned, polarity, mode);
    if rounded(fraction_bits + 1) = '1' then
      rounded  := shift_right(rounded, 1);
      unbiased := unbiased + 1;
    end if;
    if unbiased > bias then
      result_bits(66) := '1';
      result_bits(64) := '1';
      if mode = "001" or (mode = "010" and polarity = '0') or (mode = "011" and polarity = '1') then
        result_bits(63 downto 0) := fp_encode(fmt, polarity, bias * 2, (others => '1'));
      else
        result_bits(63 downto 0) := fp_encode(fmt, polarity, bias * 2 + 1, (others => '0'));
      end if;
    else
      if rounded(fraction_bits) = '1' then
        biased := unbiased + bias;
      end if;
      if aligned(1 downto 0) /= 0 then
        result_bits(64) := '1';
        if tiny then
          result_bits(65) := '1';
        end if;
      end if;
      result_bits(63 downto 0) := fp_encode(fmt, polarity, biased, rounded(51 downto 0));
    end if;
    return result_bits;
  end function fp_pack;

  -- The exponent describes bit 124. Normalize once after cancellation or
  -- product carry, then round the exact value directly to the target format.
  function fp_pack (
    -- Retain the signed scale and effective rounding mode until the final encoding.
    value    : fp_wide_t;
    exponent : integer;
    polarity : std_logic;
    mode     : fp_mode_t;
    fmt      : fp_format_t
  ) return fp_result_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Track normalization, rounding carry and tininess after rounding.
    variable result_bits   : fp_result_t            := (others => '0');
    variable leading       : natural range 0 to 127 := 0;
    variable unbiased      : integer range -8192 to 8191;
    variable fraction_bits : natural range 10 to 52;
    variable bias          : natural range 15 to 1023;
    variable aligned       : fp_wide_t;
    variable rounded       : fp_wide_t;
    variable tiny          : boolean;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    bias          := fp_bias(fmt);
    fraction_bits := fp_fraction_bits(fmt);
    if value = 0 then
      result_bits(63 downto 0) := fp_encode(fmt, polarity, 0, (others => '0'));
      return result_bits;
    end if;
    for index in 0 to 127 loop
      if value(index) = '1' then
        leading := index;
      end if;
    end loop;
    unbiased := exponent + leading - 124;
    aligned  := fp_normalize(value, 127 - leading);
    aligned  := fp_jam(aligned, 125 - fraction_bits);
    tiny     := unbiased < -bias;
    if unbiased < 1 - bias then
      if unbiased = -bias then
        rounded := fp_round(aligned, polarity, mode);
        tiny    := rounded(fraction_bits + 1) = '0';
      end if;
      aligned  := fp_jam(aligned, 1 - bias - unbiased);
      unbiased := 1 - bias;
    end if;
    return fp_pack(aligned, unbiased, tiny, polarity, mode, fmt);
  end function fp_pack;

end package body pu_riscv_pfpu64_rnd_pkg;
