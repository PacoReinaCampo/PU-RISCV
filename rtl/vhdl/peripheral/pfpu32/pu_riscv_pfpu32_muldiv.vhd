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
--              Division and square root request preparation                  --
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

-- Build the iterative request including the exponent parity needed by square root.
package pu_riscv_pfpu32_muldiv_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Set up division or square root for the shared digit recurrence.
  function fp_div_root (
    -- The root selector chooses the unary operation on the left operand.
    lhs  : fp_parts_t;
    rhs  : fp_parts_t;
    root : boolean
  ) return fp_plan_t;
end package pu_riscv_pfpu32_muldiv_pkg;

-- Implement the datapath operations declared above.
package body pu_riscv_pfpu32_muldiv_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Scale the quotient or square root before generating the digits.
  function fp_div_root (
    -- Use the normalized significands and unbiased exponents.
    lhs  : fp_parts_t;
    rhs  : fp_parts_t;
    root : boolean
  ) return fp_plan_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Keep the iterative request and its rounding controls in a single record.
    variable plan : fp_plan_t := FP_IDLE;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    plan.round_en    := true;
    plan.iterate     := true;
    plan.root        := root;
    plan.numerator   := lhs.mantissa;
    plan.denominator := rhs.mantissa;
    plan.odd         := lhs.exponent mod 2 = 1;
    if root then
      plan.exponent := (lhs.exponent - (lhs.exponent mod 2)) / 2;
    else
      plan.exponent := lhs.exponent - rhs.exponent;
      plan.polarity := lhs.polarity xor rhs.polarity;
    end if;
    return plan;
  end function fp_div_root;

end package body pu_riscv_pfpu32_muldiv_pkg;
