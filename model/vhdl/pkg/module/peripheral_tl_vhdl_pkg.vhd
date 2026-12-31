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
--              Interface package                                             --
--              TileLink Bus Interface                                        --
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

-- Shared definitions for TL.
package peripheral_tl_vhdl_pkg is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- BIU Constants Package
  constant TL_BYTE       : std_logic_vector(2 downto 0) := "000";
  constant TL_HWORD      : std_logic_vector(2 downto 0) := "001";
  constant TL_WORD       : std_logic_vector(2 downto 0) := "010";
  constant TL_DWORD      : std_logic_vector(2 downto 0) := "011";
  constant TL_QWORD      : std_logic_vector(2 downto 0) := "100";
  constant TL_UNDEF_SIZE : std_logic_vector(2 downto 0) := "XXX";

  -- Single and burst transfer encodings.
  constant TL_SINGLE      : std_logic_vector(2 downto 0) := "000";
  constant TL_INCR        : std_logic_vector(2 downto 0) := "001";
  constant TL_WRAP4       : std_logic_vector(2 downto 0) := "010";
  constant TL_INCR4       : std_logic_vector(2 downto 0) := "011";
  constant TL_WRAP8       : std_logic_vector(2 downto 0) := "100";
  constant TL_INCR8       : std_logic_vector(2 downto 0) := "101";
  constant TL_WRAP16      : std_logic_vector(2 downto 0) := "110";
  constant TL_INCR16      : std_logic_vector(2 downto 0) := "111";
  constant TL_UNDEF_BURST : std_logic_vector(2 downto 0) := "XXX";

  -- Enumeration Codes
  constant TL_PROT_INSTRUCTION  : std_logic_vector(2 downto 0) := "000";
  constant TL_PROT_DATA         : std_logic_vector(2 downto 0) := "001";
  constant TL_PROT_USER         : std_logic_vector(2 downto 0) := "000";
  constant TL_PROT_PRIVILEGED   : std_logic_vector(2 downto 0) := "010";
  constant TL_PROT_NONCACHEABLE : std_logic_vector(2 downto 0) := "000";
  constant TL_PROT_CACHEABLE    : std_logic_vector(2 downto 0) := "100";

  -- Complex Enumerations
  constant TL_NONCACHEABLE_USER_INSTRUCTION       : std_logic_vector(2 downto 0) := "000";
  constant TL_NONCACHEABLE_USER_DATA              : std_logic_vector(2 downto 0) := "001";
  constant TL_NONCACHEABLE_PRIVILEGED_INSTRUCTION : std_logic_vector(2 downto 0) := "010";
  constant TL_NONCACHEABLE_PRIVILEGED_DATA        : std_logic_vector(2 downto 0) := "011";
  constant TL_CACHEABLE_USER_INSTRUCTION          : std_logic_vector(2 downto 0) := "100";
  constant TL_CACHEABLE_USER_DATA                 : std_logic_vector(2 downto 0) := "101";
  constant TL_CACHEABLE_PRIVILEGED_INSTRUCTION    : std_logic_vector(2 downto 0) := "110";
  constant TL_CACHEABLE_PRIVILEGED_DATA           : std_logic_vector(2 downto 0) := "111";

end peripheral_tl_vhdl_pkg;
