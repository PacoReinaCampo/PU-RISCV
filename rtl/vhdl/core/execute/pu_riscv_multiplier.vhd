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
--              Core - Multiplier Unit                                        --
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
  use work.pu_riscv_vhdl_pkg.all;
  use work.vhdl_pkg.all;

-- Compute integer multiply results for the execution stage.

entity pu_riscv_multiplier is
  generic (
    -- Operand and instruction widths in bits.
    XLEN : integer := 64;
    ILEN : integer := 64;
    MULT_LATENCY : integer := 1
  );
  port (
    -- Active-low asynchronous control reset and rising-edge clock.
    rstn : in std_logic;
    clk  : in std_logic;

    -- Freeze the input stage and request a stall while the product is pending.
    ex_stall  : in  std_logic;
    mul_stall : out std_logic;

    -- Instruction presented by decode and its bubble flag.
    id_bubble : in std_logic;
    id_instr  : in std_logic_vector(ILEN - 1 downto 0);

    -- Source registers for the unsigned magnitude multiplier.
    opa : in std_logic_vector(XLEN - 1 downto 0);
    opb : in std_logic_vector(XLEN - 1 downto 0);

    -- from State
    st_xlen : in std_logic_vector(1 downto 0);

    -- to WB
    mul_bubble : out std_logic;
    mul_r      : out std_logic_vector(XLEN - 1 downto 0)
  );
end pu_riscv_multiplier;

-- Select operand magnitudes, pipeline the unsigned product and select the result slice.

architecture rtl of pu_riscv_multiplier is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- The full product occupies twice the operand width.
  constant DXLEN : integer := 2 * XLEN;

  -- The stall counter reloads with the selected pipeline depth.
  constant MAX_LATENCY : integer := 3;
  constant LATENCY     : integer := minimum(MULT_LATENCY, MAX_LATENCY);

  -- Accept an operation when idle and hold the stall until the counter expires.
  constant STATE_IDLE : std_logic := '0';
  constant STATE_WAIT : std_logic := '1';

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Execution mode and instruction used for output selection.
  signal xlen32    : std_logic;
  signal mul_instr : std_logic_vector(ILEN - 1 downto 0);

  -- Decode fields from the incoming instruction and its pipeline copy.
  signal opcode     : std_logic_vector(6 downto 2);
  signal mul_opcode : std_logic_vector(6 downto 2);
  signal func3      : std_logic_vector(2 downto 0);
  signal mul_func3  : std_logic_vector(2 downto 0);
  signal func7      : std_logic_vector(6 downto 0);
  signal mul_func7  : std_logic_vector(6 downto 0);

  -- Operand generation
  signal opa32 : std_logic_vector(31 downto 0);
  signal opb32 : std_logic_vector(31 downto 0);

  -- Operand signs and magnitudes before and after the input stage.
  signal mult_neg     : std_logic;
  signal mult_neg_reg : std_logic;
  signal mult_opa     : std_logic_vector(XLEN - 1 downto 0);
  signal mult_opa_reg : std_logic_vector(XLEN - 1 downto 0);
  signal mult_opb     : std_logic_vector(XLEN - 1 downto 0);
  signal mult_opb_reg : std_logic_vector(XLEN - 1 downto 0);

  -- Full-width product and the value selected by the sign control.
  signal mult_r            : std_logic_vector(DXLEN - 1 downto 0);
  signal mult_r_reg        : std_logic_vector(DXLEN - 1 downto 0);
  signal mult_r_signed     : std_logic_vector(DXLEN - 1 downto 0);
  signal mult_r_signed_reg : std_logic_vector(DXLEN - 1 downto 0);

  -- FSM (bubble, stall generation)
  signal is_mul : std_logic;
  signal cnt    : std_logic_vector(1 downto 0);
  signal state  : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Extend a word result to the register width.
  function sext32 (
    -- The sign bit is bit 31 for word operations.
    operand : std_logic_vector(31 downto 0)
  ) return std_logic_vector is

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Replicate the sign above the low 31 bits.
    variable sign          : std_logic;
    variable sext32_return : std_logic_vector(XLEN - 1 downto 0);

  begin
    sign          := operand(31);
    sext32_return := ((XLEN - 1 downto 31 => sign) & operand(30 downto 0));
    return sext32_return;

  end sext32;

  -- Negate one register using modular arithmetic.

  function twos (
    -- Input bit pattern at the current register width.
    a : std_logic_vector(XLEN - 1 downto 0)
  ) return std_logic_vector is

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The carry out of XLEN bits is discarded.
    variable twos_return : std_logic_vector(XLEN - 1 downto 0);

  begin
    twos_return := std_logic_vector(unsigned(not a) + 1);
    return twos_return;

  end twos;

  -- Negate the complete product before selecting either half.

  function twos_dxlen (
    -- Both halves of the unsigned product.
    a : std_logic_vector(DXLEN - 1 downto 0)
  ) return std_logic_vector is

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Keep the carry between halves and discard overflow beyond DXLEN.
    variable twos_dxlen_return : std_logic_vector(DXLEN - 1 downto 0);

  begin
    twos_dxlen_return := std_logic_vector(unsigned(not a) + 1);
    return twos_dxlen_return;

  end twos_dxlen;

  -- Convert a signed operand to an unsigned magnitude.

  function absolute (
    -- Two's complement input from the operand selector.
    a : std_logic_vector(XLEN - 1 downto 0)
  ) return std_logic_vector is

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The most negative input is representable as an unsigned magnitude.
    variable abs_return : std_logic_vector(XLEN - 1 downto 0);

  begin
    if (a(XLEN - 1) = '1') then
      abs_return := twos(a);
    else
      abs_return := a;
    end if;

    return abs_return;

  end absolute;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Instruction
  func7  <= id_instr(31 downto 25);
  func3  <= id_instr(14 downto 12);
  opcode <= id_instr(6 downto 2);

  mul_func7  <= mul_instr(31 downto 25);
  mul_func3  <= mul_instr(14 downto 12);
  mul_opcode <= mul_instr(6 downto 2);

  xlen32 <= to_stdlogic(st_xlen = RV32I);

  -- Low words for MULW.
  opa32 <= opa(31 downto 0);
  opb32 <= opb(31 downto 0);

  -- Use signed magnitudes for the first source except in MULHU.
  p_select_operand_a : process (func3, func7, opa, opa32, opcode)

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Packed instruction fields select the first operand interpretation.
    variable multiplier_a : std_logic_vector(15 downto 0);

  begin
    multiplier_a := '0' & func7 & func3 & opcode;

    if instruction_matches(multiplier_a, MULW) then
        -- RV64
        mult_opa <= absolute(sext32(opa32));
    elsif instruction_matches(multiplier_a, MULHU) then
        mult_opa <= opa;
    else
        mult_opa <= absolute(opa);
    end if;
  end process p_select_operand_a;

  -- MULHSU and MULHU both use an unsigned second operand.
  p_select_operand_b : process (func3, func7, opb, opb32, opcode)

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Packed instruction fields select the second operand interpretation.
    variable multiplier_b : std_logic_vector(15 downto 0);

  begin
    multiplier_b := '0' & func7 & func3 & opcode;

    if instruction_matches(multiplier_b, MULW) then
        -- RV64
        mult_opb <= absolute(sext32(opb32));
    elsif instruction_matches(multiplier_b, MULHSU) then
        mult_opb <= opb;
    elsif instruction_matches(multiplier_b, MULHU) then
        mult_opb <= opb;
    else
        mult_opb <= absolute(opb);
    end if;
  end process p_select_operand_b;

  -- Derive the sign control from the operand types and widths.
  p_determine_sign : process (func3, func7, opa, opa32, opb, opb32, opcode)

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Instruction fields determine which operand signs contribute.
    variable multiplier_negate : std_logic_vector(15 downto 0);

  begin
    multiplier_negate := '0' & func7 & func3 & opcode;

    if instruction_matches(multiplier_negate, MUL) then
        mult_neg <= opa(XLEN - 1) xor opb(XLEN - 1);
    elsif instruction_matches(multiplier_negate, MULH) then
        mult_neg <= opa(XLEN - 1) xor opb(XLEN - 1);
    elsif instruction_matches(multiplier_negate, MULHSU) then
        mult_neg <= opa(XLEN - 1);
    elsif instruction_matches(multiplier_negate, MULHU) then
        mult_neg <= '0';
    elsif instruction_matches(multiplier_negate, MULW) then
        -- RV64
        mult_neg <= opa32(31) xor opb32(31);
    else
        mult_neg <= 'X';
    end if;
  end process p_determine_sign;

  -- Actual multiplier
  mult_r <= std_logic_vector(unsigned(mult_opa_reg) * unsigned(mult_opb_reg));

  -- Select the product or its modular negation.
  mult_r_signed <= twos_dxlen(mult_r_reg)
                   when (mult_neg_reg = '1') else mult_r_reg;

  -- Bypass internal stages when only the output is registered.

  gen_single_cycle : if gen_bypass : (LATENCY = 0) generate
    mul_instr <= id_instr;

    mult_opa_reg <= mult_opa;
    mult_opb_reg <= mult_opb;
    mult_neg_reg <= mult_neg;

    mult_r_reg <= mult_r;

    mult_r_signed_reg <= mult_r_signed;
  end generate gen_single_cycle;

  -- Hold the input stage while execution is stalled.

  gen_pipelined : if gen_registered : (LATENCY /= 0) generate

    -- Register holding instruction for multiplier-output-selector
    p_capture_instruction : process (clk)
    begin
      if (rising_edge(clk)) then
        if (ex_stall = '0') then
          mul_instr <= id_instr;
        end if;
      end if;
    end process p_capture_instruction;

    -- Registers holding multiplier operands
    p_capture_operands : process (clk)
    begin
      if (rising_edge(clk)) then
        if (ex_stall = '0') then
          mult_opa_reg <= mult_opa;
          mult_opb_reg <= mult_opb;
          mult_neg_reg <= mult_neg;
        end if;
      end if;
    end process p_capture_operands;

    -- Forward the raw and sign-adjusted products without intermediate registers.

    gen_input_only : if gen_operands : (LATENCY = 1) generate
      mult_r_reg <= mult_r;

      mult_r_signed_reg <= mult_r_signed;
    end generate gen_input_only;

    -- Register only the unsigned product between input and output.

    gen_product_stage : if gen_product : (LATENCY = 2) generate
      -- Register holding multiplier output
      p_capture_product : process (clk)
      begin
        if (rising_edge(clk)) then
          mult_r_reg <= mult_r;
        end if;
      end process p_capture_product;

      mult_r_signed_reg <= mult_r_signed;
    end generate gen_product_stage;

    -- Separate multiplication and sign selection into registered stages.

    gen_sign_stage : if gen_signed_product : (LATENCY /= 1 and LATENCY /= 2) generate
      -- Capture the full-width magnitude product.
      p_capture_product : process (clk)
      begin
        if (rising_edge(clk)) then
          mult_r_reg <= mult_r;
        end if;
      end process p_capture_product;

      -- Register holding sign correction
      p_register_sign_result : process (clk)
      begin
        if (rising_edge(clk)) then
          mult_r_signed_reg <= mult_r_signed;
        end if;
      end process p_register_sign_result;

    end generate gen_sign_stage;

  end generate gen_pipelined;

  -- Final output register
  p_register_output : process (clk)

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The delayed instruction selects the low half, high half or sign-extended word.
    variable output_register : std_logic_vector(15 downto 0);

  begin
    if (rising_edge(clk)) then
      output_register := '0' & mul_func7 & mul_func3 & mul_opcode;

      if instruction_matches(output_register, MUL) then
          mul_r <= mult_r_signed_reg(XLEN - 1 downto 0);
      elsif instruction_matches(output_register, MULW) then
          -- RV64
          mul_r <= sext32(mult_r_signed_reg(31 downto 0));
      else
          mul_r <= mult_r_signed_reg(DXLEN - 1 downto XLEN);
      end if;
    end if;
  end process p_register_output;

  -- Stall / Bubble generation
  p_decode_multiply : process (func3, func7, opcode, xlen32)

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Decode the incoming operation and reject MULW in 32-bit mode.
    variable generation : std_logic_vector(15 downto 0);

  begin
    generation := '0' & func7 & func3 & opcode;

    if instruction_matches(generation, MUL) then
        is_mul <= '1';
    elsif instruction_matches(generation, MULH) then
        is_mul <= '1';
    elsif instruction_matches(generation, MULW) then
        is_mul <= not xlen32;
    elsif instruction_matches(generation, MULHSU) then
        is_mul <= '1';
    elsif instruction_matches(generation, MULHU) then
        is_mul <= '1';
    else
        is_mul <= '0';
    end if;
  end process p_decode_multiply;

  -- Reset asynchronously and release the result after the wait counter expires.
  p_control_stall : process (clk, rstn)
  begin
    if (rstn = '0') then
      state      <= STATE_IDLE;
      cnt        <= std_logic_vector(to_unsigned(LATENCY, cnt'length));
      mul_bubble <= '1';
      mul_stall  <= '0';
    elsif (rising_edge(clk)) then
      mul_bubble <= '1';

      case (state) is
        when STATE_IDLE =>
          if (ex_stall = '0') then
            if (id_bubble = '0' and is_mul = '1') then
              if (LATENCY = 0) then
                mul_bubble <= '0';
                mul_stall  <= '0';
              else
                state      <= STATE_WAIT;
                cnt        <= std_logic_vector(unsigned(cnt) - "01");
                mul_bubble <= '1';
                mul_stall  <= '1';
              end if;
            end if;
          end if;
        when STATE_WAIT =>
          if (reduce_or(cnt) = '1') then
            cnt <= std_logic_vector(unsigned(cnt) - "01");
          else
            state      <= STATE_IDLE;
            cnt        <= std_logic_vector(to_unsigned(LATENCY, cnt'length));
            mul_bubble <= '0';
            mul_stall  <= '0';
          end if;
        when others =>
          null;
      end case;
    end if;
  end process p_control_stall;

end rtl;
