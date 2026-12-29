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
--              Core - Division Unit                                          --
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

use work.pu_riscv_vhdl_pkg.all;
use work.vhdl_pkg.all;

-- Iterative division and remainder selection.
entity pu_riscv_divider is
  generic (
    -- Processor word size and interface dimensions.
    XLEN : integer := 64;
    ILEN : integer := 64
    );
  port (
    -- Reset and clock connections.
    rstn : in std_logic;
    clk  : in std_logic;

    -- Execution stage backpressure.
    ex_stall  : in  std_logic;
    div_stall : out std_logic;

    -- Decode validity and instruction data.
    id_bubble : in std_logic;
    id_instr  : in std_logic_vector(ILEN-1 downto 0);

    -- Execution operand values.
    opa : in std_logic_vector(XLEN-1 downto 0);
    opb : in std_logic_vector(XLEN-1 downto 0);

    -- From State
    st_xlen : in std_logic_vector(1 downto 0);

    -- To WB
    div_bubble : out std_logic;
    div_r      : out std_logic_vector(XLEN-1 downto 0)
    );
end pu_riscv_divider;

-- Track partial results and apply the requested quotient or remainder sign.
architecture rtl of pu_riscv_divider is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Extend the sign bit of a 32-bit operand.
  function sext32 (
    -- Input operand for arithmetic conversion.
    operand : std_logic_vector(31 downto 0)

    ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Operand sign for the arithmetic result.
    variable sign          : std_logic;
    variable sext32_return : std_logic_vector (XLEN-1 downto 0);
  begin
    sign          := operand(31);
    sext32_return := ((XLEN-1 downto 31 => sign) & operand(30 downto 0));
    return sext32_return;
  end sext32;

  -- Compute the two's complement of the operand.
  function twos (
    -- Input value for the conversion.
    a : std_logic_vector(XLEN-1 downto 0)
    ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the result of twos.
    variable twos_return : std_logic_vector (XLEN-1 downto 0);
  begin
    twos_return := std_logic_vector(unsigned(not a) + 1);
    return twos_return;
  end twos;

  -- Return the magnitude of the signed operand.
  function absolute (
    -- Input value for the conversion.
    a : std_logic_vector(XLEN-1 downto 0)
    ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the result of abs.
    variable abs_return : std_logic_vector (XLEN-1 downto 0);
  begin
    if (a(XLEN-1) = '1') then
      abs_return := twos(a);
    else
      abs_return := a;
    end if;

    return abs_return;
  end absolute;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Control state encodings.
  constant ST_CHK : std_logic_vector(1 downto 0) := "00";
  constant ST_DIV : std_logic_vector(1 downto 0) := "01";
  constant ST_RES : std_logic_vector(1 downto 0) := "10";

  -- Counter width.
  constant CNT_SIZE : integer := integer(log2(real(XLEN)));

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Effective operand width selection.
  signal xlen32    : std_logic;
  signal div_instr : std_logic_vector(ILEN-1 downto 0);

  -- Instruction fields used for operation selection.
  signal opcode     : std_logic_vector(6 downto 2);
  signal div_opcode : std_logic_vector(6 downto 2);
  signal func3      : std_logic_vector(2 downto 0);
  signal div_func3  : std_logic_vector(2 downto 0);
  signal func7      : std_logic_vector(6 downto 0);
  signal div_func7  : std_logic_vector(6 downto 0);

  -- Operand generation
  signal opa32 : std_logic_vector(31 downto 0);
  signal opb32 : std_logic_vector(31 downto 0);

  -- Iteration count.
  signal cnt   : std_logic_vector(CNT_SIZE-1 downto 0);
  signal neg_q : std_logic;             -- negate quotient
  signal neg_s : std_logic;             -- negate remainder

  -- divider internals
  signal pa_p         : std_logic_vector(XLEN-1 downto 0);
  signal pa_a         : std_logic_vector(XLEN-1 downto 0);
  signal pa_shifted_p : std_logic_vector(XLEN-1 downto 0);
  signal pa_shifted_a : std_logic_vector(XLEN-1 downto 0);

  -- Intermediate arithmetic for division.
  signal p_minus_b : std_logic_vector(XLEN downto 0);
  signal b         : std_logic_vector(XLEN-1 downto 0);

  -- FSM
  -- Current execution state.
  signal state : std_logic_vector(1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Instruction
  func7  <= id_instr(31 downto 25);
  func3  <= id_instr(14 downto 12);
  opcode <= id_instr(6 downto 2);

  div_func7  <= div_instr(31 downto 25);
  div_func3  <= div_instr(14 downto 12);
  div_opcode <= div_instr(6 downto 2);

  xlen32 <= to_stdlogic(st_xlen = RV32I);

  -- retain instruction
  p_decode_divide : process (clk)
  begin
    if (rising_edge(clk)) then
      if (ex_stall = '0') then
        div_instr <= id_instr;
      end if;
    end if;
  end process p_decode_divide;

  -- 32bit operands
  opa32 <= opa(31 downto 0);
  opb32 <= opb(31 downto 0);

  -- Divide operations
  pa_shifted_p <= pa_p(XLEN-2 downto 0) & pa_a(XLEN-1);
  pa_shifted_a <= std_logic_vector(unsigned(pa_a) sll 1);
  p_minus_b    <= std_logic_vector(('0' & unsigned(pa_shifted_p))-('0' & unsigned(b)));

  -- Division: bit-serial. Max XLEN cycles
  -- q = z/d + s
  -- z: Dividend
  -- d: Divisor
  -- q: Quotient
  -- s: Remainder
  -- On the rising edge of clk, update divide step.
  p_divide_step : process (clk, rstn)

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Intermediate values for the division step.
    variable dividor_register : std_logic_vector(15 downto 0);
    variable result_st        : std_logic_vector(15 downto 0);
  begin
    if (rstn = '0') then
      state      <= ST_CHK;
      div_bubble <= '1';
      div_stall  <= '0';

      div_r <= (others => 'X');

      pa_p  <= (others => 'X');
      pa_a  <= (others => 'X');
      b     <= (others => 'X');
      neg_q <= 'X';
      neg_s <= 'X';
    elsif (rising_edge(clk)) then
      div_bubble <= '1';
      case (state) is
        --  * Check for exceptions (divide by zero, signed overflow)
        --  * Setup dividor registers
        when ST_CHK =>
          if (ex_stall = '0' and id_bubble = '0') then
            dividor_register := xlen32 & func7 & func3 & opcode;
            if instruction_matches(dividor_register, DIV) then
                -- signed divide by zero
                if (reduce_nor(opb) = '1') then
                  div_r      <= (others => '1');  -- =-1
                  div_bubble <= '0';
                elsif (signed(opa) = shift_left(to_signed(1, XLEN), XLEN-1) and reduce_and(opb) = '1') then  -- signed overflow (Dividend=-2^(XLEN-1), Divisor=-1)
                  div_r      <= opa;
                  div_bubble <= '0';
                else
                  cnt       <= (others => '1');
                  state     <= ST_DIV;
                  div_stall <= '1';

                  neg_q <= opa(XLEN-1) xor opb(XLEN-1);
                  neg_s <= opa(XLEN-1);

                  pa_p <= (others => '0');
                  pa_a <= absolute(opa);
                  b    <= absolute(opb);
                end if;
            elsif instruction_matches(dividor_register, DIVW) then
                -- signed divide by zero
                if (reduce_nor(opb32) = '1') then
                  div_r      <= (others => '1');  -- =-1
                  div_bubble <= '0';
                elsif (opa32 = X"80000000" and reduce_and(opb32) = '1') then  -- signed overflow (Dividend=-2^(XLEN-1), Divisor=-1)
                  div_r      <= sext32((31 => '1', 30 downto 0 => '0'));
                  div_bubble <= '0';
                else
                  cnt       <= std_logic_vector(to_unsigned(31, CNT_SIZE));
                  state     <= ST_DIV;
                  div_stall <= '1';

                  neg_q <= opa32(31) xor opb32(31);
                  neg_s <= opa32(31);

                  pa_p <= (others => '0');
                  pa_a <= std_logic_vector(shift_left(unsigned(absolute(sext32(opa32))), XLEN-32));
                  b    <= absolute(sext32(opb32));
                end if;
            elsif instruction_matches(dividor_register, DIVU) then
                -- unsigned divide by zero
                if (reduce_nor(opb) = '1') then
                  div_r      <= (others => '1');  -- = 2^XLEN -1
                  div_bubble <= '0';
                else
                  cnt       <= (others => '1');
                  state     <= ST_DIV;
                  div_stall <= '1';

                  neg_q <= '0';
                  neg_s <= '0';

                  pa_p <= (others => '0');
                  pa_a <= opa;
                  b    <= opb;
                end if;
            elsif instruction_matches(dividor_register, DIVUW) then
                -- unsigned divide by zero
                if (reduce_nor(opb32) = '1') then
                  div_r      <= (others => '1');  -- = 2^XLEN -1
                  div_bubble <= '0';
                else
                  cnt       <= std_logic_vector(to_unsigned(31, CNT_SIZE));
                  state     <= ST_DIV;
                  div_stall <= '1';

                  neg_q <= '0';
                  neg_s <= '0';

                  pa_p <= (others                    => '0');
                  pa_a <= std_logic_vector(shift_left(resize(unsigned(opa32), XLEN), XLEN-32));
                  b    <= std_logic_vector(resize(unsigned(opb32), XLEN));
                end if;
            elsif instruction_matches(dividor_register, REMX) then
                -- signed divide by zero
                if (reduce_nor(opb) = '1') then
                  div_r      <= opa;
                  div_bubble <= '0';
                elsif (signed(opa) = shift_left(to_signed(1, XLEN), XLEN-1) and reduce_and(opb) = '1') then  -- signed overflow (Dividend=-2^(XLEN-1), Divisor=-1)
                  div_r      <= (others => '0');
                  div_bubble <= '0';
                else
                  cnt       <= (others => '1');
                  state     <= ST_DIV;
                  div_stall <= '1';

                  neg_q <= opa(XLEN-1) xor opb(XLEN-1);
                  neg_s <= opa(XLEN-1);

                  pa_p <= (others => '0');
                  pa_a <= absolute(opa);
                  b    <= absolute(opb);
                end if;
            elsif instruction_matches(dividor_register, REMW) then
                -- signed divide by zero
                if (reduce_nor(opb32) = '1') then
                  div_r      <= sext32(opa32);
                  div_bubble <= '0';
                elsif (opa32 = X"80000000" and reduce_and(opb32) = '1') then  -- signed overflow (Dividend=-2^(XLEN-1), Divisor=-1)
                  div_r      <= (others => '0');
                  div_bubble <= '0';
                else
                  cnt       <= std_logic_vector(to_unsigned(31, CNT_SIZE));
                  state     <= ST_DIV;
                  div_stall <= '1';

                  neg_q <= opa32(31) xor opb32(31);
                  neg_s <= opa32(31);

                  pa_p <= (others => '0');
                  pa_a <= std_logic_vector(shift_left(unsigned(absolute(sext32(opa32))), XLEN-32));
                  b    <= absolute(sext32(opb32));
                end if;
            elsif instruction_matches(dividor_register, REMU) then
                -- unsigned divide by zero
                if (reduce_nor(opb) = '1') then
                  div_r      <= opa;
                  div_bubble <= '0';
                else
                  cnt       <= (others => '1');
                  state     <= ST_DIV;
                  div_stall <= '1';

                  neg_q <= '0';
                  neg_s <= '0';

                  pa_p <= (others => '0');
                  pa_a <= opa;
                  b    <= opb;
                end if;
            elsif instruction_matches(dividor_register, REMUW) then
                if (reduce_nor(opb32) = '1') then
                  div_r      <= sext32(opa32);
                  div_bubble <= '0';
                else
                  cnt       <= std_logic_vector(to_unsigned(31, CNT_SIZE));
                  state     <= ST_DIV;
                  div_stall <= '1';

                  neg_q <= '0';
                  neg_s <= '0';

                  pa_p <= (others                      => '0');
                  pa_a <= std_logic_vector(shift_left(resize(unsigned(opa32), XLEN), XLEN-32));
                  b    <= std_logic_vector(resize(unsigned(opb32), XLEN));
                end if;
            else
                null;
            end if;
          end if;
        -- actual division loop
        when ST_DIV =>
          cnt <= std_logic_vector(unsigned(cnt) - "01");
          if (reduce_nor(cnt) = '1') then
            state <= ST_RES;
          end if;
          -- restoring divider section
          if (p_minus_b(XLEN) = '1') then  -- sub gave negative result
            pa_p <= pa_shifted_p;       -- restore
            pa_a <= (pa_shifted_a(XLEN-1 downto 1) & '0');  -- shift in '0' for Q
          else                          -- sub gave positive result
            -- store sub result
            pa_p <= p_minus_b(XLEN-1 downto 0);
            pa_a <= (pa_shifted_a(XLEN-1 downto 1) & '1');  -- shift in '1' for Q
          end if;
        -- Result
        when ST_RES =>
          state      <= ST_CHK;
          div_bubble <= '0';
          div_stall  <= '0';
          result_st  := '0' & div_func7 & div_func3 & div_opcode;
          if instruction_matches(result_st, DIV) then
              if (neg_q = '1') then
                div_r <= twos(pa_a);
              else
                div_r <= pa_a;
              end if;
          elsif instruction_matches(result_st, DIVW) then
              if (neg_q = '1') then
                div_r <= sext32(twos(pa_a)(31 downto 0));
              else
                div_r <= sext32(pa_a(31 downto 0));
              end if;
          elsif instruction_matches(result_st, DIVU) then
              div_r <= pa_a;
          elsif instruction_matches(result_st, DIVUW) then
              div_r <= sext32(pa_a(31 downto 0));
          elsif instruction_matches(result_st, REMX) then
              if (neg_s = '1') then
                div_r <= twos(pa_p);
              else
                div_r <= pa_p;
              end if;
          elsif instruction_matches(result_st, REMW) then
              if (neg_s = '1') then
                div_r <= sext32(twos(pa_p)(31 downto 0));
              else
                div_r <= sext32(pa_p(31 downto 0));
              end if;
          elsif instruction_matches(result_st, REMU) then
              div_r <= pa_p;
          elsif instruction_matches(result_st, REMUW) then
              div_r <= sext32(pa_p(31 downto 0));
          else
              div_r <= (others => 'X');
          end if;
        when others =>
          null;
      end case;
    end if;
  end process p_divide_step;
end rtl;
