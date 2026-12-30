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
--              OSVVM verification                                            --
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
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_pfpu32_top is
    port (
      -- A uses the conversion source format. B and C use the operation format.
      a_i          : in    std_logic_vector(63 downto 0);
      b_i          : in    std_logic_vector(63 downto 0);
      c_i          : in    std_logic_vector(63 downto 0);
      source_fmt_i : in    std_logic_vector(1 downto 0);
      fmt_i        : in    std_logic_vector(1 downto 0);
      -- Return unboxed values or the canonical quiet NaN for that precision.
      a_o : out   std_logic_vector(63 downto 0);
      b_o : out   std_logic_vector(63 downto 0);
      c_o : out   std_logic_vector(63 downto 0)
    );
  end component pu_riscv_pfpu32_top;

end package pu_riscv_pfpu32_sv_unit_testbench_support_pkg;
