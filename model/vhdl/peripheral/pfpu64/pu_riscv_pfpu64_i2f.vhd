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
--              Integer sign and magnitude conversion                         --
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

-- Adapt the PFPU64 sign-mask conversion to signed and unsigned operands.
package pu_riscv_pfpu64_i2f_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Return the unsigned magnitude of a 64-bit integer.
  function fp_magnitude_64 (
    -- Negative indicates when a signed operand needs negation.
    operand  : std_logic_vector(63 downto 0);
    negative : std_logic
  ) return unsigned;
end package pu_riscv_pfpu64_i2f_pkg;

-- Implement the datapath operations declared above.
package body pu_riscv_pfpu64_i2f_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Negate at the source width to preserve the most negative magnitude.
  function fp_magnitude_64 (
    -- Pass the original integer bits and the decoded sign.
    operand  : std_logic_vector(63 downto 0);
    negative : std_logic
  ) return unsigned is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Conditional inversion and carry implement the two's complement operation.
    variable sign_mask : unsigned(63 downto 0);
    variable increment : unsigned(63 downto 0) := (others => '0');
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    sign_mask    := (others => negative);
    increment(0) := negative;
    return (unsigned(operand) xor sign_mask) + increment;
  end function fp_magnitude_64;

end package body pu_riscv_pfpu64_i2f_pkg;
