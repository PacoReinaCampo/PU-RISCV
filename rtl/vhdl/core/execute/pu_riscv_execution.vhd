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
--              Core - Execution Unit                                         --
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
  use work.vhdl_pkg.instruction_matches;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Operand selection and execution unit coordination.
entity pu_riscv_execution is
  generic (
    -- Processor word size and interface dimensions.
    XLEN           : integer   := 64;
    ILEN           : integer   := 64;
    EXCEPTION_SIZE : integer   := 64;
    BP_GLOBAL_BITS : integer   := 64;
    HAS_RVC        : std_logic := '1';
    HAS_RVA        : std_logic := '1';
    HAS_RVM        : std_logic := '1';
    HAS_FPU        : std_logic := '1';
    MULT_LATENCY   : integer   := 1;

    -- Startup addresses and processor configuration.
    PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000";
    -- Integrated scalar retirement is one cycle after WB.
    DEFER_FP : boolean := false
  );
  port (
    -- Reset and clock connections.
    rstn : in    std_logic;
    clk  : in    std_logic;

    -- Writeback stage backpressure.
    wb_stall : in    std_logic;
    ex_stall : out   std_logic;

    -- Program counter
    id_pc         : in    std_logic_vector(XLEN - 1 downto 0);
    ex_pc         : out   std_logic_vector(XLEN - 1 downto 0);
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
    id_instr  : in    std_logic_vector(ILEN - 1 downto 0);
    ex_bubble : out   std_logic;
    ex_instr  : out   std_logic_vector(ILEN - 1 downto 0);

    -- Decode stage exceptions.
    id_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    mem_exception : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    wb_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    ex_exception  : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

    -- from ID
    id_userf_opa  : in    std_logic;
    id_userf_opb  : in    std_logic;
    id_bypex_opa  : in    std_logic;
    id_bypex_opb  : in    std_logic;
    id_bypmem_opa : in    std_logic;
    id_bypmem_opb : in    std_logic;
    id_bypwb_opa  : in    std_logic;
    id_bypwb_opb  : in    std_logic;
    id_opa        : in    std_logic_vector(XLEN - 1 downto 0);
    id_opb        : in    std_logic_vector(XLEN - 1 downto 0);

    -- from RF
    rf_srcv1 : in    std_logic_vector(XLEN - 1 downto 0);
    rf_srcv2 : in    std_logic_vector(XLEN - 1 downto 0);

    -- to MEM
    ex_r : out   std_logic_vector(XLEN - 1 downto 0);

    -- Bypasses
    -- Memory stage result.
    mem_r : in    std_logic_vector(XLEN - 1 downto 0);
    wb_r  : in    std_logic_vector(XLEN - 1 downto 0);

    -- To State
    ex_csr_reg  : out   std_logic_vector(11 downto 0);
    ex_csr_wval : out   std_logic_vector(XLEN - 1 downto 0);
    ex_csr_we   : out   std_logic;

    -- From State
    st_prv      : in    std_logic_vector(1 downto 0);
    st_xlen     : in    std_logic_vector(1 downto 0);
    st_flush    : in    std_logic;
    st_csr_rval : in    std_logic_vector(XLEN - 1 downto 0);

    -- To DCACHE/Memory
    dmem_adr        : out   std_logic_vector(XLEN - 1 downto 0);
    dmem_d          : out   std_logic_vector(XLEN - 1 downto 0);
    dmem_req        : out   std_logic;
    dmem_we         : out   std_logic;
    dmem_size       : out   std_logic_vector(2 downto 0);
    dmem_ack        : in    std_logic;
    dmem_q          : in    std_logic_vector(XLEN - 1 downto 0);
    dmem_misaligned : in    std_logic;
    dmem_page_fault : in    std_logic;

    -- Debug Unit
    du_stall     : in    std_logic;
    du_stall_dly : in    std_logic;
    du_flush     : in    std_logic;
    du_we_pc     : in    std_logic;
    du_dato      : in    std_logic_vector(XLEN - 1 downto 0);
    du_ie        : in    std_logic_vector(31 downto 0);
    dmem_err     : in    std_logic                    := '0';
    fp_rm        : in    std_logic_vector(2 downto 0) := (others => '0');
    fp_flags     : out   std_logic_vector(4 downto 0);
    fp_dirty     : out   std_logic;
    du_we_frf    : in    std_logic                    := '0';
    du_faddr     : in    std_logic_vector(4 downto 0) := (others => '0');
    du_frdata    : out   std_logic_vector(XLEN - 1 downto 0)
  );
end pu_riscv_execution;

-- Forward operands to the enabled functional units and select their outputs.
architecture rtl of pu_riscv_execution is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_alu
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
  end component;

  component pu_riscv_lsu
    generic (
      -- Processor word size and interface dimensions.
      XLEN           : integer := 64;
      ILEN           : integer := 64;
      EXCEPTION_SIZE : integer := 16
    );
    port (
      -- Reset and clock connections.
      rstn : in    std_logic;
      clk  : in    std_logic;

      -- Execution stage backpressure.
      ex_stall  : in    std_logic;
      lsu_stall : out   std_logic;

      -- Decode validity and instruction data.
      id_bubble : in    std_logic;
      id_instr  : in    std_logic_vector(ILEN - 1 downto 0);

      -- Load and store pipeline status.
      lsu_bubble : out   std_logic;
      lsu_r      : out   std_logic_vector(XLEN - 1 downto 0);

      -- Decode stage exceptions.
      id_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
      ex_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
      mem_exception : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
      wb_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
      lsu_exception : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

      -- Execution operand values.
      opa : in    std_logic_vector(XLEN - 1 downto 0);
      opb : in    std_logic_vector(XLEN - 1 downto 0);

      -- From State
      st_xlen : in    std_logic_vector(1 downto 0);

      -- To Memory
      dmem_adr  : out   std_logic_vector(XLEN - 1 downto 0);
      dmem_d    : out   std_logic_vector(XLEN - 1 downto 0);
      dmem_req  : out   std_logic;
      dmem_we   : out   std_logic;
      dmem_size : out   std_logic_vector(2 downto 0);

      -- From Memory (for AMO)
      dmem_ack        : in    std_logic;
      dmem_q          : in    std_logic_vector(XLEN - 1 downto 0);
      dmem_misaligned : in    std_logic;
      dmem_page_fault : in    std_logic;
      dmem_err        : in    std_logic                         := '0';
      fp_store_data   : in    std_logic_vector(63 downto 0)     := (others => '0');
      fp_load_data    : out   std_logic_vector(63 downto 0)
    );
  end component;

  component pu_riscv_bu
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
      id_instr  : in    std_logic_vector(ILEN - 1 downto 0);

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
  end component;

  component pu_riscv_multiplier
    generic (
      -- Processor word size and interface dimensions.
      XLEN         : integer := 64;
      ILEN         : integer := 64;
      MULT_LATENCY : integer := 1
    );
    port (
      -- Reset and clock connections.
      rstn : in    std_logic;
      clk  : in    std_logic;

      -- Execution stage backpressure.
      ex_stall  : in    std_logic;
      mul_stall : out   std_logic;

      -- Decode validity and instruction data.
      id_bubble : in    std_logic;
      id_instr  : in    std_logic_vector(ILEN - 1 downto 0);

      -- Execution operand values.
      opa : in    std_logic_vector(XLEN - 1 downto 0);
      opb : in    std_logic_vector(XLEN - 1 downto 0);

      -- from State
      st_xlen : in    std_logic_vector(1 downto 0);

      -- to WB
      mul_bubble : out   std_logic;
      mul_r      : out   std_logic_vector(XLEN - 1 downto 0)
    );
  end component;

  component pu_riscv_divider
    generic (
      -- Processor word size and interface dimensions.
      XLEN : integer := 64;
      ILEN : integer := 64
    );
    port (
      -- Reset and clock connections.
      rstn : in    std_logic;
      clk  : in    std_logic;

      -- Execution stage backpressure.
      ex_stall  : in    std_logic;
      div_stall : out   std_logic;

      -- Decode validity and instruction data.
      id_bubble : in    std_logic;
      id_instr  : in    std_logic_vector(ILEN - 1 downto 0);

      -- Execution operand values.
      opa : in    std_logic_vector(XLEN - 1 downto 0);
      opb : in    std_logic_vector(XLEN - 1 downto 0);

      -- From State
      st_xlen : in    std_logic_vector(1 downto 0);

      -- To WB
      div_bubble : out   std_logic;
      div_r      : out   std_logic_vector(XLEN - 1 downto 0)
    );
  end component;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- FLEN stays at 64 bits for both RV32 and RV64, including boxed narrow values.

  type fp_bank_t is array (0 to 31) of std_logic_vector(63 downto 0);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Operand generation
  signal opa : std_logic_vector(XLEN - 1 downto 0);
  signal opb : std_logic_vector(XLEN - 1 downto 0);

  -- Functional unit results.
  signal alu_r : std_logic_vector(XLEN - 1 downto 0);
  signal lsu_r : std_logic_vector(XLEN - 1 downto 0);
  signal mul_r : std_logic_vector(XLEN - 1 downto 0);
  signal div_r : std_logic_vector(XLEN - 1 downto 0);

  -- Pipeline Bubbles
  signal alu_bubble : std_logic;
  signal lsu_bubble : std_logic;
  signal mul_bubble : std_logic;
  signal div_bubble : std_logic;

  -- Pipeline stalls
  signal lsu_stall : std_logic;
  signal mul_stall : std_logic;
  signal div_stall : std_logic;

  -- Exceptions
  -- Branch and execution exceptions.
  signal bu_exception     : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal branch_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal lsu_exception    : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

  -- Cancel the LR reservation on context changes using the LSU kill input.
  signal translation_change : std_logic;
  signal lsu_cancel         : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

  -- Execution backpressure.
  signal ex_stall_sgn     : std_logic;
  signal ex_r_sgn         : std_logic_vector(XLEN - 1 downto 0);
  signal ex_exception_sgn : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

  -- Separate arithmetic retirement from register updates after a completed load.
  signal fp_registers  : fp_bank_t;
  signal fp_result     : std_logic_vector(68 downto 0);
  signal fp_valid      : std_logic;
  signal fp_load_data  : std_logic_vector(63 downto 0);
  signal fp_store_data : std_logic_vector(63 downto 0);
  signal fp_load       : std_logic;
  signal fp_integer    : std_logic;

  -- Keep the serialized FP result stable until the instruction retires.
  signal fp_mem_valid     : std_logic;
  signal fp_retire_valid  : std_logic;
  signal fp_effect_valid  : std_logic;
  signal fp_wb_valid      : std_logic;
  signal fp_pending_write : std_logic;
  signal fp_pending_flags : std_logic_vector(4 downto 0);
  signal fp_commit_rd     : std_logic_vector(4 downto 0);
  signal fp_commit_data   : std_logic_vector(63 downto 0);
  signal fp_commit_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal fp_commit_write  : std_logic;

  -- Issue one request per decoded FP operation and hold EX until its result is ready.
  signal fp_busy  : std_logic;
  signal fp_issue : std_logic;
  signal fp_a     : std_logic_vector(63 downto 0);
  signal fp_b     : std_logic_vector(63 downto 0);
  signal fp_c     : std_logic_vector(63 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Instantiate the arithmetic unit and architectural register file only for a floating-point core.
  gen_floating : if gen_with_fpu : HAS_FPU = '1' generate
    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- A single launch pulse precedes the wait for the registered response.
    signal request_valid    : std_logic;
    signal response_pending : std_logic;

    -- The PFPU returns five exception flags above the 64-bit result.
    signal unit_busy   : std_logic;
    signal unit_result : std_logic_vector(68 downto 0);

    -- The saved instruction, operands and rounding mode remain stable throughout execution.
    signal request_instruction : std_logic_vector(31 downto 0);
    signal request_a           : std_logic_vector(63 downto 0);
    signal request_b           : std_logic_vector(63 downto 0);
    signal request_c           : std_logic_vector(63 downto 0);
    signal request_integer     : std_logic_vector(63 downto 0);
    signal request_mode        : std_logic_vector(2 downto 0);

  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    du_frdata <= fp_registers(to_integer(unsigned(du_faddr)))(XLEN - 1 downto 0)
                 when not is_x(du_faddr) else (others => '0');
    fp_issue  <= '1' when ex_stall_sgn = '0' and id_bubble = '0' and
                   (id_instr(6 downto 0) = "1010011" or id_instr(6 downto 0) = "1000011" or
                   id_instr(6 downto 0) = "1000111" or id_instr(6 downto 0) = "1001011" or
                   id_instr(6 downto 0) = "1001111") else '0';

    -- Guard the asynchronous register reads until their addresses are valid.
    fp_a <= fp_registers(to_integer(unsigned(id_instr(19 downto 15))))
            when not is_x(id_instr(19 downto 15)) else (others => '0');
    fp_b <= fp_registers(to_integer(unsigned(id_instr(24 downto 20))))
            when not is_x(id_instr(24 downto 20)) else (others => '0');
    fp_c <= fp_registers(to_integer(unsigned(id_instr(31 downto 27))))
            when not is_x(id_instr(31 downto 27)) else (others => '0');

    fp_busy <= request_valid or response_pending;

    -- Sample all sources on the same ID advance. Memory protection may
    -- block admission but never drives normalization or fused arithmetic.
    p_floating_payload : process (clk)
    begin
      if rising_edge(clk) then
        if fp_issue = '1' then
          request_instruction <= id_instr(31 downto 0);
          request_a           <= fp_a;
          request_b           <= fp_b;
          request_c           <= fp_c;
          request_integer     <= std_logic_vector(resize(unsigned(opa), 64));
          request_mode        <= fp_rm;
        end if;
      end if;
    end process p_floating_payload;

    -- Launch once, then hold EX until the rounded data and flags are
    -- registered. Downstream backpressure cannot replay the operation.
    p_floating_transaction : process (clk, rstn)
    begin
      if rstn = '0' then
        request_valid    <= '0';
        response_pending <= '0';
        fp_result        <= (others => '0');
      elsif rising_edge(clk) then
        request_valid <= fp_issue;
        if request_valid = '1' then
          response_pending <= '1';
        elsif response_pending = '1' and unit_busy = '0' then
          fp_result        <= unit_result;
          response_pending <= '0';
        end if;
      end if;
    end process p_floating_transaction;

    ----------------------------------------------------------------------------
    -- Instances
    ----------------------------------------------------------------------------
    -- Drive the arithmetic unit exclusively from the registered request.
    u_pfpu : entity work.pu_riscv_pfpu64_top
      port map (
        clk       => clk,
        rstn      => rstn,
        issue_i   => request_valid,
        insn_i    => request_instruction,
        rfa_i     => request_a,
        rfb_i     => request_b,
        rfc_i     => request_c,
        integer_i => request_integer,
        frm_i     => request_mode,
        busy_o    => unit_busy,
        result_o  => unit_result
      );

    fp_store_data <= fp_registers(to_integer(unsigned(id_instr(24 downto 20))))
                     when not is_x(id_instr(24 downto 20)) and id_bubble = '0' and id_instr(6 downto 0) = "0100111" else (others => '0');
    fp_integer    <= '1' when ex_instr(6 downto 0) = "1010011" and (ex_instr(31 downto 27) = "10100" or
                                                                     ex_instr(31 downto 27) = "11000" or ex_instr(31 downto 27) = "11100") else '0';
    fp_load       <= '1' when lsu_bubble = '0' and ex_instr(6 downto 0) = "0000111" else '0';
    -- Debug writes are independent of normal instruction retirement.
    fp_effect_valid <= fp_retire_valid when DEFER_FP else fp_wb_valid;
    fp_dirty        <= rstn and fp_effect_valid and not (or wb_exception) and not du_we_frf;
    fp_flags        <= fp_pending_flags when fp_dirty = '1' else (others => '0');
    fp_commit_write <= fp_dirty and fp_pending_write;

    -- Align the flags and destination with WB even when EX takes several cycles.
    p_floating_execute : process (clk, rstn)
    begin
      if rstn = '0' then
        fp_valid         <= '0';
        fp_mem_valid     <= '0';
        fp_wb_valid      <= '0';
        fp_retire_valid  <= '0';
        fp_pending_write <= '0';
        fp_pending_flags <= (others => '0');
        fp_commit_rd     <= (others => '0');
        fp_commit_data   <= (others => '0');
        fp_commit_pc     <= (others => '0');
        fp_registers     <= (others => (others => '0'));
      elsif rising_edge(clk) then
        if ex_stall_sgn = '0' then
          fp_valid <= fp_issue;
        end if;
        fp_retire_valid <= fp_wb_valid and not (or wb_exception);
        fp_wb_valid     <= not wb_stall and fp_mem_valid and not (or mem_exception) and not (or wb_exception);
        if wb_stall = '0' then
          fp_mem_valid <= not ex_stall_sgn and not (or ex_exception_sgn) and not (or mem_exception) and
                          not (or wb_exception) and (fp_load or (fp_valid and (not fp_integer or (or fp_result(68 downto 64)))));
        end if;
        if ex_stall_sgn = '0' and (fp_load = '1' or fp_valid = '1') then
          if fp_valid = '1' then
            fp_pending_flags <= fp_result(68 downto 64);
          else
            fp_pending_flags <= (others => '0');
          end if;
          fp_pending_write <= fp_load or not fp_integer;
          fp_commit_pc     <= ex_pc;
          fp_commit_rd     <= ex_instr(11 downto 7);
          if fp_load = '1' then
            fp_commit_data <= fp_load_data;
          else
            fp_commit_data <= fp_result(63 downto 0);
          end if;
        end if;
        if du_we_frf = '1' then
          fp_registers(to_integer(unsigned(du_faddr)))                    <= (others => '1');
          fp_registers(to_integer(unsigned(du_faddr)))(XLEN - 1 downto 0) <= du_dato;
        elsif fp_commit_write = '1' then
          fp_registers(to_integer(unsigned(fp_commit_rd))) <= fp_commit_data;
        end if;
      end if;
    end process p_floating_execute;

  -- Disable all observable floating-point side effects without an FPU.
  else gen_without_fpu : generate
    fp_store_data   <= (others => '0');
    fp_result       <= (others => '0');
    fp_busy         <= '0';
    fp_valid        <= '0';
    fp_integer      <= '0';
    fp_load         <= '0';
    fp_flags        <= (others => '0');
    fp_dirty        <= '0';
    fp_commit_write <= '0';
    du_frdata       <= (others => '0');
  end generate gen_floating;

  -- Program Counter
  p_pipeline_pc : process (clk, rstn)
  begin
    if (rstn = '0') then
      ex_pc <= PC_INIT(XLEN - 1 downto 0);
    elsif (rising_edge(clk)) then
      if (ex_stall_sgn = '0' and du_stall = '0') then  -- stall during DBG to retain PPC
        ex_pc <= id_pc;
      end if;
    end if;
  end process p_pipeline_pc;

  -- On the rising edge of clk, pipeline instruction.
  p_pipeline_instruction : process (clk)
  begin
    if (rising_edge(clk)) then
      if (ex_stall_sgn = '0') then
        ex_instr <= id_instr;
      end if;
    end if;
  end process p_pipeline_instruction;

  -- Bypasses

  -- Ignore the bypasses during dbg_stall, use register-file instead
  -- use du_stall_dly, because this is combinatorial
  -- When the pipeline is longer than the time for the debugger to access the system, this fails
  p_select_operand_a : process (du_stall_dly, ex_r_sgn, id_bypex_opa, id_bypmem_opa, id_bypwb_opa, id_opa, id_userf_opa, mem_r, rf_srcv1, wb_r)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Local selection and decode state.
    variable state : std_logic_vector(3 downto 0);
  begin
    state := id_userf_opa & id_bypwb_opa & id_bypmem_opa & id_bypex_opa;
    if instruction_matches(state, "XXX1") then
      if (du_stall_dly = '1') then
        opa <= rf_srcv1;
      else
        opa <= ex_r_sgn;
      end if;
    elsif instruction_matches(state, "XX10") then
      if (du_stall_dly = '1') then
        opa <= rf_srcv1;
      else
        opa <= mem_r;
      end if;
    elsif instruction_matches(state, "X100") then
      if (du_stall_dly = '1') then
        opa <= rf_srcv1;
      else
        opa <= wb_r;
      end if;
    elsif instruction_matches(state, "1000") then
      opa <= rf_srcv1;
    else
      opa <= id_opa;
    end if;
  end process p_select_operand_a;

  -- Select operand b.
  p_select_operand_b : process (du_stall_dly, ex_r_sgn, id_bypex_opb, id_bypmem_opb, id_bypwb_opb, id_opb, id_userf_opb, mem_r, rf_srcv2, wb_r)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Local selection and decode state.
    variable state : std_logic_vector(3 downto 0);
  begin
    state := id_userf_opb & id_bypwb_opb & id_bypmem_opb & id_bypex_opb;
    if instruction_matches(state, "XXX1") then
      if (du_stall_dly = '1') then
        opb <= rf_srcv2;
      else
        opb <= ex_r_sgn;
      end if;
    elsif instruction_matches(state, "XX10") then
      if (du_stall_dly = '1') then
        opb <= rf_srcv2;
      else
        opb <= mem_r;
      end if;
    elsif instruction_matches(state, "X100") then
      if (du_stall_dly = '1') then
        opb <= rf_srcv2;
      else
        opb <= wb_r;
      end if;
    elsif instruction_matches(state, "1000") then
      opb <= rf_srcv2;
    else
      opb <= id_opb;
    end if;
  end process p_select_operand_b;

  -- Execution Units
  u_alu : pu_riscv_alu
    generic map (
      XLEN    => XLEN,
      ILEN    => ILEN,
      HAS_RVC => HAS_RVC
    )
    port map (
      rstn        => rstn,
      clk         => clk,
      ex_stall    => ex_stall_sgn,
      id_pc       => id_pc,
      id_bubble   => id_bubble,
      id_instr    => id_instr,
      opa         => opa,
      opb         => opb,
      alu_bubble  => alu_bubble,
      alu_r       => alu_r,
      ex_csr_reg  => ex_csr_reg,
      ex_csr_wval => ex_csr_wval,
      ex_csr_we   => ex_csr_we,
      st_csr_rval => st_csr_rval,
      st_xlen     => st_xlen
    );

  -- Load-Store Unit
  translation_change <= '1' when id_bubble = '0' and ex_stall_sgn = '0' and id_instr(6 downto 0) = "1110011" and
                          ((id_instr(31 downto 25) = "0001001" and id_instr(14 downto 12) = "000") or id_instr(31 downto 20) = x"180") else '0';
  lsu_cancel         <= std_logic_vector(to_unsigned(1, EXCEPTION_SIZE)) when st_flush = '1' or du_flush = '1' or translation_change = '1' else wb_exception;
  -- Cancel the active LR reservation on a redirect or translation context change.
  u_lsu : pu_riscv_lsu
    generic map (
      XLEN           => XLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE
    )
    port map (
      rstn            => rstn,
      clk             => clk,
      ex_stall        => ex_stall_sgn,
      lsu_stall       => lsu_stall,
      id_bubble       => id_bubble,
      id_instr        => id_instr,
      lsu_bubble      => lsu_bubble,
      lsu_r           => lsu_r,
      id_exception    => id_exception,
      ex_exception    => ex_exception_sgn,
      mem_exception   => mem_exception,
      wb_exception    => lsu_cancel,
      lsu_exception   => lsu_exception,
      opa             => opa,
      opb             => opb,
      st_xlen         => st_xlen,
      dmem_adr        => dmem_adr,
      dmem_d          => dmem_d,
      dmem_req        => dmem_req,
      dmem_we         => dmem_we,
      dmem_size       => dmem_size,
      dmem_ack        => dmem_ack,
      dmem_q          => dmem_q,
      dmem_misaligned => dmem_misaligned,
      dmem_page_fault => dmem_page_fault,
      fp_store_data   => fp_store_data,
      fp_load_data    => fp_load_data,
      dmem_err        => dmem_err
    );

  -- Branch Unit
  u_bu : pu_riscv_bu
    generic map (
      XLEN           => XLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE,
      BP_GLOBAL_BITS => BP_GLOBAL_BITS,

      HAS_RVC => HAS_RVC,
      PC_INIT => PC_INIT
    )
    port map (
      rstn          => rstn,
      clk           => clk,
      ex_stall      => ex_stall_sgn,
      st_flush      => st_flush,
      id_pc         => id_pc,
      bu_nxt_pc     => bu_nxt_pc,
      bu_flush      => bu_flush,
      bu_cacheflush => bu_cacheflush,
      id_bp_predict => id_bp_predict,
      bu_bp_predict => bu_bp_predict,
      bu_bp_history => bu_bp_history,
      bu_bp_btaken  => bu_bp_btaken,
      bu_bp_update  => bu_bp_update,
      id_bubble     => id_bubble,
      id_instr      => id_instr,
      id_exception  => id_exception,
      ex_exception  => ex_exception_sgn,
      mem_exception => mem_exception,
      wb_exception  => wb_exception,
      bu_exception  => branch_exception,
      opa           => opa,
      opb           => opb,
      du_stall      => du_stall,
      du_flush      => du_flush,
      du_we_pc      => du_we_pc,
      du_dato       => du_dato,
      du_ie         => du_ie
    );

  ex_exception_sgn <= branch_exception or lsu_exception;
  ex_exception     <= ex_exception_sgn;

  -- Include the multiplier and divider when the M extension is enabled.
  gen_multiply_divide : if gen_with_rvm : (HAS_RVM = '1') generate
    -- Connect the multiplier interface.
    u_multiplier : pu_riscv_multiplier
      generic map (
        XLEN         => XLEN,
        ILEN         => ILEN,
        MULT_LATENCY => MULT_LATENCY
      )
      port map (
        rstn       => rstn,
        clk        => clk,
        ex_stall   => ex_stall_sgn,
        mul_stall  => mul_stall,
        id_bubble  => id_bubble,
        id_instr   => id_instr,
        opa        => opa,
        opb        => opb,
        st_xlen    => st_xlen,
        mul_bubble => mul_bubble,
        mul_r      => mul_r
      );

    -- Connect the divider interface.
    u_divider : pu_riscv_divider
      generic map (
        XLEN => XLEN,
        ILEN => ILEN
      )
      port map (
        rstn       => rstn,
        clk        => clk,
        ex_stall   => ex_stall_sgn,
        div_stall  => div_stall,
        id_bubble  => id_bubble,
        id_instr   => id_instr,
        opa        => opa,
        opb        => opb,
        st_xlen    => st_xlen,
        div_bubble => div_bubble,
        div_r      => div_r
      );

  -- Tie off multiply and divide responses when the M extension is disabled.
  elsif gen_without_rvm : (HAS_RVM = '0') generate
    mul_bubble <= '1';
    mul_r      <= (others => '0');
    mul_stall  <= '0';

    div_bubble <= '1';
    div_r      <= (others => '0');
    div_stall  <= '0';
  end generate gen_multiply_divide;

  -- Combine outputs into 1 single EX output
  ex_bubble    <= (not fp_valid or fp_busy) and alu_bubble and lsu_bubble and mul_bubble and div_bubble;
  ex_stall_sgn <= wb_stall or lsu_stall or mul_stall or div_stall or fp_busy;

  ex_stall <= ex_stall_sgn;

  -- result
  -- Select result.
  p_select_result : process (fp_result, fp_valid, alu_r, div_bubble, div_r, lsu_bubble, lsu_r, mul_bubble, mul_r)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Local selection and decode state.
    variable state : std_logic_vector(2 downto 0);
  begin
    state := mul_bubble & div_bubble & lsu_bubble;
    if instruction_matches(state, "110") then
      ex_r_sgn <= lsu_r;
    elsif instruction_matches(state, "101") then
      ex_r_sgn <= div_r;
    elsif instruction_matches(state, "011") then
      ex_r_sgn <= mul_r;
    else
      if fp_valid = '1' then
        ex_r_sgn <= fp_result(XLEN - 1 downto 0);
      else
        ex_r_sgn <= alu_r;
      end if;
    end if;
  end process p_select_result;

  ex_r <= ex_r_sgn;
end rtl;
