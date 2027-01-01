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
--              Half and single precision encoding                            --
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

-- Binary32 and binary16 encoding, shared guard and sticky rounding controls.
package pu_riscv_pfpu32_rnd_pkg is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- IEEE binary16/32/64 share a normalized 53-bit significand. The 128-bit
  -- accumulator retains the entire 106-bit product until the FMA rounds.

  subtype fp_bits_t is std_logic_vector(63 downto 0);

  -- The result carries five flags above the register payload.

  subtype fp_result_t is std_logic_vector(68 downto 0);

  -- The rounding field can select any supported static or dynamic mode.

  subtype fp_mode_t is std_logic_vector(2 downto 0);

  -- A wide accumulator preserves all significant product bits.

  subtype fp_wide_t is unsigned(127 downto 0);

  -- Two instruction bits select single, double or half precision.

  subtype fp_format_t is std_logic_vector(1 downto 0);

  -- Retain the original encoding, classification and normalized magnitude.

  type fp_parts_t is record
    -- The mantissa includes the implicit leading bit for normalized operands.
    raw       : fp_bits_t;
    polarity  : std_logic;
    exponent  : integer range -4096 to 4095;
    mantissa  : unsigned(52 downto 0);
    zero      : boolean;
    subnormal : boolean;
    infinity  : boolean;
    nan       : boolean;
    signaling : boolean;
  end record fp_parts_t;

  -- Keep the exact significand until the shared output rounder. Direct
  -- results bypass normalization for moves, comparisons and exceptions.

  type fp_plan_t is record
    -- The round and iterate controls select the valid fields of the pending result.
    -- Carry the second term to registered alignment and accumulation.
    addend      : fp_wide_t;
    distance    : natural range 0 to 128;
    shift_first : boolean;
    subtract    : boolean;
    direct      : fp_result_t;
    magnitude   : fp_wide_t;
    exponent    : integer range -8192 to 8191;
    polarity    : std_logic;
    round_en    : boolean;
    iterate     : boolean;
    root        : boolean;
    numerator   : unsigned(52 downto 0);
    denominator : unsigned(52 downto 0);
    odd         : boolean;
  end record fp_plan_t;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Clearing the request disables iteration and returns a zero payload with no flags.
  constant FP_IDLE : fp_plan_t := (addend => (others => '0'), distance => 0, shift_first => false, subtract => false, direct => (others => '0'), magnitude => (others => '0'), exponent => 0, polarity => '0', round_en => false, iterate => false, root => false, numerator => (others => '0'), denominator => (others => '0'), odd => false);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Return the stored fraction width for the selected precision.
  function fp_fraction_bits (
    -- Identify the number of stored significand bits.
    fmt : fp_format_t
  ) return natural;

  -- Return the offset used to encode a normal exponent.
  function fp_bias (
    -- Select the exponent bias by precision.
    fmt : fp_format_t
  ) return positive;

  -- Assemble a boxed binary16 or binary32 result.
  function fp_encode_narrow (
    -- The exponent is already biased and the fraction excludes the implicit bit.
    fmt      : fp_format_t;
    polarity : std_logic;
    biased   : natural;
    fraction : unsigned(51 downto 0)
  ) return fp_bits_t;

  -- Return a quiet NaN in the requested register format.
  function fp_canonical_nan (
    -- Use the format field of the result instruction.
    fmt : fp_format_t
  ) return fp_bits_t;

  -- Normalize 53-bit inputs and 128-bit intermediate results.
  function fp_normalize (
    -- Left shift the significand by the normalization count.
    value    : unsigned;
    distance : natural
  ) return unsigned;

  -- Fold every nonzero discarded bit into the sticky bit.
  function fp_jam (
    -- The shift distance is the exponent difference.
    value    : fp_wide_t;
    distance : natural
  ) return fp_wide_t;

  -- Apply one rounding decision at the retained precision.
  function fp_round (
    -- The retained magnitude includes guard and sticky information.
    value    : fp_wide_t;
    polarity : std_logic;
    mode     : fp_mode_t
  ) return fp_wide_t;

  -- Construct a bypass result containing the flags and register payload.
  function fp_direct (
    -- Bypass normalization for an already assembled payload.
    value : fp_result_t
  ) return fp_plan_t;

  -- Construct an unrounded finite result.
  function fp_pending (
    -- Represent the exact value with a magnitude, scale and sign.
    magnitude : fp_wide_t;
    exponent  : integer;
    polarity  : std_logic
  ) return fp_plan_t;
end package pu_riscv_pfpu32_rnd_pkg;

-- Implement the datapath operations declared above.
package body pu_riscv_pfpu32_rnd_pkg is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ignore the implicit leading bit when counting stored bits.
  function fp_fraction_bits (
    -- Identify the number of stored significand bits.
    fmt : fp_format_t
  ) return natural is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    case fmt is
      when "01" => return 52;
      when "10" => return 10;
      when others => return 23;
    end case;
  end function fp_fraction_bits;

  -- Select the bias used by the target exponent field.
  function fp_bias (
    -- Select the exponent bias by precision.
    fmt : fp_format_t
  ) return positive is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    case fmt is
      when "01" => return 1023;
      when "10" => return 15;
      when others => return 127;
    end case;
  end function fp_bias;

  -- Keep all bits above the narrow encoding set for NaN boxing.
  function fp_encode_narrow (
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
    case fmt is
      when "10" =>
        bits(15 downto 0) := polarity & std_logic_vector(to_unsigned(biased, 5)) & std_logic_vector(fraction(9 downto 0));
      when others =>
        bits(31 downto 0) := polarity & std_logic_vector(to_unsigned(biased, 8)) & std_logic_vector(fraction(22 downto 0));
    end case;
    return bits;
  end function fp_encode_narrow;

  -- Return the boxed canonical quiet NaN for the target precision.
  function fp_canonical_nan (
    -- Use the format field of the result instruction.
    fmt : fp_format_t
  ) return fp_bits_t is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    case fmt is
      when "01" => return x"7ff8000000000000";
      when "10" => return x"ffffffffffff7e00";
      when others => return x"ffffffff7fc00000";
    end case;
  end function fp_canonical_nan;

  -- Normalize 53-bit inputs and 128-bit intermediate results.
  function fp_normalize (
    -- The shift count selects binary stages from 64 bits down to one bit.
    value    : unsigned;
    distance : natural
  ) return unsigned is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Fixed powers of two keep each stage a bank of two-input selectors.
    variable shifted  : unsigned(value'range) := value;
    variable controls : unsigned(6 downto 0);
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    controls := to_unsigned(distance, controls'length);
    for stage in controls'range loop
      if controls(stage) = '1' then
        shifted := shift_left(shifted, 2 ** stage);
      end if;
    end loop;
    return shifted;
  end function fp_normalize;

  -- Accumulate discarded bits at each stage without a reverse shifter.
  function fp_jam (
    -- The shift distance is the exponent difference.
    value    : fp_wide_t;
    distance : natural
  ) return fp_wide_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Preserve bits shifted out at every stage in a single sticky flag.
    variable shifted  : fp_wide_t := value;
    variable controls : unsigned(6 downto 0);
    variable sticky   : std_logic := '0';
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if distance >= value'length then
      shifted := (others => '0');
      sticky  := or value;
    else
      controls := to_unsigned(distance, controls'length);
      for stage in controls'range loop
        if controls(stage) = '1' then
          sticky  := sticky or (or shifted((2 ** stage) - 1 downto 0));
          shifted := shift_right(shifted, 2 ** stage);
        end if;
      end loop;
    end if;
    shifted(0) := shifted(0) or sticky;
    return shifted;
  end function fp_jam;

  -- The low two bits are the guard bit and the accumulated sticky bit.
  function fp_round (
    -- The retained magnitude includes guard and sticky information.
    value    : fp_wide_t;
    polarity : std_logic;
    mode     : fp_mode_t
  ) return fp_wide_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Decide the rounding increment from the sign, mode and discarded bits.
    variable rounded   : fp_wide_t;
    variable increment : boolean := false;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    rounded := shift_right(value, 2);
    case mode is
      when "000" => increment := value(1) = '1' and (value(0) = '1' or value(2) = '1');
      when "010" => increment := polarity = '1' and value(1 downto 0) /= 0;
      when "011" => increment := polarity = '0' and value(1 downto 0) /= 0;
      when "100" => increment := value(1) = '1';
      when others => null;
    end case;
    if increment then
      rounded := rounded + 1;
    end if;
    return rounded;
  end function fp_round;

  -- Select a direct register value without modifying its payload.
  function fp_direct (
    -- Bypass normalization for an already assembled payload.
    value : fp_result_t
  ) return fp_plan_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- An idle request bypasses the iterative unit and the rounder.
    variable plan : fp_plan_t := FP_IDLE;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    plan.direct := value;
    return plan;
  end function fp_direct;

  -- Carry one exact value to the single physical rounding stage.
  function fp_pending (
    -- Use the retained magnitude and exponent without intermediate rounding.
    magnitude : fp_wide_t;
    exponent  : integer;
    polarity  : std_logic
  ) return fp_plan_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Enable the rounder for this finite result.
    variable plan : fp_plan_t := FP_IDLE;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    plan.round_en  := true;
    plan.magnitude := magnitude;
    plan.exponent  := exponent;
    plan.polarity  := polarity;
    return plan;
  end function fp_pending;

end package body pu_riscv_pfpu32_rnd_pkg;
