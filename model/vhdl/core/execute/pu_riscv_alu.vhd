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
--              Core - Arithmetic & Logical Unit                              --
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

-- Arithmetic, logic and control register operations.
entity pu_riscv_alu is
  generic (
    -- Processor word size and interface dimensions.
    XLEN    : integer   := 64;
    ILEN    : integer   := 64;
    HAS_RVC : std_logic := '1'
  );
  port (
    -- Reset and clock connections.
    rstn : in    std_logic;
    clk  : in    std_logic;

    -- Execution stage backpressure.
    ex_stall : in    std_logic;

    -- Program counter
    id_pc : in    std_logic_vector(XLEN - 1 downto 0);

    -- Decode validity and instruction data.
    id_bubble : in    std_logic;
    id_instr  : in    std_logic_vector(ILEN - 1 downto 0);

    -- Execution operand values.
    opa : in    std_logic_vector(XLEN - 1 downto 0);
    opb : in    std_logic_vector(XLEN - 1 downto 0);

    -- to WB
    alu_bubble : out   std_logic;
    alu_r      : out   std_logic_vector(XLEN - 1 downto 0);

    -- To State
    ex_csr_reg  : out   std_logic_vector(11 downto 0);
    ex_csr_wval : out   std_logic_vector(XLEN - 1 downto 0);
    ex_csr_we   : out   std_logic;

    -- From State
    st_csr_rval : in    std_logic_vector(XLEN - 1 downto 0);
    st_xlen     : in    std_logic_vector(1 downto 0)
  );
end pu_riscv_alu;

-- Select an arithmetic result or forward a control register access.
architecture rtl of pu_riscv_alu is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Selection field width.
  constant SBITS : integer := integer(log2(real(XLEN)));

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Instruction fields used for operation selection.
  signal opcode    : std_logic_vector(6 downto 2);
  signal func3     : std_logic_vector(2 downto 0);
  signal func7     : std_logic_vector(6 downto 0);
  signal rs1       : std_logic_vector(4 downto 0);
  signal xlen32    : std_logic;
  signal has_rvc_s : std_logic;

  -- Operand generation
  signal opa32   : std_logic_vector(31 downto 0);
  signal opb32   : std_logic_vector(31 downto 0);
  signal shamt   : std_logic_vector(SBITS - 1 downto 0);
  signal shamt32 : std_logic_vector(4 downto 0);
  signal csri    : std_logic_vector(XLEN - 1 downto 0);

  -- Shared operation classifier and combinational bit-manipulation result.
  signal bit_operation : bit_operation_t;
  signal bit_result    : std_logic_vector(XLEN - 1 downto 0);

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
    variable sext32_return : std_logic_vector(XLEN - 1 downto 0);
  begin
    sign          := operand(31);
    sext32_return := ((XLEN - 1 downto 31 => sign) & operand(30 downto 0));
    return sext32_return;
  end sext32;

  -- Each leaf holds its scan position or XLEN when its bit is absent.
  -- All priority decisions and additions operate on equal-sized halves.
  function count_bits (
    -- Select a scan direction and width for the unsigned source.
    operand : unsigned(XLEN - 1 downto 0);
    operation : bit_operation_t
  ) return unsigned is
    ----------------------------------------------------------------------------
    -- Types
    ----------------------------------------------------------------------------
    -- A missing set bit uses the representable sentinel XLEN.

    type count_tree_t is array (1 to 2 * XLEN - 1) of natural range 0 to XLEN;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The root is node one. The second half of the array contains leaves.
    variable position   : count_tree_t;
    variable population : count_tree_t;
    variable scan_bits  : unsigned(XLEN - 1 downto 0);
    variable word_mode  : boolean;
  begin
    word_mode := operation = BM_CLZW or operation = BM_CTZW or operation = BM_CPOPW;
    scan_bits := operand;
    for lane in 0 to XLEN - 1 loop
      if operation = BM_CLZ then
        scan_bits(lane) := operand(XLEN - 1 - lane);
      end if;
      if operation = BM_CLZW then
        scan_bits(lane) := operand(31 - (lane mod 32));
      end if;
      if word_mode and lane >= 32 then
        scan_bits(lane) := '0';
      end if;
      if scan_bits(lane) = '1' then
        position(XLEN + lane)   := lane;
        population(XLEN + lane) := 1;
      else
        position(XLEN + lane)   := XLEN;
        population(XLEN + lane) := 0;
      end if;
    end loop;
    -- Select the first nonempty subtree and sum both population counts.
    for node in XLEN - 1 downto 1 loop
      if position(2 * node) = XLEN then
        position(node) := position(2 * node + 1);
      else
        position(node) := position(2 * node);
      end if;
      population(node) := population(2 * node) + population(2 * node + 1);
    end loop;
    if operation = BM_CPOP or operation = BM_CPOPW then
      return to_unsigned(population(1), XLEN);
    elsif word_mode and position(1) = XLEN then
      return to_unsigned(32, XLEN);
    end if;
    return to_unsigned(position(1), XLEN);
  end function count_bits;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Instruction
  func7  <= id_instr(31 downto 25);
  func3  <= id_instr(14 downto 12);
  opcode <= id_instr(6 downto 2);

  xlen32    <= to_stdlogic(st_xlen = RV32I);
  has_rvc_s <= to_stdlogic(HAS_RVC /= '0');

  opa32   <= opa(31 downto 0);
  opb32   <= opb(31 downto 0);
  shamt   <= opb(SBITS - 1 downto 0);
  shamt32 <= opb(4 downto 0);

  -- Address generation and integer bit manipulation. Shift amounts come from
  -- the forwarded register or from the decoded immediate, modulo the operand width.
  bit_operation <= decode_bit_operation(id_instr(31 downto 0), xlen32);

  -- Select the bit manipulation result before the main ALU output multiplexer.
  p_bit_result : process (opa, opb, shamt, shamt32, bit_operation)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Use full-width operands for shifts and a double-width carry-less product.
    variable a             : unsigned(XLEN - 1 downto 0);
    variable b             : unsigned(XLEN - 1 downto 0);
    variable word_unsigned : unsigned(XLEN - 1 downto 0);
    variable one_hot       : unsigned(XLEN - 1 downto 0);
    variable product       : unsigned(2 * XLEN - 1 downto 0);
    variable result_value  : unsigned(XLEN - 1 downto 0);
    variable amount        : natural range 0 to XLEN - 1;
    variable word_amount   : natural range 0 to 31;
  begin
    a           := unsigned(opa);
    b           := unsigned(opb);
    amount      := 0;
    word_amount := 0;
    if bit_operation /= BM_NONE then
      amount      := to_integer(unsigned(shamt));
      word_amount := to_integer(unsigned(shamt32));
    end if;
    one_hot       := shift_left(to_unsigned(1, XLEN), amount);
    word_unsigned := resize(a(31 downto 0), XLEN);
    product       := (others => '0');
    result_value  := (others => '0');
    case bit_operation is
      when BM_SH1ADD => result_value := shift_left(a, 1) + b;
      when BM_SH2ADD => result_value := shift_left(a, 2) + b;
      when BM_SH3ADD => result_value := shift_left(a, 3) + b;
      when BM_ADD_UW => result_value := word_unsigned + b;
      when BM_SH1ADD_UW => result_value := shift_left(word_unsigned, 1) + b;
      when BM_SH2ADD_UW => result_value := shift_left(word_unsigned, 2) + b;
      when BM_SH3ADD_UW => result_value := shift_left(word_unsigned, 3) + b;
      when BM_SLLI_UW => result_value := shift_left(word_unsigned, amount);
      when BM_ANDN => result_value := a and not b;
      when BM_ORN => result_value := a or not b;
      when BM_XNOR => result_value := a xor not b;
      when BM_CLZ | BM_CTZ | BM_CPOP | BM_CLZW | BM_CTZW | BM_CPOPW =>
        result_value := count_bits(a, bit_operation);
      when BM_MIN =>
        if signed(a) < signed(b) then result_value := a; else result_value := b; end if;
      when BM_MINU =>
        if a < b then result_value := a; else result_value := b; end if;
      when BM_MAX =>
        if signed(a) > signed(b) then result_value := a; else result_value := b; end if;
      when BM_MAXU =>
        if a > b then result_value := a; else result_value := b; end if;
      when BM_SEXT_B => result_value := unsigned(resize(signed(a(7 downto 0)), XLEN));
      when BM_SEXT_H => result_value := unsigned(resize(signed(a(15 downto 0)), XLEN));
      when BM_ZEXT_H => result_value := resize(a(15 downto 0), XLEN);
      when BM_ROL => result_value := rotate_left(a, amount);
      when BM_ROR => result_value := rotate_right(a, amount);
      when BM_ROLW => result_value := unsigned(resize(signed(rotate_left(a(31 downto 0), word_amount)), XLEN));
      when BM_RORW => result_value := unsigned(resize(signed(rotate_right(a(31 downto 0), word_amount)), XLEN));
      when BM_ORC_B =>
        for i in 0 to XLEN / 8 - 1 loop
          result_value(i * 8 + 7 downto i * 8) := (others => reduce_or(opa(i * 8 + 7 downto i * 8)));
        end loop;
      when BM_REV8 =>
        for i in 0 to XLEN / 8 - 1 loop
          result_value(i * 8 + 7 downto i * 8) := a(XLEN - 1 - i * 8 downto XLEN - 8 - i * 8);
        end loop;
      when BM_BCLR => result_value := a and not one_hot;
      when BM_BEXT => result_value(0) := a(amount);
      when BM_BINV => result_value := a xor one_hot;
      when BM_BSET => result_value := a or one_hot;
      when BM_CLMUL | BM_CLMULH | BM_CLMULR =>
        -- Polynomial multiplication uses XOR for accumulation, with no carry.
        for i in 0 to XLEN - 1 loop
          product := product xor (shift_left(resize(a, 2 * XLEN), i) and (product'range => b(i)));
        end loop;
        case bit_operation is
          when BM_CLMUL => result_value := product(XLEN - 1 downto 0);
          when BM_CLMULH => result_value := product(2 * XLEN - 1 downto XLEN);
          when others => result_value := product(2 * XLEN - 2 downto XLEN - 1);
        end case;
      when BM_NONE => null;
    end case;
    bit_result <= std_logic_vector(result_value);
  end process p_bit_result;

  -- ALU operations
  p_compute_result : process (clk, rstn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Arithmetic operation selection.
    variable operations : std_logic_vector(15 downto 0);
  begin
    if (rstn = '0') then
      alu_r <= (others => '0');
    elsif (rising_edge(clk)) then
      if (ex_stall = '0') then
        operations := xlen32 & func7 & func3 & opcode;
        if bit_operation /= BM_NONE then
          alu_r <= bit_result;
        elsif instruction_matches(operations, LUI) then
          -- actually just opB, but simplify encoding
          alu_r <= std_logic_vector(unsigned(opa) + unsigned(opb));
        elsif instruction_matches(operations, AUIPC) then
          alu_r <= std_logic_vector(unsigned(opa) + unsigned(opb));
        elsif instruction_matches(operations, JAL) or instruction_matches(operations, JALR) then
          -- Expanded compressed jumps carry 01 in the low bits.
          if has_rvc_s = '1' and id_instr(1 downto 0) = "01" then
            alu_r <= std_logic_vector(unsigned(id_pc) + 2);
          else
            alu_r <= std_logic_vector(unsigned(id_pc) + 4);
          end if;
        -- logical operators
        elsif instruction_matches(operations, ADDI) then
          alu_r <= std_logic_vector(unsigned(opa) + unsigned(opb));
        elsif instruction_matches(operations, ADDX) then
          alu_r <= std_logic_vector(unsigned(opa) + unsigned(opb));
        elsif instruction_matches(operations, ADDIW) then
          -- RV64
          alu_r <= sext32(std_logic_vector(unsigned(opa32) + unsigned(opb32)));
        elsif instruction_matches(operations, ADDW) then
          -- RV64
          alu_r <= sext32(std_logic_vector(unsigned(opa32) + unsigned(opb32)));
        elsif instruction_matches(operations, SUBX) then
          alu_r <= std_logic_vector(unsigned(opa) - unsigned(opb));
        elsif instruction_matches(operations, SUBW) then
          -- RV64
          alu_r <= sext32(std_logic_vector(unsigned(opa32) - unsigned(opb32)));
        elsif instruction_matches(operations, XORI) then
          alu_r <= opa xor opb;
        elsif instruction_matches(operations, XORX) then
          alu_r <= opa xor opb;
        elsif instruction_matches(operations, ORI) then
          alu_r <= opa or opb;
        elsif instruction_matches(operations, ORX) then
          alu_r <= opa or opb;
        elsif instruction_matches(operations, ANDI) then
          alu_r <= opa and opb;
        elsif instruction_matches(operations, ANDX) then
          alu_r <= opa and opb;
        elsif instruction_matches(operations, SLLI) then
          alu_r <= std_logic_vector(unsigned(opa) sll to_integer(unsigned(shamt)));
        elsif instruction_matches(operations, SLLX) then
          alu_r <= std_logic_vector(unsigned(opa) sll to_integer(unsigned(shamt)));
        elsif instruction_matches(operations, SLLIW) then
          -- RV64
          alu_r <= sext32(std_logic_vector(unsigned(opa32) sll to_integer(unsigned(shamt32))));
        elsif instruction_matches(operations, SLLW) then
          -- RV64
          alu_r <= sext32(std_logic_vector(unsigned(opa32) sll to_integer(unsigned(shamt32))));
        elsif instruction_matches(operations, SLTI) then
          if (not opa(XLEN - 1) & opa(XLEN - 2 downto 0)) < (not opb(XLEN - 1) & opb(XLEN - 2 downto 0)) then
            alu_r <= std_logic_vector(to_unsigned(1, XLEN));
          else
            alu_r <= (others => '0');
          end if;
        elsif instruction_matches(operations, SLT) then
          if (not opa(XLEN - 1) & opa(XLEN - 2 downto 0)) < (not opb(XLEN - 1) & opb(XLEN - 2 downto 0)) then
            alu_r <= std_logic_vector(to_unsigned(1, XLEN));
          else
            alu_r <= (others => '0');
          end if;
        elsif instruction_matches(operations, SLTIU) then
          if (opa < opb) then
            alu_r <= std_logic_vector(to_unsigned(1, XLEN));
          else
            alu_r <= (others => '0');
          end if;
        elsif instruction_matches(operations, SLTU) then
          if (opa < opb) then
            alu_r <= std_logic_vector(to_unsigned(1, XLEN));
          else
            alu_r <= (others => '0');
          end if;
        elsif instruction_matches(operations, SRLI) then
          alu_r <= std_logic_vector(unsigned(opa) srl to_integer(unsigned(shamt)));
        elsif instruction_matches(operations, SRLX) then
          alu_r <= std_logic_vector(unsigned(opa) srl to_integer(unsigned(shamt)));
        elsif instruction_matches(operations, SRLIW) then
          -- RV64
          alu_r <= sext32(std_logic_vector(unsigned(opa32) srl to_integer(unsigned(shamt32))));
        elsif instruction_matches(operations, SRLW) then
          -- RV64
          alu_r <= sext32(std_logic_vector(unsigned(opa32) srl to_integer(unsigned(shamt32))));
        elsif instruction_matches(operations, SRAI) then
          alu_r <= std_logic_vector(shift_right(signed(opa), to_integer(unsigned(shamt))));
        elsif instruction_matches(operations, SRAX) then
          alu_r <= std_logic_vector(shift_right(signed(opa), to_integer(unsigned(shamt))));
        elsif instruction_matches(operations, SRAIW) then
          alu_r <= std_logic_vector(shift_right(signed(sext32(opa32)), to_integer(unsigned(shamt32))));
        elsif instruction_matches(operations, SRAW) then
          alu_r <= std_logic_vector(shift_right(signed(sext32(opa32)), to_integer(unsigned(shamt32))));
        -- CSR access
        elsif instruction_matches(operations(14 downto 0), CSRRW(14 downto 0)) then
          alu_r <= (alu_r'range => '0') or st_csr_rval;
        elsif instruction_matches(operations(14 downto 0), CSRRWI(14 downto 0)) then
          alu_r <= (alu_r'range => '0') or st_csr_rval;
        elsif instruction_matches(operations(14 downto 0), CSRRS(14 downto 0)) then
          alu_r <= (alu_r'range => '0') or st_csr_rval;
        elsif instruction_matches(operations(14 downto 0), CSRRSI(14 downto 0)) then
          alu_r <= (alu_r'range => '0') or st_csr_rval;
        elsif instruction_matches(operations(14 downto 0), CSRRC(14 downto 0)) then
          alu_r <= (alu_r'range => '0') or st_csr_rval;
        elsif instruction_matches(operations(14 downto 0), CSRRCI(14 downto 0)) then
          alu_r <= (alu_r'range => '0') or st_csr_rval;
        else
          alu_r <= (others => 'X');
        end if;
      end if;
    end if;
  end process p_compute_result;

  -- On the rising edge of clk, propagate bubble.
  p_propagate_bubble : process (clk, rstn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Pipeline validity calculation.
    variable bubble : std_logic_vector(15 downto 0);
  begin
    if (rstn = '0') then
      alu_bubble <= '1';
    elsif (rising_edge(clk)) then
      if (ex_stall = '0') then
        bubble := xlen32 & func7 & func3 & opcode;
        if bit_operation /= BM_NONE then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, LUI) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, AUIPC) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, JAL) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, JALR) then
          alu_bubble <= id_bubble;
        -- logical operators
        elsif instruction_matches(bubble, ADDI) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, ADDX) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, ADDIW) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, ADDW) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SUBX) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SUBW) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, XORI) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, XORX) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, ORI) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, ORX) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, ANDI) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, ANDX) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SLLI) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SLLX) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SLLIW) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SLLW) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SLTI) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SLT) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SLTIU) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SLTU) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SRLI) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SRLX) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SRLIW) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SRLW) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SRAI) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SRAX) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SRAIW) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble, SRAW) then
          alu_bubble <= id_bubble;
        -- CSR access
        elsif instruction_matches(bubble(14 downto 0), CSRRW(14 downto 0)) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble(14 downto 0), CSRRWI(14 downto 0)) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble(14 downto 0), CSRRS(14 downto 0)) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble(14 downto 0), CSRRSI(14 downto 0)) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble(14 downto 0), CSRRC(14 downto 0)) then
          alu_bubble <= id_bubble;
        elsif instruction_matches(bubble(14 downto 0), CSRRCI(14 downto 0)) then
          alu_bubble <= id_bubble;
        else
          alu_bubble <= '1';
        end if;
      end if;
    end if;
  end process p_propagate_bubble;

  -- CSR
  ex_csr_reg <= id_instr(31 downto 20);
  csri       <= ((XLEN - 1 downto 5 => '0') & opb(4 downto 0));

  -- Determine CSR access.
  p_csr_access : process (opa, csri, func3, func7, id_bubble, id_instr, opcode, st_csr_rval)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Control register access fields.
    variable csr : std_logic_vector(15 downto 0);
  begin
    csr := id_bubble & func7 & func3 & opcode;
    if id_bubble = '0' and instruction_matches(csr, CSRRW) then
      ex_csr_we   <= '1';
      ex_csr_wval <= opa;
    elsif id_bubble = '0' and instruction_matches(csr, CSRRWI) then
      ex_csr_we   <= '1';
      ex_csr_wval <= csri;
    elsif id_bubble = '0' and instruction_matches(csr, CSRRS) then
      ex_csr_we   <= reduce_or(id_instr(19 downto 15));
      ex_csr_wval <= st_csr_rval or opa;
    elsif id_bubble = '0' and instruction_matches(csr, CSRRSI) then
      ex_csr_we   <= reduce_or(csri);
      ex_csr_wval <= st_csr_rval or csri;
    elsif id_bubble = '0' and instruction_matches(csr, CSRRC) then
      ex_csr_we   <= reduce_or(id_instr(19 downto 15));
      ex_csr_wval <= st_csr_rval and not opa;
    elsif id_bubble = '0' and instruction_matches(csr, CSRRCI) then
      ex_csr_we   <= reduce_or(csri);
      ex_csr_wval <= st_csr_rval and not csri;
    else
      ex_csr_we   <= '0';
      ex_csr_wval <= (others => 'X');
    end if;
  end process p_csr_access;

end rtl;
