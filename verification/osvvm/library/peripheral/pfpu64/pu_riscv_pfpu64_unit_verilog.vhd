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

library osvvm;
  use osvvm.AlertLogPkg.all;
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;

library ieee;
  use ieee.std_logic_1164.all;

-- Present the same flat observation interface to this methodology for both RTLs.
entity pu_riscv_pfpu64_unit_dut is
  port (
    -- Issue an instruction with its register operands and rounding mode.
    clk       : in    std_logic;
    rstn      : in    std_logic;
    issue_i   : in    std_logic;
    insn_i    : in    std_logic_vector(31 downto 0);
    rfa_i     : in    std_logic_vector(63 downto 0);
    rfb_i     : in    std_logic_vector(63 downto 0);
    rfc_i     : in    std_logic_vector(63 downto 0);
    integer_i : in    std_logic_vector(63 downto 0);
    frm_i     : in    std_logic_vector(2 downto 0);
    -- Observe completion and the combined exception flags and 64-bit result.
    busy_o   : out   std_logic;
    result_o : out   std_logic_vector(68 downto 0)
  );
end entity pu_riscv_pfpu64_unit_dut;

-- Bind the operand ports by name to the selected implementation.
architecture binding of pu_riscv_pfpu64_unit_dut is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Match the input operand names of this RTL implementation.
  component pu_riscv_pfpu64_top is
    port (
      -- Capture one instruction and its register operands on issue. Busy delays retirement.
      clk           : in    std_logic;
      rstn          : in    std_logic;
      issue_i       : in    std_logic;
      instruction_i : in    std_logic_vector(31 downto 0);
      a_i           : in    std_logic_vector(63 downto 0);
      b_i           : in    std_logic_vector(63 downto 0);
      c_i           : in    std_logic_vector(63 downto 0);
      integer_i     : in    std_logic_vector(63 downto 0);
      frm_i         : in    std_logic_vector(2 downto 0);
      busy_o        : out   std_logic;
      result_o      : out   std_logic_vector(68 downto 0)
    );
  end component pu_riscv_pfpu64_top;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Preserve the result and handshake timing across the binding.
  u_dut : component pu_riscv_pfpu64_top
    port map (
      clk           => clk,
      rstn          => rstn,
      issue_i       => issue_i,
      instruction_i => insn_i,
      a_i           => rfa_i,
      b_i           => rfb_i,
      c_i           => rfc_i,
      integer_i     => integer_i,
      frm_i         => frm_i,
      busy_o        => busy_o,
      result_o      => result_o
    );

end architecture binding;
