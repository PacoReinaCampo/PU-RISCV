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
--              Instruction issue and arithmetic front end                    --
--              PFPU32                                                        --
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
  use work.pu_riscv_pfpu64_cmp_pkg.all;
  use work.pu_riscv_pfpu32_f2i_pkg.all;
  use work.pu_riscv_pfpu64_f2i_pkg.all;
  use work.pu_riscv_pfpu32_i2f_pkg.all;
  use work.pu_riscv_pfpu64_i2f_pkg.all;
  use work.pu_riscv_pfpu64_addsub_pkg.all;
  use work.pu_riscv_pfpu32_muldiv_pkg.all;

-- Both front ends share exact instruction semantics. The standalone narrow
-- interface remains single-cycle, while PFPU64 registers its intermediate data.
package pu_riscv_pfpu_plan_pkg is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- FCVT selects the source format independently of the destination.
  function fp_source_format (
    -- The complete instruction supplies the opcode and both format selectors.
    insn : std_logic_vector(31 downto 0)
  ) return fp_format_t;
  -- Classify the instruction and prepare either a direct result or a rounding request.
  function fp_prepare (
    -- Integer conversions use int_a while the fused instructions consume three floating-point sources.
    insn  : std_logic_vector(31 downto 0);
    a     : fp_bits_t;
    lhs : fp_parts_t;
    rhs : fp_parts_t;
    third : fp_parts_t;
    full_product : unsigned(105 downto 0);
    int_a : fp_bits_t;
    frm   : fp_mode_t;
    pipeline_integer : boolean := false
  ) return fp_plan_t;
  -- Keep the standalone narrow pipeline and the registered datapath consistent.
  function fp_align_terms (
    -- The incoming plan specifies which term has lower weight.
    terms : fp_plan_t
  ) return fp_plan_t;
  -- Resolve the sum and the polarity of an exact cancellation.
  function fp_sum_terms (
    -- Carry the effective rounding mode alongside the aligned operands.
    aligned_terms : fp_plan_t;
    rounding_mode : fp_mode_t
  ) return fp_plan_t;
end package pu_riscv_pfpu_plan_pkg;

-- Construct a plan from stable, decoded operands without intermediate rounding.
package body pu_riscv_pfpu_plan_pkg is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Conversion opcodes encode the source format in the second register field.
  function fp_source_format (
    -- The complete instruction supplies the opcode and both format selectors.
    insn : std_logic_vector(31 downto 0)
  ) return fp_format_t is
  begin
    if insn(6 downto 0) = "1010011" and insn(31 downto 27) = "01000" then
      return insn(21 downto 20);
    end if;
    return insn(26 downto 25);
  end function fp_source_format;

  -- Classify the instruction and prepare either a direct result or a rounding request.
  function fp_prepare (
    -- Integer conversions use int_a while the fused instructions consume three floating-point sources.
    insn  : std_logic_vector(31 downto 0);
    a     : fp_bits_t;
    lhs : fp_parts_t;
    rhs : fp_parts_t;
    third : fp_parts_t;
    full_product : unsigned(105 downto 0);
    int_a : fp_bits_t;
    frm   : fp_mode_t;
    pipeline_integer : boolean := false
  ) return fp_plan_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Resolve source and destination precision and effective rounding mode.
    variable fmt   : fp_format_t;
    variable mode  : fp_mode_t;
    variable op    : std_logic_vector(4 downto 0);
    variable field : fp_mode_t;
    variable kind  : std_logic_vector(1 downto 0);
    -- Subtraction can reverse the sign of the third term.
    variable addend : fp_parts_t := third;
    -- Keep the full product and signed exponents through alignment and cancellation.
    variable result_bits : fp_result_t := (others => '0');
    variable polarity    : std_logic;
    variable other_sign  : std_logic;
    variable magnitude   : fp_wide_t;
    variable fused       : boolean;
    variable product     : boolean;
    variable invalid     : boolean;
    variable unordered   : boolean;
    variable less        : boolean;
    variable equal       : boolean;
    -- Track conversion width and the output bit for classification.
    variable int_magnitude : unsigned(63 downto 0);
    variable sign_index    : natural range 15 to 63;
    variable class_index   : natural range 0 to 9;
    variable infinite      : fp_bits_t;
  begin
    fmt   := insn(26 downto 25);
    field := insn(14 downto 12);
    mode  := field;
    if field = "111" then
      mode := frm;
    end if;
    op      := insn(31 downto 27);
    kind    := insn(21 downto 20);
    fused   := insn(6 downto 0) /= "1010011";
    product := fused or op = "00010";
    case fmt is
      when "01" => sign_index := 63;
      when "10" => sign_index := 15;
      when others => sign_index := 31;
    end case;
    infinite := fp_encode(fmt, '0', 2 * fp_bias(fmt) + 1, (others => '0'));
    polarity := lhs.polarity;
    if not fused then
      case op is
        when "11100" =>
          if field = "000" then
            -- FMV.X copies an unboxed payload and sign-extends narrow moves.
            result_bits(63 downto 0) := fp_move_integer(a, fmt);
          else
            if lhs.signaling then
              class_index := 8;
            elsif lhs.nan then
              class_index := 9;
            else
              if lhs.infinity then
                class_index := 0;
              elsif lhs.zero then
                class_index := 3;
              elsif lhs.subnormal then
                class_index := 2;
              else
                class_index := 1;
              end if;
              if polarity = '0' then
                class_index := 7 - class_index;
              end if;
            end if;
            result_bits(class_index) := '1';
          end if;
          return fp_direct(result_bits);
        when "11110" =>
          result_bits(63 downto 0) := int_a;
          case fmt is
            when "10" => result_bits(63 downto 16) := (others => '1');
            when "00" => result_bits(63 downto 32) := (others => '1');
            when others => null;
          end case;
          return fp_direct(result_bits);
        when "00100" =>
          -- Sign injection preserves even signaling NaN payloads.
          result_bits(63 downto 0) := lhs.raw;
          case field is
            when "000" => result_bits(sign_index) := rhs.polarity;
            when "001" => result_bits(sign_index) := not rhs.polarity;
            when others => result_bits(sign_index) := lhs.polarity xor rhs.polarity;
          end case;
          return fp_direct(result_bits);
        when "00101" | "10100" =>
          unordered := lhs.nan or rhs.nan;
          equal     := (lhs.zero and rhs.zero) or lhs.raw = rhs.raw;
          if lhs.polarity /= rhs.polarity then
            less := lhs.polarity = '1';
          elsif lhs.polarity = '0' then
            less := unsigned(lhs.raw) < unsigned(rhs.raw);
          else
            less := unsigned(lhs.raw) > unsigned(rhs.raw);
          end if;
          invalid := lhs.signaling or rhs.signaling;
          if op = "00101" then
            -- MIN/MAX select negative/positive zero, respectively.
            if lhs.nan and rhs.nan then
              result_bits(63 downto 0) := fp_canonical_nan(fmt);
            elsif rhs.nan or (not lhs.nan and (less = (field = "000"))) then
              result_bits(63 downto 0) := lhs.raw;
            else
              result_bits(63 downto 0) := rhs.raw;
            end if;
          elsif unordered then
            invalid := invalid or field /= "010";
          elsif (field = "010" and equal) or (field = "001" and less and not equal) or
                (field = "000" and (less or equal)) then
            result_bits(0) := '1';
          end if;
          if invalid then
            result_bits(68) := '1';
          end if;
          return fp_direct(result_bits);
        when "11000" =>
          if pipeline_integer then
            return FP_IDLE;
          end if;
          return fp_direct(fp_to_integer(lhs, kind, mode));
        when "11010" =>
          if kind(1) = '0' then
            polarity      := (not kind(0)) and int_a(31);
            int_magnitude := resize(fp_magnitude_32(int_a(31 downto 0), polarity), 64);
          else
            polarity      := (not kind(0)) and int_a(63);
            int_magnitude := fp_magnitude_64(int_a, polarity);
          end if;
          magnitude := shift_left(resize(int_magnitude, 128), 61);
          return fp_pending(magnitude, 63, polarity);
        when "01000" | "01011" =>
          invalid := lhs.signaling or (op = "01011" and polarity = '1' and not lhs.zero and not lhs.nan);
          if invalid or lhs.nan then
            result_bits(63 downto 0) := fp_canonical_nan(fmt);
            if invalid then
              result_bits(68) := '1';
            end if;
          elsif lhs.infinity then
            result_bits(63 downto 0) := infinite;
            result_bits(sign_index)  := polarity;
          elsif lhs.zero then
            result_bits(63 downto 0) := fp_encode(fmt, polarity, 0, (others => '0'));
          elsif op = "01011" then
            return fp_div_root(lhs, rhs, true);
          else
            magnitude := shift_left(resize(lhs.mantissa, 128), 72);
            return fp_pending(magnitude, lhs.exponent, polarity);
          end if;
          return fp_direct(result_bits);
        when "00011" =>
          polarity := lhs.polarity xor rhs.polarity;
          invalid  := lhs.signaling or rhs.signaling or (lhs.zero and rhs.zero) or (lhs.infinity and rhs.infinity);
          if invalid or lhs.nan or rhs.nan then
            result_bits(63 downto 0) := fp_canonical_nan(fmt);
            if invalid then
              result_bits(68) := '1';
            end if;
          elsif lhs.infinity or rhs.zero then
            result_bits(63 downto 0) := infinite;
            result_bits(sign_index)  := polarity;
            if not lhs.infinity and rhs.zero then
              result_bits(67) := '1';
            end if;
          elsif lhs.zero or rhs.infinity then
            result_bits(63 downto 0) := fp_encode(fmt, polarity, 0, (others => '0'));
          else
            return fp_div_root(lhs, rhs, false);
          end if;
          return fp_direct(result_bits);
        when others => null;
      end case;
    end if;

    -- Handle additive and fused special cases before finite exponent alignment.
    -- FMSUB negates the addend. FNMSUB negates the product.
    invalid   := lhs.signaling or rhs.signaling;
    unordered := lhs.nan or rhs.nan;
    if product then
      invalid  := invalid or (lhs.infinity and rhs.zero) or (lhs.zero and rhs.infinity);
      polarity := lhs.polarity xor rhs.polarity;
      if fused then
        polarity        := polarity xor insn(3);
        addend.polarity := addend.polarity xor insn(2);
        invalid         := invalid or addend.signaling;
        unordered       := unordered or addend.nan;
      end if;
    else
      addend          := rhs;
      addend.polarity := rhs.polarity xor op(0);
    end if;
    other_sign := addend.polarity;
    if not unordered and (lhs.infinity or (product and rhs.infinity)) and
       (not product or fused) and addend.infinity and polarity /= other_sign then
      invalid := true;
    end if;
    if invalid or unordered then
      result_bits(63 downto 0) := fp_canonical_nan(fmt);
      if invalid then
        result_bits(68) := '1';
      end if;
      return fp_direct(result_bits);
    elsif lhs.infinity or (product and rhs.infinity) then
      result_bits(63 downto 0) := infinite;
      result_bits(sign_index)  := polarity;
      return fp_direct(result_bits);
    elsif (not product or fused) and addend.infinity then
      result_bits(63 downto 0) := infinite;
      result_bits(sign_index)  := other_sign;
      return fp_direct(result_bits);
    end if;

    return fp_addend(lhs, rhs, addend, full_product, product, fused, polarity, mode);
  end function fp_prepare;

  -- Shift one operand and keep all discarded information in the sticky bit.
  function fp_align_terms (
    -- The incoming plan specifies which term has lower weight.
    terms : fp_plan_t
  ) return fp_plan_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Direct and iterative results retain their original selection bits.
    variable result_plan : fp_plan_t;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    result_plan := terms;
    if terms.shift_first then
      result_plan.magnitude := fp_jam(terms.magnitude, terms.distance);
    else
      result_plan.addend := fp_jam(terms.addend, terms.distance);
    end if;
    return result_plan;
  end function fp_align_terms;

  -- Combine aligned terms without an intermediate rounding decision.
  function fp_sum_terms (
    -- Carry the effective rounding mode alongside the aligned operands.
    aligned_terms : fp_plan_t;
    rounding_mode : fp_mode_t
  ) return fp_plan_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Direct and iterative results retain their original selection bits.
    variable result_plan : fp_plan_t;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    result_plan := aligned_terms;
    if not aligned_terms.subtract then
      result_plan.magnitude := aligned_terms.magnitude + aligned_terms.addend;
    elsif aligned_terms.magnitude > aligned_terms.addend then
      result_plan.magnitude := aligned_terms.magnitude - aligned_terms.addend;
    elsif aligned_terms.magnitude < aligned_terms.addend then
      result_plan.magnitude := aligned_terms.addend - aligned_terms.magnitude;
      result_plan.polarity  := not aligned_terms.polarity;
    else
      result_plan.magnitude := (others => '0');
      result_plan.polarity  := '0';
      if rounding_mode = "010" then
        result_plan.polarity := '1';
      end if;
    end if;
    return result_plan;
  end function fp_sum_terms;

end package body pu_riscv_pfpu_plan_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.pu_riscv_pfpu32_rnd_pkg.all;
  use work.pu_riscv_pfpu64_rnd_pkg.all;
  use work.pu_riscv_pfpu64_cmp_pkg.all;
  use work.pu_riscv_pfpu32_f2i_pkg.all;
  use work.pu_riscv_pfpu64_f2i_pkg.all;
  use work.pu_riscv_pfpu32_i2f_pkg.all;
  use work.pu_riscv_pfpu64_i2f_pkg.all;
  use work.pu_riscv_pfpu64_addsub_pkg.all;
  use work.pu_riscv_pfpu32_muldiv_pkg.all;
  use work.pu_riscv_pfpu_plan_pkg.all;

-- Issue an F or Zfh instruction, extending the same exact datapath for D when enabled.

entity pu_riscv_pfpu32_top is
  generic (
    -- Enable binary64 decoding in the shared front end.
    HAS_DOUBLE : boolean := false
  );
  port (
    -- Register the instruction, operands and effective rounding controls on issue.
    clk       : in    std_logic;
    rstn      : in    std_logic;
    issue_i   : in    std_logic;
    insn_i    : in    std_logic_vector(31 downto 0);
    rfa_i     : in    fp_bits_t;
    rfb_i     : in    fp_bits_t;
    rfc_i     : in    fp_bits_t;
    integer_i : in    fp_bits_t;
    frm_i     : in    fp_mode_t;
    plan_o    : out   fp_plan_t;
    format_o  : out   fp_format_t;
    mode_o    : out   fp_mode_t
  );
end entity pu_riscv_pfpu32_top;

-- Capture exact arithmetic and direct results before the common rounding stage.
architecture rtl of pu_riscv_pfpu32_top is

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Inactive inputs can change during integer execution without decoding FP fields.
  p_prepare : process (clk, rstn)
    -- Decode and multiply locally for the original single-cycle interface.
    variable lhs          : fp_parts_t;
    variable rhs          : fp_parts_t;
    variable third        : fp_parts_t;
    variable full_product : unsigned(105 downto 0);
    variable narrow_mode  : fp_mode_t;
  begin
    if rstn = '0' then
      plan_o   <= FP_IDLE;
      format_o <= "00";
      mode_o   <= "000";
    elsif rising_edge(clk) then
      if issue_i = '1' then
        if not HAS_DOUBLE and (insn_i(26 downto 25) = "01" or
                               (insn_i(6 downto 0) = "1010011" and insn_i(31 downto 27) = "01000" and insn_i(21 downto 20) = "01")) then
          plan_o <= fp_direct("10000" & fp_canonical_nan("00"));
        else
          lhs          := fp_decode(rfa_i, fp_source_format(insn_i));
          rhs          := fp_decode(rfb_i, insn_i(26 downto 25));
          third        := fp_decode(rfc_i, insn_i(26 downto 25));
          full_product := resize(('0' & lhs.mantissa) * rhs.mantissa, 106);
          narrow_mode  := insn_i(14 downto 12);
          if narrow_mode = "111" then
            narrow_mode := frm_i;
          end if;
          plan_o <= fp_sum_terms(fp_align_terms(fp_prepare(insn_i, rfa_i, lhs, rhs, third, full_product, integer_i, frm_i)), narrow_mode);
        end if;
        format_o <= insn_i(26 downto 25);
        if insn_i(14 downto 12) = "111" then
          mode_o <= frm_i;
        else
          mode_o <= insn_i(14 downto 12);
        end if;
      end if;
    end if;
  end process p_prepare;

end architecture rtl;
