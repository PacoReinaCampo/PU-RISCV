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
--              Processor core                                                --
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

-- Processor pipeline with native instruction and data interfaces.
entity pu_riscv_core is
  generic (
    -- Processor word size and interface dimensions.
    XLEN           : integer   := 64;
    PLEN           : integer   := 64;
    ILEN           : integer   := 64;
    EXCEPTION_SIZE : integer   := 16;
    HAS_USER       : std_logic := '1';
    HAS_SUPER      : std_logic := '1';
    HAS_HYPER      : std_logic := '0';
    HAS_BPU        : std_logic := '1';
    HAS_FPU        : std_logic := '1';
    HAS_MMU        : std_logic := '1';
    HAS_RVA        : std_logic := '1';
    HAS_RVM        : std_logic := '1';
    HAS_RVC        : std_logic := '1';
    IS_RV32E       : std_logic := '0';

    -- Execution latency parameters.
    MULT_LATENCY : integer := 1;

    -- Hardware breakpoint capacity.
    BREAKPOINTS : integer := 8;

    -- Number of physical memory attribute regions.
    PMA_CNT : integer := 4;
    PMP_CNT : integer := 16;

    -- Branch history and prediction table dimensions.
    BP_GLOBAL_BITS    : integer := 2;
    BP_LOCAL_BITS     : integer := 10;
    BP_LOCAL_BITS_LSB : integer := 2;

    -- Debug address width.
    DU_ADDR_SIZE    : integer := 12;
    MAX_BREAKPOINTS : integer := 8;

    -- Implementation technology selection.
    TECHNOLOGY : string := "GENERIC";

    -- Startup addresses and processor configuration.
    PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000";

    -- Initial exception and interrupt vectors.
    MNMIVEC_DEFAULT : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 4);
    MTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 64);
    HTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 128);
    STVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 192);
    UTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 256);

    -- Manufacturer identification fields.
    JEDEC_BANK            : integer                      := 10;
    JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0) := X"6E";

    -- Hardware thread identifier.
    HARTID : integer := 0;

    -- Fetch parcel width and instruction buffering.
    PARCEL_SIZE : integer := 64
  );
  port (
    -- Reset and clock connections.
    rstn : in    std_logic; -- Reset
    clk  : in    std_logic; -- Pipeline clock

    -- Instruction Memory Access bus
    if_stall_nxt_pc      : in    std_logic;
    if_nxt_pc            : out   std_logic_vector(XLEN - 1 downto 0);
    if_stall             : out   std_logic;
    if_flush             : out   std_logic;
    if_parcel            : in    std_logic_vector(PARCEL_SIZE - 1 downto 0);
    if_parcel_pc         : in    std_logic_vector(XLEN - 1 downto 0);
    if_parcel_valid      : in    std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
    if_parcel_misaligned : in    std_logic;
    if_parcel_page_fault : in    std_logic;

    -- Data Memory Access bus
    dmem_adr        : out   std_logic_vector(XLEN - 1 downto 0);
    dmem_d          : out   std_logic_vector(XLEN - 1 downto 0);
    dmem_q          : in    std_logic_vector(XLEN - 1 downto 0);
    dmem_we         : out   std_logic;
    dmem_size       : out   std_logic_vector(2 downto 0);
    dmem_req        : out   std_logic;
    dmem_ack        : in    std_logic;
    dmem_err        : in    std_logic;
    dmem_misaligned : in    std_logic;
    dmem_page_fault : in    std_logic;

    -- cpu state
    st_prv     : out   std_logic_vector(1 downto 0);
    st_pmpcfg  : out   std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
    st_pmpaddr : out   std_logic_matrix_t(PMP_CNT - 1 downto 0)(PLEN - 1 downto 0);

    -- Cache invalidation controls.
    bu_cacheflush : out   std_logic;

    -- Interrupts
    -- External interrupt sources.
    ext_nmi  : in    std_logic;
    ext_tint : in    std_logic;
    ext_sint : in    std_logic;
    ext_int  : in    std_logic_vector(3 downto 0);

    -- Debug Interface
    dbg_stall       : in    std_logic;
    dbg_strb        : in    std_logic;
    dbg_we          : in    std_logic;
    dbg_addr        : in    std_logic_vector(PLEN - 1 downto 0);
    dbg_dati        : in    std_logic_vector(XLEN - 1 downto 0);
    dbg_dato        : out   std_logic_vector(XLEN - 1 downto 0);
    dbg_ack         : out   std_logic;
    dbg_bp          : out   std_logic;
    vm_context_o    : out   std_logic_vector(XLEN + 4 downto 0) := (others => '0');
    if_parcel_error : in    std_logic                           := '0'
  );
end pu_riscv_core;

-- Connect the instruction pipeline to the register file, debug unit and privilege state.
architecture rtl of pu_riscv_core is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_if
    generic (
      -- Processor word size and interface dimensions.
      XLEN           : integer := 64;
      ILEN           : integer := 64;
      PARCEL_SIZE    : integer := 64;
      EXCEPTION_SIZE : integer := 16;

      -- Startup addresses and processor configuration.
      PC_INIT           : std_logic_vector(63 downto 0) := X"0000000080000000";
      HAS_RVC           : std_logic                     := '1';
      PACK_RAW          : boolean := false;
      PREDICTOR_ENABLED : std_logic := '1'
    );
    port (
      -- Reset and clock connections.
      rstn : in    std_logic; -- Reset
      clk  : in    std_logic; -- Pipeline clock
      -- Decode backpressure.
      id_stall : in    std_logic;

      -- Next fetch address control.
      if_stall_nxt_pc      : in    std_logic;
      if_parcel            : in    std_logic_vector(PARCEL_SIZE - 1 downto 0);
      if_parcel_pc         : in    std_logic_vector(XLEN - 1 downto 0);
      if_parcel_valid      : in    std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
      if_parcel_misaligned : in    std_logic;
      if_parcel_page_fault : in    std_logic;

      if_instr     : out   std_logic_vector(ILEN - 1 downto 0);           -- Instruction out
      if_bubble    : out   std_logic;                                     -- Insert bubble in the pipe (NOP instruction)
      if_exception : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0); -- Exceptions

      bp_bp_predict : in    std_logic_vector(1 downto 0); -- Branch Prediction bits
      if_bp_predict : out   std_logic_vector(1 downto 0); -- push down the pipe

      bu_flush : in    std_logic; -- flush pipe & load new program counter
      st_flush : in    std_logic;
      du_flush : in    std_logic; -- flush pipe after debug exit

      bu_nxt_pc : in    std_logic_vector(XLEN - 1 downto 0); -- Branch Unit Next Program Counter
      st_nxt_pc : in    std_logic_vector(XLEN - 1 downto 0); -- State Next Program Counter

      if_nxt_pc       : out   std_logic_vector(XLEN - 1 downto 0); -- next Program Counter
      if_stall        : out   std_logic;                           -- stall instruction fetch BIU (cache/bus-interface)
      if_flush        : out   std_logic;                           -- flush instruction fetch BIU (cache/bus-interface)
      if_pc           : out   std_logic_vector(XLEN - 1 downto 0);
      if_parcel_error : in    std_logic                         := '0'
    );
  end component;

  component pu_riscv_id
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
      if_instr   : in    std_logic_vector(ILEN - 1 downto 0);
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
      fp_control : in    std_logic_vector(4 downto 0)      := (others => '0')
    );
  end component;

  component pu_riscv_execution
    generic (
      -- Processor word size and interface dimensions.
      XLEN           : integer   := 64;
      ILEN           : integer   := 64;
      EXCEPTION_SIZE : integer   := 16;
      BP_GLOBAL_BITS : integer   := 2;
      HAS_RVC        : std_logic := '1';
      HAS_RVA        : std_logic := '1';
      HAS_RVM        : std_logic := '1';
      HAS_FPU        : std_logic := '1';
      MULT_LATENCY   : integer := 1;

      -- Startup addresses and processor configuration.
      PC_INIT  : std_logic_vector(63 downto 0) := X"0000000080000000";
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
      dmem_err     : in    std_logic                         := '0';
      fp_rm        : in    std_logic_vector(2 downto 0)      := (others => '0');
      fp_flags     : out   std_logic_vector(4 downto 0);
      fp_dirty     : out   std_logic;
      du_we_frf    : in    std_logic := '0';
      du_faddr     : in    std_logic_vector(4 downto 0) := (others => '0');
      du_frdata    : out   std_logic_vector(XLEN - 1 downto 0)
    );
  end component;

  component pu_riscv_memory
    generic (
      -- Processor word size and interface dimensions.
      XLEN : integer := 64;
      ILEN : integer := 64;

      -- Exception vector width.
      EXCEPTION_SIZE : integer := 16;

      -- Startup addresses and processor configuration.
      PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000"
    );
    port (
      -- Reset and clock connections.
      rstn : in    std_logic;
      clk  : in    std_logic;

      -- Writeback stage backpressure.
      wb_stall : in    std_logic;

      -- Program counter
      ex_pc  : in    std_logic_vector(XLEN - 1 downto 0);
      mem_pc : out   std_logic_vector(XLEN - 1 downto 0);

      -- Execution stage status.
      ex_bubble  : in    std_logic;
      ex_instr   : in    std_logic_vector(ILEN - 1 downto 0);
      mem_bubble : out   std_logic;
      mem_instr  : out   std_logic_vector(ILEN - 1 downto 0);

      -- Execution exception vector.
      ex_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
      wb_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
      mem_exception : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

      -- From EX
      ex_r     : in    std_logic_vector(XLEN - 1 downto 0);
      dmem_adr : in    std_logic_vector(XLEN - 1 downto 0);

      -- To WB
      mem_r      : out   std_logic_vector(XLEN - 1 downto 0);
      mem_memadr : out   std_logic_vector(XLEN - 1 downto 0)
    );
  end component;

  component pu_riscv_writeback
    generic (
      -- Processor word size and interface dimensions.
      XLEN : integer := 64;
      ILEN : integer := 64;

      -- Exception vector width.
      EXCEPTION_SIZE : integer := 16;

      -- Startup addresses and processor configuration.
      PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000"
    );
    port (
      -- Reset and clock connections.
      rst_ni : in    std_logic; -- Reset
      clk_i  : in    std_logic; -- Pipeline clock

      wb_stall_o : out   std_logic; -- Stall on memory-wait

      mem_pc_i : in    std_logic_vector(XLEN - 1 downto 0);
      wb_pc_o  : out   std_logic_vector(XLEN - 1 downto 0);

      -- Memory stage instruction.
      mem_instr_i  : in    std_logic_vector(ILEN - 1 downto 0);
      mem_bubble_i : in    std_logic;
      wb_instr_o   : out   std_logic_vector(ILEN - 1 downto 0);
      wb_bubble_o  : out   std_logic;

      -- Memory exception vector.
      mem_exception_i : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
      wb_exception_o  : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
      wb_badaddr_o    : out   std_logic_vector(XLEN - 1 downto 0);

      -- Memory result and writeback data.
      mem_r_i      : in    std_logic_vector(XLEN - 1 downto 0);
      mem_memadr_i : in    std_logic_vector(XLEN - 1 downto 0);

      -- From Memory System
      dmem_ack_i        : in    std_logic;
      dmem_err_i        : in    std_logic;
      dmem_q_i          : in    std_logic_vector(XLEN - 1 downto 0);
      dmem_misaligned_i : in    std_logic;
      dmem_page_fault_i : in    std_logic;

      -- To Register File
      wb_dst_o : out   std_logic_vector(4 downto 0);
      wb_r_o   : out   std_logic_vector(XLEN - 1 downto 0);
      wb_we_o  : out   std_logic
    );
  end component;

  component pu_riscv_state
    generic (
      -- Processor word size and interface dimensions.
      XLEN           : integer := 64;
      FLEN           : integer := 64;
      ILEN           : integer := 64;
      EXCEPTION_SIZE : integer := 16;

      -- Register file and ISA configuration.
      IS_RV32E : std_logic := '0';
      HAS_RVN  : std_logic := '0';
      HAS_RVC  : std_logic := '1';
      HAS_FPU  : std_logic := '1';
      HAS_MMU  : std_logic := '1';
      HAS_RVM  : std_logic := '1';
      HAS_RVA  : std_logic := '1';
      HAS_RVB  : std_logic := '1';
      HAS_RVT  : std_logic := '0';
      HAS_RVP  : std_logic := '0';
      HAS_EXT  : std_logic := '0';

      -- Privilege and instruction set options.
      HAS_USER  : std_logic := '1';
      HAS_SUPER : std_logic := '1';
      HAS_HYPER : std_logic := '0';

      -- Startup addresses and processor configuration.
      PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000";

      -- Initial exception and interrupt vectors.
      MNMIVEC_DEFAULT : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 4);
      MTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 64);
      HTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 128);
      STVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 192);
      UTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 256);

      -- Manufacturer identification fields.
      JEDEC_BANK            : integer                      := 10;
      JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0) := X"6E";

      -- Physical memory protection entries.
      PMP_CNT : integer := 16;
      HARTID  : integer := 0
    );
    port (
      -- Reset and clock connections.
      rstn : in    std_logic;
      clk  : in    std_logic;

      -- Program counter at decode.
      id_pc     : in    std_logic_vector(XLEN - 1 downto 0);
      id_bubble : in    std_logic;
      id_instr  : in    std_logic_vector(ILEN - 1 downto 0);
      id_stall  : in    std_logic;

      -- Branch redirection controls.
      bu_flush  : in    std_logic;
      bu_nxt_pc : in    std_logic_vector(XLEN - 1 downto 0);
      st_flush  : out   std_logic;
      st_nxt_pc : out   std_logic_vector(XLEN - 1 downto 0);

      -- Program counter at writeback.
      wb_pc        : in    std_logic_vector(XLEN - 1 downto 0);
      wb_bubble    : in    std_logic;
      wb_instr     : in    std_logic_vector(ILEN - 1 downto 0);
      wb_exception : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
      wb_badaddr   : in    std_logic_vector(XLEN - 1 downto 0);

      -- Interrupt and trap state.
      st_interrupt  : out   std_logic;
      st_prv        : out   std_logic_vector(1 downto 0); -- Privilege level
      st_xlen       : out   std_logic_vector(1 downto 0); -- Active Architecture
      st_tvm        : out   std_logic;                    -- trap on satp access or SFENCE.VMA
      st_tw         : out   std_logic;                    -- trap on WFI (after time >=0)
      st_tsr        : out   std_logic;                    -- trap SRET
      st_mcounteren : out   std_logic_vector(XLEN - 1 downto 0);
      st_scounteren : out   std_logic_vector(XLEN - 1 downto 0);
      st_pmpcfg     : out   std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
      st_pmpaddr    : out   std_logic_matrix_t(PMP_CNT - 1 downto 0)(work.pu_riscv_vhdl_pkg.PLEN - 1 downto 0);

      -- interrupts (3=M-mode, 0=U-mode)
      ext_int  : in    std_logic_vector(3 downto 0); -- external interrupt (per privilege mode; determined by PIC)
      ext_tint : in    std_logic;                    -- machine timer interrupt
      ext_sint : in    std_logic;                    -- machine software interrupt (for ipi)
      ext_nmi  : in    std_logic;                    -- non-maskable interrupt

      -- CSR interface
      ex_csr_reg  : in    std_logic_vector(11 downto 0);
      ex_csr_we   : in    std_logic;
      ex_csr_wval : in    std_logic_vector(XLEN - 1 downto 0);
      st_csr_rval : out   std_logic_vector(XLEN - 1 downto 0);

      -- Debug interface
      du_stall       : in    std_logic;
      du_flush       : in    std_logic;
      du_we_csr      : in    std_logic;
      du_dato        : in    std_logic_vector(XLEN - 1 downto 0); -- output from debug unit
      du_addr        : in    std_logic_vector(11 downto 0);
      du_ie          : in    std_logic_vector(31 downto 0);
      du_exceptions  : out   std_logic_vector(31 downto 0);
      vm_context_o   : out   std_logic_vector(XLEN + 4 downto 0) := (others => '0');
      fp_flags       : in    std_logic_vector(4 downto 0)      := (others => '0');
      fp_dirty       : in    std_logic                         := '0';
      fp_control     : out   std_logic_vector(4 downto 0);
      irq_hold       : out   std_logic;
      trigger_enable : out   std_logic;
      wb_second      : in    std_logic := '0'
    );
  end component;

  component pu_riscv_rf
    generic (
      -- Processor word size and interface dimensions.
      XLEN    : integer := 64;
      AR_BITS : integer := 5;
      RDPORTS : integer := 2;
      WRPORTS : integer := 1
    );
    port (
      -- Reset and clock connections.
      rstn : in    std_logic;
      clk  : in    std_logic;

      -- Register File read
      rf_src1  : in    std_logic_matrix_t(RDPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
      rf_src2  : in    std_logic_matrix_t(RDPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
      rf_srcv1 : out   std_logic_matrix_t(RDPORTS - 1 downto 0)(XLEN - 1 downto 0);
      rf_srcv2 : out   std_logic_matrix_t(RDPORTS - 1 downto 0)(XLEN - 1 downto 0);

      -- Register File write
      rf_dst  : in    std_logic_matrix_t(WRPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
      rf_dstv : in    std_logic_matrix_t(WRPORTS - 1 downto 0)(XLEN - 1 downto 0);
      rf_we   : in    std_logic_vector(WRPORTS - 1 downto 0);

      -- Debug Interface
      du_stall   : in    std_logic;
      du_we_rf   : in    std_logic;
      du_dato    : in    std_logic_vector(XLEN - 1 downto 0); -- output from debug unit
      du_dati_rf : out   std_logic_vector(XLEN - 1 downto 0);
      du_addr    : in    std_logic_vector(11 downto 0)
    );
  end component;

  component pu_riscv_bp
    generic (
      -- Processor word size and interface dimensions.
      XLEN : integer := 64;

      -- Branch prediction configuration.
      HAS_BPU : std_logic := '1';

      -- Branch history and prediction table dimensions.
      BP_GLOBAL_BITS    : integer := 2;
      BP_LOCAL_BITS     : integer := 10;
      BP_LOCAL_BITS_LSB : integer := 2;

      -- Implementation technology selection.
      TECHNOLOGY : string := "GENERIC";

      -- Simulation handling for unknown values.
      AVOID_X : std_logic := '0';

      -- Startup addresses and processor configuration.
      PC_INIT  : std_logic_vector(63 downto 0) := X"0000000080000000";
      KEY_BITS : natural := 0
    );
    port (
      -- Reset and clock connections.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      -- Read side
      id_stall_i      : in    std_logic;
      if_parcel_pc_i  : in    std_logic_vector(XLEN - 1 downto 0);
      bp_bp_predict_o : out   std_logic_vector(KEY_BITS + 1 downto 0);

      -- Write side
      ex_pc_i         : in    std_logic_vector(XLEN - 1 downto 0);
      bu_bp_history_i : in    std_logic_vector(BP_GLOBAL_BITS - 1 downto 0); -- branch history
      bu_bp_predict_i : in    std_logic_vector(KEY_BITS + 1 downto 0);       -- prediction bits for branch
      bu_bp_btaken_i  : in    std_logic;
      bu_bp_update_i  : in    std_logic
    );
  end component;

  component pu_riscv_du
    generic (
      -- Processor word size and interface dimensions.
      XLEN : integer := 64;
      PLEN : integer := 64;
      ILEN : integer := 64;

      -- Exception vector width.
      EXCEPTION_SIZE : integer := 16;

      -- Debug address width.
      DU_ADDR_SIZE    : integer := 12;
      MAX_BREAKPOINTS : integer := 8;

      -- Hardware breakpoint capacity.
      BREAKPOINTS : integer := 3
    );
    port (
      -- Reset and clock connections.
      rstn : in    std_logic;
      clk  : in    std_logic;

      -- Debug Port interface
      dbg_stall : in    std_logic;
      dbg_strb  : in    std_logic;
      dbg_we    : in    std_logic;
      dbg_addr  : in    std_logic_vector(63 downto 0);
      dbg_dati  : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dato  : out   std_logic_vector(XLEN - 1 downto 0);
      dbg_ack   : out   std_logic;
      dbg_bp    : out   std_logic;

      -- CPU signals
      du_stall     : out   std_logic;
      du_stall_dly : out   std_logic;
      du_flush     : out   std_logic;
      du_we_rf     : out   std_logic;
      du_we_frf    : out   std_logic;
      du_we_csr    : out   std_logic;
      du_we_pc     : out   std_logic;
      du_addr      : out   std_logic_vector(DU_ADDR_SIZE - 1 downto 0);
      du_dato      : out   std_logic_vector(XLEN - 1 downto 0);
      du_ie        : out   std_logic_vector(31 downto 0);
      du_dati_rf   : in    std_logic_vector(XLEN - 1 downto 0);
      du_dati_frf  : in    std_logic_vector(XLEN - 1 downto 0);
      st_csr_rval  : in    std_logic_vector(XLEN - 1 downto 0);
      if_pc        : in    std_logic_vector(XLEN - 1 downto 0);
      id_pc        : in    std_logic_vector(XLEN - 1 downto 0);
      ex_pc        : in    std_logic_vector(XLEN - 1 downto 0);
      bu_nxt_pc    : in    std_logic_vector(XLEN - 1 downto 0);
      bu_flush     : in    std_logic;
      st_flush     : in    std_logic;

      -- Fetched instruction and pipeline metadata.
      if_instr      : in    std_logic_vector(ILEN - 1 downto 0);
      mem_instr     : in    std_logic_vector(ILEN - 1 downto 0);
      if_bubble     : in    std_logic;
      mem_bubble    : in    std_logic;
      mem_exception : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
      mem_memadr    : in    std_logic_vector(XLEN - 1 downto 0);
      dmem_ack      : in    std_logic;
      ex_stall      : in    std_logic;

      -- From state
      du_exceptions : in    std_logic_vector(31 downto 0)
    );
  end component;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- RF access
  constant RDPORTS : integer := 2;
  constant WRPORTS : integer := 2;
  constant AR_BITS : integer := 5;

  -- Transport the table index with the instruction through stalls and redirects.
  constant KEY_BITS : natural := BP_GLOBAL_BITS + BP_LOCAL_BITS;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Store a lookup address per fetch or reorder buffer slot.

  subtype key_t is std_logic_vector(KEY_BITS - 1 downto 0);

  -- Fetch and reorder queues use the same tag width at different depths.

  type key_array_t is array (natural range <>) of key_t;

  -- Preserve each fetched word together with its original instruction bits.

  type fetch_packet_array_t is array (0 to 3) of std_logic_vector(63 downto 0);

  -- Retain the address of each queued fetch response.

  type fetch_pc_array_t is array (0 to 3) of std_logic_vector(XLEN - 1 downto 0);

  -- Carry fetch exceptions alongside each instruction.

  type fetch_fault_array_t is array (0 to 3) of std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

  -- Queue branch predictions in fetch order.

  type fetch_predict_array_t is array (0 to 3) of std_logic_vector(1 downto 0);

  -- Keep addresses, operand values and results at the configured register width.

  type rob_pc_array_t is array (0 to 15) of std_logic_vector(XLEN - 1 downto 0);

  -- Store both decoded and original instruction encodings until retirement.

  type rob_instr_array_t is array (0 to 15) of std_logic_vector(31 downto 0);

  -- Retain the prediction associated with each allocated instruction.

  type rob_predict_array_t is array (0 to 15) of std_logic_vector(1 downto 0);

  -- Keep faults private to each entry until it reaches the head.

  type rob_fault_array_t is array (0 to 15) of std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

  -- A wrap bit distinguishes successive uses of the same physical entry.

  type rob_tag_array_t is array (0 to 15) of std_logic_vector(4 downto 0);

  -- Map each architectural register to its most recent producer.

  type rat_tag_array_t is array (0 to 31) of std_logic_vector(4 downto 0);

  -- Keep tags local to the four-entry memory queue.

  type memory_tags_t is array (0 to 3) of std_logic_vector(4 downto 0);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Branch unit redirect address.
  signal bu_nxt_pc : std_logic_vector(XLEN - 1 downto 0);
  signal st_nxt_pc : std_logic_vector(XLEN - 1 downto 0);
  signal if_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal id_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal ex_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal mem_pc    : std_logic_vector(XLEN - 1 downto 0);
  signal wb_pc     : std_logic_vector(XLEN - 1 downto 0);

  -- Fetched instruction and decode inputs.
  signal if_instr  : std_logic_vector(ILEN - 1 downto 0);
  signal id_instr  : std_logic_vector(ILEN - 1 downto 0);
  signal ex_instr  : std_logic_vector(ILEN - 1 downto 0);
  signal mem_instr : std_logic_vector(ILEN - 1 downto 0);
  signal wb_instr  : std_logic_vector(ILEN - 1 downto 0);

  -- Fetch stage validity.
  signal if_bubble  : std_logic;
  signal id_bubble  : std_logic;
  signal ex_bubble  : std_logic;
  signal mem_bubble : std_logic;
  signal wb_bubble  : std_logic;

  -- Branch and pipeline flush controls.
  signal bu_flush : std_logic;
  signal st_flush : std_logic;
  signal du_flush : std_logic;

  -- Pipeline stall propagation.
  signal id_stall     : std_logic;
  signal ex_stall     : std_logic;
  signal wb_stall     : std_logic;
  signal du_stall     : std_logic;
  signal du_stall_dly : std_logic;

  -- Branch Prediction
  signal bp_bp_predict : std_logic_vector(1 downto 0);
  signal if_bp_predict : std_logic_vector(1 downto 0);
  signal id_bp_predict : std_logic_vector(1 downto 0);
  signal bu_bp_predict : std_logic_vector(1 downto 0);

  -- Branch prediction history and updates.
  signal bu_bp_history : std_logic_vector(BP_GLOBAL_BITS - 1 downto 0);
  signal bu_bp_btaken  : std_logic;
  signal bu_bp_update  : std_logic;

  -- Exceptions
  -- Pipeline exception vectors.
  signal if_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal id_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal ex_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal mem_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal wb_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

  -- Decoded source register controls.
  signal id_srcv2 : std_logic_vector(XLEN - 1 downto 0);
  signal rf_src1  : std_logic_matrix_t(RDPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
  signal rf_src2  : std_logic_matrix_t(RDPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
  signal rf_dst   : std_logic_matrix_t(WRPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
  signal rf_srcv1 : std_logic_matrix_t(RDPORTS - 1 downto 0)(XLEN - 1 downto 0);
  signal rf_srcv2 : std_logic_matrix_t(RDPORTS - 1 downto 0)(XLEN - 1 downto 0);
  signal rf_dstv  : std_logic_matrix_t(WRPORTS - 1 downto 0)(XLEN - 1 downto 0);
  signal rf_we    : std_logic_vector(WRPORTS - 1 downto 0);

  -- ALU signals
  signal id_opa     : std_logic_vector(XLEN - 1 downto 0);
  signal id_opb     : std_logic_vector(XLEN - 1 downto 0);
  signal ex_r       : std_logic_vector(XLEN - 1 downto 0);
  signal ex_memadr  : std_logic_vector(XLEN - 1 downto 0);
  signal mem_r      : std_logic_vector(XLEN - 1 downto 0);
  signal mem_memadr : std_logic_vector(XLEN - 1 downto 0);

  -- Register operand selection and bypass controls.
  signal id_userf_opa  : std_logic;
  signal id_userf_opb  : std_logic;
  signal id_bypex_opa  : std_logic;
  signal id_bypex_opb  : std_logic;
  signal id_bypmem_opa : std_logic;
  signal id_bypmem_opb : std_logic;
  signal id_bypwb_opa  : std_logic;
  signal id_bypwb_opb  : std_logic;

  -- CPU state
  signal st_xlen       : std_logic_vector(1 downto 0);
  signal fp_control    : std_logic_vector(4 downto 0);
  signal fp_flags      : std_logic_vector(4 downto 0);
  signal fp_dirty      : std_logic;
  signal st_tvm        : std_logic;
  signal st_tw         : std_logic;
  signal st_tsr        : std_logic;
  signal st_mcounteren : std_logic_vector(XLEN - 1 downto 0);
  signal st_scounteren : std_logic_vector(XLEN - 1 downto 0);
  signal st_interrupt  : std_logic;
  signal ex_csr_reg    : std_logic_vector(11 downto 0);
  signal ex_csr_wval   : std_logic_vector(XLEN - 1 downto 0);
  signal st_csr_rval   : std_logic_vector(XLEN - 1 downto 0);
  signal ex_csr_we     : std_logic;

  -- Write back
  signal wb_dst     : std_logic_vector(4 downto 0);
  signal wb_r       : std_logic_vector(XLEN - 1 downto 0);
  signal wb_we      : std_logic;
  signal wb_badaddr : std_logic_vector(XLEN - 1 downto 0);

  -- Debug
  -- Debug register file access.
  signal du_we_rf      : std_logic;
  signal du_dati_frf   : std_logic_vector(XLEN - 1 downto 0);
  signal du_we_frf     : std_logic;
  signal du_we_csr     : std_logic;
  signal du_we_pc      : std_logic;
  signal du_addr       : std_logic_vector(DU_ADDR_SIZE - 1 downto 0);
  signal du_dato       : std_logic_vector(XLEN - 1 downto 0);
  signal du_dati_rf    : std_logic_vector(XLEN - 1 downto 0);
  signal du_dati_csr   : std_logic_vector(XLEN - 1 downto 0);
  signal du_ie         : std_logic_vector(31 downto 0);
  signal du_exceptions : std_logic_vector(31 downto 0);

  -- Data memory request fields.
  signal dmem_adr_sgn : std_logic_vector(XLEN - 1 downto 0);
  signal st_prv_sgn   : std_logic_vector(1 downto 0);

  -- The state block uses the package physical width for PMP registers.
  signal pmpaddr : std_logic_matrix_t(PMP_CNT - 1 downto 0)(work.pu_riscv_vhdl_pkg.PLEN - 1 downto 0);

  -- A single M-mode address-match trigger with TSELECT fixed to zero.
  signal trigger_address      : std_logic_vector(XLEN - 1 downto 0);
  signal trigger_config       : std_logic_vector(XLEN - 1 downto 0);
  signal trigger_enable       : std_logic;
  signal irq_hold             : std_logic;
  signal older_busy           : std_logic;
  signal issue_bubble         : std_logic;
  signal restart_pc           : std_logic_vector(XLEN - 1 downto 0);
  signal state_instruction    : std_logic_vector(ILEN - 1 downto 0);
  signal atomic_rmw           : boolean;
  signal state_value          : std_logic_vector(XLEN - 1 downto 0);
  signal committing_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal fetch_exception      : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal execute_exception    : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal memory_request       : std_logic;
  signal trigger_active       : boolean;
  signal fetch_match          : boolean;

  -- Keep response data and all completion indications aligned.
  signal response_ack        : std_logic;
  signal response_err        : std_logic;
  signal response_misaligned : std_logic;
  signal response_page_fault : std_logic;
  signal response_q          : std_logic_vector(XLEN - 1 downto 0);
  signal data_match          : boolean;

  -- BP packets enter an elastic four-instruction FIFO before decode.
  -- Each partner owns independent read ports, producer tags and a ROB slot.
  signal bp_pair         : std_logic;
  signal decode_pair     : std_logic;
  signal id_pair         : std_logic;
  signal rf_pair         : std_logic;
  signal ren_pair        : std_logic;
  signal dis_pair        : std_logic;
  signal issue_pair      : std_logic;
  signal commit2_valid   : std_logic;
  signal commit2_we      : std_logic;
  signal need2_a         : std_logic;
  signal need2_b         : std_logic;
  signal push_count      : std_logic_vector(2 downto 0);
  signal pop_count       : std_logic_vector(2 downto 0);
  signal src2_a          : std_logic_vector(4 downto 0);
  signal src2_b          : std_logic_vector(4 downto 0);
  signal ren2_rd         : std_logic_vector(4 downto 0);
  signal commit2_rd      : std_logic_vector(4 downto 0);
  signal previous2_rd    : std_logic_vector(4 downto 0);
  signal fast_candidate  : std_logic_vector(4 downto 0);
  signal alloc2_tag      : std_logic_vector(4 downto 0);
  signal issue2_tag      : std_logic_vector(4 downto 0);
  signal head2_tag       : std_logic_vector(4 downto 0);
  signal rob_pair        : std_logic_vector(15 downto 0);
  signal pair_issued     : std_logic_vector(15 downto 0);
  signal decoded2_raw    : std_logic_vector(31 downto 0);
  signal decoded2_instr  : std_logic_vector(31 downto 0);
  signal rf2_raw         : std_logic_vector(31 downto 0);
  signal rf2_instr       : std_logic_vector(31 downto 0);
  signal commit2_instr   : std_logic_vector(31 downto 0);
  signal commit2_raw     : std_logic_vector(31 downto 0);
  signal commit2_order   : std_logic_vector(63 downto 0);
  signal rf2_pc          : std_logic_vector(XLEN - 1 downto 0);
  signal rename2_a       : std_logic_vector(XLEN - 1 downto 0);
  signal rename2_b       : std_logic_vector(XLEN - 1 downto 0);
  signal previous2_value : std_logic_vector(XLEN - 1 downto 0);
  signal commit2_data    : std_logic_vector(XLEN - 1 downto 0);
  signal commit2_pc      : std_logic_vector(XLEN - 1 downto 0);
  signal fq_next         : natural range 0 to 3;
  signal fq_second       : natural range 0 to 3;
  signal alloc2_idx      : natural range 0 to 15;
  signal issue2_idx      : natural range 0 to 15;
  signal head2_idx       : natural range 0 to 15;
  signal src2_idx_a      : natural range 0 to 31;
  signal src2_idx_b      : natural range 0 to 31;
  signal bp_packet       : std_logic_vector(127 downto 0);
  signal bp_pc           : std_logic_vector(XLEN - 1 downto 0);
  signal bp_prediction   : std_logic_vector(1 downto 0);
  signal bp_fault        : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal bp_empty        : std_logic;

  -- The predictor response carries the lookup address above the counter bits.
  signal prediction     : std_logic_vector(KEY_BITS + 1 downto 0);
  signal packet_key     : key_t;
  signal fetch_key      : key_array_t(0 to 3);
  signal decoded_key    : key_t;
  signal rf_key         : key_t;
  signal rob_key        : key_array_t(0 to 15);
  signal update_key     : key_t;
  signal update_packet  : std_logic_vector(KEY_BITS + 1 downto 0);
  signal train_branch   : std_logic;
  signal bp_hold        : std_logic;
  signal fetch_pop      : std_logic;
  signal fetch_push     : std_logic;
  signal frontend_flush : std_logic;
  signal decode_block   : std_logic;
  signal decode_hold    : std_logic;
  signal decode_take    : std_logic;
  signal fetch_count    : std_logic_vector(2 downto 0);
  signal fetch_read     : std_logic_vector(1 downto 0);
  signal fetch_write    : std_logic_vector(1 downto 0);
  signal fetch_packet   : fetch_packet_array_t;
  signal fetch_pc       : fetch_pc_array_t;
  signal fetch_fault    : fetch_fault_array_t;
  signal fetch_predict  : fetch_predict_array_t;

  -- Preserve the original bits and the register operands across the RF stage.
  signal decoded_raw      : std_logic_vector(31 downto 0);
  signal rf_raw           : std_logic_vector(31 downto 0);
  signal decode_valid     : std_logic;
  signal rf_valid         : std_logic;
  signal rf_use_a         : std_logic;
  signal rf_use_b         : std_logic;
  signal serialize_decode : std_logic;
  signal rf_pc            : std_logic_vector(XLEN - 1 downto 0);
  signal rf_imm_a         : std_logic_vector(XLEN - 1 downto 0);
  signal rf_imm_b         : std_logic_vector(XLEN - 1 downto 0);
  signal previous_value   : std_logic_vector(XLEN - 1 downto 0);
  signal rf_instr         : std_logic_vector(31 downto 0);
  signal rf_predict       : std_logic_vector(1 downto 0);
  signal rf_fault         : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal previous_rd      : std_logic_vector(4 downto 0);

  -- Each pointer includes a wrap bit. The allocation and dispatch boundaries are distinct.
  signal rob_head       : std_logic_vector(4 downto 0);
  signal ren_tail       : std_logic_vector(4 downto 0);
  signal dis_tail       : std_logic_vector(4 downto 0);
  signal sch_head       : std_logic_vector(4 downto 0);
  signal rob_count      : std_logic_vector(4 downto 0);
  signal ex_tag         : std_logic_vector(4 downto 0);
  signal mem_tag        : std_logic_vector(4 downto 0);
  signal wb_tag         : std_logic_vector(4 downto 0);
  signal rob_full       : std_logic;
  signal rob_empty      : std_logic;
  signal ren_valid      : std_logic;
  signal dis_valid      : std_logic;
  signal sch_valid      : std_logic;
  signal sch_issue      : std_logic;
  signal ex_valid       : std_logic;
  signal mem_valid      : std_logic;
  signal wb_valid       : std_logic;
  signal exclusive_busy : std_logic;
  signal sch_exclusive  : std_logic;
  signal sch_faulted    : std_logic;
  signal head_ready     : std_logic;
  signal return_commit  : std_logic;
  signal state_empty    : std_logic;
  signal sch_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal sch_a          : std_logic_vector(XLEN - 1 downto 0);
  signal sch_b          : std_logic_vector(XLEN - 1 downto 0);
  signal commit_badaddr : std_logic_vector(XLEN - 1 downto 0);
  signal sch_instr      : std_logic_vector(ILEN - 1 downto 0);
  signal sch_prediction : std_logic_vector(1 downto 0);
  signal sch_fault      : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal commit_raw     : std_logic_vector(31 downto 0);
  signal commit_short   : std_logic;

  -- The ROB holds the issue operands and the completed result until in-order retirement.
  signal rob_pc      : rob_pc_array_t;
  signal rob_a       : rob_pc_array_t;
  signal rob_b       : rob_pc_array_t;
  signal rob_result  : rob_pc_array_t;
  signal rob_badaddr : rob_pc_array_t;
  signal rob_instr   : rob_instr_array_t;
  signal rob_raw     : rob_instr_array_t;
  signal rob_predict : rob_predict_array_t;
  signal rob_fault   : rob_fault_array_t;
  signal rob_tag     : rob_tag_array_t;
  signal producer_a  : rob_tag_array_t;
  signal producer_b  : rob_tag_array_t;
  signal rob_done    : std_logic_vector(15 downto 0);
  signal rob_we      : std_logic_vector(15 downto 0);
  signal wait_a      : std_logic_vector(15 downto 0);
  signal wait_b      : std_logic_vector(15 downto 0);

  -- Only valid mappings identify outstanding producers of architectural registers.
  signal rat_valid : std_logic_vector(31 downto 0);
  signal rat_tag   : rat_tag_array_t;

  -- Rename reads both old mappings before installing the new destination.
  signal src_a      : std_logic_vector(4 downto 0);
  signal src_b      : std_logic_vector(4 downto 0);
  signal ren_rd     : std_logic_vector(4 downto 0);
  signal ren_writes : std_logic;
  signal need_a     : std_logic;
  signal need_b     : std_logic;
  signal rename_a   : std_logic_vector(XLEN - 1 downto 0);
  signal rename_b   : std_logic_vector(XLEN - 1 downto 0);
  signal fq_r       : natural range 0 to 3;
  signal fq_w       : natural range 0 to 3;
  signal alloc_idx  : natural range 0 to 15;
  signal issue_idx  : natural range 0 to 15;
  signal wb_idx     : natural range 0 to 15;
  signal head_idx   : natural range 0 to 15;
  signal src_idx_a  : natural range 0 to 31;
  signal src_idx_b  : natural range 0 to 31;
  signal rd_idx     : natural range 0 to 31;

  -- Report interrupt entry and preserve the original encoding for trap CSRs.
  signal commit_interrupt : std_logic;
  signal state_raw        : std_logic_vector(ILEN - 1 downto 0);

  -- The oldest completed entry supplies the architectural event and write data.
  signal commit_valid     : std_logic;
  signal commit_trap      : std_logic;
  signal commit_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal commit_pc        : std_logic_vector(XLEN - 1 downto 0);
  signal commit_instr     : std_logic_vector(31 downto 0);
  signal commit_order     : std_logic_vector(63 downto 0);
  signal commit_we        : std_logic;
  signal commit_rd        : std_logic_vector(4 downto 0);
  signal commit_data      : std_logic_vector(XLEN - 1 downto 0);

  -- Decode serializes CSR accesses until their pending write has retired.
  -- Break the path from retirement qualification back to the CSR read decoder.
  signal pending_csr_addr : std_logic_vector(11 downto 0);
  signal csr_pending      : std_logic;
  signal pending_csr_data : std_logic_vector(XLEN - 1 downto 0);
  signal commit_csr_we    : std_logic;
  signal state_csr_addr   : std_logic_vector(11 downto 0);

  -- Remember valid decode state while the debugger masks the decoder output.
  signal id_occupied : std_logic;

  -- Separate the exception selection path from debug release and commit.
  signal debug_events : std_logic_vector(31 downto 0);

  -- Tag the one pending memory instruction independently of its individual beats.
  signal memory_tag : std_logic_vector(5 - 1 downto 0);

  -- Retain the grant until the access retires or raises a precise fault.
  signal memory_owned : std_logic;

  -- Gate every external request with both queue identities.
  signal memory_authorized : std_logic;

  -- Reserve four memory positions in program order, including atomic and block operations.
  signal mq_head  : std_logic_vector(3 - 1 downto 0);
  signal mq_tail  : std_logic_vector(3 - 1 downto 0);
  signal mq_count : std_logic_vector(3 - 1 downto 0);

  -- Control queue allocation, head selection and release.
  signal mq_full    : std_logic;
  signal mq_match   : std_logic;
  signal mq_push    : std_logic;
  signal mq_pop     : std_logic;
  signal ren_memory : std_logic;

  -- Classify each slot at rename to shorten the ready selection path.
  signal rob_memory : std_logic_vector(16 - 1 downto 0);

  -- EX bypass class aligned with the full producer tag.
  signal forward_integer : std_logic;
  signal fast_capable    : std_logic_vector(16 - 1 downto 0);
  signal fast_taken      : std_logic_vector(16 - 1 downto 0);

  -- Mark previously issued operations when the in-order frontier catches up.
  signal sch_skip : std_logic;

  -- One global grant per cycle selects either the main pipeline or a ready integer operation.
  signal fast_found : std_logic;
  signal fast_issue : std_logic;

  -- Carry the complete circular identity through the independent ALU pipeline.
  signal fast_tag     : std_logic_vector(5 - 1 downto 0);
  signal fast_ex_tag  : std_logic_vector(5 - 1 downto 0);
  signal fast_mem_tag : std_logic_vector(5 - 1 downto 0);
  signal fast_wb_tag  : std_logic_vector(5 - 1 downto 0);

  -- Track validity separately so a redirect cancels even a simultaneous writeback.
  signal fast_ex_valid  : std_logic;
  signal fast_mem_valid : std_logic;
  signal fast_wb_valid  : std_logic;
  signal fast_publish   : std_logic;

  -- Store the issued operands before evaluating the fast arithmetic operation.
  signal fast_left     : std_logic_vector(XLEN - 1 downto 0);
  signal fast_right    : std_logic_vector(XLEN - 1 downto 0);
  signal fast_mem_data : std_logic_vector(XLEN - 1 downto 0);
  signal fast_wb_data  : std_logic_vector(XLEN - 1 downto 0);

  -- Limit the fast path to decoded, nonfaulting integer operations.
  signal fast_instr : std_logic_vector(32 - 1 downto 0);

  -- Do not acknowledge debugger access until older external effects are drained.
  signal primary_active : std_logic;
  signal debug_access   : std_logic;
  signal debug_replay   : std_logic;
  signal step_mode      : std_logic;
  signal step_busy      : std_logic;
  signal step_start     : std_logic;

  -- Preserve the restart address on architectural debugger writes.
  signal replay_pc : std_logic_vector(XLEN - 1 downto 0);

  -- Present the retiring instruction and its precise PC to the debug unit.
  signal debug_instr : std_logic_vector(ILEN - 1 downto 0);

  -- Remember the last successfully retired address for a halted debugger.
  signal debug_pc : std_logic_vector(XLEN - 1 downto 0);

  -- Flush both the frontend and the reservation on a debugger restart.
  signal pipeline_redirect : std_logic;

  -- Choose the architectural restart address for the fetch unit.
  signal redirect_pc : std_logic_vector(XLEN - 1 downto 0);

  -- Match the oldest memory request against the full ROB tag at retirement.
  signal mq_tags : memory_tags_t;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Uninitialized payloads are never consumed before their validity bit.
  function slot_index (
    -- Address bits from a valid queue entry.
    bits : std_logic_vector
  ) return natural is
  begin
    if is_x(bits) then
      return 0;
    end if;
    return to_integer(unsigned(bits));
  end function slot_index;

  -- Advance the circular pointers with their wrap bit intact.
  function increment (
    -- Unsigned counter, including any wrap bit.
    bits : std_logic_vector
  ) return std_logic_vector is
  begin
    return std_logic_vector(unsigned(bits) + 1);
  end function increment;

  -- An FP comparison or a conversion to an integer also produces an X value.
  function writes_x (
    -- Expanded instruction whose destination may require a rename.
    insn : std_logic_vector(31 downto 0)
  ) return boolean is
  begin
    case insn(6 downto 2) is
      when "00000" | "00100" | "00101" | "00110" | "01011" | "01100" | "01101" | "01110" | "11001" | "11011" =>
        return true;
      when "11100" =>
        return insn(14 downto 12) /= "000";
      when "10100" =>
        return insn(31 downto 27) = "10100" or insn(31 downto 27) = "11000" or insn(31 downto 27) = "11100";
      when others =>
        return false;
    end case;
  end function writes_x;

  -- Only integer ALU and multiply or divide operations may run behind older work.
  function needs_head (
    -- Decoded instruction checked for exclusive issue.
    insn : std_logic_vector(31 downto 0)
  ) return boolean is
  begin
    case insn(6 downto 2) is
      when "00100" | "00101" | "00110" | "01100" | "01101" | "01110" =>
        return false;
      when others =>
        return true;
    end case;
  end function needs_head;

  -- Integer and floating memory operations share the ordered LSU.
  function uses_memory (
    -- Expanded opcode and function bits, including the block-zero encoding.
    insn : std_logic_vector(31 downto 0)
  ) return boolean is
  begin
    case insn(6 downto 0) is
      when "0000011" | "0100011" | "0000111" | "0100111" | "0101111" =>
        return true;
      when "0001111" =>
        return insn(31 downto 20) = x"004" and insn(14 downto 12) = "010";
      when others =>
        return false;
    end case;
  end function uses_memory;

  -- Exclude shifts, bit manipulation and every instruction with side effects.
  function simple_integer (
    -- Expanded instruction tested for execution on the independent ALU.
    insn : std_logic_vector(31 downto 0)
  ) return boolean is
  begin
    case insn(6 downto 0) is
      when "0110111" | "0010111" =>
        return true;
      when "0010011" =>
        return insn(13 downto 12) /= "01";
      when "0110011" =>
        return (insn(31 downto 25) = "0000000" and insn(13 downto 12) /= "01") or
               (insn(31 downto 25) = "0100000" and insn(14 downto 12) = "000");
      when "0011011" =>
        return XLEN = 64 and insn(14 downto 12) = "000";
      when "0111011" =>
        return XLEN = 64 and insn(14 downto 12) = "000" and
               (insn(31 downto 25) = "0000000" or insn(31 downto 25) = "0100000");
      when others =>
        return false;
    end case;
  end function simple_integer;

  -- Operands include sign-extended immediates selected by the decoder.
  function integer_result (
    -- Operation and both resolved operands at issue.
    insn : std_logic_vector(31 downto 0);
    lhs : std_logic_vector(XLEN - 1 downto 0);
    rhs : std_logic_vector(XLEN - 1 downto 0)
  ) return std_logic_vector is
    -- Select the ALU result before sign-extending any RV64 word operation.
    variable value : std_logic_vector(XLEN - 1 downto 0);
  begin
    if insn(5) = '1' and insn(30) = '1' and insn(4 downto 2) /= "101" then
      value := std_logic_vector(unsigned(lhs) - unsigned(rhs));
    else
      value := std_logic_vector(unsigned(lhs) + unsigned(rhs));
    end if;
    if insn(6 downto 0) = "0110011" or insn(6 downto 0) = "0010011" then
      case insn(14 downto 12) is
        when "010" =>
          value := (others => '0');
          if signed(lhs) < signed(rhs) then
            value(0) := '1';
          end if;
        when "011" =>
          value := (others => '0');
          if unsigned(lhs) < unsigned(rhs) then
            value(0) := '1';
          end if;
        when "100" =>
          value := lhs xor rhs;
        when "110" =>
          value := lhs or rhs;
        when "111" =>
          value := lhs and rhs;
        when others =>
          null;
      end case;
    end if;
    if insn(3) = '1' then
      return std_logic_vector(resize(signed(value(31 downto 0)), XLEN));
    end if;
    return value;
  end function integer_result;

  -- Admit only base ALU instructions that cannot fault after decode.
  function pair_alu (
    -- Expanded integer instruction.
    op : std_logic_vector(31 downto 0)
  ) return boolean is
  begin
    return op(11 downto 7) /= "00000" and op(13 downto 12) /= "01" and
      (op(6 downto 0) = "0010011" or (op(6 downto 0) = "0110011" and
      (op(31 downto 25) = "0000000" or (op(31 downto 25) = "0100000" and op(14 downto 12) = "000"))));
  end function pair_alu;

  -- Move one slot, or two slots for a valid pair, preserving the generation bit.
  function advance (
    -- Circular pointer or retirement ordinal.
    bits : std_logic_vector;
    -- The second slot advances with the oldest instruction.
    paired : std_logic
  ) return std_logic_vector is
  begin
    if paired = '1' then
      return std_logic_vector(unsigned(bits) + 2);
    end if;
    return increment(bits);
  end function advance;

begin
  -- Select the oldest ready integer operation within the eight-entry window.
  p_select_ready : process (all)
    -- Rotate one ready mask so bit zero represents the oldest slot.
    variable ready_slots : std_logic_vector(15 downto 0);
    variable ring        : std_logic_vector(31 downto 0);
    variable eligible    : unsigned(7 downto 0);
    variable grant       : unsigned(7 downto 0);
    variable offset      : unsigned(2 downto 0);
    variable first_slot  : natural range 0 to 15;
    variable pending     : natural range 0 to 31;
  begin
    ready_slots := fast_capable and not (fast_taken or wait_a or wait_b);
    ring        := ready_slots & ready_slots;
    first_slot  := slot_index(sch_head(3 downto 0));
    pending     := slot_index(std_logic_vector(unsigned(dis_tail) - unsigned(sch_head)));
    eligible    := (others => '0');
    for distance in 0 to 7 loop
      if distance < pending and ring(first_slot + distance) = '1' then
        eligible(distance) := '1';
      end if;
    end loop;
    -- Encode the least significant request before adding the wrap bit.
    grant          := eligible and ((not eligible) + 1);
    offset(0)      := or (grant and x"AA");
    offset(1)      := or (grant and x"CC");
    offset(2)      := or (grant and x"F0");
    fast_found     <= or eligible;
    fast_candidate <= std_logic_vector(unsigned(sch_head) + offset);
  end process p_select_ready;

  sch_skip <= sch_valid and fast_taken(issue_idx);
  -- An adjacent ready partner has priority over the out-of-order search.
  issue2_tag <= increment(sch_head);
  issue2_idx <= slot_index(issue2_tag(3 downto 0));
  issue_pair <= sch_issue and not step_mode and rob_pair(issue_idx) and not fast_taken(issue2_idx) and
                not wait_a(issue2_idx) and not wait_b(issue2_idx) and fast_capable(issue2_idx) when issue2_tag /= dis_tail else '0';
  fast_tag   <= issue2_tag when issue_pair = '1' else fast_candidate;
  -- During catch-up keep a ready pair together for the next dual issue.
  fast_issue   <= issue_pair or (fast_found and not sch_issue and not (sch_skip and rob_pair(slot_index(fast_candidate(3 downto 0)))) and not frontend_flush and not irq_hold and
                                 not du_stall and not step_mode and not commit_trap);
  fast_publish <= fast_wb_valid and not frontend_flush and fast_taken(slot_index(fast_wb_tag(3 downto 0)))
                  when rob_tag(slot_index(fast_wb_tag(3 downto 0))) = fast_wb_tag else '0';

  -- These registers advance independently of a held divider or external load.
  p_fast_pipeline : process (clk, rstn)
  begin
    if rstn = '0' then
      fast_ex_valid  <= '0';
      fast_mem_valid <= '0';
      fast_wb_valid  <= '0';
      fast_taken     <= (others => '0');
    elsif rising_edge(clk) then
      if frontend_flush = '1' then
        fast_ex_valid  <= '0';
        fast_mem_valid <= '0';
        fast_wb_valid  <= '0';
        fast_taken     <= (others => '0');
      else
        fast_ex_valid  <= fast_issue;
        fast_mem_valid <= fast_ex_valid;
        fast_wb_valid  <= fast_mem_valid;
        if ren_valid = '1' then
          fast_taken(alloc_idx) <= '0';
          if simple_integer(rf_instr) and (or rf_fault) = '0' and (XLEN = 32 or st_xlen = "10") then
            fast_capable(alloc_idx) <= '1';
          else
            fast_capable(alloc_idx) <= '0';
          end if;
        end if;
        if ren_pair = '1' then
          fast_capable(alloc2_idx) <= '1';
          fast_taken(alloc2_idx)   <= '0';
        end if;
        if fast_issue = '1' then
          fast_taken(slot_index(fast_tag(3 downto 0))) <= '1';
          fast_ex_tag                                  <= fast_tag;
          fast_instr                                   <= rob_instr(slot_index(fast_tag(3 downto 0)));
          fast_left                                    <= rob_a(slot_index(fast_tag(3 downto 0)));
          fast_right                                   <= rob_b(slot_index(fast_tag(3 downto 0)));
        end if;
        if fast_ex_valid = '1' then
          fast_mem_tag  <= fast_ex_tag;
          fast_mem_data <= integer_result(fast_instr, fast_left, fast_right);
        end if;
        if fast_mem_valid = '1' then
          fast_wb_tag  <= fast_mem_tag;
          fast_wb_data <= fast_mem_data;
        end if;
      end if;
    end if;
  end process p_fast_pipeline;

  -- A single tag owns every beat until commit, including atomic read and write.
  ren_memory        <= rf_valid when uses_memory(rf_instr) else '0';
  mq_count          <= std_logic_vector(unsigned(mq_tail) - unsigned(mq_head));
  mq_full           <= '1' when mq_count = "100" else '0';
  mq_match          <= '1' when mq_count /= "000" and mq_tags(slot_index(mq_head(1 downto 0))) = rob_head else '0';
  mq_push           <= ren_valid and ren_memory;
  mq_pop            <= commit_valid and rob_memory(head_idx) and mq_match;
  memory_authorized <= memory_owned and mq_match when memory_tag = rob_head else '0';

  -- Reserve an entry at rename and release it at retirement or on a flush.
  p_memory_queue : process (clk, rstn)
  begin
    if rstn = '0' then
      mq_head      <= (others => '0');
      mq_tail      <= (others => '0');
      memory_owned <= '0';
    elsif rising_edge(clk) then
      if frontend_flush = '1' then
        mq_head      <= (others => '0');
        mq_tail      <= (others => '0');
        memory_owned <= '0';
      else
        if ren_valid = '1' then
          rob_memory(alloc_idx) <= ren_memory;
          if ren_pair = '1' then
            rob_memory(alloc2_idx) <= '0';
          end if;
        end if;
        if mq_push = '1' then
          mq_tags(slot_index(mq_tail(1 downto 0))) <= ren_tail;
          mq_tail                                  <= increment(mq_tail);
        end if;
        if mq_pop = '1' then
          mq_head      <= increment(mq_head);
          memory_owned <= '0';
        end if;
        if sch_issue = '1' and rob_memory(issue_idx) = '1' then
          memory_owned <= '1';
          memory_tag   <= sch_head;
        end if;
      end if;
    end if;
  end process p_memory_queue;

  -- Debugger writes invalidate unissued operands after draining older effects.
  primary_active    <= ex_valid or mem_valid or wb_valid or ex_stall or memory_request;
  debug_access      <= dbg_strb and (not dbg_stall or not (primary_active or head_ready or fast_ex_valid or fast_mem_valid or fast_wb_valid));
  debug_replay      <= du_stall and (du_we_pc or (not state_empty and (du_we_rf or du_we_frf or du_we_csr or step_start)));
  replay_pc         <= du_dato when du_we_pc = '1' else restart_pc;
  pipeline_redirect <= st_flush or debug_replay;
  redirect_pc       <= st_nxt_pc when st_flush = '1' else replay_pc;
  debug_instr       <= std_logic_vector(resize(unsigned(commit_instr), ILEN));

  -- Step mode permits exactly one main issue per resume.
  p_step_control : process (clk, rstn)
  begin
    if rstn = '0' then
      id_occupied  <= '0';
      debug_events <= (others => '0');
      debug_pc     <= PC_INIT(XLEN - 1 downto 0);
      step_mode    <= '0';
      step_start   <= '0';
      step_busy    <= '0';
    elsif rising_edge(clk) then
      if du_stall = '1' then
        debug_events <= debug_events or du_exceptions;
      else
        debug_events <= du_exceptions;
      end if;
      if frontend_flush = '1' then
        id_occupied <= '0';
      elsif decode_hold = '0' then
        id_occupied <= decode_take;
      end if;
      if commit_valid = '1' then
        if commit2_valid = '1' then
          debug_pc <= commit2_pc;
        else
          debug_pc <= commit_pc;
        end if;
      end if;
      step_start <= '0';
      if debug_access = '1' and dbg_we = '1' and (or dbg_addr) = '0' then
        step_mode  <= dbg_dati(0);
        step_start <= dbg_dati(0) and not step_mode;
      end if;
      if du_stall = '1' or commit_trap = '1' or step_mode = '0' then
        step_busy <= '0';
      elsif sch_issue = '1' then
        step_busy <= '1';
      end if;
    end if;
  end process p_step_control;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- An older writeback trap supersedes any speculative memory exception.
  committing_exception <= mem_exception when (or wb_exception) = '0' else (others => '0');
  trigger_active       <= st_prv_sgn = PRV_M and trigger_enable = '1' and trigger_config(6) = '1';
  fetch_match          <= trigger_active and trigger_config(2) = '1' and if_bubble = '0' and if_pc = trigger_address;
  -- Check integer, FP, atomic and block-zero transfers before issuing a bus request.
  atomic_rmw <= ex_instr(6 downto 0) = "0101111" and ex_instr(31 downto 27) /= "00010" and ex_instr(31 downto 27) /= "00011";
  -- The controller blocks unauthorized beats immediately. Register its
  -- entire response before releasing WB, LSU and debug on the same edge.
  p_memory_response : process (clk, rstn)
  begin
    if rstn = '0' then
      response_ack        <= '0';
      response_err        <= '0';
      response_misaligned <= '0';
      response_page_fault <= '0';
      response_q          <= (others => '0');
    elsif rising_edge(clk) then
      response_ack        <= dmem_ack;
      response_err        <= dmem_err;
      response_misaligned <= dmem_misaligned;
      response_page_fault <= dmem_page_fault;
      if dmem_ack = '1' then
        response_q <= dmem_q;
      end if;
    end if;
  end process p_memory_response;

  data_match   <= trigger_active and memory_request = '1' and dmem_adr_sgn = trigger_address and
                  (((dmem_we = '1' or atomic_rmw) and trigger_config(1) = '1') or (dmem_we = '0' and trigger_config(0) = '1'));
  if_exception <= std_logic_vector(to_unsigned(2 ** CAUSE_BREAKPOINT, EXCEPTION_SIZE)) when fetch_match else fetch_exception;
  ex_exception <= std_logic_vector(to_unsigned(2 ** CAUSE_BREAKPOINT, EXCEPTION_SIZE)) when data_match else execute_exception;
  dmem_req     <= '0' when data_match else rstn and memory_authorized and memory_request and not (or mem_exception) and not (or wb_exception);
  st_csr_rval  <= state_value when du_stall = '1' else
                  (others => '0') when ex_csr_reg = TSELECT else
                  trigger_config when ex_csr_reg = TDATA1 else
                  trigger_address when ex_csr_reg = TDATA2 else state_value;

  -- IF1 and IF2 retain the address and the parcel queue in the fetch unit.
  -- BP supplies complete packets to the four-entry FIFO in front of ID.
  commit_interrupt <= st_interrupt and st_flush;
  frontend_flush   <= bu_flush or pipeline_redirect or du_flush;
  -- Accept a wide BP packet only when both expanded instructions fit.
  bp_pair    <= not bp_empty and (or bp_packet(111 downto 96));
  bp_hold    <= '1' when fetch_count = "100" or (bp_pair = '1' and fetch_count = "011") else '0';
  fq_next    <= slot_index(increment(fetch_read));
  fq_second  <= slot_index(increment(fetch_write));
  push_count <= "000" when fetch_push = '0' else "010" when bp_pair = '1' else "001";
  pop_count  <= "000" when fetch_pop = '0' else "010" when decode_pair = '1' else "001";

  -- Split RAW and WAW pairs. A WAR pair reads pre-rename values.
  decode_pair     <= '1' when decode_take = '1' and slot_index(fetch_count) >= 2 and step_mode = '0' and
                       not trigger_active and (or du_ie) = '0' and (XLEN = 32 or st_xlen = "10") and
                       (or fetch_exception) = '0' and (or fetch_fault(fq_next)) = '0' and
                       pair_alu(if_instr(31 downto 0)) and pair_alu(fetch_packet(fq_next)(31 downto 0)) and
                       ((fetch_packet(fq_r)(33 downto 32) = "11" and fetch_packet(fq_next)(33 downto 32) = "11" and
                        fetch_pc(fq_next) = std_logic_vector(unsigned(if_pc) + 4)) or
                       (fetch_packet(fq_r)(33 downto 32) /= "11" and fetch_packet(fq_next)(33 downto 32) /= "11" and
                         fetch_pc(fq_next) = std_logic_vector(unsigned(if_pc) + 2))) and
                       if_instr(11 downto 7) /= fetch_packet(fq_next)(11 downto 7) and
                       if_instr(11 downto 7) /= fetch_packet(fq_next)(19 downto 15) and
                       (fetch_packet(fq_next)(5) = '0' or if_instr(11 downto 7) /= fetch_packet(fq_next)(24 downto 20)) else '0';
  fetch_push      <= not bp_empty and not bp_hold;
  fq_r            <= slot_index(fetch_read);
  fq_w            <= slot_index(fetch_write);
  if_bubble       <= '1' when fetch_count = "000" else '0';
  if_instr        <= std_logic_vector(to_unsigned(19, ILEN)) when if_bubble = '1' else
                     std_logic_vector(resize(unsigned(fetch_packet(fq_r)(31 downto 0)), ILEN));
  if_pc           <= bp_pc when if_bubble = '1' else fetch_pc(fq_r);
  if_bp_predict   <= (others => '0') when if_bubble = '1' else fetch_predict(fq_r);
  fetch_exception <= (others => '0') when if_bubble = '1' else fetch_fault(fq_r);
  decode_block    <= serialize_decode or irq_hold;
  decode_hold     <= '1' when rf_valid = '1' and rf_pair = '1' and rob_count = "01111" else
                     (rf_valid and rob_full) or (ren_memory and mq_full) or du_stall;
  fetch_pop       <= not if_bubble and not decode_block and not decode_hold and not id_stall;
  decode_take     <= fetch_pop and not frontend_flush;
  decode_valid    <= not id_bubble or (or id_exception);

  -- Re-read the held RF addresses to capture a concurrent retirement.
  rf_src1(0) <= rf_instr(19 downto 15) when decode_hold = '1' else id_instr(19 downto 15);
  rf_src2(0) <= rf_instr(24 downto 20) when decode_hold = '1' else id_instr(24 downto 20);

  rf_src1(1) <= rf2_instr(19 downto 15) when decode_hold = '1' else decoded2_instr(19 downto 15);
  rf_src2(1) <= rf2_instr(24 downto 20) when decode_hold = '1' else decoded2_instr(24 downto 20);

  -- Serialize state changes at the decode boundary and preserve original encodings.
  p_frontend : process (clk, rstn)
  begin
    if rstn = '0' then
      fetch_count      <= (others => '0');
      fetch_read       <= (others => '0');
      fetch_write      <= (others => '0');
      rf_valid         <= '0';
      id_pair          <= '0';
      rf_pair          <= '0';
      serialize_decode <= '0';
    elsif rising_edge(clk) then
      if frontend_flush = '1' then
        fetch_count      <= (others => '0');
        fetch_read       <= (others => '0');
        fetch_write      <= (others => '0');
        rf_valid         <= '0';
        id_pair          <= '0';
        rf_pair          <= '0';
        serialize_decode <= '0';
      else
        if fetch_push = '1' then
          fetch_packet(fq_w)  <= bp_packet(63 downto 0);
          fetch_pc(fq_w)      <= bp_pc;
          fetch_fault(fq_w)   <= bp_fault;
          fetch_predict(fq_w) <= bp_prediction;
          fetch_write         <= advance(fetch_write, bp_pair);
          if bp_pair = '1' then
            fetch_packet(fq_second) <= bp_packet(127 downto 64);
            if bp_packet(33 downto 32) = "11" then
              fetch_pc(fq_second) <= std_logic_vector(unsigned(bp_pc) + 4);
            else
              fetch_pc(fq_second) <= std_logic_vector(unsigned(bp_pc) + 2);
            end if;
            fetch_fault(fq_second)   <= (others => '0');
            fetch_predict(fq_second) <= (others => '0');
          end if;
        end if;
        if decode_take = '1' then
          decoded_raw <= fetch_packet(fq_r)(63 downto 32);
          fetch_read  <= advance(fetch_read, decode_pair);
          if if_instr(6 downto 2) = OPC_SYSTEM or if_instr(6 downto 2) = OPC_MISC_MEM then
            serialize_decode <= '1';
          end if;
        end if;
        if commit_valid = '1' and (commit_instr(6 downto 2) = OPC_SYSTEM or commit_instr(6 downto 2) = OPC_MISC_MEM) then
          serialize_decode <= '0';
        end if;
        fetch_count <= std_logic_vector(unsigned(fetch_count) + unsigned(push_count) - unsigned(pop_count));
        if decode_hold = '0' then
          id_pair        <= decode_pair;
          decoded2_raw   <= fetch_packet(fq_next)(63 downto 32);
          decoded2_instr <= fetch_packet(fq_next)(31 downto 0);
          rf_pair        <= id_pair and decode_valid and not (or id_exception);
          if decoded_raw(1 downto 0) = "11" then
            rf2_pc <= std_logic_vector(unsigned(id_pc) + 4);
          else
            rf2_pc <= std_logic_vector(unsigned(id_pc) + 2);
          end if;
          rf2_instr  <= decoded2_instr;
          rf2_raw    <= decoded2_raw;
          rf_valid   <= decode_valid;
          rf_pc      <= id_pc;
          rf_instr   <= id_instr(31 downto 0);
          rf_raw     <= decoded_raw;
          rf_fault   <= id_exception;
          rf_predict <= id_bp_predict;
          rf_imm_a   <= id_opa;
          rf_imm_b   <= id_opb;
          rf_use_a   <= id_userf_opa;
          rf_use_b   <= id_userf_opb;
        end if;
      end if;
    end if;
  end process p_frontend;

  rob_count  <= std_logic_vector(unsigned(ren_tail) - unsigned(rob_head));
  rob_full   <= '1' when rob_count = "10000" else '0';
  rob_empty  <= '1' when ren_tail = rob_head else '0';
  alloc_idx  <= slot_index(ren_tail(3 downto 0));
  head_idx   <= slot_index(rob_head(3 downto 0));
  issue_idx  <= slot_index(sch_head(3 downto 0));
  wb_idx     <= slot_index(wb_tag(3 downto 0));
  src_a      <= rf_instr(19 downto 15) when rf_valid = '1' else "00000";
  src_b      <= rf_instr(24 downto 20) when rf_valid = '1' else "00000";
  ren_rd     <= rf_instr(11 downto 7) when rf_valid = '1' else "00000";
  src_idx_a  <= slot_index(src_a);
  src_idx_b  <= slot_index(src_b);
  rd_idx     <= slot_index(ren_rd);
  ren_writes <= '1' when writes_x(rf_instr) and ren_rd /= "00000" and (or rf_fault) = '0' else '0';
  ren_valid  <= rf_valid and not decode_hold and not frontend_flush;
  ren_pair   <= ren_valid and rf_pair;
  alloc2_tag <= increment(ren_tail);
  alloc2_idx <= slot_index(alloc2_tag(3 downto 0));
  src2_a     <= rf2_instr(19 downto 15) when rf_pair = '1' else "00000";
  src2_b     <= rf2_instr(24 downto 20) when rf_pair = '1' else "00000";
  src2_idx_a <= slot_index(src2_a);
  src2_idx_b <= slot_index(src2_b);
  ren2_rd    <= rf2_instr(11 downto 7) when rf_pair = '1' else "00000";
  dis_pair   <= dis_valid and rob_pair(slot_index(dis_tail(3 downto 0)));
  dis_valid  <= '1' when dis_tail /= ren_tail else '0';
  sch_valid  <= '1' when sch_head /= dis_tail else '0';

  -- Forward the broadcast or retiring value if its producer is already ready.
  p_resolve_sources : process (all)
  begin
    rename_a <= rf_imm_a;
    need_a   <= '0';
    if rf_use_a = '1' and rf_valid = '1' then
      rename_a <= rf_srcv1(0);
      if src_a = "00000" then
        rename_a <= (others => '0');
      elsif rat_valid(src_idx_a) = '1' then
        if wb_valid = '1' and rat_tag(src_idx_a) = wb_tag then
          rename_a <= wb_r;
        elsif fast_publish = '1' and rat_tag(src_idx_a) = fast_wb_tag then
          rename_a <= fast_wb_data;
        elsif rob_done(slot_index(rat_tag(src_idx_a)(3 downto 0))) = '1' and rob_tag(slot_index(rat_tag(src_idx_a)(3 downto 0))) = rat_tag(src_idx_a) then
          rename_a <= rob_result(slot_index(rat_tag(src_idx_a)(3 downto 0)));
        elsif commit_we = '1' and rat_tag(src_idx_a) = rob_head then
          rename_a <= commit_data;
        else
          need_a <= '1';
        end if;
      elsif previous2_rd = src_a then
        rename_a <= previous2_value;
      elsif previous_rd = src_a then
        rename_a <= previous_value;
      end if;
    end if;
    rename_b <= rf_imm_b;
    need_b   <= '0';
    if rf_use_b = '1' and rf_valid = '1' then
      rename_b <= rf_srcv2(0);
      if src_b = "00000" then
        rename_b <= (others => '0');
      elsif rat_valid(src_idx_b) = '1' then
        if wb_valid = '1' and rat_tag(src_idx_b) = wb_tag then
          rename_b <= wb_r;
        elsif fast_publish = '1' and rat_tag(src_idx_b) = fast_wb_tag then
          rename_b <= fast_wb_data;
        elsif rob_done(slot_index(rat_tag(src_idx_b)(3 downto 0))) = '1' and rob_tag(slot_index(rat_tag(src_idx_b)(3 downto 0))) = rat_tag(src_idx_b) then
          rename_b <= rob_result(slot_index(rat_tag(src_idx_b)(3 downto 0)));
        elsif commit_we = '1' and rat_tag(src_idx_b) = rob_head then
          rename_b <= commit_data;
        else
          need_b <= '1';
        end if;
      elsif previous2_rd = src_b then
        rename_b <= previous2_value;
      elsif previous_rd = src_b then
        rename_b <= previous_value;
      end if;
    end if;
  end process p_resolve_sources;

  -- Resolve both sources before updating either rename mapping.
  p_resolve_partner : process (all)
  begin
    rename2_a <= (others => '0');
    need2_a   <= '0';
    if rf_pair = '1' then
      rename2_a <= rf_srcv1(1);
      if src2_a = "00000" then
        rename2_a <= (others => '0');
      elsif rat_valid(src2_idx_a) = '1' then
        if wb_valid = '1' and rat_tag(src2_idx_a) = wb_tag then
          rename2_a <= wb_r;
        elsif fast_publish = '1' and rat_tag(src2_idx_a) = fast_wb_tag then
          rename2_a <= fast_wb_data;
        elsif rob_done(slot_index(rat_tag(src2_idx_a)(3 downto 0))) = '1' and rob_tag(slot_index(rat_tag(src2_idx_a)(3 downto 0))) = rat_tag(src2_idx_a) then
          rename2_a <= rob_result(slot_index(rat_tag(src2_idx_a)(3 downto 0)));
        elsif commit_we = '1' and rat_tag(src2_idx_a) = rob_head then
          rename2_a <= commit_data;
        else
          need2_a <= '1';
        end if;
      elsif previous2_rd = src2_a then
        rename2_a <= previous2_value;
      elsif previous_rd = src2_a then
        rename2_a <= previous_value;
      end if;
    end if;
    rename2_b <= std_logic_vector(resize(signed(rf2_instr(31 downto 20)), XLEN));
    need2_b   <= '0';
    if rf_pair = '1' and rf2_instr(5) = '1' then
      rename2_b <= rf_srcv2(1);
      if src2_b = "00000" then
        rename2_b <= (others => '0');
      elsif rat_valid(src2_idx_b) = '1' then
        if wb_valid = '1' and rat_tag(src2_idx_b) = wb_tag then
          rename2_b <= wb_r;
        elsif fast_publish = '1' and rat_tag(src2_idx_b) = fast_wb_tag then
          rename2_b <= fast_wb_data;
        elsif rob_done(slot_index(rat_tag(src2_idx_b)(3 downto 0))) = '1' and rob_tag(slot_index(rat_tag(src2_idx_b)(3 downto 0))) = rat_tag(src2_idx_b) then
          rename2_b <= rob_result(slot_index(rat_tag(src2_idx_b)(3 downto 0)));
        elsif commit_we = '1' and rat_tag(src2_idx_b) = rob_head then
          rename2_b <= commit_data;
        else
          need2_b <= '1';
        end if;
      elsif previous2_rd = src2_b then
        rename2_b <= previous2_value;
      elsif previous_rd = src2_b then
        rename2_b <= previous_value;
      end if;
    end if;
  end process p_resolve_partner;

  -- The main path serves the oldest unissued operation. The LSU and PFPU own
  -- the head exclusively until COMMIT, keeping memory non-speculative.
  sch_pc <= rob_pc(issue_idx) when sch_valid = '1' else (others => '0');

  -- Read the immutable word at the DIS/SCH boundary. Newly allocated
  -- entries are not yet dispatched. Wakeups still update the live operands.
  p_schedule_word : process (clk, rstn)
    -- Keep the wrap bit for the empty-queue comparison.
    variable next_head : std_logic_vector(4 downto 0);
  begin
    if rstn = '0' then
      sch_instr <= std_logic_vector(to_unsigned(19, ILEN));
    elsif rising_edge(clk) then
      next_head := sch_head;
      if sch_issue = '1' or sch_skip = '1' then
        next_head := advance(sch_head, issue_pair);
      end if;
      if frontend_flush = '1' or (next_head = dis_tail and dis_valid = '0') then
        sch_instr <= std_logic_vector(to_unsigned(19, ILEN));
      else
        sch_instr <= std_logic_vector(resize(unsigned(rob_instr(slot_index(next_head(3 downto 0)))), ILEN));
      end if;
    end if;
  end process p_schedule_word;

  sch_prediction <= rob_predict(issue_idx) when sch_valid = '1' else "00";
  sch_a          <= rob_a(issue_idx);
  sch_b          <= rob_b(issue_idx);
  sch_faulted    <= sch_valid and (or rob_fault(issue_idx));
  sch_exclusive  <= '1' when sch_faulted = '1' or needs_head(sch_instr(31 downto 0)) else '0';
  sch_issue      <= sch_valid and not sch_skip and not step_busy and not wait_a(issue_idx) and not wait_b(issue_idx) and not exclusive_busy and
                    not frontend_flush and not irq_hold and not ex_stall and not du_stall and not commit_trap
                    when (sch_exclusive = '0' or sch_head = rob_head) and
                      (rob_memory(issue_idx) = '0' or (mq_match = '1' and memory_owned = '0' and sch_head = rob_head)) else '0';
  issue_bubble   <= not sch_issue or sch_faulted;
  sch_fault      <= rob_fault(issue_idx) when sch_issue = '1' else (others => '0');

  -- Only a completed, live head can modify the architectural state.
  head_ready       <= not pipeline_redirect and not du_flush and not rob_empty and rob_done(head_idx) and
                      not (irq_hold and fast_taken(head_idx) and not primary_active)
                      when rob_tag(head_idx) = rob_head else '0';
  commit_exception <= rob_fault(head_idx) when head_ready = '1' else (others => '0');
  commit_trap      <= or commit_exception;
  commit_valid     <= head_ready and not commit_trap;
  commit_pc        <= rob_pc(head_idx) when head_ready = '1' else (others => '0');
  commit_instr     <= rob_instr(head_idx) when head_ready = '1' else x"00000013";
  commit_raw       <= rob_raw(head_idx) when head_ready = '1' else (others => '0');
  commit_short     <= head_ready and HAS_RVC when commit_raw(1 downto 0) /= "11" else '0';
  commit_badaddr   <= rob_badaddr(head_idx) when head_ready = '1' else (others => '0');
  commit_we        <= commit_valid and rob_we(head_idx) and (or commit_instr(11 downto 7)) and not du_we_rf;
  commit_rd        <= commit_instr(11 downto 7) when commit_we = '1' else "00000";
  commit_data      <= rob_result(head_idx) when commit_we = '1' else (others => '0');
  -- Retire consecutive live slots only after both results have arrived.
  head2_tag         <= increment(rob_head);
  head2_idx         <= slot_index(head2_tag(3 downto 0));
  commit2_valid     <= commit_we and pair_issued(head_idx) and not step_mode and rob_done(head2_idx) and
                       rob_we(head2_idx) and not (or rob_fault(head2_idx))
                       when slot_index(rob_count) >= 2 and rob_tag(head2_idx) = head2_tag else '0';
  commit2_order     <= increment(commit_order);
  commit2_pc        <= rob_pc(head2_idx) when commit2_valid = '1' else (others => '0');
  commit2_instr     <= rob_instr(head2_idx) when commit2_valid = '1' else x"00000013";
  commit2_raw       <= rob_raw(head2_idx) when commit2_valid = '1' else (others => '0');
  commit2_we        <= commit2_valid;
  commit2_rd        <= commit2_instr(11 downto 7);
  commit2_data      <= rob_result(head2_idx) when commit2_valid = '1' else (others => '0');
  return_commit     <= commit_valid when commit_instr = x"30200073" or commit_instr = x"10200073" else '0';
  older_busy        <= not return_commit and (ex_valid or mem_valid or wb_valid or head_ready or ex_stall or memory_request);
  restart_pc        <= rob_pc(head_idx) when rob_empty = '0' else rf_pc when rf_valid = '1' else
                       id_pc when id_occupied = '1' else if_pc;
  state_empty       <= rob_empty and not rf_valid and not id_occupied and if_bubble;
  state_raw         <= std_logic_vector(resize(unsigned(commit_raw), ILEN));
  state_instruction <= std_logic_vector(resize(unsigned(commit_instr), ILEN)) when return_commit = '1' else (others => '0');

  -- Preserve the identity of each issued operation through all execution waits.
  p_pipeline_tags : process (clk, rstn)
  begin
    if rstn = '0' then
      ex_valid       <= '0';
      mem_valid      <= '0';
      wb_valid       <= '0';
      exclusive_busy <= '0';
      previous_rd    <= (others => '0');
      previous2_rd   <= (others => '0');
    elsif rising_edge(clk) then
      if pipeline_redirect = '1' or du_flush = '1' then
        ex_valid       <= '0';
        mem_valid      <= '0';
        wb_valid       <= '0';
        exclusive_busy <= '0';
        previous_rd    <= (others => '0');
        previous2_rd   <= (others => '0');
      else
        previous_rd     <= commit_rd;
        previous2_rd    <= commit2_rd;
        previous2_value <= commit2_data;
        previous_value  <= commit_data;
        if ex_stall = '0' then
          ex_valid <= sch_issue;
          ex_tag   <= sch_head;
        end if;
        if wb_stall = '0' then
          mem_valid <= ex_valid and not ex_stall;
          mem_tag   <= ex_tag;
        end if;
        wb_valid <= mem_valid and not wb_stall;
        wb_tag   <= mem_tag;
        if sch_issue = '1' and sch_exclusive = '1' then
          exclusive_busy <= '1';
        elsif head_ready = '1' then
          exclusive_busy <= '0';
        end if;
      end if;
    end if;
  end process p_pipeline_tags;

  -- Only nonfaulting integer operations may wake consumers from EX.
  -- WB remains the sole completion point for the primary pipeline.
  p_forward_class : process (clk)
  begin
    if rising_edge(clk) then
      if ex_stall = '0' then
        forward_integer <= fast_capable(issue_idx);
      end if;
    end if;
  end process p_forward_class;

  -- WB publishes to all consumers. Only the youngest mapping may be cleared.
  p_rob : process (clk, rstn)
  begin
    if rstn = '0' then
      rob_head     <= (others => '0');
      ren_tail     <= (others => '0');
      dis_tail     <= (others => '0');
      sch_head     <= (others => '0');
      rat_valid    <= (others => '0');
      rob_done     <= (others => '0');
      commit_order <= (others => '0');
    elsif rising_edge(clk) then
      if pipeline_redirect = '1' or du_flush = '1' then
        rob_head  <= ren_tail;
        sch_head  <= ren_tail;
        dis_tail  <= ren_tail;
        rat_valid <= (others => '0');
        rob_done  <= (others => '0');
      else
        if commit_valid = '1' then
          rob_head           <= advance(rob_head, commit2_valid);
          rob_done(head_idx) <= '0';
          commit_order       <= advance(commit_order, commit2_valid);
          if commit2_valid = '1' then
            rob_done(head2_idx) <= '0';
            if rat_tag(slot_index(commit2_rd)) = head2_tag then
              rat_valid(slot_index(commit2_rd)) <= '0';
            end if;
          end if;
          if commit_we = '1' and rat_tag(slot_index(commit_rd)) = rob_head then
            rat_valid(slot_index(commit_rd)) <= '0';
          end if;
        end if;
        -- Match the complete tag, including the wrap bit, on both sources.
        if ex_valid = '1' and forward_integer = '1' and ex_bubble = '0' and ex_stall = '0'
           and (or ex_exception) = '0' then
          for entry in 0 to 15 loop
            if wait_a(entry) = '1' and producer_a(entry) = ex_tag then
              rob_a(entry)  <= ex_r;
              wait_a(entry) <= '0';
            end if;
            if wait_b(entry) = '1' and producer_b(entry) = ex_tag then
              rob_b(entry)  <= ex_r;
              wait_b(entry) <= '0';
            end if;
          end loop;
        end if;
        if wb_valid = '1' and rob_tag(wb_idx) = wb_tag then
          rob_done(wb_idx)    <= '1';
          rob_result(wb_idx)  <= wb_r;
          rob_we(wb_idx)      <= wb_we;
          rob_badaddr(wb_idx) <= wb_badaddr;
          rob_fault(wb_idx)   <= wb_exception;
          for slot in 0 to 15 loop
            if wait_a(slot) = '1' and producer_a(slot) = wb_tag then
              rob_a(slot)  <= wb_r;
              wait_a(slot) <= '0';
            end if;
            if wait_b(slot) = '1' and producer_b(slot) = wb_tag then
              rob_b(slot)  <= wb_r;
              wait_b(slot) <= '0';
            end if;
          end loop;
        end if;
        if fast_publish = '1' then
          rob_done(slot_index(fast_wb_tag(3 downto 0)))    <= '1';
          rob_result(slot_index(fast_wb_tag(3 downto 0)))  <= fast_wb_data;
          rob_we(slot_index(fast_wb_tag(3 downto 0)))      <= '1';
          rob_badaddr(slot_index(fast_wb_tag(3 downto 0))) <= (others => '0');
          for consumer in 0 to 15 loop
            if wait_a(consumer) = '1' and producer_a(consumer) = fast_wb_tag then
              rob_a(consumer)  <= fast_wb_data;
              wait_a(consumer) <= '0';
            end if;
            if wait_b(consumer) = '1' and producer_b(consumer) = fast_wb_tag then
              rob_b(consumer)  <= fast_wb_data;
              wait_b(consumer) <= '0';
            end if;
          end loop;
        end if;
        if bu_flush = '1' then
          -- A redirecting instruction is the oldest. Retain its own link mapping.
          ren_tail  <= sch_head;
          dis_tail  <= sch_head;
          rat_valid <= (others => '0');
          if ex_valid = '1' and writes_x(ex_instr(31 downto 0)) and ex_instr(11 downto 7) /= "00000" then
            rat_valid(slot_index(ex_instr(11 downto 7))) <= '1';
            rat_tag(slot_index(ex_instr(11 downto 7)))   <= ex_tag;
          end if;
        else
          if sch_issue = '1' or sch_skip = '1' then
            sch_head <= advance(sch_head, issue_pair);
            if issue_pair = '1' then
              pair_issued(issue_idx) <= '1';
            end if;
          end if;
          if dis_valid = '1' then
            dis_tail <= advance(dis_tail, dis_pair);
          end if;
          if ren_valid = '1' then
            ren_tail               <= advance(ren_tail, ren_pair);
            rob_pair(alloc_idx)    <= ren_pair;
            pair_issued(alloc_idx) <= '0';
            if ren_pair = '1' then
              rob_pair(alloc2_idx)           <= '0';
              pair_issued(alloc2_idx)        <= '0';
              rob_tag(alloc2_idx)            <= alloc2_tag;
              rob_pc(alloc2_idx)             <= rf2_pc;
              rob_instr(alloc2_idx)          <= rf2_instr;
              rob_raw(alloc2_idx)            <= rf2_raw;
              rob_predict(alloc2_idx)        <= (others => '0');
              rob_fault(alloc2_idx)          <= (others => '0');
              rob_done(alloc2_idx)           <= '0';
              rob_a(alloc2_idx)              <= rename2_a;
              rob_b(alloc2_idx)              <= rename2_b;
              producer_a(alloc2_idx)         <= rat_tag(src2_idx_a);
              producer_b(alloc2_idx)         <= rat_tag(src2_idx_b);
              wait_a(alloc2_idx)             <= need2_a;
              wait_b(alloc2_idx)             <= need2_b;
              rat_valid(slot_index(ren2_rd)) <= '1';
              rat_tag(slot_index(ren2_rd))   <= alloc2_tag;
            end if;
            rob_tag(alloc_idx)     <= ren_tail;
            rob_pc(alloc_idx)      <= rf_pc;
            rob_instr(alloc_idx)   <= rf_instr;
            rob_raw(alloc_idx)     <= rf_raw;
            rob_predict(alloc_idx) <= rf_predict;
            rob_fault(alloc_idx)   <= rf_fault;
            rob_done(alloc_idx)    <= '0';
            rob_a(alloc_idx)       <= rename_a;
            rob_b(alloc_idx)       <= rename_b;
            producer_a(alloc_idx)  <= rat_tag(src_idx_a);
            producer_b(alloc_idx)  <= rat_tag(src_idx_b);
            wait_a(alloc_idx)      <= need_a;
            wait_b(alloc_idx)      <= need_b;
            if ren_writes = '1' then
              rat_valid(rd_idx) <= '1';
              rat_tag(rd_idx)   <= ren_tail;
            end if;
          end if;
        end if;
      end if;
    end if;
  end process p_rob;

  -- Share the read address port with serialized, nonfaulting CSR writes.
  commit_csr_we  <= commit_valid and csr_pending and not du_we_csr when
                      commit_instr(6 downto 0) = "1110011" and commit_instr(14 downto 12) /= "000" else '0';
  state_csr_addr <= pending_csr_addr when csr_pending = '1' else ex_csr_reg;

  -- Hold the CSR result from issue until retirement or cancellation by a trap.
  p_csr_pending : process (clk, rstn)
  begin
    if rstn = '0' then
      pending_csr_addr <= (others => '0');
      csr_pending      <= '0';
      pending_csr_data <= (others => '0');
    elsif rising_edge(clk) then
      if frontend_flush = '1' or commit_trap = '1' or commit_csr_we = '1' then
        csr_pending <= '0';
      elsif issue_bubble = '0' and ex_stall = '0' and sch_instr(6 downto 0) = "1110011" and sch_instr(14 downto 12) /= "000" then
        pending_csr_addr <= ex_csr_reg;
        csr_pending      <= ex_csr_we;
        pending_csr_data <= ex_csr_wval;
      end if;
    end if;
  end process p_csr_pending;

  -- Suppress matching transfers before they can modify memory.
  p_address_trigger : process (clk, rstn)
  begin
    if rstn = '0' then
      trigger_address <= (others => '0');
      trigger_config  <= (others => '0');
    elsif rising_edge(clk) then
      if commit_csr_we = '1' and st_prv_sgn = PRV_M then
        case state_csr_addr is
          when TDATA1 =>
            if pending_csr_data(XLEN - 1 downto XLEN - 4) = X"2" then
              trigger_config <= X"2" & (XLEN - 5 downto 7 => '0') & pending_csr_data(6) & "000" & pending_csr_data(2 downto 0);
            else
              trigger_config <= (others => '0');
            end if;
          when TDATA2 => trigger_address <= pending_csr_data;
          when others => null;
        end case;
      end if;
    end if;
  end process p_address_trigger;

  -- Adapt each protection address to the physical address bus width.
  gen_pmp_width : for i in pmpaddr'range generate
    st_pmpaddr(i) <= std_logic_vector(resize(unsigned(pmpaddr(i)), PLEN));
  end generate gen_pmp_width;

  --  * Instruction Fetch
  --  *
  --  * Calculate next Program Counter
  --  * Fetch next instruction

  u_if_unit : pu_riscv_if
    generic map (
      XLEN           => XLEN,
      ILEN           => 128,
      PARCEL_SIZE    => PARCEL_SIZE,
      EXCEPTION_SIZE => EXCEPTION_SIZE,

      PC_INIT           => PC_INIT,
      PACK_RAW          => true,
      PREDICTOR_ENABLED => HAS_BPU,
      HAS_RVC           => HAS_RVC
    )
    port map (
      rstn                 => rstn,
      clk                  => clk,
      id_stall             => bp_hold,
      if_stall_nxt_pc      => if_stall_nxt_pc,
      if_parcel            => if_parcel,
      if_parcel_pc         => if_parcel_pc,
      if_parcel_valid      => if_parcel_valid,
      if_parcel_misaligned => if_parcel_misaligned,
      if_parcel_page_fault => if_parcel_page_fault,
      if_parcel_error      => if_parcel_error,
      if_instr             => bp_packet,
      if_bubble            => bp_empty,
      if_exception         => bp_fault,
      bp_bp_predict        => bp_bp_predict,
      if_bp_predict        => bp_prediction,
      bu_flush             => bu_flush,
      st_flush             => pipeline_redirect,
      du_flush             => du_flush,
      bu_nxt_pc            => bu_nxt_pc,
      st_nxt_pc            => redirect_pc,
      if_nxt_pc            => if_nxt_pc,
      if_stall             => if_stall,
      if_flush             => if_flush,
      if_pc                => bp_pc
    );

  --  * Instruction Decoder
  --  *
  --  * Data from RF/ROB is available here

  u_id_unit : pu_riscv_id
    generic map (
      XLEN           => XLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE,
      HAS_RVA        => HAS_RVA,
      HAS_RVM        => HAS_RVM,
      HAS_USER       => HAS_USER,
      HAS_SUPER      => HAS_SUPER
    )
    port map (
      rstn          => rstn,
      clk           => clk,
      id_stall      => id_stall,
      ex_stall      => decode_hold,
      du_stall      => du_stall,
      bu_flush      => bu_flush,
      st_flush      => pipeline_redirect,
      du_flush      => du_flush,
      bu_nxt_pc     => bu_nxt_pc,
      st_nxt_pc     => redirect_pc,
      if_pc         => if_pc,
      id_pc         => id_pc,
      if_bp_predict => if_bp_predict,
      id_bp_predict => id_bp_predict,
      if_instr      => if_instr,
      if_bubble     => if_bubble or decode_block,
      id_instr      => id_instr,
      id_bubble     => id_bubble,
      ex_instr      => ex_instr,
      ex_bubble     => ex_bubble,
      mem_instr     => mem_instr,
      mem_bubble    => mem_bubble,
      wb_instr      => wb_instr,
      wb_bubble     => '1',
      if_exception  => if_exception,
      ex_exception  => ex_exception,
      mem_exception => mem_exception,
      wb_exception  => wb_exception,
      id_exception  => id_exception,
      st_prv        => st_prv_sgn,
      st_xlen       => st_xlen,
      st_tvm        => st_tvm,
      st_tw         => st_tw,
      st_tsr        => st_tsr,
      st_mcounteren => st_mcounteren,
      st_scounteren => st_scounteren,

      id_src1 => open,
      id_src2 => open,

      id_opa        => id_opa,
      id_opb        => id_opb,
      id_userf_opa  => id_userf_opa,
      id_userf_opb  => id_userf_opb,
      id_bypex_opa  => id_bypex_opa,
      id_bypex_opb  => id_bypex_opb,
      id_bypmem_opa => id_bypmem_opa,
      id_bypmem_opb => id_bypmem_opb,
      id_bypwb_opa  => id_bypwb_opa,
      id_bypwb_opb  => id_bypwb_opb,
      mem_r         => mem_r,
      wb_r          => wb_r,
      fp_control    => fp_control
    );

  -- Execution units
  u_execution_unit : pu_riscv_execution
    generic map (
      XLEN           => XLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE,
      BP_GLOBAL_BITS => BP_GLOBAL_BITS,
      HAS_RVC        => HAS_RVC,
      HAS_RVA        => HAS_RVA,
      HAS_RVM        => HAS_RVM,
      MULT_LATENCY   => MULT_LATENCY,
      HAS_FPU        => HAS_FPU,

      DEFER_FP => true,
      PC_INIT  => PC_INIT
    )
    port map (
      rstn          => rstn,
      clk           => clk,
      wb_stall      => wb_stall,
      ex_stall      => ex_stall,
      id_pc         => sch_pc,
      ex_pc         => ex_pc,
      bu_nxt_pc     => bu_nxt_pc,
      bu_flush      => bu_flush,
      bu_cacheflush => bu_cacheflush,
      id_bp_predict => sch_prediction,
      bu_bp_predict => bu_bp_predict,
      bu_bp_history => bu_bp_history,
      bu_bp_btaken  => bu_bp_btaken,
      bu_bp_update  => bu_bp_update,
      id_bubble     => issue_bubble,
      id_instr      => sch_instr,
      ex_bubble     => ex_bubble,
      ex_instr      => ex_instr,
      id_exception  => sch_fault,
      mem_exception => mem_exception,
      wb_exception  => wb_exception,
      ex_exception  => execute_exception,
      id_userf_opa  => '0',
      id_userf_opb  => '0',
      id_bypex_opa  => '0',
      id_bypex_opb  => '0',
      id_bypmem_opa => '0',
      id_bypmem_opb => '0',
      id_bypwb_opa  => '0',
      id_bypwb_opb  => '0',
      id_opa        => sch_a,
      id_opb        => sch_b,

      rf_srcv1 => rf_srcv1(0),
      rf_srcv2 => rf_srcv2(0),

      ex_r            => ex_r,
      mem_r           => mem_r,
      wb_r            => wb_r,
      ex_csr_reg      => ex_csr_reg,
      ex_csr_wval     => ex_csr_wval,
      ex_csr_we       => ex_csr_we,
      st_prv          => st_prv_sgn,
      st_xlen         => st_xlen,
      st_flush        => pipeline_redirect,
      st_csr_rval     => st_csr_rval,
      dmem_adr        => dmem_adr_sgn,
      dmem_d          => dmem_d,
      dmem_req        => memory_request,
      dmem_we         => dmem_we,
      dmem_size       => dmem_size,
      dmem_ack        => response_ack,
      dmem_q          => response_q,
      dmem_misaligned => response_misaligned,
      dmem_page_fault => response_page_fault,
      fp_rm           => fp_control(2 downto 0),
      fp_flags        => fp_flags,
      fp_dirty        => fp_dirty,
      du_we_frf       => du_we_frf,
      du_faddr        => du_addr(4 downto 0),
      du_frdata       => du_dati_frf,
      -- Release the LSU on a suppressed beat without waiting for a bus response.
      dmem_err     => response_err or to_stdlogic(data_match),
      du_stall     => du_stall,
      du_stall_dly => du_stall_dly,
      du_flush     => du_flush,
      du_we_pc     => '0',
      du_dato      => du_dato,
      du_ie        => du_ie
    );

  -- Memory access
  u_memory_unit : pu_riscv_memory
    generic map (
      XLEN => XLEN,
      ILEN => ILEN,

      EXCEPTION_SIZE => EXCEPTION_SIZE,

      PC_INIT => PC_INIT
    )
    port map (
      rstn          => rstn,
      clk           => clk,
      wb_stall      => wb_stall,
      ex_pc         => ex_pc,
      mem_pc        => mem_pc,
      ex_bubble     => ex_bubble or (or wb_exception),
      ex_instr      => ex_instr,
      mem_bubble    => mem_bubble,
      mem_instr     => mem_instr,
      ex_exception  => ex_exception,
      wb_exception  => wb_exception,
      mem_exception => mem_exception,
      ex_r          => ex_r,
      dmem_adr      => dmem_adr_sgn,
      mem_r         => mem_r,
      mem_memadr    => mem_memadr
    );

  dmem_adr <= dmem_adr_sgn;

  -- Memory acknowledge + Write Back unit
  u_wb_unit : pu_riscv_writeback
    generic map (
      XLEN => XLEN,
      ILEN => ILEN,

      EXCEPTION_SIZE => EXCEPTION_SIZE,

      PC_INIT => PC_INIT
    )
    port map (
      rst_ni            => rstn,
      clk_i             => clk,
      mem_pc_i          => mem_pc,
      mem_instr_i       => mem_instr,
      mem_bubble_i      => mem_bubble or (or wb_exception),
      mem_r_i           => mem_r,
      mem_exception_i   => committing_exception,
      mem_memadr_i      => mem_memadr,
      wb_pc_o           => wb_pc,
      wb_stall_o        => wb_stall,
      wb_instr_o        => wb_instr,
      wb_bubble_o       => wb_bubble,
      wb_exception_o    => wb_exception,
      wb_badaddr_o      => wb_badaddr,
      dmem_ack_i        => response_ack,
      dmem_err_i        => response_err,
      dmem_q_i          => response_q,
      dmem_misaligned_i => response_misaligned,
      dmem_page_fault_i => response_page_fault,
      wb_dst_o          => wb_dst,
      wb_r_o            => wb_r,
      wb_we_o           => wb_we
    );

  rf_dst(1)   <= commit2_rd;
  rf_dstv(1)  <= commit2_data;
  rf_we(1)    <= commit2_we;
  rf_dst (0)  <= commit_rd;
  rf_dstv (0) <= commit_data;
  rf_we (0)   <= commit_we;

  -- Thread state
  u_cpu_state : pu_riscv_state
    generic map (
      XLEN           => XLEN,
      FLEN           => 64,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE,

      IS_RV32E => IS_RV32E,
      HAS_RVN  => HAS_RVN,
      HAS_RVC  => HAS_RVC,
      HAS_FPU  => HAS_FPU,
      HAS_MMU  => HAS_MMU,
      HAS_RVM  => HAS_RVM,
      HAS_RVA  => HAS_RVA,
      HAS_RVB  => HAS_RVB,
      HAS_RVT  => HAS_RVT,
      HAS_RVP  => HAS_RVP,
      HAS_EXT  => HAS_EXT,

      HAS_USER  => HAS_USER,
      HAS_SUPER => HAS_SUPER,
      HAS_HYPER => HAS_HYPER,

      PC_INIT => PC_INIT,

      MNMIVEC_DEFAULT => MNMIVEC_DEFAULT,
      MTVEC_DEFAULT   => MTVEC_DEFAULT,
      HTVEC_DEFAULT   => HTVEC_DEFAULT,
      STVEC_DEFAULT   => STVEC_DEFAULT,
      UTVEC_DEFAULT   => UTVEC_DEFAULT,

      JEDEC_BANK            => JEDEC_BANK,
      JEDEC_MANUFACTURER_ID => JEDEC_MANUFACTURER_ID,

      PMP_CNT => PMP_CNT,
      HARTID  => HARTID
    )
    port map (
      rstn => rstn,
      clk  => clk,

      id_pc          => restart_pc,
      id_bubble      => state_empty,
      id_instr       => state_instruction,
      id_stall       => older_busy,
      irq_hold       => irq_hold,
      trigger_enable => trigger_enable,
      wb_second      => commit2_valid,

      bu_flush  => bu_flush,
      bu_nxt_pc => bu_nxt_pc,
      st_flush  => st_flush,
      st_nxt_pc => st_nxt_pc,

      wb_pc        => commit_pc,
      wb_bubble    => not commit_valid,
      wb_instr     => state_raw,
      wb_exception => commit_exception,
      wb_badaddr   => commit_badaddr,

      st_interrupt  => st_interrupt,
      st_prv        => st_prv_sgn,
      st_xlen       => st_xlen,
      st_tvm        => st_tvm,
      st_tw         => st_tw,
      st_tsr        => st_tsr,
      st_mcounteren => st_mcounteren,
      st_scounteren => st_scounteren,
      st_pmpcfg     => st_pmpcfg,
      st_pmpaddr    => pmpaddr,

      ext_int  => ext_int,
      ext_tint => ext_tint,
      ext_sint => ext_sint,
      ext_nmi  => ext_nmi,

      ex_csr_reg  => state_csr_addr,
      ex_csr_we   => commit_csr_we,
      ex_csr_wval => pending_csr_data,
      st_csr_rval => state_value,

      du_stall  => du_stall,
      du_flush  => du_flush,
      du_we_csr => du_we_csr,
      du_dato   => du_dato,

      du_addr       => du_addr,
      du_ie         => du_ie,
      du_exceptions => du_exceptions,
      fp_control    => fp_control,
      fp_flags      => fp_flags,
      fp_dirty      => fp_dirty,
      vm_context_o  => vm_context_o
    );

  -- Integer Register File
  u_rf_unit : pu_riscv_rf
    generic map (
      XLEN    => XLEN,
      AR_BITS => AR_BITS,
      RDPORTS => RDPORTS,
      WRPORTS => WRPORTS
    )
    port map (
      rstn       => rstn,
      clk        => clk,
      rf_src1    => rf_src1,
      rf_src2    => rf_src2,
      rf_srcv1   => rf_srcv1,
      rf_srcv2   => rf_srcv2,
      rf_dst     => rf_dst,
      rf_dstv    => rf_dstv,
      rf_we      => rf_we,
      du_stall   => du_stall,
      du_we_rf   => du_we_rf,
      du_dato    => du_dato,
      du_dati_rf => du_dati_rf,
      du_addr    => du_addr
    );

  -- Branch Prediction Unit

  -- Get Branch Prediction for Next Program Counter
  gen_prediction : if gen_no_predictor : (HAS_BPU = '0') generate
    bp_bp_predict <= "00";
  elsif gen_with_predictor : (HAS_BPU /= '0') generate
    update_packet <= update_key & bu_bp_predict;
    train_branch  <= bu_bp_update and ex_valid and not pipeline_redirect and not du_flush;
    bp_bp_predict <= prediction(1 downto 0);
    -- Advance the prediction tag only on the associated pipeline transfer.
    p_branch_key : process (clk)
    begin
      if rising_edge(clk) then
        if bp_hold = '0' then
          packet_key <= prediction(KEY_BITS + 1 downto 2);
        end if;
        if fetch_push = '1' then
          fetch_key(fq_w) <= packet_key;
        end if;
        if decode_take = '1' then
          decoded_key <= fetch_key(fq_r);
        end if;
        if decode_hold = '0' then
          rf_key <= decoded_key;
        end if;
        if ren_valid = '1' then
          rob_key(alloc_idx) <= rf_key;
        end if;
        if sch_issue = '1' then
          update_key <= rob_key(issue_idx);
        end if;
      end if;
    end process p_branch_key;

    -- Update the counter indexed by the original branch lookup.
    u_bp_unit : pu_riscv_bp
      generic map (
        XLEN     => XLEN,
        KEY_BITS => KEY_BITS,

        HAS_BPU => HAS_BPU,

        BP_GLOBAL_BITS    => BP_GLOBAL_BITS,
        BP_LOCAL_BITS     => BP_LOCAL_BITS,
        BP_LOCAL_BITS_LSB => BP_LOCAL_BITS_LSB,

        TECHNOLOGY => TECHNOLOGY,

        AVOID_X => '0',

        PC_INIT => PC_INIT
      )
      port map (
        rst_ni => rstn,
        clk_i  => clk,

        id_stall_i      => bp_hold,
        if_parcel_pc_i  => if_parcel_pc,
        bp_bp_predict_o => prediction,

        ex_pc_i         => ex_pc,
        bu_bp_history_i => bu_bp_history,
        bu_bp_predict_i => update_packet,  -- prediction bits for branch
        bu_bp_btaken_i  => bu_bp_btaken,
        bu_bp_update_i  => train_branch
      );

  end generate gen_prediction;

  -- Debug Unit
  u_du_unit : pu_riscv_du
    generic map (
      XLEN => XLEN,
      PLEN => PLEN,
      ILEN => ILEN,

      EXCEPTION_SIZE => EXCEPTION_SIZE,

      DU_ADDR_SIZE    => DU_ADDR_SIZE,
      MAX_BREAKPOINTS => MAX_BREAKPOINTS,

      BREAKPOINTS => BREAKPOINTS
    )
    port map (
      rstn         => rstn,
      clk          => clk,
      dbg_stall    => dbg_stall,
      dbg_strb     => debug_access,
      dbg_we       => dbg_we,
      dbg_addr     => std_logic_vector(resize(unsigned(dbg_addr), 64)),
      dbg_dati     => dbg_dati,
      dbg_dato     => dbg_dato,
      dbg_ack      => dbg_ack,
      dbg_bp       => dbg_bp,
      du_stall     => du_stall,
      du_stall_dly => du_stall_dly,
      du_flush     => du_flush,
      du_we_rf     => du_we_rf,
      du_we_frf    => du_we_frf,
      du_we_csr    => du_we_csr,
      du_we_pc     => du_we_pc,
      du_addr      => du_addr,
      du_dato      => du_dato,
      du_ie        => du_ie,
      du_dati_rf   => du_dati_rf,
      -- No floating register debug read port is exposed by this implementation.
      du_dati_frf   => du_dati_frf,
      st_csr_rval   => st_csr_rval,
      if_pc         => commit_pc,
      id_pc         => restart_pc,
      ex_pc         => debug_pc,
      bu_nxt_pc     => bu_nxt_pc,
      bu_flush      => bu_flush,
      st_flush      => st_flush,
      if_instr      => debug_instr,
      mem_instr     => mem_instr,
      if_bubble     => not commit_valid,
      mem_bubble    => mem_bubble,
      mem_exception => mem_exception,
      mem_memadr    => mem_memadr,
      dmem_ack      => response_ack,
      ex_stall      => ex_stall,
      du_exceptions => debug_events
    );

  st_prv <= st_prv_sgn;
end rtl;
