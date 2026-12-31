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
--              VHDL types and conversion functions                           --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2017-2018 by the author(s)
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
  use ieee.math_real.all;

-- Shared unconstrained array types and logic reduction helpers.
package vhdl_pkg is

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Nested vectors with independent bounds at each level.

  type std_logic_matrix_t is array (natural range <>) of std_logic_vector;

  -- Single index for elements of type std_logic_matrix.

  type std_logic_3array_t is array (natural range <>) of std_logic_matrix_t;

  -- Single index for elements of type std_logic_3array.

  type std_logic_4array_t is array (natural range <>) of std_logic_3array_t;

  -- Single index for elements of type std_logic_4array.

  type std_logic_5array_t is array (natural range <>) of std_logic_4array_t;

  -- Single index for elements of type std_logic_5array.

  type std_logic_6array_t is array (natural range <>) of std_logic_5array_t;

  -- Single index for elements of type std_logic_6array.

  type std_logic_7array_t is array (natural range <>) of std_logic_6array_t;

  -- Single index for elements of type std_logic_7array.

  type std_logic_8array_t is array (natural range <>) of std_logic_7array_t;

  -- Single index for elements of type std_logic_8array.

  type std_logic_9array_t is array (natural range <>) of std_logic_8array_t;

  -- Two-dimensional indices select a scalar, vector or nested array.

  type xy_std_logic_t is array (natural range <>, natural range <>) of std_logic;

  -- Two independent indices for elements of type std_logic_vector.

  type xy_std_logic_vector_t is array (natural range <>, natural range <>) of std_logic_vector;

  -- Two independent indices for elements of type std_logic_matrix.

  type xy_std_logic_matrix_t is array (natural range <>, natural range <>) of std_logic_matrix_t;

  -- Two independent indices for elements of type std_logic_3array.

  type xy_std_logic_3array_t is array (natural range <>, natural range <>) of std_logic_3array_t;

  -- Two independent indices for elements of type std_logic_4array.

  type xy_std_logic_4array_t is array (natural range <>, natural range <>) of std_logic_4array_t;

  -- Two independent indices for elements of type std_logic_5array.

  type xy_std_logic_5array_t is array (natural range <>, natural range <>) of std_logic_5array_t;

  -- Two independent indices for elements of type std_logic_6array.

  type xy_std_logic_6array_t is array (natural range <>, natural range <>) of std_logic_6array_t;

  -- Two independent indices for elements of type std_logic_7array.

  type xy_std_logic_7array_t is array (natural range <>, natural range <>) of std_logic_7array_t;

  -- Two independent indices for elements of type std_logic_8array.

  type xy_std_logic_8array_t is array (natural range <>, natural range <>) of std_logic_8array_t;

  -- Two independent indices for elements of type std_logic_9array.

  type xy_std_logic_9array_t is array (natural range <>, natural range <>) of std_logic_9array_t;

  -- Three-dimensional indices select a scalar, vector or nested array.

  type xyz_std_logic_t is array (natural range <>, natural range <>, natural range <>) of std_logic;

  -- Three independent indices for elements of type std_logic_vector.

  type xyz_std_logic_vector_t is array (natural range <>, natural range <>, natural range <>) of std_logic_vector;

  -- Three independent indices for elements of type std_logic_matrix.

  type xyz_std_logic_matrix_t is array (natural range <>, natural range <>, natural range <>) of std_logic_matrix_t;

  -- Three independent indices for elements of type std_logic_3array.

  type xyz_std_logic_3array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_3array_t;

  -- Three independent indices for elements of type std_logic_4array.

  type xyz_std_logic_4array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_4array_t;

  -- Three independent indices for elements of type std_logic_5array.

  type xyz_std_logic_5array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_5array_t;

  -- Three independent indices for elements of type std_logic_6array.

  type xyz_std_logic_6array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_6array_t;

  -- Three independent indices for elements of type std_logic_7array.

  type xyz_std_logic_7array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_7array_t;

  -- Three independent indices for elements of type std_logic_8array.

  type xyz_std_logic_8array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_8array_t;

  -- Three independent indices for elements of type std_logic_9array.

  type xyz_std_logic_9array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_9array_t;

  -- Convert Boolean predicates and reduce vectors to one logic bit.

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Decode only known instruction bits, treating X in the pattern as a wildcard.
  function instruction_matches (
    -- Compare the candidate instruction against the masked opcode pattern.
    actual  : std_logic_vector;
    pattern : std_logic_vector
  ) return boolean;

  -- Convert Boolean conditions to std_logic values.
  function to_stdlogic (
    -- Boolean condition to convert.
    input : boolean
  ) return std_logic;

  -- Reduce the vector with a bitwise AND.
  function reduce_and (
    -- Input bits for reduction.
    reduce_and_in : std_logic_vector
  ) return std_logic;

  -- Reduce the vector with a bitwise NAND.
  function reduce_nand (
    -- Input bits for reduction.
    reduce_nand_in : std_logic_vector
  ) return std_logic;

  -- Reduce the vector with a bitwise NOR.
  function reduce_nor (
    -- Input bits for reduction.
    reduce_nor_in : std_logic_vector
  ) return std_logic;

  -- Reduce the vector with a bitwise OR.
  function reduce_or (
    -- Input bits for reduction.
    reduce_or_in : std_logic_vector
  ) return std_logic;

  -- Reduce the vector with a bitwise XOR.
  function reduce_xor (
    -- Input bits for reduction.
    reduce_xor_in : std_logic_vector
  ) return std_logic;

end vhdl_pkg;

-- Implement the conversion and reduction functions for arbitrary vector ranges.

package body vhdl_pkg is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Decode only known instruction bits, treating X in the pattern as a wildcard.
  function instruction_matches (
    -- Compare the candidate instruction against the masked opcode pattern.
    actual  : std_logic_vector;
    pattern : std_logic_vector
  ) return boolean is
    alias bits : std_logic_vector(1 to actual'length) is actual;
    alias mask : std_logic_vector(1 to pattern'length) is pattern;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if bits'length /= mask'length then
      return false;
    end if;
    for i in mask'range loop
      if mask(i) /= 'X' and mask(i) /= bits(i) then
        return false;
      end if;
    end loop;
    return true;
  end function instruction_matches;

  -- Convert a Boolean condition to a logic bit.
  function to_stdlogic (
    -- Boolean condition to convert.
    input : boolean
  ) return std_logic is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if input then
      return('1');
    else
      return('0');
    end if;
  end function to_stdlogic;

  -- Reduce the vector with a bitwise AND.
  function reduce_and (
    -- Vector elements to reduce.
    reduce_and_in : std_logic_vector
  ) return std_logic is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the AND reduction.
    variable reduce_and_out : std_logic := '1';
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    for i in reduce_and_in'range loop
      reduce_and_out := reduce_and_out and reduce_and_in(i);
    end loop;
    return reduce_and_out;
  end reduce_and;

  -- Reduce the vector with a bitwise NAND.
  function reduce_nand (
    -- Vector elements to reduce.
    reduce_nand_in : std_logic_vector
  ) return std_logic is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the NAND reduction.
    variable reduce_nand_out : std_logic := '1';
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    for i in reduce_nand_in'range loop
      reduce_nand_out := reduce_nand_out and reduce_nand_in(i);
    end loop;
    return not reduce_nand_out;
  end reduce_nand;

  -- Invert once after folding OR so an all-zero vector always produces one.

  function reduce_nor (
    -- Vector elements to reduce.
    reduce_nor_in : std_logic_vector
  ) return std_logic is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the NOR reduction.
    variable reduce_nor_out : std_logic := '0';
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    for i in reduce_nor_in'range loop
      reduce_nor_out := reduce_nor_out or reduce_nor_in(i);
    end loop;
    return not reduce_nor_out;
  end reduce_nor;

  -- Detect an asserted bit anywhere in the input range.

  function reduce_or (
    -- Vector elements to reduce.
    reduce_or_in : std_logic_vector
  ) return std_logic is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the OR reduction.
    variable reduce_or_out : std_logic := '0';
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    for i in reduce_or_in'range loop
      reduce_or_out := reduce_or_out or reduce_or_in(i);
    end loop;
    return reduce_or_out;
  end reduce_or;

  -- Fold XOR over the input range to compute parity.

  function reduce_xor (
    -- Vector elements to reduce.
    reduce_xor_in : std_logic_vector
  ) return std_logic is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the XOR reduction.
    variable reduce_xor_out : std_logic := '0';
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    for i in reduce_xor_in'range loop
      reduce_xor_out := reduce_xor_out xor reduce_xor_in(i);
    end loop;
    return reduce_xor_out;
  end reduce_xor;

end vhdl_pkg;
