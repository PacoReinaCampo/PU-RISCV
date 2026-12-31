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
--              Significand alignment and cancellation                        --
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

-- Align the exact significands and apply the sign rule for exact cancellation.
package pu_riscv_pfpu32_addsub_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Sum two signed, scaled magnitudes before rounding.
  function fp_accumulate (
    -- The exponent pair gives the relative shift. The mode determines the sign of exact zero.
    first           : fp_wide_t;
    second          : fp_wide_t;
    first_exponent  : integer;
    second_exponent : integer;
    first_sign      : std_logic;
    other_sign      : std_logic;
    mode            : fp_mode_t
  ) return fp_plan_t;
end package pu_riscv_pfpu32_addsub_pkg;

-- Implement the datapath operations declared above.
package body pu_riscv_pfpu32_addsub_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Align the operand of lower weight with sticky information.
  function fp_accumulate (
    -- Each term carries an independent magnitude, exponent and polarity.
    first           : fp_wide_t;
    second          : fp_wide_t;
    first_exponent  : integer;
    second_exponent : integer;
    first_sign      : std_logic;
    other_sign      : std_logic;
    mode            : fp_mode_t
  ) return fp_plan_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Retain both magnitudes and saturate the shift distance at the accumulator width.
    variable magnitude       : fp_wide_t                   := first;
    variable other_magnitude : fp_wide_t                   := second;
    variable exponent        : integer range -8192 to 8191 := first_exponent;
    variable other_exponent  : integer range -8192 to 8191 := second_exponent;
    variable terms           : fp_plan_t;
    variable distance        : natural;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if magnitude = 0 then
      exponent := other_exponent;
    elsif other_magnitude = 0 then
      other_exponent := exponent;
    end if;
    terms             := fp_pending(first, maximum(exponent, other_exponent), first_sign);
    terms.addend      := second;
    terms.subtract    := first_sign /= other_sign;
    terms.shift_first := exponent < other_exponent;
    distance          := abs (exponent - other_exponent);
    if distance >= 128 then
      terms.distance := 128;
    else
      terms.distance := distance;
    end if;
    return terms;
  end function fp_accumulate;

end package body pu_riscv_pfpu32_addsub_pkg;
