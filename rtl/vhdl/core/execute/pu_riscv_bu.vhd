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
--              Core - Branch Unit                                            --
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

-- Branch resolution, redirect requests and exception handling.
entity pu_riscv_bu is
  generic (
    -- Processor word size and interface dimensions.
    XLEN           : integer := 64;
    ILEN           : integer := 64;
    EXCEPTION_SIZE : integer := 16;
    BP_GLOBAL_BITS : integer := 2;

    -- Instruction set feature switches.
    HAS_RVC : std_logic                     := '1';
    PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000"
  );
  port (
    -- Reset and clock connections.
    rstn : in    std_logic;
    clk  : in    std_logic;

    -- Execution stage backpressure.
    ex_stall : in    std_logic;
    st_flush : in    std_logic;

    -- Program counter
    id_pc         : in    std_logic_vector(XLEN - 1 downto 0);
    bu_nxt_pc     : out   std_logic_vector(XLEN - 1 downto 0);
    bu_flush      : out   std_logic;
    bu_cacheflush : out   std_logic;
    id_bp_predict : in    std_logic_vector(1 downto 0);
    bu_bp_predict : out   std_logic_vector(1 downto 0);
    bu_bp_history : out   std_logic_vector(BP_GLOBAL_BITS - 1 downto 0);
    bu_bp_btaken  : out   std_logic;
    bu_bp_update  : out   std_logic;

    -- Decode validity and instruction data.
    id_bubble : in    std_logic;
    id_instr  : in    std_logic_vector(63 downto 0);

    -- Decode stage exceptions.
    id_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    ex_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    mem_exception : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    wb_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    bu_exception  : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

    -- from ID
    opa : in    std_logic_vector(XLEN - 1 downto 0);
    opb : in    std_logic_vector(XLEN - 1 downto 0);

    -- Debug Unit
    du_stall : in    std_logic;
    du_flush : in    std_logic;
    du_we_pc : in    std_logic;
    du_dato  : in    std_logic_vector(XLEN - 1 downto 0);
    du_ie    : in    std_logic_vector(31 downto 0)
  );
end pu_riscv_bu;

-- Compare the resolved branch direction with the prediction and redirect fetch.
architecture rtl of pu_riscv_bu is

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
  signal has_rvc_s : std_logic;

  -- Operand generation
  signal immj : std_logic_vector(XLEN - 1 downto 0);
  signal immb : std_logic_vector(XLEN - 1 downto 0);

  -- Branch controls
  signal pipeflush    : std_logic;
  signal cacheflush   : std_logic;
  signal btaken       : std_logic;
  signal bp_update    : std_logic;
  signal bp_history   : std_logic_vector(BP_GLOBAL_BITS downto 0);
  signal fallthrough  : std_logic_vector(XLEN - 1 downto 0);
  signal nxt_pc       : std_logic_vector(XLEN - 1 downto 0);
  signal du_nxt_pc    : std_logic_vector(XLEN - 1 downto 0);
  signal du_we_pc_dly : std_logic;
  signal du_wrote_pc  : std_logic;

  -- Branch redirect and flush controls.
  signal bu_flush_o : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Instruction
  func7  <= id_instr(31 downto 25);
  func3  <= id_instr(14 downto 12);
  opcode <= id_instr(6 downto 2);

  has_rvc_s <= to_stdlogic(HAS_RVC /= '0');

  -- Exceptions
  -- On the rising edge of clk, update branch exceptions.
  p_branch_exceptions : process (clk, rstn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Exception selection.
    variable exceptions : std_logic_vector(5 downto 0);
  begin
    if (rstn = '0') then
      bu_exception <= (others => '0');
    elsif (rising_edge(clk)) then
      if (ex_stall = '0') then
        if (bu_flush_o = '1' or
            st_flush = '1' or
            reduce_or(ex_exception) = '1' or
            reduce_or(mem_exception) = '1' or
            reduce_or(wb_exception) = '1') then
          bu_exception <= (others => '0');
        elsif (du_stall = '0') then
          bu_exception <= id_exception;
          exceptions   := id_bubble & opcode;
          case (exceptions) is
            when OPC0_JALR | OPC0_JAL | OPC0_BRANCH =>
              bu_exception(CAUSE_MISALIGNED_INSTRUCTION) <= id_exception(CAUSE_MISALIGNED_INSTRUCTION) or
                                                            nxt_pc(0) or (not has_rvc_s and nxt_pc(1));
            when others =>
              bu_exception(CAUSE_MISALIGNED_INSTRUCTION) <= id_exception(CAUSE_MISALIGNED_INSTRUCTION);
          end case;
        end if;
      end if;
    end if;
  end process p_branch_exceptions;

  -- Decode Immediates
  immj <= ((XLEN - 1 downto 20 => id_instr(31)) & id_instr(19 downto 12) & id_instr(20) & id_instr(30 downto 25) & id_instr(24 downto 21) & '0');
  immb <= ((XLEN - 1 downto 12 => id_instr(31)) & id_instr(7) & id_instr(30 downto 25) & id_instr(11 downto 8) & '0');

  --  * Program Counter modifications
  --  * - Branches/JALR (JAL/JALR results handled by ALU)
  --  * - Exceptions
  --  * - Debug Unit NPC access

  p_delay_pc_write : process (clk)
  begin
    if (rising_edge(clk)) then
      du_we_pc_dly <= du_we_pc;
    end if;
  end process p_delay_pc_write;

  -- On the rising edge of clk, record pc write.
  p_record_pc_write : process (clk, rstn)
  begin
    if (rstn = '0') then
      du_wrote_pc <= '0';
    elsif (rising_edge(clk)) then
      du_wrote_pc <= du_we_pc or (du_wrote_pc and du_stall);
    end if;
  end process p_record_pc_write;

  -- On the rising edge of clk, update debug next pc.
  p_debug_next_pc : process (clk)
  begin
    if (rising_edge(clk)) then
      if (du_we_pc = '1') then
        du_nxt_pc <= du_dato;
      end if;
    end if;
  end process p_debug_next_pc;

  -- Preserve the original length of expanded compressed transfers.
  fallthrough <= std_logic_vector(unsigned(id_pc) + 2) when id_instr(1 downto 0) = "01" else
                 std_logic_vector(unsigned(id_pc) + 4);

  -- Resolve branch.
  p_resolve_branch : process (fallthrough, id_exception, btaken, func3, func7, id_bp_predict, id_bubble, id_instr, id_pc, immb, immj, opa, opb, opcode)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Debug and branch control.
    variable debug : std_logic_vector(15 downto 0);
  begin
    debug := id_bubble & func7 & func3 & opcode;
    if id_bubble = '0' and instruction_matches(debug, JAL) then
      -- This is really only for the debug unit, such that NPC points to the correct address
      btaken     <= '1';
      bp_update  <= '0';
      pipeflush  <= '0';              -- Handled in IF, do NOT flush here!!
      cacheflush <= '0';
      nxt_pc     <= std_logic_vector(unsigned(id_pc) + unsigned(immj));
    elsif id_bubble = '0' and instruction_matches(debug, JALR) then
      btaken     <= '1';
      bp_update  <= '0';
      pipeflush  <= '1';
      cacheflush <= '0';
      nxt_pc     <= std_logic_vector(unsigned(opa) + unsigned(opb)) and not std_logic_vector(to_unsigned(1, XLEN));
    elsif id_bubble = '0' and instruction_matches(debug, BEQ) then
      btaken     <= to_stdlogic(opa = opb);
      bp_update  <= '1';
      pipeflush  <= btaken xor id_bp_predict(1);
      cacheflush <= '0';
      if (btaken = '1') then
        nxt_pc <= std_logic_vector(unsigned(id_pc) + unsigned(immb));
      else
        nxt_pc <= fallthrough;
      end if;
    elsif id_bubble = '0' and instruction_matches(debug, BNE) then
      btaken     <= to_stdlogic(opa /= opb);
      bp_update  <= '1';
      pipeflush  <= btaken xor id_bp_predict(1);
      cacheflush <= '0';
      if (btaken = '1') then
        nxt_pc <= std_logic_vector(unsigned(id_pc) + unsigned(immb));
      else
        nxt_pc <= fallthrough;
      end if;
    elsif id_bubble = '0' and instruction_matches(debug, BLTU) then
      btaken     <= to_stdlogic(opa < opb);
      bp_update  <= '1';
      pipeflush  <= btaken xor id_bp_predict(1);
      cacheflush <= '0';
      if (btaken = '1') then
        nxt_pc <= std_logic_vector(unsigned(id_pc) + unsigned(immb));
      else
        nxt_pc <= fallthrough;
      end if;
    elsif id_bubble = '0' and instruction_matches(debug, BGEU) then
      btaken     <= to_stdlogic(opa >= opb);
      bp_update  <= '1';
      pipeflush  <= btaken xor id_bp_predict(1);
      cacheflush <= '0';
      if (btaken = '1') then
        nxt_pc <= std_logic_vector(unsigned(id_pc) + unsigned(immb));
      else
        nxt_pc <= fallthrough;
      end if;
    elsif id_bubble = '0' and instruction_matches(debug, BLT) then
      btaken     <= to_stdlogic(signed(opa) < signed(opb));
      bp_update  <= '1';
      pipeflush  <= btaken xor id_bp_predict(1);
      cacheflush <= '0';
      if (btaken = '1') then
        nxt_pc <= std_logic_vector(unsigned(id_pc) + unsigned(immb));
      else
        nxt_pc <= fallthrough;
      end if;
    elsif id_bubble = '0' and instruction_matches(debug, BGE) then
      btaken     <= to_stdlogic(signed(opa) >= signed(opb));
      bp_update  <= '1';
      pipeflush  <= btaken xor id_bp_predict(1);
      cacheflush <= '0';
      if (btaken = '1') then
        nxt_pc <= std_logic_vector(unsigned(id_pc) + unsigned(immb));
      else
        nxt_pc <= fallthrough;
      end if;
    elsif id_bubble = '0' and instruction_matches(debug, MISCMEM) then
      -- FENCE.I serializes the fetch stream regardless of reserved fields.
      btaken     <= '0';
      bp_update  <= '0';
      pipeflush  <= to_stdlogic(func3 = "001");
      cacheflush <= to_stdlogic(func3 = "001");
      nxt_pc     <= fallthrough;
    elsif id_bubble = '0' and func7 = "0001001" and id_instr(14 downto 0) = "000000001110011" then
      -- Refetch instructions after SFENCE.VMA.
      btaken     <= '0';
      bp_update  <= '0';
      pipeflush  <= not reduce_or(id_exception);
      cacheflush <= not reduce_or(id_exception);
      nxt_pc     <= fallthrough;
    else
      btaken     <= '0';
      bp_update  <= '0';
      pipeflush  <= '0';
      cacheflush <= '0';
      nxt_pc     <= fallthrough;
    end if;
  end process p_resolve_branch;

  -- Program Counter modifications (Branches/JALR)
  p_pipeline_branch : process (clk, rstn)
  begin
    if (rstn = '0') then
      bu_flush_o    <= '1';
      bu_cacheflush <= '0';
      bu_nxt_pc     <= PC_INIT(XLEN - 1 downto 0);

      bu_bp_predict <= "00";
      bu_bp_btaken  <= '0';
      bu_bp_update  <= '0';
      bp_history    <= (others => '0');
    elsif (rising_edge(clk)) then
      if (du_wrote_pc = '1') then
        bu_flush_o    <= du_we_pc_dly;
        bu_cacheflush <= '0';
        bu_nxt_pc     <= du_nxt_pc;
        bu_bp_predict <= "00";
        bu_bp_btaken  <= '0';
        bu_bp_update  <= '0';
      else
        bu_flush_o    <= (pipeflush and not du_stall and not du_flush);
        bu_cacheflush <= cacheflush;
        bu_nxt_pc     <= nxt_pc;
        bu_bp_predict <= id_bp_predict;
        bu_bp_btaken  <= btaken;
        bu_bp_update  <= bp_update;
        if (bp_update = '1') then
          bp_history <= (bp_history(BP_GLOBAL_BITS - 1 downto 0) & btaken);
        end if;
      end if;
    end if;
  end process p_pipeline_branch;

  bu_flush <= bu_flush_o;

  -- don't take myself (current branch) into account when updating branch history
  bu_bp_history <= bp_history(BP_GLOBAL_BITS downto 1);
end rtl;
