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
--              Floating-point result and exception checks                    --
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
package pu_riscv_pfpu64_unit_testbench_support_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Advance the clock and wait for the registered response.
  procedure tick (
    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- Test clock driven high for five nanoseconds per cycle.
    signal clk : out std_logic
  );
end package pu_riscv_pfpu64_unit_testbench_support_pkg;

package body pu_riscv_pfpu64_unit_testbench_support_pkg is

  -- Drive a 10 ns cycle and leave one nanosecond for the falling edge to settle.
  procedure tick (
    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- Test clock driven high for five nanoseconds per cycle.
    signal clk : out std_logic
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    wait for 4 ns;
    clk <= '1';
    wait for 5 ns;
    clk <= '0';
    wait for 1 ns;
  end procedure tick;

end package body pu_riscv_pfpu64_unit_testbench_support_pkg;
