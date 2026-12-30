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
--              PU-RISCV CPU                                                  --
--              Single and half precision operand checks                      --
--              Procedure-based verification                                  --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library ieee;
  use ieee.std_logic_1164.all;

-- Local support for the selected floating-point implementation.
package pu_riscv_pfpu32_sv_unit_testbench_support_pkg is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- IEEE payloads and precision tags.

  subtype word_t is std_logic_vector(63 downto 0);

  -- Distinguish half, single and double precision.

  subtype format_t is std_logic_vector(1 downto 0);

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_pfpu32_top is
    port (
      -- Supply three boxed operands and check the corresponding unboxed values.
      a_i          : in    word_t;
      b_i          : in    word_t;
      c_i          : in    word_t;
      source_fmt_i : in    format_t;
      fmt_i        : in    format_t;
      a_o          : out   word_t;
      b_o          : out   word_t;
      c_o          : out   word_t
    );
  end component pu_riscv_pfpu32_top;

end package pu_riscv_pfpu32_sv_unit_testbench_support_pkg;
