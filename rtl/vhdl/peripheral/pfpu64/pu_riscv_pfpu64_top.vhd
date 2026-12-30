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
--              Shared floating-point execution and rounding                  --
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
  use work.pu_riscv_pfpu64_rnd_pkg.all;

-- Couple the widened PFPU32 front end to the double-precision iterative unit and rounder.

entity pu_riscv_pfpu64_top is
  port (
    -- Capture one instruction and its register operands on issue. Busy delays retirement.
    clk       : in    std_logic;
    rstn      : in    std_logic;
    issue_i   : in    std_logic;
    insn_i    : in    std_logic_vector(31 downto 0);
    rfa_i     : in    fp_bits_t;
    rfb_i     : in    fp_bits_t;
    rfc_i     : in    fp_bits_t;
    integer_i : in    fp_bits_t;
    frm_i     : in    fp_mode_t;
    busy_o    : out   std_logic;
    result_o  : out   fp_result_t
  );
end entity pu_riscv_pfpu64_top;

-- One significand datapath and one rounding point serve all supported formats.
architecture rtl of pu_riscv_pfpu64_top is
  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Keep the exact result plan and effective rounding policy together.
  signal plan             : fp_plan_t;
  signal fmt              : fp_format_t;
  signal rounding_mode    : fp_mode_t;
  signal iterative_result : fp_wide_t;
  signal start            : std_logic;
  signal accept           : std_logic;
  signal busy             : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  accept <= issue_i and not busy;
  busy_o <= busy;
  start  <= '1' when accept = '1' and insn_i(6 downto 0) = "1010011" and
              (insn_i(31 downto 27) = "00011" or insn_i(31 downto 27) = "01011") else '0';

  -- Use the narrow request interface with the full binary64 extension enabled.
  u_front : entity work.pu_riscv_pfpu32_top
    generic map (
      HAS_DOUBLE => true
    )
    port map (
      clk       => clk,
      rstn      => rstn,
      issue_i   => accept,
      insn_i    => insn_i,
      rfa_i     => rfa_i,
      rfb_i     => rfb_i,
      rfc_i     => rfc_i,
      integer_i => integer_i,
      frm_i     => frm_i,
      plan_o    => plan,
      format_o  => fmt,
      mode_o    => rounding_mode
    );

  -- Even exceptional FDIV and FSQRT operands observe the same latency.
  u_iterate : entity work.pu_riscv_pfpu64_muldiv
    port map (
      clk         => clk,
      rstn        => rstn,
      start_i     => start,
      plan_i      => plan,
      busy_o      => busy,
      magnitude_o => iterative_result
    );

  -- Suppress uncommitted flags until the final digit has been registered.
  p_round : process (all)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Select accumulated bits or generated digits before the common rounding step.
    variable magnitude : fp_wide_t;
  begin
    magnitude := plan.magnitude;
    if plan.iterate then
      magnitude := iterative_result;
    end if;
    if busy /= '0' or rstn /= '1' then
      result_o <= (others => '0');
    elsif plan.round_en then
      result_o <= fp_pack(magnitude, plan.exponent, plan.polarity, rounding_mode, fmt);
    else
      result_o <= plan.direct;
    end if;
  end process p_round;

end architecture rtl;
