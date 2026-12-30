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
--              Full product and fused addition                               --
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
  use work.pu_riscv_pfpu32_addsub_pkg.all;

-- Retain the complete 106-bit product until cancellation against the third operand.
package pu_riscv_pfpu64_addsub_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Prepare a sum, product or fused operation for the shared accumulator.
  function fp_addend (
    -- Product and fused select the terms to combine before rounding.
    lhs      : fp_parts_t;
    rhs      : fp_parts_t;
    addend   : fp_parts_t;
    product  : boolean;
    fused    : boolean;
    polarity : std_logic;
    mode     : fp_mode_t
  ) return fp_plan_t;
end package pu_riscv_pfpu64_addsub_pkg;

-- Implement the datapath operations declared above.
package body pu_riscv_pfpu64_addsub_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Weight the full product and the aligned addend for one rounding decision.
  function fp_addend (
    -- A fused operation uses all three decoded operands.
    lhs      : fp_parts_t;
    rhs      : fp_parts_t;
    addend   : fp_parts_t;
    product  : boolean;
    fused    : boolean;
    polarity : std_logic;
    mode     : fp_mode_t
  ) return fp_plan_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The widened operands retain guard information across cancellation.
    variable magnitude       : fp_wide_t;
    variable other_magnitude : fp_wide_t;
    variable exponent        : integer range -8192 to 8191;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if product then
      -- Retain the product carry when synthesis lowers this unsigned
      -- multiplication to a signed resize with a dedicated sign bit.
      magnitude := shift_left(resize(('0' & lhs.mantissa) * rhs.mantissa, 128), 20);
      exponent  := lhs.exponent + rhs.exponent;
      if not fused then
        return fp_pending(magnitude, exponent, polarity);
      end if;
    else
      magnitude := shift_left(resize(lhs.mantissa, 128), 72);
      exponent  := lhs.exponent;
    end if;
    other_magnitude := shift_left(resize(addend.mantissa, 128), 72);

    return fp_accumulate(magnitude, other_magnitude, exponent, addend.exponent, polarity, addend.polarity, mode);
  end function fp_addend;

end package body pu_riscv_pfpu64_addsub_pkg;
