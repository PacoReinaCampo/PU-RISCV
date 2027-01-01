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
  use work.pu_riscv_pfpu_plan_pkg.all;
  use work.pu_riscv_pfpu64_f2i_pkg.all;
  use work.pu_riscv_pfpu32_cmp_pkg.all;
  use work.pu_riscv_pfpu64_cmp_pkg.all;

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
  -- Conversion uses the product, preparation and alignment registers.
  signal integer_scaled   : fp_wide_t;
  signal integer_rounded  : fp_wide_t;
  signal integer_result   : fp_result_t;
  signal plan             : fp_plan_t;
  signal terms            : fp_plan_t;
  signal aligned_terms    : fp_plan_t;
  signal terms_valid      : std_logic;
  signal aligned_valid    : std_logic;
  signal sum_valid        : std_logic;
  signal exponent_valid   : std_logic;
  signal normalized_value : fp_wide_t;
  signal normalized_exp   : integer range -8192 to 8191;
  signal positioned_value : fp_wide_t;
  signal adjusted_exp     : integer range -8192 to 8191;
  signal tiny_result      : boolean;
  signal fmt              : fp_format_t;
  signal rounding_mode    : fp_mode_t;
  signal iterative_result : fp_wide_t;
  signal start            : std_logic;
  signal accept           : std_logic;
  signal busy             : std_logic;

  -- Hold a single decoded request through multiplication and alignment.
  signal decoded_valid     : std_logic;
  signal product_valid     : std_logic;
  signal restore_busy      : std_logic;
  signal lhs               : fp_parts_t;
  signal rhs               : fp_parts_t;
  signal third             : fp_parts_t;
  signal full_product      : unsigned(105 downto 0);
  signal saved_instruction : std_logic_vector(31 downto 0);
  signal saved_integer     : fp_bits_t;
  signal saved_raw         : fp_bits_t;
  signal saved_mode        : fp_mode_t;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  busy   <= decoded_valid or product_valid or terms_valid or aligned_valid or sum_valid or exponent_valid or restore_busy;
  accept <= issue_i and not busy;
  busy_o <= busy;
  start  <= '1' when aligned_valid = '1' and saved_instruction(6 downto 0) = "1010011" and
              (saved_instruction(31 downto 27) = "00011" or saved_instruction(31 downto 27) = "01011") else '0';

  -- Capture raw moves separately from decoded operands. Preserve the complete
  -- product carry when synthesis maps unsigned multiplication to signed DSPs.
  p_sources : process (clk)
  begin
    if rising_edge(clk) then
      if accept = '1' then
        lhs               <= fp_decode(rfa_i, fp_source_format(insn_i));
        rhs               <= fp_decode(rfb_i, insn_i(26 downto 25));
        third             <= fp_decode(rfc_i, insn_i(26 downto 25));
        saved_instruction <= insn_i;
        saved_integer     <= integer_i;
        saved_raw         <= rfa_i;
        saved_mode        <= frm_i;
      end if;
      if decoded_valid = '1' then
        integer_scaled <= fp_integer_align(lhs);
        full_product   <= resize(('0' & lhs.mantissa) * rhs.mantissa, 106);
      end if;
    end if;
  end process p_sources;

  -- Launch the restoring engine on the same edge that registers its plan.
  p_pipeline : process (clk, rstn)
  begin
    if rstn = '0' then
      decoded_valid  <= '0';
      product_valid  <= '0';
      terms          <= FP_IDLE;
      terms_valid    <= '0';
      aligned_valid  <= '0';
      sum_valid      <= '0';
      exponent_valid <= '0';
      fmt            <= "00";
      rounding_mode  <= "000";
    elsif rising_edge(clk) then
      decoded_valid  <= accept;
      product_valid  <= decoded_valid;
      terms_valid    <= product_valid;
      aligned_valid  <= terms_valid;
      sum_valid      <= aligned_valid or (sum_valid and restore_busy);
      exponent_valid <= sum_valid and not restore_busy;
      if product_valid = '1' then
        terms <= fp_prepare(saved_instruction, saved_raw, lhs, rhs, third, full_product, saved_integer, saved_mode, true);
        fmt   <= saved_instruction(26 downto 25);
        if saved_instruction(14 downto 12) = "111" then
          integer_rounded <= fp_round(integer_scaled, lhs.polarity, saved_mode);
          rounding_mode   <= saved_mode;
        else
          integer_rounded <= fp_round(integer_scaled, lhs.polarity, saved_instruction(14 downto 12));
          rounding_mode   <= saved_instruction(14 downto 12);
        end if;
      end if;
    end if;
  end process p_pipeline;

  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Even exceptional FDIV and FSQRT operands observe the same latency.
  u_iterate : entity work.pu_riscv_pfpu64_muldiv
    port map (
      clk         => clk,
      rstn        => rstn,
      start_i     => start,
      plan_i      => plan,
      busy_o      => restore_busy,
      magnitude_o => iterative_result
    );

  -- Keep the barrel shifter, carry chain and normalization on separate edges.
  p_accumulate : process (clk, rstn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Compute the leading position before applying the subnormal shift.
    variable value         : fp_wide_t;
    variable leading       : natural range 0 to 127;
    variable fraction_bits : natural range 10 to 52;
    variable bias          : natural range 15 to 1023;
    variable rounded       : fp_wide_t;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if rstn = '0' then
      plan <= FP_IDLE;
    elsif rising_edge(clk) then
      if terms_valid = '1' then
        integer_result <= fp_integer_finish(lhs, saved_instruction(21 downto 20), integer_rounded, integer_scaled(1 downto 0) /= 0);
        aligned_terms  <= fp_align_terms(terms);
      end if;
      if aligned_valid = '1' then
        if saved_instruction(6 downto 0) = "1010011" and saved_instruction(31 downto 27) = "11000" then
          plan <= fp_direct(integer_result);
        else
          plan <= fp_sum_terms(aligned_terms, rounding_mode);
        end if;
      end if;
      if sum_valid = '1' and restore_busy = '0' then
        value := plan.magnitude;
        if plan.iterate then
          value := iterative_result;
        end if;
        leading := 0;
        for index in 0 to 127 loop
          if value(index) = '1' then
            leading := index;
          end if;
        end loop;
        normalized_exp   <= plan.exponent + leading - 124;
        normalized_value <= fp_normalize(value, 127 - leading);
      end if;
      if exponent_valid = '1' then
        bias          := fp_bias(fmt);
        fraction_bits := fp_fraction_bits(fmt);
        value         := fp_jam(normalized_value, 125 - fraction_bits);
        tiny_result   <= normalized_exp < -bias;
        adjusted_exp  <= normalized_exp;
        if normalized_exp < 1 - bias then
          if normalized_exp = -bias then
            rounded     := fp_round(value, plan.polarity, rounding_mode);
            tiny_result <= rounded(fraction_bits + 1) = '0';
          end if;
          value        := fp_jam(value, 1 - bias - normalized_exp);
          adjusted_exp <= 1 - bias;
        end if;
        positioned_value <= value;
      end if;
    end if;
  end process p_accumulate;

  -- Deliver flags and data together after the final alignment edge.
  result_o <= (others => '0') when busy /= '0' or rstn /= '1' else
              fp_pack(positioned_value, adjusted_exp, tiny_result, plan.polarity, rounding_mode, fmt)
              when plan.round_en else plan.direct;

end architecture rtl;
