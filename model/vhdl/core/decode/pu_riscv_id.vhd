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
--              Core - Instruction Decoder                                    --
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

-- Instruction decode, register bypass and legality checks.
entity pu_riscv_id is
  generic (
    -- Processor word size and interface dimensions.
    XLEN           : integer   := 64;
    ILEN           : integer   := 64;
    EXCEPTION_SIZE : integer   := 16;
    HAS_RVA        : std_logic := '1';
    HAS_RVM        : std_logic := '1';
    HAS_USER       : std_logic := '1';
    HAS_SUPER      : std_logic := '1'
  );
  port (
    -- Reset and clock connections.
    rstn : in    std_logic;
    clk  : in    std_logic;

    -- Decode stage backpressure.
    id_stall : out   std_logic;
    ex_stall : in    std_logic;
    du_stall : in    std_logic;

    -- Branch redirection controls.
    bu_flush : in    std_logic;
    st_flush : in    std_logic;
    du_flush : in    std_logic;

    -- Next instruction address from branch resolution.
    bu_nxt_pc : in    std_logic_vector(XLEN - 1 downto 0);
    st_nxt_pc : in    std_logic_vector(XLEN - 1 downto 0);

    -- Program counter
    if_pc         : in    std_logic_vector(XLEN - 1 downto 0);
    id_pc         : out   std_logic_vector(XLEN - 1 downto 0);
    if_bp_predict : in    std_logic_vector(1 downto 0);
    id_bp_predict : out   std_logic_vector(1 downto 0);

    -- Fetched instruction and pipeline metadata.
    if_instr   : in    std_logic_vector(63 downto 0);
    if_bubble  : in    std_logic;
    id_instr   : out   std_logic_vector(ILEN - 1 downto 0);
    id_bubble  : out   std_logic;
    ex_instr   : in    std_logic_vector(ILEN - 1 downto 0);
    ex_bubble  : in    std_logic;
    mem_instr  : in    std_logic_vector(ILEN - 1 downto 0);
    mem_bubble : in    std_logic;
    wb_instr   : in    std_logic_vector(ILEN - 1 downto 0);
    wb_bubble  : in    std_logic;

    -- Exceptions
    -- Fetch exception vector.
    if_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    ex_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    mem_exception : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    wb_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    id_exception  : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

    -- From State
    st_prv        : in    std_logic_vector(1 downto 0);
    st_xlen       : in    std_logic_vector(1 downto 0);
    st_tvm        : in    std_logic;
    st_tw         : in    std_logic;
    st_tsr        : in    std_logic;
    st_mcounteren : in    std_logic_vector(XLEN - 1 downto 0);
    st_scounteren : in    std_logic_vector(XLEN - 1 downto 0);

    -- To RF
    id_src1 : out   std_logic_vector(4 downto 0);
    id_src2 : out   std_logic_vector(4 downto 0);

    -- To execution units
    id_opa : out   std_logic_vector(XLEN - 1 downto 0);
    id_opb : out   std_logic_vector(XLEN - 1 downto 0);

    -- Register operand selection.
    id_userf_opa  : out   std_logic;
    id_userf_opb  : out   std_logic;
    id_bypex_opa  : out   std_logic;
    id_bypex_opb  : out   std_logic;
    id_bypmem_opa : out   std_logic;
    id_bypmem_opb : out   std_logic;
    id_bypwb_opa  : out   std_logic;
    id_bypwb_opb  : out   std_logic;

    -- from MEM/WB
    mem_r      : in    std_logic_vector(XLEN - 1 downto 0);
    wb_r       : in    std_logic_vector(XLEN - 1 downto 0);
    fp_control : in    std_logic_vector(4 downto 0) := (others => '0')
  );
end pu_riscv_id;

-- Decode instruction fields and select forwarded values before execution.
architecture rtl of pu_riscv_id is
  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Instruction validity after decode.
  signal serialize_memory        : std_logic;
  signal id_bubble_r             : std_logic;
  signal multi_cycle_instruction : std_logic;
  signal stall                   : std_logic;

  -- Immediates
  -- Immediate fields extracted from the instruction.
  signal immi : std_logic_vector(XLEN - 1 downto 0);
  signal immu : std_logic_vector(XLEN - 1 downto 0);

  -- Opcodes
  -- Instruction opcode and function fields.
  signal if_opcode  : std_logic_vector(6 downto 2);
  signal id_opcode  : std_logic_vector(6 downto 2);
  signal ex_opcode  : std_logic_vector(6 downto 2);
  signal mem_opcode : std_logic_vector(6 downto 2);
  signal wb_opcode  : std_logic_vector(6 downto 2);

  -- Instruction function fields.
  signal if_func3 : std_logic_vector(2 downto 0);
  signal if_func7 : std_logic_vector(6 downto 0);

  signal xlen_s     : std_logic; -- Current CPU state XLEN
  signal xlen64     : std_logic; -- Is the CPU state set to RV64?
  signal xlen32     : std_logic; -- Is the CPU state set to RV32?
  signal has_fpu_s  : std_logic;
  signal has_muldiv : std_logic;
  signal has_amo    : std_logic;
  signal has_u      : std_logic;
  signal has_s      : std_logic;
  signal has_h      : std_logic;

  -- Register selectors extracted from the instruction.
  signal if_src1 : std_logic_vector(4 downto 0);
  signal if_src2 : std_logic_vector(4 downto 0);
  signal id_dst  : std_logic_vector(4 downto 0);
  signal ex_dst  : std_logic_vector(4 downto 0);
  signal mem_dst : std_logic_vector(4 downto 0);
  signal wb_dst  : std_logic_vector(4 downto 0);

  -- Operand bypass eligibility.
  signal can_bypex  : std_logic;
  signal can_bypmem : std_logic;
  signal can_bypwb  : std_logic;
  signal can_ldwb   : std_logic;

  -- Instruction legality checks.
  signal illegal_instr        : std_logic;
  signal illegal_alu_instr    : std_logic;
  signal illegal_lsu_instr    : std_logic;
  signal illegal_muldiv_instr : std_logic;
  signal illegal_csr_rd       : std_logic;
  signal illegal_csr_wr       : std_logic;

  -- Decode stall control.
  signal id_stall_sgn  : std_logic;
  signal id_instr_sgn  : std_logic_vector(ILEN - 1 downto 0);
  signal id_bubble_sgn : std_logic;

  -- Separate the dynamic rounding check from move and conversion width checks.
  signal fp_rm_ok   : boolean;
  signal fp_fmt_ok  : boolean;
  signal fp_move_ok : boolean;
  signal fp_legal   : boolean;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Serialize state dependencies and multibeat memory accesses.
  function fp_serial (
    -- Check the complete instruction word.
    insn : std_logic_vector(31 downto 0)
  ) return boolean is
  begin
    case insn(6 downto 2) is
      when OPC_LOAD_FP | OPC_STORE_FP | OPC_OP_FP | OPC_MADD | OPC_MSUB | OPC_NMSUB | OPC_NMADD => return true;
      when OPC_MISC_MEM => return insn(14 downto 12) = "010";
      when OPC_SYSTEM => return insn(31 downto 20) = FRM or insn(31 downto 20) = FFLAGS or insn(31 downto 20) = FCSR;
      when others => return false;
    end case;
  end function fp_serial;

  -- Only the five defined static rounding modes select arithmetic.
  -- Decode the three instruction bits or the rounding field read from FRM.
  function valid_rounding (
    -- Encodings five through seven cannot select a static rounding operation.
    mode_bits : std_logic_vector(2 downto 0)
  ) return boolean is
  begin
    case mode_bits is
      when "000" | "001" | "010" | "011" | "100" => return true;
      when others => return false;
    end case;
  end function valid_rounding;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Check rounding modes, reserved formats and the integer operand width.
  fp_rm_ok   <= valid_rounding(if_func3) or (if_func3 = "111" and valid_rounding(fp_control(2 downto 0)));
  fp_fmt_ok  <= if_instr(26 downto 25) /= "11";
  fp_move_ok <= if_instr(26 downto 25) /= "01" or xlen64 = '1';
  -- Distinguish operations using rm from those that encode a suboperation.
  p_fp_encoding : process (all)
  begin
    case if_instr(31 downto 27) is
      when "00000" | "00001" | "00010" | "00011" => fp_legal <= fp_rm_ok;
      when "00100" | "10100" => fp_legal <= if_func3 = "000" or if_func3 = "001" or if_func3 = "010";
      when "00101" => fp_legal <= if_func3 = "000" or if_func3 = "001";
      when "01000" => fp_legal <= fp_rm_ok and (if_src2 = "00000" or if_src2 = "00001" or if_src2 = "00010")
                                  and if_src2(1 downto 0) /= if_instr(26 downto 25);
      when "01011" => fp_legal <= fp_rm_ok and if_src2 = "00000";
      when "11000" | "11010" => fp_legal <= fp_rm_ok and (if_src2 = "00000" or if_src2 = "00001"
                                                          or (xlen64 = '1' and (if_src2 = "00010" or if_src2 = "00011")));
      when "11100" => fp_legal <= if_src2 = "00000" and (if_func3 = "001" or (if_func3 = "000" and fp_move_ok));
      when "11110" => fp_legal <= if_src2 = "00000" and if_func3 = "000" and fp_move_ok;
      when others => fp_legal <= false;
    end case;
  end process p_fp_encoding;

  -- Program Counter
  p_pipeline_pc : process (clk, rstn)
  begin
    if (rstn = '0') then
      id_pc <= PC_INIT(XLEN - 1 downto 0);
    elsif (rising_edge(clk)) then
      if (st_flush = '1') then
        id_pc <= st_nxt_pc;
      elsif (bu_flush = '1' or du_flush = '1') then  -- Is this required?!
        id_pc <= bu_nxt_pc;
      elsif (stall = '0' and id_stall_sgn = '0') then
        id_pc <= if_pc;
      end if;
    end if;
  end process p_pipeline_pc;

  -- Instruction
  -- TO-DO: push if-instr upon illegal-instruction

  p_capture_instruction : process (clk)
  begin
    if (rising_edge(clk)) then
      if (stall = '0') then
        id_instr_sgn <= if_instr;
      end if;
    end if;
  end process p_capture_instruction;

  id_instr <= id_instr_sgn;

  -- On the rising edge of clk, mark bubble.
  p_mark_bubble : process (clk, rstn)
  begin
    if (rstn = '0') then
      id_bubble_r <= '1';
    elsif (rising_edge(clk)) then
      if (bu_flush = '1' or st_flush = '1' or du_flush = '1') then
        id_bubble_r <= '1';
      elsif (stall = '0') then
        if (id_stall_sgn = '1') then
          id_bubble_r <= '1';
        else
          -- Keep exception metadata, but never execute an illegal CSR or memory operation.
          id_bubble_r <= if_bubble or illegal_instr or reduce_or(if_exception);
        end if;
      end if;
    end if;
  end process p_mark_bubble;

  -- local stall
  stall         <= ex_stall or (du_stall and reduce_nor(wb_exception));
  id_bubble_sgn <= stall or bu_flush or st_flush or reduce_or(ex_exception) or reduce_or(mem_exception) or reduce_or(wb_exception) or id_bubble_r;
  id_bubble     <= id_bubble_sgn;

  if_opcode <= if_instr(6 downto 2);
  if_func7  <= if_instr(31 downto 25);
  if_func3  <= if_instr(14 downto 12);

  id_opcode  <= id_instr_sgn(6 downto 2);
  ex_opcode  <= ex_instr(6 downto 2);
  mem_opcode <= mem_instr(6 downto 2);
  wb_opcode  <= wb_instr(6 downto 2);
  id_dst     <= id_instr_sgn(11 downto 7);
  ex_dst     <= ex_instr(11 downto 7);
  mem_dst    <= mem_instr(11 downto 7);
  wb_dst     <= wb_instr(11 downto 7);

  has_fpu_s  <= fp_control(3);
  has_muldiv <= to_stdlogic(HAS_RVM /= '0');
  has_amo    <= to_stdlogic(HAS_RVA /= '0');
  has_u      <= to_stdlogic(HAS_USER /= '0');
  has_s      <= to_stdlogic(HAS_SUPER /= '0') and has_u;
  has_h      <= '0'; -- No hypervisor unit in this pipeline.

  xlen64 <= to_stdlogic(st_xlen = RV64I);
  xlen32 <= to_stdlogic(st_xlen = RV32I);

  -- On the rising edge of clk, capture prediction.
  p_capture_prediction : process (clk)
  begin
    if (rising_edge(clk)) then
      if (stall = '0' and id_stall_sgn = '0') then
        id_bp_predict <= if_bp_predict;
      end if;
    end if;
  end process p_capture_prediction;

  -- Exceptions
  -- On the rising edge of clk, pipeline exception.
  p_pipeline_exception : process (clk, rstn)
  begin
    if (rstn = '0') then
      id_exception <= (others => '0');
    elsif (rising_edge(clk)) then
      if bu_flush = '1' or st_flush = '1' or du_flush = '1' or
         reduce_or(ex_exception or mem_exception or wb_exception) = '1' then
        -- A younger fault must not replace the cause of the retiring trap.
        id_exception <= (others => '0');
      elsif (stall = '0') then
        if id_stall_sgn = '1' or if_bubble = '1' then
          id_exception <= (others => '0');
        elsif reduce_or(if_exception) = '1' then
          -- Fetch faults and execute triggers take precedence over decoding.
          id_exception <= if_exception;
        else
          id_exception                            <= if_exception;
          id_exception(CAUSE_ILLEGAL_INSTRUCTION) <= not if_bubble and illegal_instr;
          id_exception(CAUSE_BREAKPOINT)          <= not if_bubble and to_stdlogic(if_instr(31 downto 0) = EBREAK(31 downto 0));
          id_exception(CAUSE_UMODE_ECALL)         <= not if_bubble and to_stdlogic(if_instr(31 downto 0) = ECALL(31 downto 0)) and to_stdlogic(st_prv = PRV_U) and has_u;
          id_exception(CAUSE_SMODE_ECALL)         <= not if_bubble and to_stdlogic(if_instr(31 downto 0) = ECALL(31 downto 0)) and to_stdlogic(st_prv = PRV_S) and has_s;
          id_exception(CAUSE_HMODE_ECALL)         <= not if_bubble and to_stdlogic(if_instr(31 downto 0) = ECALL(31 downto 0)) and to_stdlogic(st_prv = PRV_H) and has_h;
          id_exception(CAUSE_MMODE_ECALL)         <= not if_bubble and to_stdlogic(if_instr(31 downto 0) = ECALL(31 downto 0)) and to_stdlogic(st_prv = PRV_M);
        end if;
      end if;
    end if;
  end process p_pipeline_exception;

  -- To Register File

  -- address into register file. Gets registered in memory
  -- Should the hold be handled by the memory?!
  id_src1 <= if_instr(19 downto 15)
             when (du_stall or ex_stall) = '0' else id_instr_sgn(19 downto 15);
  id_src2 <= if_instr(24 downto 20)
             when (du_stall or ex_stall) = '0' else id_instr_sgn(24 downto 20);

  if_src1 <= if_instr(19 downto 15);
  if_src2 <= if_instr(24 downto 20);

  -- Decode Immediates

  immi <= std_logic_vector(resize(signed(if_instr(31 downto 20)), XLEN));
  immu <= std_logic_vector(resize(signed(if_instr(31 downto 12)), XLEN - 12)) & x"000";

  -- Create ALU operands

  -- generate Load-WB-result
  -- result might fall inbetween wb_r and data available in Register File
  p_check_load_bypass : process (wb_bubble, wb_opcode)
  begin
    case ((wb_opcode)) is
      when OPC_LOAD =>
        can_ldwb <= not wb_bubble;
      when OPC_OP_IMM =>
        can_ldwb <= not wb_bubble;
      when OPC_AUIPC =>
        can_ldwb <= not wb_bubble;
      when OPC_OP_IMM32 =>
        can_ldwb <= not wb_bubble;
      when OPC_AMO =>
        can_ldwb <= not wb_bubble;
      when OPC_OP =>
        can_ldwb <= not wb_bubble;
      when OPC_LUI =>
        can_ldwb <= not wb_bubble;
      when OPC_OP32 =>
        can_ldwb <= not wb_bubble;
      when OPC_JALR =>
        can_ldwb <= not wb_bubble;
      when OPC_JAL =>
        can_ldwb <= not wb_bubble;
      when OPC_SYSTEM =>
        -- TO-DO: not ALL SYSTEM
        can_ldwb <= not wb_bubble;
      when others =>
        can_ldwb <= '0';
    end case;
  end process p_check_load_bypass;

  -- On the rising edge of clk, select register inputs.
  p_select_register_inputs : process (clk)
  begin
    if (rising_edge(clk)) then
      if (stall = '0') then
        case ((if_opcode)) is
          when OPC_OP_IMM =>
            id_userf_opa <= not (to_stdlogic(if_src1 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
            id_userf_opb <= '0';
          when OPC_AUIPC =>
            id_userf_opa <= '0';
            id_userf_opb <= '0';
          when OPC_OP_IMM32 =>
            id_userf_opa <= not (to_stdlogic(if_src1 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
            id_userf_opb <= '0';
          when OPC_OP | OPC_AMO =>
            id_userf_opa <= not (to_stdlogic(if_src1 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
            id_userf_opb <= not (to_stdlogic(if_src2 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
          when OPC_LUI =>
            id_userf_opa <= '0';
            id_userf_opb <= '0';
          when OPC_OP32 =>
            id_userf_opa <= not (to_stdlogic(if_src1 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
            id_userf_opb <= not (to_stdlogic(if_src2 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
          when OPC_BRANCH =>
            id_userf_opa <= not (to_stdlogic(if_src1 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
            id_userf_opb <= not (to_stdlogic(if_src2 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
          when OPC_JALR =>
            id_userf_opa <= not (to_stdlogic(if_src1 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
            id_userf_opb <= '0';
          when OPC_LOAD =>
            id_userf_opa <= not (to_stdlogic(if_src1 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
            id_userf_opb <= '0';
          when OPC_STORE =>
            id_userf_opa <= not (to_stdlogic(if_src1 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
            id_userf_opb <= not (to_stdlogic(if_src2 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
          when OPC_SYSTEM =>
            id_userf_opa <= not (to_stdlogic(if_src1 = wb_dst) and reduce_or(wb_dst) and can_ldwb);
            id_userf_opb <= '0';
          when others =>
            id_userf_opa <= '1';
            id_userf_opb <= '1';
        end case;
      end if;
    end if;
  end process p_select_register_inputs;

  -- On the rising edge of clk, select operands.
  p_select_operands : process (clk)
  begin
    if (rising_edge(clk)) then
      if (stall = '0') then
        case ((if_opcode)) is
          when OPC_LOAD_FP =>
            null;
          when OPC_MISC_MEM =>
            null;
          when OPC_OP_IMM =>
            id_opa <= wb_r;
            id_opb <= immi;
          when OPC_AUIPC =>
            id_opa <= if_pc;
            id_opb <= immu;
          when OPC_OP_IMM32 =>
            id_opa <= wb_r;
            id_opb <= immi;
          when OPC_LOAD =>
            id_opa <= wb_r;
            id_opb <= immi;
          when OPC_STORE =>
            id_opa <= wb_r;
            id_opb <= wb_r;
          when OPC_STORE_FP =>
            null;
          when OPC_OP | OPC_AMO =>
            id_opa <= wb_r;
            id_opb <= wb_r;
          when OPC_LUI =>
            id_opa <= (others => '0');
            id_opb <= immu;
          when OPC_OP32 =>
            id_opa <= wb_r;
            id_opb <= wb_r;
          when OPC_MADD =>
            null;
          when OPC_MSUB =>
            null;
          when OPC_NMSUB =>
            null;
          when OPC_NMADD =>
            null;
          when OPC_OP_FP =>
            null;
          when OPC_BRANCH =>
            id_opa <= wb_r;
            id_opb <= wb_r;
          when OPC_JALR =>
            id_opa <= wb_r;
            id_opb <= immi;
          when OPC_SYSTEM =>
            -- for CSRxx
            id_opa <= wb_r;
            id_opb <= ((XLEN - 1 downto 5 => '0') & if_src1);  -- for CSRxxI
          when others =>
            id_opa <= (others => 'X');
            id_opb <= (others => 'X');
        end case;
      end if;
    end if;
  end process p_select_operands;

  -- Bypasses
  -- On the rising edge of clk, update multicycle control.
  p_multicycle_control : process (clk, rstn, if_func3, if_func7, if_opcode, xlen32)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Local selection and decode state.
    variable state : std_logic_vector(15 downto 0);
  begin
    state := xlen32 & if_func7 & if_func3 & if_opcode;
    if (rstn = '0') then
      multi_cycle_instruction <= '0';
    elsif (rising_edge(clk)) then
      if (stall = '0') then
        if instruction_matches(state, MUL) then
          if (MULT_LATENCY > 0) then
            multi_cycle_instruction <= has_muldiv;
          else
            multi_cycle_instruction <= '0';
          end if;
        elsif instruction_matches(state, MULH) then
          if (MULT_LATENCY > 0) then
            multi_cycle_instruction <= has_muldiv;
          else
            multi_cycle_instruction <= '0';
          end if;
        elsif instruction_matches(state, MULW) then
          if (MULT_LATENCY > 0) then
            multi_cycle_instruction <= has_muldiv;
          else
            multi_cycle_instruction <= '0';
          end if;
        elsif instruction_matches(state, MULHSU) then
          if (MULT_LATENCY > 0) then
            multi_cycle_instruction <= has_muldiv;
          else
            multi_cycle_instruction <= '0';
          end if;
        elsif instruction_matches(state, MULHU) then
          if (MULT_LATENCY > 0) then
            multi_cycle_instruction <= has_muldiv;
          else
            multi_cycle_instruction <= '0';
          end if;
        elsif instruction_matches(state, DIV) then
          multi_cycle_instruction <= has_muldiv;
        elsif instruction_matches(state, DIVW) then
          multi_cycle_instruction <= has_muldiv;
        elsif instruction_matches(state, DIVU) then
          multi_cycle_instruction <= has_muldiv;
        elsif instruction_matches(state, DIVUW) then
          multi_cycle_instruction <= has_muldiv;
        elsif instruction_matches(state, REMX) then
          multi_cycle_instruction <= has_muldiv;
        elsif instruction_matches(state, REMW) then
          multi_cycle_instruction <= has_muldiv;
        elsif instruction_matches(state, REMU) then
          multi_cycle_instruction <= has_muldiv;
        elsif instruction_matches(state, REMUW) then
          multi_cycle_instruction <= has_muldiv;
        else
          multi_cycle_instruction <= '0';
        end if;
      end if;
    end if;
  end process p_multicycle_control;

  -- Check for each stage if the result should be used
  p_check_execution_bypass : process (id_bubble_sgn, id_opcode)
  begin
    case ((id_opcode)) is
      when OPC_LOAD =>
        can_bypex <= not id_bubble_sgn;
      when OPC_OP_IMM =>
        can_bypex <= not id_bubble_sgn;
      when OPC_AUIPC =>
        can_bypex <= not id_bubble_sgn;
      when OPC_OP_IMM32 =>
        can_bypex <= not id_bubble_sgn;
      when OPC_AMO =>
        can_bypex <= not id_bubble_sgn;
      when OPC_OP =>
        can_bypex <= not id_bubble_sgn;
      when OPC_LUI =>
        can_bypex <= not id_bubble_sgn;
      when OPC_OP32 =>
        can_bypex <= not id_bubble_sgn;
      when OPC_JALR =>
        can_bypex <= not id_bubble_sgn;
      when OPC_JAL =>
        can_bypex <= not id_bubble_sgn;
      when OPC_SYSTEM =>
        -- TO-DO: not ALL SYSTEM
        can_bypex <= not id_bubble_sgn;
      when others =>
        can_bypex <= '0';
    end case;
  end process p_check_execution_bypass;

  -- Check memory bypass.
  p_check_memory_bypass : process (ex_bubble, ex_opcode, multi_cycle_instruction)
  begin
    case ((ex_opcode)) is
      when OPC_LOAD =>
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when OPC_OP_IMM =>
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when OPC_AUIPC =>
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when OPC_OP_IMM32 =>
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when OPC_AMO =>
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when OPC_OP =>
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when OPC_LUI =>
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when OPC_OP32 =>
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when OPC_JALR =>
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when OPC_JAL =>
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when OPC_SYSTEM =>
        -- TO-DO: not ALL SYSTEM
        can_bypmem <= not ex_bubble and not multi_cycle_instruction;
      when others =>
        can_bypmem <= '0';
    end case;
  end process p_check_memory_bypass;

  -- Check writeback bypass.
  p_check_writeback_bypass : process (mem_bubble, mem_opcode, multi_cycle_instruction)
  begin
    case ((mem_opcode)) is
      when OPC_LOAD =>
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when OPC_OP_IMM =>
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when OPC_AUIPC =>
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when OPC_OP_IMM32 =>
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when OPC_AMO =>
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when OPC_OP =>
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when OPC_LUI =>
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when OPC_OP32 =>
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when OPC_JALR =>
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when OPC_JAL =>
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when OPC_SYSTEM =>
        -- TO-DO: not ALL SYSTEM
        can_bypwb <= not mem_bubble and not multi_cycle_instruction;
      when others =>
        can_bypwb <= '0';
    end case;
  end process p_check_writeback_bypass;

  --  set bypass switches.
  --  'x0' is used as a black hole. It should always be zero, but may contain other values in the pipeline
  --  therefore we check if dst is non-zero

  p_select_bypass : process (clk)
  begin
    if (rising_edge(clk)) then
      if (stall = '0') then
        case ((if_opcode)) is
          when OPC_OP_IMM =>
            id_bypex_opa <= to_stdlogic(if_src1 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypex_opb <= '0';

            id_bypmem_opa <= to_stdlogic(if_src1 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypmem_opb <= '0';

            id_bypwb_opa <= to_stdlogic(if_src1 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
            id_bypwb_opb <= '0';
          when OPC_OP_IMM32 =>
            id_bypex_opa  <= to_stdlogic(if_src1 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypex_opb  <= '0';
            id_bypmem_opa <= to_stdlogic(if_src1 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypmem_opb <= '0';
            id_bypwb_opa  <= to_stdlogic(if_src1 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
            id_bypwb_opb  <= '0';
          when OPC_OP | OPC_AMO =>
            id_bypex_opa  <= to_stdlogic(if_src1 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypex_opb  <= to_stdlogic(if_src2 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypmem_opa <= to_stdlogic(if_src1 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypmem_opb <= to_stdlogic(if_src2 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypwb_opa  <= to_stdlogic(if_src1 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
            id_bypwb_opb  <= to_stdlogic(if_src2 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
          when OPC_OP32 =>
            id_bypex_opa  <= to_stdlogic(if_src1 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypex_opb  <= to_stdlogic(if_src2 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypmem_opa <= to_stdlogic(if_src1 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypmem_opb <= to_stdlogic(if_src2 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypwb_opa  <= to_stdlogic(if_src1 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
            id_bypwb_opb  <= to_stdlogic(if_src2 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
          when OPC_BRANCH =>
            id_bypex_opa  <= to_stdlogic(if_src1 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypex_opb  <= to_stdlogic(if_src2 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypmem_opa <= to_stdlogic(if_src1 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypmem_opb <= to_stdlogic(if_src2 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypwb_opa  <= to_stdlogic(if_src1 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
            id_bypwb_opb  <= to_stdlogic(if_src2 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
          when OPC_JALR =>
            id_bypex_opa  <= to_stdlogic(if_src1 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypex_opb  <= '0';
            id_bypmem_opa <= to_stdlogic(if_src1 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypmem_opb <= '0';
            id_bypwb_opa  <= to_stdlogic(if_src1 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
            id_bypwb_opb  <= '0';
          when OPC_LOAD =>
            id_bypex_opa  <= to_stdlogic(if_src1 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypex_opb  <= '0';
            id_bypmem_opa <= to_stdlogic(if_src1 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypmem_opb <= '0';
            id_bypwb_opa  <= to_stdlogic(if_src1 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
            id_bypwb_opb  <= '0';
          when OPC_STORE =>
            id_bypex_opa  <= to_stdlogic(if_src1 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypex_opb  <= to_stdlogic(if_src2 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypmem_opa <= to_stdlogic(if_src1 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypmem_opb <= to_stdlogic(if_src2 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypwb_opa  <= to_stdlogic(if_src1 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
            id_bypwb_opb  <= to_stdlogic(if_src2 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
          when OPC_SYSTEM =>
            id_bypex_opa  <= to_stdlogic(if_src1 = id_dst) and reduce_or(id_dst) and can_bypex;
            id_bypex_opb  <= '0';
            id_bypmem_opa <= to_stdlogic(if_src1 = ex_dst) and reduce_or(ex_dst) and can_bypmem;
            id_bypmem_opb <= '0';
            id_bypwb_opa  <= to_stdlogic(if_src1 = mem_dst) and reduce_or(mem_dst) and can_bypwb;
            id_bypwb_opb  <= '0';
          when others =>
            id_bypex_opa  <= '0';
            id_bypex_opb  <= '0';
            id_bypmem_opa <= '0';
            id_bypmem_opb <= '0';
            id_bypwb_opa  <= '0';
            id_bypwb_opb  <= '0';
        end case;
      end if;
    end if;
  end process p_select_bypass;

  -- Wait for older memory requests before fences, privilege changes and CSR side effects.
  serialize_memory <= to_stdlogic(if_opcode = OPC_MISC_MEM or if_opcode = OPC_SYSTEM);

  -- Generate STALL
  p_stall_decode : process (all)
  begin
    if (bu_flush = '1' or st_flush = '1' or du_flush = '1') then -- flush overrules stall
      id_stall_sgn <= '0';
    elsif (stall = '1') then                                     -- ignore NOPs e.g. after flush or IF-stall
      id_stall_sgn <= not if_bubble;
    elsif if_bubble = '0' and (if_instr(31 downto 0) = MRET(31 downto 0) or if_instr(31 downto 0) = SRET(31 downto 0)) and
          (id_bubble_sgn = '0' or ex_bubble = '0' or mem_bubble = '0' or wb_bubble = '0') then
      -- Wait for the registered fault response before allowing a privilege return.
      id_stall_sgn <= '1';
    elsif if_bubble = '0' and
          ((fp_serial(if_instr(31 downto 0)) and (id_bubble_sgn = '0' or ex_bubble = '0' or mem_bubble = '0' or wb_bubble = '0')) or
           (id_bubble_sgn = '0' and fp_serial(id_instr_sgn(31 downto 0))) or
           (ex_bubble = '0' and fp_serial(ex_instr(31 downto 0))) or
           (mem_bubble = '0' and fp_serial(mem_instr(31 downto 0))) or
           (wb_bubble = '0' and fp_serial(wb_instr(31 downto 0)))) then
      id_stall_sgn <= '1';
    elsif id_opcode = OPC_AMO and id_bubble_sgn = '0' then
      -- An atomic read-modify-write owns the memory path until it completes.
      id_stall_sgn <= not if_bubble;
    elsif if_bubble = '0' and if_opcode = OPC_SYSTEM and if_instr(14 downto 12) /= "000" and
          (if_instr(31 downto 20) = INSTRET or if_instr(31 downto 20) = INSTRETH or
           if_instr(31 downto 20) = MINSTRET or if_instr(31 downto 20) = MINSTRETH) and
          (id_bubble_sgn = '0' or ex_bubble = '0' or mem_bubble = '0') then
      -- Wait until earlier instructions have left the memory stage.
      id_stall_sgn <= '1';
    elsif if_bubble = '0' and (serialize_memory = '1' or if_opcode = OPC_LOAD or if_opcode = OPC_STORE or if_opcode = OPC_AMO) and
          ((id_bubble_sgn = '0' and (id_opcode = OPC_LOAD or id_opcode = OPC_STORE)) or
           (ex_bubble = '0' and (ex_opcode = OPC_AMO or
                                  (if_opcode /= OPC_LOAD and (ex_opcode = OPC_LOAD or ex_opcode = OPC_STORE))))) then
      -- A following independent load waits in ID for WB. Its base
      -- register is still checked for RAW hazards below.
      id_stall_sgn <= '1';
    elsif (id_opcode = OPC_LOAD and id_bubble_sgn = '0' and id_dst /= "00000") then
      case ((if_opcode)) is
        when OPC_OP_IMM =>
          id_stall_sgn <= to_stdlogic(if_src1 = id_dst);
        when OPC_OP_IMM32 =>
          id_stall_sgn <= to_stdlogic(if_src1 = id_dst);
        when OPC_OP | OPC_AMO =>
          id_stall_sgn <= to_stdlogic(if_src1 = id_dst) or to_stdlogic(if_src2 = id_dst);
        when OPC_OP32 =>
          id_stall_sgn <= to_stdlogic(if_src1 = id_dst) or to_stdlogic(if_src2 = id_dst);
        when OPC_BRANCH =>
          id_stall_sgn <= to_stdlogic(if_src1 = id_dst) or to_stdlogic(if_src2 = id_dst);
        when OPC_JALR =>
          id_stall_sgn <= to_stdlogic(if_src1 = id_dst);
        when OPC_LOAD =>
          id_stall_sgn <= to_stdlogic(if_src1 = id_dst);
        when OPC_STORE =>
          id_stall_sgn <= to_stdlogic(if_src1 = id_dst) or to_stdlogic(if_src2 = id_dst);
        when OPC_SYSTEM =>
          id_stall_sgn <= to_stdlogic(if_src1 = id_dst);
        when others =>
          id_stall_sgn <= '0';
      end case;
    elsif ((ex_opcode = OPC_LOAD or ex_opcode = OPC_AMO) and ex_bubble = '0' and ex_dst /= "00000") then
      case (if_opcode) is
        when OPC_OP_IMM =>
          id_stall_sgn <= to_stdlogic(if_src1 = ex_dst);
        when OPC_OP_IMM32 =>
          id_stall_sgn <= to_stdlogic(if_src1 = ex_dst);
        when OPC_OP | OPC_AMO =>
          id_stall_sgn <= to_stdlogic(if_src1 = ex_dst) or to_stdlogic(if_src2 = ex_dst);
        when OPC_OP32 =>
          id_stall_sgn <= to_stdlogic(if_src1 = ex_dst) or to_stdlogic(if_src2 = ex_dst);
        when OPC_BRANCH =>
          id_stall_sgn <= to_stdlogic(if_src1 = ex_dst) or to_stdlogic(if_src2 = ex_dst);
        when OPC_JALR =>
          id_stall_sgn <= to_stdlogic(if_src1 = ex_dst);
        when OPC_LOAD =>
          id_stall_sgn <= to_stdlogic(if_src1 = ex_dst);
        when OPC_STORE =>
          id_stall_sgn <= to_stdlogic(if_src1 = ex_dst) or to_stdlogic(if_src2 = ex_dst);
        when OPC_SYSTEM =>
          id_stall_sgn <= to_stdlogic(if_src1 = ex_dst);
        when others =>
          id_stall_sgn <= '0';
      end case;
    else
      --  else if (mem_opcode == OPC_LOAD)
      --    casex (if_opcode)
      --      OPC_OP_IMM  : id_stall = (if_src1 == mem_dst);
      --      OPC_OP_IMM32: id_stall = (if_src1 == mem_dst);
      --      OPC_OP      : id_stall = (if_src1 == mem_dst) | (if_src2 == mem_dst);
      --      OPC_OP32    : id_stall = (if_src1 == mem_dst) | (if_src2 == mem_dst);
      --      OPC_BRANCH  : id_stall = (if_src1 == mem_dst) | (if_src2 == mem_dst);
      --      OPC_JALR    : id_stall = (if_src1 == mem_dst);
      --      OPC_LOAD    : id_stall = (if_src1 == mem_dst);
      --      OPC_STORE   : id_stall = (if_src1 == mem_dst) | (if_src2 == mem_dst);
      --      OPC_SYSTEM  : id_stall = (if_src1 == mem_dst);
      --      default     : id_stall = 'b0;
      --    endcase

      id_stall_sgn <= '0';
    end if;
  end process p_stall_decode;

  id_stall <= id_stall_sgn;

  -- Generate Illegal Instruction
  p_check_instruction : process (all)
  begin
    case (if_opcode) is
      when OPC_LOAD_FP | OPC_STORE_FP =>
        illegal_instr <= to_stdlogic(has_fpu_s /= '1' or if_func3 < "001" or if_func3 > "011");
      when OPC_OP_FP =>
        illegal_instr <= to_stdlogic(has_fpu_s /= '1' or not fp_fmt_ok or not fp_legal);
      when OPC_MADD | OPC_MSUB | OPC_NMSUB | OPC_NMADD =>
        illegal_instr <= to_stdlogic(has_fpu_s /= '1' or not fp_fmt_ok or not fp_rm_ok);
      when OPC_MISC_MEM =>
        if if_func3 = "010" then
          illegal_instr <= to_stdlogic((if_instr(31 downto 0) and x"FFF07FFF") /= x"0040200F" or fp_control(4) /= '1');
        else
          illegal_instr <= illegal_alu_instr;
        end if;
      when OPC_AMO =>
        -- aq/rl are independent of funct5. LR reserves rs2 = x0.
        case if_instr(31 downto 27) is
          when "00000" | "00001" | "00010" | "00011" | "00100" | "01000" |
               "01100" | "10000" | "10100" | "11000" | "11100" =>
            illegal_instr <= not has_amo or
                             to_stdlogic(not (if_func3 = "010" or (xlen64 = '1' and if_func3 = "011"))) or
                             to_stdlogic(if_instr(31 downto 27) = "00010" and if_src2 /= "00000");
          when others =>
            illegal_instr <= '1';
        end case;
      when OPC_OP32 | OPC_OP_IMM32 =>
        illegal_instr <= xlen32 or (illegal_alu_instr and (not has_muldiv or illegal_muldiv_instr));
      when OPC_LOAD =>
        illegal_instr <= illegal_lsu_instr;
      when OPC_STORE =>
        illegal_instr <= illegal_lsu_instr;
      when others =>
        illegal_instr <= illegal_alu_instr and (not has_muldiv or illegal_muldiv_instr);
    end case;
  end process p_check_instruction;

  -- ALU
  -- Check alu.
  p_check_alu : process (if_instr, has_s, has_u, if_func3, if_func7, if_opcode, if_src1, illegal_csr_rd, illegal_csr_wr, st_prv, st_tsr, st_tvm, st_tw, xlen32)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Local selection and decode state.
    variable state : std_logic_vector(15 downto 0);
  begin
    state := xlen32 & if_func7 & if_func3 & if_opcode;
    if instruction_matches(if_instr(31 downto 0), "0001001XXXXXXXXXX000000001110011") then
      -- SFENCE.VMA observes the TVM restriction in supervisor mode.
      illegal_alu_instr <= not has_s or to_stdlogic(st_prv < PRV_S) or (to_stdlogic(st_prv = PRV_S) and st_tvm);
    elsif if_instr(31 downto 0) = WFI(31 downto 0) then
      illegal_alu_instr <= (to_stdlogic(st_prv /= PRV_M) and st_tw) or (has_s and to_stdlogic(st_prv = PRV_U));
    elsif instruction_matches(if_instr(31 downto 0), FENCE(31 downto 0)) then
      illegal_alu_instr <= '0';
    elsif instruction_matches(if_instr(31 downto 0), FENCE_I(31 downto 0)) then
      illegal_alu_instr <= '0';
    elsif instruction_matches(if_instr(31 downto 0), ECALL(31 downto 0)) then
      illegal_alu_instr <= '0';
    elsif instruction_matches(if_instr(31 downto 0), EBREAK(31 downto 0)) then
      illegal_alu_instr <= '0';
    elsif instruction_matches(if_instr(31 downto 0), URET(31 downto 0)) then
      illegal_alu_instr <= '1';
    elsif instruction_matches(if_instr(31 downto 0), SRET(31 downto 0)) then
      illegal_alu_instr <= not has_s or to_stdlogic(st_prv < PRV_S) or (to_stdlogic(st_prv = PRV_S) and st_tsr);
    elsif instruction_matches(if_instr(31 downto 0), MRET(31 downto 0)) then
      illegal_alu_instr <= to_stdlogic(st_prv /= PRV_M);
    else
      if instruction_matches(state, LUI) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, AUIPC) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, JAL) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, JALR) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, BEQ) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, BNE) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, BLT) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, BGE) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, BLTU) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, BGEU) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, ADDI) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, ADDX) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, ADDIW) then
        -- RV64
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, ADDW) then
        -- RV64
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SUBX) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SUBW) then
        -- RV64
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, XORI) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, XORX) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, ORI) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, ORX) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, ANDI) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, ANDX) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SLLI) then
        -- shamt[5] illegal for RV32
        illegal_alu_instr <= xlen32 and if_func7(0);
      elsif instruction_matches(state, SLLX) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SLLIW) then
        -- RV64
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SLLW) then
        -- RV64
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SLTI) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SLT) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SLTIU) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SLTU) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SRLI) then
        -- shamt[5] illegal for RV32
        illegal_alu_instr <= xlen32 and if_func7(0);
      elsif instruction_matches(state, SRLX) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SRLIW) then
        -- RV64
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SRLW) then
        -- RV64
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SRAI) then
        -- shamt[5] illegal for RV32
        illegal_alu_instr <= xlen32 and if_func7(0);
      elsif instruction_matches(state, SRAX) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SRAIW) then
        illegal_alu_instr <= '0';
      elsif instruction_matches(state, SRAW) then
        illegal_alu_instr <= '0';
      -- system
      elsif instruction_matches(state(14 downto 0), CSRRW(14 downto 0)) then
        illegal_alu_instr <= illegal_csr_rd or illegal_csr_wr;
      elsif instruction_matches(state(14 downto 0), CSRRS(14 downto 0)) then
        illegal_alu_instr <= illegal_csr_rd or (reduce_or(if_src1) and illegal_csr_wr);
      elsif instruction_matches(state(14 downto 0), CSRRC(14 downto 0)) then
        illegal_alu_instr <= illegal_csr_rd or (reduce_or(if_src1) and illegal_csr_wr);
      elsif instruction_matches(state(14 downto 0), CSRRWI(14 downto 0)) then
        illegal_alu_instr <= illegal_csr_rd or illegal_csr_wr;
      elsif instruction_matches(state(14 downto 0), CSRRSI(14 downto 0)) then
        illegal_alu_instr <= illegal_csr_rd or (reduce_or(if_src1) and illegal_csr_wr);
      elsif instruction_matches(state(14 downto 0), CSRRCI(14 downto 0)) then
        illegal_alu_instr <= illegal_csr_rd or (reduce_or(if_src1) and illegal_csr_wr);
      else
        illegal_alu_instr <= to_stdlogic(decode_bit_operation(if_instr(31 downto 0), xlen32) = BM_NONE);
      end if;
    end if;
  end process p_check_alu;

  -- LSU
  -- Check memory.
  p_check_memory : process (has_amo, if_func3, if_func7, if_opcode, xlen32)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Local selection and decode state.
    variable state : std_logic_vector(15 downto 0);
  begin
    state := has_amo & if_func7 & if_func3 & if_opcode;
    if instruction_matches(state, LB) then
      illegal_lsu_instr <= '0';
    elsif instruction_matches(state, LH) then
      illegal_lsu_instr <= '0';
    elsif instruction_matches(state, LW) then
      illegal_lsu_instr <= '0';
    elsif instruction_matches(state, LD) then
      -- RV64
      illegal_lsu_instr <= xlen32;
    elsif instruction_matches(state, LBU) then
      illegal_lsu_instr <= '0';
    elsif instruction_matches(state, LHU) then
      illegal_lsu_instr <= '0';
    elsif instruction_matches(state, LWU) then
      -- RV64
      illegal_lsu_instr <= xlen32;
    elsif instruction_matches(state, SB) then
      illegal_lsu_instr <= '0';
    elsif instruction_matches(state, SH) then
      illegal_lsu_instr <= '0';
    elsif instruction_matches(state, SW) then
      illegal_lsu_instr <= '0';
    elsif instruction_matches(state, SD) then
      -- RV64
      illegal_lsu_instr <= xlen32;
    -- AMO
    else
      illegal_lsu_instr <= '1';
    end if;
  end process p_check_memory;

  -- MULDIV
  -- Check multiply divide.
  p_check_multiply_divide : process (if_func3, if_func7, if_opcode, xlen32)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Local selection and decode state.
    variable state : std_logic_vector(15 downto 0);
  begin
    state := xlen32 & if_func7 & if_func3 & if_opcode;
    if instruction_matches(state, MUL) then
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, MULH) then
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, MULW) then
      -- RV64
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, MULHSU) then
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, MULHU) then
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, DIV) then
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, DIVW) then
      -- RV64
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, DIVU) then
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, DIVUW) then
      -- RV64
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, REMX) then
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, REMW) then
      -- RV64
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, REMU) then
      illegal_muldiv_instr <= '0';
    elsif instruction_matches(state, REMUW) then
      illegal_muldiv_instr <= '0';
    else
      illegal_muldiv_instr <= '1';
    end if;
  end process p_check_multiply_divide;

  -- Check CSR accesses
  p_check_csr_read : process (all)
  begin
    case ((if_instr(31 downto 20))) is
      -- User
      when USTATUS =>
        illegal_csr_rd <= '1';
      when UIE =>
        illegal_csr_rd <= '1';
      when UTVEC =>
        illegal_csr_rd <= '1';
      when USCRATCH =>
        illegal_csr_rd <= '1';
      when UEPC =>
        illegal_csr_rd <= '1';
      when UCAUSE =>
        illegal_csr_rd <= '1';
      when UTVAL =>
        illegal_csr_rd <= '1';
      when UIP =>
        illegal_csr_rd <= '1';
      when x"30A" => illegal_csr_rd <= to_stdlogic(st_prv /= PRV_M);
      when x"10A" => illegal_csr_rd <= to_stdlogic(has_s = '0' or st_prv < PRV_S);
      when FFLAGS =>
        illegal_csr_rd <= not has_fpu_s;
      when FRM =>
        illegal_csr_rd <= not has_fpu_s;
      when FCSR =>
        illegal_csr_rd <= not has_fpu_s;
      when CYCLE =>
        illegal_csr_rd <= (to_stdlogic(st_prv /= PRV_M) and not st_mcounteren(CY)) or
                          (to_stdlogic(st_prv = PRV_U) and has_s and not st_scounteren(CY));
      when TIMEX =>
        illegal_csr_rd <= (to_stdlogic(st_prv /= PRV_M) and not st_mcounteren(TM)) or
                          (to_stdlogic(st_prv = PRV_U) and has_s and not st_scounteren(TM));
      when INSTRET =>
        illegal_csr_rd <= (to_stdlogic(st_prv /= PRV_M) and not st_mcounteren(IR)) or
                          (to_stdlogic(st_prv = PRV_U) and has_s and not st_scounteren(IR));
      when CYCLEH =>
        illegal_csr_rd <= not xlen32 or (to_stdlogic(st_prv /= PRV_M) and not st_mcounteren(CY)) or
                          (to_stdlogic(st_prv = PRV_U) and has_s and not st_scounteren(CY));
      when TIMEH =>
        illegal_csr_rd <= not xlen32 or (to_stdlogic(st_prv /= PRV_M) and not st_mcounteren(TM)) or
                          (to_stdlogic(st_prv = PRV_U) and has_s and not st_scounteren(TM));
      when INSTRETH =>
        illegal_csr_rd <= not xlen32 or (to_stdlogic(st_prv /= PRV_M) and not st_mcounteren(IR)) or
                          (to_stdlogic(st_prv = PRV_U) and has_s and not st_scounteren(IR));
      -- TO-DO: hpmcounters
      -- Supervisor
      when SSTATUS =>
        illegal_csr_rd <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SEDELEG | SIDELEG =>
        -- User trap delegation requires the unimplemented N extension.
        illegal_csr_rd <= '1';
      when SIE =>
        illegal_csr_rd <= not has_s or to_stdlogic(st_prv < PRV_S);
      when STVEC | SCOUNTEREN =>
        illegal_csr_rd <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SSCRATCH =>
        illegal_csr_rd <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SEPC =>
        illegal_csr_rd <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SCAUSE =>
        illegal_csr_rd <= not has_s or to_stdlogic(st_prv < PRV_S);
      when STVAL =>
        illegal_csr_rd <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SIP =>
        illegal_csr_rd <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SATP =>
        illegal_csr_rd <= not has_s or to_stdlogic(st_prv < PRV_S) or (to_stdlogic(st_prv = PRV_S) and st_tvm);
      -- Hypervisor
      --
      --  HSTATUS   : illegal_csr_rd = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HEDELEG   : illegal_csr_rd = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HIDELEG   : illegal_csr_rd = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HIE       : illegal_csr_rd = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HTVEC     : illegal_csr_rd = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HSCRATCH  : illegal_csr_rd = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HEPC      : illegal_csr_rd = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HCAUSE    : illegal_csr_rd = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HTVAL     : illegal_csr_rd = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HIP       : illegal_csr_rd = (HAS_HYPER == 0) | (st_prv < PRV_H);

      -- Machine
      when MVENDORID =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MARCHID =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MSTATUSH | MENVCFGH =>
        illegal_csr_rd <= to_stdlogic(st_prv /= PRV_M) or not xlen32;
      when MCONFIGPTR | MIMPID =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MHARTID =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MSTATUS =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MISA =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MEDELEG =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MIDELEG =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MIE =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MTVEC | MNMIVEC =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MCOUNTEREN | MCOUNTINHIBIT | TSELECT | TDATA1 | TDATA2 | TCONTROL =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MSCRATCH =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MEPC =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MCAUSE =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MTVAL =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MIP =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPCFG0 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPCFG1 =>
        illegal_csr_rd <= to_stdlogic(XLEN > 32) or to_stdlogic(st_prv < PRV_M);
      when PMPCFG2 =>
        illegal_csr_rd <= to_stdlogic(XLEN > 64) or to_stdlogic(st_prv < PRV_M);
      when PMPCFG3 =>
        illegal_csr_rd <= to_stdlogic(XLEN > 32) or to_stdlogic(st_prv < PRV_M);
      when PMPADDR0 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR1 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR2 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR3 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR4 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR5 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR6 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR7 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR8 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR9 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR10 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR11 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR12 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR13 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR14 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR15 =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MCYCLE =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      when MINSTRET =>
        illegal_csr_rd <= to_stdlogic(st_prv < PRV_M);
      -- TO-DO: performance counters
      when MCYCLEH =>
        illegal_csr_rd <= to_stdlogic(XLEN > 32) or to_stdlogic(st_prv < PRV_M);
      when MINSTRETH =>
        illegal_csr_rd <= to_stdlogic(XLEN > 32) or to_stdlogic(st_prv < PRV_M);
      when others =>
        illegal_csr_rd <= '1';
    end case;
  end process p_check_csr_read;

  -- Check csr write.
  p_check_csr_write : process (all)
  begin
    case ((if_instr(31 downto 20))) is
      when USTATUS =>
        illegal_csr_wr <= '1';
      when UIE =>
        illegal_csr_wr <= '1';
      when UTVEC =>
        illegal_csr_wr <= '1';
      when USCRATCH =>
        illegal_csr_wr <= '1';
      when UEPC =>
        illegal_csr_wr <= '1';
      when UCAUSE =>
        illegal_csr_wr <= '1';
      when UTVAL =>
        illegal_csr_wr <= '1';
      when UIP =>
        illegal_csr_wr <= '1';
      when x"30A" => illegal_csr_wr <= to_stdlogic(st_prv /= PRV_M);
      when x"10A" => illegal_csr_wr <= to_stdlogic(has_s = '0' or st_prv < PRV_S);
      when FFLAGS =>
        illegal_csr_wr <= not has_fpu_s;
      when FRM =>
        illegal_csr_wr <= not has_fpu_s;
      when FCSR =>
        illegal_csr_wr <= not has_fpu_s;
      when CYCLE =>
        illegal_csr_wr <= '1';
      when TIMEX =>
        illegal_csr_wr <= '1';
      when INSTRET =>
        illegal_csr_wr <= '1';
      -- TO-DO:hpmcounters
      when CYCLEH =>
        illegal_csr_wr <= '1';
      when TIMEH =>
        illegal_csr_wr <= '1';
      when INSTRETH =>
        illegal_csr_wr <= '1';
      -- Supervisor
      when SSTATUS =>
        illegal_csr_wr <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SEDELEG | SIDELEG =>
        -- User trap delegation requires the unimplemented N extension.
        illegal_csr_wr <= '1';
      when SIE =>
        illegal_csr_wr <= not has_s or to_stdlogic(st_prv < PRV_S);
      when STVEC =>
        illegal_csr_wr <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SCOUNTEREN =>
        illegal_csr_wr <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SSCRATCH =>
        illegal_csr_wr <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SEPC =>
        illegal_csr_wr <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SCAUSE =>
        illegal_csr_wr <= not has_s or to_stdlogic(st_prv < PRV_S);
      when STVAL =>
        illegal_csr_wr <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SIP =>
        illegal_csr_wr <= not has_s or to_stdlogic(st_prv < PRV_S);
      when SATP =>
        illegal_csr_wr <= not has_s or to_stdlogic(st_prv < PRV_S) or (to_stdlogic(st_prv = PRV_S) and st_tvm);
      -- Hypervisor
      --
      --  HSTATUS   : illegal_csr_wr = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HEDELEG   : illegal_csr_wr = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HIDELEG   : illegal_csr_wr = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HIE       : illegal_csr_wr = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HTVEC     : illegal_csr_wr = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HSCRATCH  : illegal_csr_wr = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HEPC      : illegal_csr_wr = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HCAUSE    : illegal_csr_wr = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HBADADDR  : illegal_csr_wr = (HAS_HYPER == 0) | (st_prv < PRV_H);
      --  HIP       : illegal_csr_wr = (HAS_HYPER == 0) | (st_prv < PRV_H);

      -- Machine
      when MVENDORID =>
        illegal_csr_wr <= '1';
      when MARCHID =>
        illegal_csr_wr <= '1';
      when MSTATUSH | MENVCFGH =>
        illegal_csr_wr <= to_stdlogic(st_prv /= PRV_M) or not xlen32;
      when MCONFIGPTR | MIMPID =>
        illegal_csr_wr <= '1';
      when MHARTID =>
        illegal_csr_wr <= '1';
      when MSTATUS =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MISA =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MEDELEG =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MIDELEG =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MIE =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MTVEC =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MNMIVEC =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MCOUNTEREN | MCOUNTINHIBIT | TSELECT | TDATA1 | TDATA2 | TCONTROL =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MSCRATCH =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MEPC =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MCAUSE =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MTVAL =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MIP =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPCFG0 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPCFG1 =>
        illegal_csr_wr <= to_stdlogic(XLEN > 32) or to_stdlogic(st_prv < PRV_M);
      when PMPCFG2 =>
        illegal_csr_wr <= to_stdlogic(XLEN > 64) or to_stdlogic(st_prv < PRV_M);
      when PMPCFG3 =>
        illegal_csr_wr <= to_stdlogic(XLEN > 32) or to_stdlogic(st_prv < PRV_M);
      when PMPADDR0 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR1 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR2 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR3 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR4 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR5 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR6 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR7 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR8 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR9 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR10 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR11 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR12 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR13 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR14 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when PMPADDR15 =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MCYCLE =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      when MINSTRET =>
        illegal_csr_wr <= to_stdlogic(st_prv < PRV_M);
      -- TO-DO: performance counters
      when MCYCLEH =>
        illegal_csr_wr <= to_stdlogic(XLEN > 32) or to_stdlogic(st_prv < PRV_M);
      when MINSTRETH =>
        illegal_csr_wr <= to_stdlogic(XLEN > 32) or to_stdlogic(st_prv < PRV_M);
      when others =>
        illegal_csr_wr <= '1';
    end case;
  end process p_check_csr_write;

end rtl;
