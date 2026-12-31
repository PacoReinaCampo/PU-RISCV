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
--              Processing unit                                               --
--              AMBA4 AXI4 Bus Interface                                      --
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
--   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.pu_riscv_vhdl_pkg.all;
  use work.vhdl_pkg.all;

-- Connect the processor and its instruction and data memory controllers to separate AXI4 links.

entity pu_riscv_axi4 is
  generic (
    -- Transaction identifier width in bits.
    AXI_ID_WIDTH   : integer := 10;
    AXI_ADDR_WIDTH : integer := 64;
    AXI_DATA_WIDTH : integer := 64;
    AXI_STRB_WIDTH : integer := AXI_DATA_WIDTH / 8;
    AXI_USER_WIDTH : integer := 10;

    -- Bus width parameters.
    AHB_ADDR_WIDTH : integer := 64;
    AHB_DATA_WIDTH : integer := 64;

    -- Processor word width in bits.
    XLEN : integer := 64;
    PLEN : integer := 64;

    -- Privilege levels and optional processor features.
    HAS_USER  : std_logic := '1';
    HAS_SUPER : std_logic := '1';
    HAS_HYPER : std_logic := '0';
    HAS_BPU   : std_logic := '1';
    HAS_FPU   : std_logic := '1';
    HAS_MMU   : std_logic := '1';
    HAS_RVM   : std_logic := '1';
    HAS_RVA   : std_logic := '1';
    HAS_RVC   : std_logic := '1';
    IS_RV32E  : std_logic := '0';

    -- Multiplier pipeline configuration.
    MULT_LATENCY : integer := 1;

    BREAKPOINTS : integer := 8; -- Number of hardware breakpoints

    PMA_CNT : integer := 4;
    PMP_CNT : integer := 16; -- Number of Physical Memory Protection entries

    BP_GLOBAL_BITS    : integer := 2;
    BP_LOCAL_BITS     : integer := 10;
    BP_LOCAL_BITS_LSB : integer := 2;

    ICACHE_SIZE        : integer := 64; -- in KBytes
    ICACHE_BLOCK_SIZE  : integer := 64; -- in Bytes
    ICACHE_WAYS        : integer := 2;  -- 'n'-way set associative
    ICACHE_REPLACE_ALG : integer := 0;
    ITCM_SIZE          : integer := 0;

    DCACHE_SIZE        : integer := 64; -- in KBytes
    DCACHE_BLOCK_SIZE  : integer := 64; -- in Bytes
    DCACHE_WAYS        : integer := 2;  -- 'n'-way set associative
    DCACHE_REPLACE_ALG : integer := 0;
    DTCM_SIZE          : integer := 0;
    WRITEBUFFER_SIZE   : integer := 8;

    -- Memory implementation selected by the platform.
    TECHNOLOGY : string := "GENERIC";

    -- Reset program counter.
    PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000";

    -- Initial trap vectors for each privilege level.
    MNMIVEC_DEFAULT : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 4);
    MTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 64);
    HTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 128);
    STVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 192);
    UTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 256);

    -- Vendor identification fields.
    JEDEC_BANK            : integer                      := 10;
    JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0) := X"6E";

    -- Identifier for this hardware thread.
    HARTID : integer := 0;

    -- Instruction fetch parcel width in bits.
    PARCEL_SIZE : integer := 32
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk    : in    std_logic;
    hresetn : in    std_logic;

    -- Physical memory attributes and region boundaries.
    pma_cfg_i : in    std_logic_matrix_t(PMA_CNT - 1 downto 0)(13 downto 0);
    pma_adr_i : in    std_logic_matrix_t(PMA_CNT - 1 downto 0)(XLEN - 1 downto 0);

    -- Instruction AXI4 write address.
    axi4_ins_aw_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_ins_aw_addr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi4_ins_aw_len    : out   std_logic_vector(7 downto 0);
    axi4_ins_aw_size   : out   std_logic_vector(2 downto 0);
    axi4_ins_aw_burst  : out   std_logic_vector(1 downto 0);
    axi4_ins_aw_lock   : out   std_logic;
    axi4_ins_aw_cache  : out   std_logic_vector(3 downto 0);
    axi4_ins_aw_prot   : out   std_logic_vector(2 downto 0);
    axi4_ins_aw_qos    : out   std_logic_vector(3 downto 0);
    axi4_ins_aw_region : out   std_logic_vector(3 downto 0);
    axi4_ins_aw_user   : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ins_aw_valid  : out   std_logic;
    axi4_ins_aw_ready  : in    std_logic;
    -- Instruction AXI4 write data.
    axi4_ins_w_data  : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi4_ins_w_strb  : out   std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
    axi4_ins_w_last  : out   std_logic;
    axi4_ins_w_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ins_w_valid : out   std_logic;
    axi4_ins_w_ready : in    std_logic;
    -- Instruction AXI4 write response.
    axi4_ins_b_id    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_ins_b_resp  : in    std_logic_vector(1 downto 0);
    axi4_ins_b_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ins_b_valid : in    std_logic;
    axi4_ins_b_ready : out   std_logic;
    -- Instruction AXI4 read address.
    axi4_ins_ar_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_ins_ar_addr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi4_ins_ar_len    : out   std_logic_vector(7 downto 0);
    axi4_ins_ar_size   : out   std_logic_vector(2 downto 0);
    axi4_ins_ar_burst  : out   std_logic_vector(1 downto 0);
    axi4_ins_ar_lock   : out   std_logic;
    axi4_ins_ar_cache  : out   std_logic_vector(3 downto 0);
    axi4_ins_ar_prot   : out   std_logic_vector(2 downto 0);
    axi4_ins_ar_qos    : out   std_logic_vector(3 downto 0);
    axi4_ins_ar_region : out   std_logic_vector(3 downto 0);
    axi4_ins_ar_user   : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ins_ar_valid  : out   std_logic;
    axi4_ins_ar_ready  : in    std_logic;
    -- Instruction AXI4 read data.
    axi4_ins_r_id    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_ins_r_data  : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi4_ins_r_resp  : in    std_logic_vector(1 downto 0);
    axi4_ins_r_last  : in    std_logic;
    axi4_ins_r_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ins_r_valid : in    std_logic;
    axi4_ins_r_ready : out   std_logic;

    -- Data AXI4 write address.
    axi4_dat_aw_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_dat_aw_addr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi4_dat_aw_len    : out   std_logic_vector(7 downto 0);
    axi4_dat_aw_size   : out   std_logic_vector(2 downto 0);
    axi4_dat_aw_burst  : out   std_logic_vector(1 downto 0);
    axi4_dat_aw_lock   : out   std_logic;
    axi4_dat_aw_cache  : out   std_logic_vector(3 downto 0);
    axi4_dat_aw_prot   : out   std_logic_vector(2 downto 0);
    axi4_dat_aw_qos    : out   std_logic_vector(3 downto 0);
    axi4_dat_aw_region : out   std_logic_vector(3 downto 0);
    axi4_dat_aw_user   : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_dat_aw_valid  : out   std_logic;
    axi4_dat_aw_ready  : in    std_logic;
    -- Data AXI4 write data.
    axi4_dat_w_data  : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi4_dat_w_strb  : out   std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
    axi4_dat_w_last  : out   std_logic;
    axi4_dat_w_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_dat_w_valid : out   std_logic;
    axi4_dat_w_ready : in    std_logic;
    -- Data AXI4 write response.
    axi4_dat_b_id    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_dat_b_resp  : in    std_logic_vector(1 downto 0);
    axi4_dat_b_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_dat_b_valid : in    std_logic;
    axi4_dat_b_ready : out   std_logic;
    -- Data AXI4 read address.
    axi4_dat_ar_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_dat_ar_addr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi4_dat_ar_len    : out   std_logic_vector(7 downto 0);
    axi4_dat_ar_size   : out   std_logic_vector(2 downto 0);
    axi4_dat_ar_burst  : out   std_logic_vector(1 downto 0);
    axi4_dat_ar_lock   : out   std_logic;
    axi4_dat_ar_cache  : out   std_logic_vector(3 downto 0);
    axi4_dat_ar_prot   : out   std_logic_vector(2 downto 0);
    axi4_dat_ar_qos    : out   std_logic_vector(3 downto 0);
    axi4_dat_ar_region : out   std_logic_vector(3 downto 0);
    axi4_dat_ar_user   : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_dat_ar_valid  : out   std_logic;
    axi4_dat_ar_ready  : in    std_logic;
    -- Data AXI4 read data.
    axi4_dat_r_id    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_dat_r_data  : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi4_dat_r_resp  : in    std_logic_vector(1 downto 0);
    axi4_dat_r_last  : in    std_logic;
    axi4_dat_r_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_dat_r_valid : in    std_logic;
    axi4_dat_r_ready : out   std_logic;

    -- Interrupts
    -- External interrupt sources.
    ext_nmi  : in    std_logic;
    ext_tint : in    std_logic;
    ext_sint : in    std_logic;
    ext_int  : in    std_logic_vector(3 downto 0);

    -- Debug Interface
    dbg_stall : in    std_logic;
    dbg_strb  : in    std_logic;
    dbg_we    : in    std_logic;
    dbg_addr  : in    std_logic_vector(PLEN - 1 downto 0);
    dbg_dati  : in    std_logic_vector(XLEN - 1 downto 0);
    dbg_dato  : out   std_logic_vector(XLEN - 1 downto 0);
    dbg_ack   : out   std_logic;
    dbg_bp    : out   std_logic
  );
end entity pu_riscv_axi4;

-- The instruction and data paths share the processor clock and active-low reset.

architecture rtl of pu_riscv_axi4 is

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_core
    generic (
      -- Processor word width in bits.
      XLEN           : integer := 64;
      PLEN           : integer := 64;
      ILEN           : integer := 64;
      EXCEPTION_SIZE : integer := 16;
      -- Privilege levels and optional processor features.
      HAS_USER  : std_logic := '1';
      HAS_SUPER : std_logic := '1';
      HAS_HYPER : std_logic := '0';
      HAS_BPU   : std_logic := '1';
      HAS_FPU   : std_logic := '1';
      HAS_MMU   : std_logic := '1';
      HAS_RVA   : std_logic := '1';
      HAS_RVM   : std_logic := '1';
      HAS_RVC   : std_logic := '1';
      IS_RV32E  : std_logic := '0';

      -- Multiplier pipeline configuration.
      MULT_LATENCY : integer := 1;

      -- Hardware breakpoint capacity.
      BREAKPOINTS : integer := 8;

      -- Physical memory attribute region count.
      PMA_CNT : integer := 4;
      PMP_CNT : integer := 16;

      -- Branch predictor indexing parameters.
      BP_GLOBAL_BITS    : integer := 2;
      BP_LOCAL_BITS     : integer := 10;
      BP_LOCAL_BITS_LSB : integer := 2;

      -- Debug address width.
      DU_ADDR_SIZE    : integer := 12;
      MAX_BREAKPOINTS : integer := 8;

      -- Memory implementation selected by the platform.
      TECHNOLOGY : string := "GENERIC";

      -- Reset program counter.
      PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000";

      -- Initial trap vectors for each privilege level.
      MNMIVEC_DEFAULT : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 4);
      MTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 64);
      HTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 128);
      STVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 192);
      UTVEC_DEFAULT   : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 256);

      -- Vendor identification fields.
      JEDEC_BANK            : integer                      := 10;
      JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0) := X"6E";

      -- Identifier for this hardware thread.
      HARTID : integer := 0;

      -- Instruction fetch parcel width in bits.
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
      vm_context_o    : out   std_logic_vector(XLEN + 4 downto 0)   := (others => '0');
      if_parcel_error : in    std_logic                           := '0'
    );
  end component;

  component pu_riscv_imem_ctrl
    generic (
      -- Processor word width in bits.
      XLEN : integer := 64;
      PLEN : integer := 64;

      -- Instruction fetch parcel width in bits.
      PARCEL_SIZE : integer := 64;

      -- Instruction set feature switches.
      HAS_RVC : std_logic := '1';

      -- Physical memory attribute region count.
      PMA_CNT : integer := 4;
      PMP_CNT : integer := 16;

      -- Instruction cache capacity in KiB.
      ICACHE_SIZE        : integer := 64;
      ICACHE_BLOCK_SIZE  : integer := 64;
      ICACHE_WAYS        : integer := 2;
      ICACHE_REPLACE_ALG : integer := 2;
      ITCM_SIZE          : integer := 0;

      -- Memory implementation selected by the platform.
      TECHNOLOGY : string := "GENERIC"
    );
    port (
      -- Active-low reset and rising-edge clock.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      -- Configuration
      -- Physical memory attribute configuration.
      pma_cfg_i : std_logic_matrix_t(PMA_CNT - 1 downto 0)(13 downto 0);
      pma_adr_i : std_logic_matrix_t(PMA_CNT - 1 downto 0)(PLEN - 1 downto 0);

      -- CPU side
      nxt_pc_i       : in    std_logic_vector(XLEN - 1 downto 0);
      stall_nxt_pc_o : out   std_logic;
      stall_i        : in    std_logic;
      flush_i        : in    std_logic;
      parcel_pc_o    : out   std_logic_vector(XLEN - 1 downto 0);
      parcel_o       : out   std_logic_vector(PARCEL_SIZE - 1 downto 0);
      parcel_valid_o : out   std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
      err_o          : out   std_logic;
      misaligned_o   : out   std_logic;
      page_fault_o   : out   std_logic;
      cache_flush_i  : in    std_logic;
      dcflush_rdy_i  : in    std_logic;

      -- Memory protection configuration.
      st_pmpcfg_i  : in    std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
      st_pmpaddr_i : in    std_logic_matrix_t(PMP_CNT - 1 downto 0)(PLEN - 1 downto 0);
      st_prv_i     : in    std_logic_vector(1 downto 0);

      -- BIU ports
      biu_stb_o     : out   std_logic;
      biu_stb_ack_i : in    std_logic;
      biu_d_ack_i   : in    std_logic;
      biu_adri_o    : out   std_logic_vector(PLEN - 1 downto 0);
      biu_adro_i    : in    std_logic_vector(PLEN - 1 downto 0);
      biu_size_o    : out   std_logic_vector(2 downto 0);
      biu_type_o    : out   std_logic_vector(2 downto 0);
      biu_we_o      : out   std_logic;
      biu_lock_o    : out   std_logic;
      biu_prot_o    : out   std_logic_vector(2 downto 0);
      biu_d_o       : out   std_logic_vector(XLEN - 1 downto 0);
      biu_q_i       : in    std_logic_vector(XLEN - 1 downto 0);
      biu_ack_i     : in    std_logic;
      biu_err_i     : in    std_logic;
      vm_context_i  : in    std_logic_vector(XLEN + 4 downto 0)   := (others => '0')
    );
  end component;

  component pu_riscv_dmem_ctrl
    generic (
      -- Processor word width in bits.
      XLEN : integer := 64;
      PLEN : integer := 64;

      -- Instruction set feature switches.
      HAS_RVC : std_logic := '1';

      -- Physical memory attribute region count.
      PMA_CNT : integer := 4;
      PMP_CNT : integer := 16;

      -- Data cache capacity in KiB.
      DCACHE_SIZE        : integer := 64;
      DCACHE_BLOCK_SIZE  : integer := 64;
      DCACHE_WAYS        : integer := 2;
      DCACHE_REPLACE_ALG : integer := 2;
      DTCM_SIZE          : integer := 0;

      -- Memory implementation selected by the platform.
      TECHNOLOGY : string := "GENERIC"
    );
    port (
      -- Active-low reset and rising-edge clock.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      -- Configuration
      -- Physical memory attribute configuration.
      pma_cfg_i : std_logic_matrix_t(PMA_CNT - 1 downto 0)(13 downto 0);
      pma_adr_i : std_logic_matrix_t(PMA_CNT - 1 downto 0)(XLEN - 1 downto 0);

      -- CPU side
      mem_req_i        : in    std_logic;
      mem_adr_i        : in    std_logic_vector(XLEN - 1 downto 0);
      mem_size_i       : in    std_logic_vector(2 downto 0);
      mem_lock_i       : in    std_logic;
      mem_we_i         : in    std_logic;
      mem_d_i          : in    std_logic_vector(XLEN - 1 downto 0);
      mem_q_o          : out   std_logic_vector(XLEN - 1 downto 0);
      mem_ack_o        : out   std_logic;
      mem_err_o        : out   std_logic;
      mem_misaligned_o : out   std_logic;
      mem_page_fault_o : out   std_logic;
      cache_flush_i    : in    std_logic;
      dcflush_rdy_o    : out   std_logic;

      -- Memory protection configuration.
      st_pmpcfg_i  : in    std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
      st_pmpaddr_i : in    std_logic_matrix_t(PMP_CNT - 1 downto 0)(PLEN - 1 downto 0);
      st_prv_i     : in    std_logic_vector(1 downto 0);

      -- BIU ports
      biu_stb_o     : out   std_logic;
      biu_stb_ack_i : in    std_logic;
      biu_d_ack_i   : in    std_logic;
      biu_adri_o    : out   std_logic_vector(PLEN - 1 downto 0);
      biu_adro_i    : in    std_logic_vector(PLEN - 1 downto 0);
      biu_size_o    : out   std_logic_vector(2 downto 0);
      biu_type_o    : out   std_logic_vector(2 downto 0);
      biu_we_o      : out   std_logic;
      biu_lock_o    : out   std_logic;
      biu_prot_o    : out   std_logic_vector(2 downto 0);
      biu_d_o       : out   std_logic_vector(XLEN - 1 downto 0);
      biu_q_i       : in    std_logic_vector(XLEN - 1 downto 0);
      biu_ack_i     : in    std_logic;
      biu_err_i     : in    std_logic;
      vm_context_i  : in    std_logic_vector(XLEN + 4 downto 0)   := (others => '0')
    );
  end component;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Address generation stall control.
  signal if_stall_nxt_pc : std_logic;
  signal if_nxt_pc       : std_logic_vector(XLEN - 1 downto 0);

  -- Front-end stall and pipeline flush requests.
  signal if_stall : std_logic;
  signal if_flush : std_logic;

  -- Instruction bits, validity and fetch exception status.
  signal if_parcel            : std_logic_vector(PARCEL_SIZE - 1 downto 0);
  signal if_parcel_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal if_parcel_valid      : std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
  signal if_parcel_misaligned : std_logic;
  signal if_parcel_page_fault : std_logic;

  -- Load and store requests with their completion status.
  signal dmem_req        : std_logic;
  signal dmem_adr        : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_size       : std_logic_vector(2 downto 0);
  signal dmem_we         : std_logic;
  signal dmem_d          : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_q          : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_ack        : std_logic;
  signal dmem_err        : std_logic;
  signal dmem_misaligned : std_logic;
  signal dmem_page_fault : std_logic;

  -- Privilege and protection settings used for address checks.
  signal st_prv          : std_logic_vector(1 downto 0);
  signal if_parcel_error : std_logic;
  signal vm_context      : std_logic_vector(XLEN + 4 downto 0);
  signal st_pmpcfg       : std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
  signal st_pmpaddr      : std_logic_matrix_t(PMP_CNT - 1 downto 0)(XLEN - 1 downto 0);

  -- Coordinate cache flushes with instruction fetch.
  signal cacheflush  : std_logic;
  signal dcflush_rdy : std_logic;

  -- Instruction Memory BIU connections
  signal ibiu_stb     : std_logic;
  signal ibiu_stb_ack : std_logic;
  signal ibiu_d_ack   : std_logic;
  signal ibiu_adri    : std_logic_vector(PLEN - 1 downto 0);
  signal ibiu_adro    : std_logic_vector(PLEN - 1 downto 0);
  signal ibiu_size    : std_logic_vector(2 downto 0);
  signal ibiu_type    : std_logic_vector(2 downto 0);
  signal ibiu_we      : std_logic;
  signal ibiu_lock    : std_logic;
  signal ibiu_prot    : std_logic_vector(2 downto 0);
  signal ibiu_d       : std_logic_vector(XLEN - 1 downto 0);
  signal ibiu_q       : std_logic_vector(XLEN - 1 downto 0);
  signal ibiu_ack     : std_logic;
  signal ibiu_err     : std_logic;

  -- Data Memory BIU connections
  signal dbiu_stb     : std_logic;
  signal dbiu_stb_ack : std_logic;
  signal dbiu_d_ack   : std_logic;
  signal dbiu_adri    : std_logic_vector(PLEN - 1 downto 0);
  signal dbiu_adro    : std_logic_vector(PLEN - 1 downto 0);
  signal dbiu_size    : std_logic_vector(2 downto 0);
  signal dbiu_type    : std_logic_vector(2 downto 0);
  signal dbiu_we      : std_logic;
  signal dbiu_lock    : std_logic;
  signal dbiu_prot    : std_logic_vector(2 downto 0);
  signal dbiu_d       : std_logic_vector(XLEN - 1 downto 0);
  signal dbiu_q       : std_logic_vector(XLEN - 1 downto 0);
  signal dbiu_ack     : std_logic;
  signal dbiu_err     : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Instantiate RISC-V core
  u_core : pu_riscv_core
    generic map (
      XLEN           => XLEN,
      PLEN           => PLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE,
      HAS_USER       => HAS_USER,
      HAS_SUPER      => HAS_SUPER,
      HAS_HYPER      => HAS_HYPER,
      HAS_BPU        => HAS_BPU,
      HAS_FPU        => HAS_FPU,
      HAS_MMU        => HAS_MMU,
      HAS_RVA        => HAS_RVA,
      HAS_RVM        => HAS_RVM,
      HAS_RVC        => HAS_RVC,
      IS_RV32E       => IS_RV32E,

      MULT_LATENCY => MULT_LATENCY,

      BREAKPOINTS => BREAKPOINTS,

      PMA_CNT => PMA_CNT,
      PMP_CNT => PMP_CNT,

      BP_GLOBAL_BITS    => BP_GLOBAL_BITS,
      BP_LOCAL_BITS     => BP_LOCAL_BITS,
      BP_LOCAL_BITS_LSB => BP_LOCAL_BITS_LSB,

      DU_ADDR_SIZE    => DU_ADDR_SIZE,
      MAX_BREAKPOINTS => MAX_BREAKPOINTS,

      TECHNOLOGY => TECHNOLOGY,

      PC_INIT => PC_INIT,

      MNMIVEC_DEFAULT => MNMIVEC_DEFAULT,
      MTVEC_DEFAULT   => MTVEC_DEFAULT,
      HTVEC_DEFAULT   => HTVEC_DEFAULT,
      STVEC_DEFAULT   => STVEC_DEFAULT,
      UTVEC_DEFAULT   => UTVEC_DEFAULT,

      JEDEC_BANK            => JEDEC_BANK,
      JEDEC_MANUFACTURER_ID => JEDEC_MANUFACTURER_ID,

      HARTID => HARTID,

      PARCEL_SIZE => PARCEL_SIZE
    )
    port map (
      rstn => hresetn,
      clk  => hclk,

      if_stall_nxt_pc      => if_stall_nxt_pc,
      if_nxt_pc            => if_nxt_pc,
      if_stall             => if_stall,
      if_flush             => if_flush,
      if_parcel            => if_parcel,
      if_parcel_pc         => if_parcel_pc,
      if_parcel_valid      => if_parcel_valid,
      if_parcel_misaligned => if_parcel_misaligned,
      if_parcel_page_fault => if_parcel_page_fault,
      dmem_adr             => dmem_adr,
      dmem_d               => dmem_d,
      dmem_q               => dmem_q,
      dmem_we              => dmem_we,
      dmem_size            => dmem_size,
      dmem_req             => dmem_req,
      dmem_ack             => dmem_ack,
      dmem_err             => dmem_err,
      dmem_misaligned      => dmem_misaligned,
      dmem_page_fault      => dmem_page_fault,
      st_prv               => st_prv,
      vm_context_o         => vm_context,
      if_parcel_error      => if_parcel_error,
      st_pmpcfg            => st_pmpcfg,
      st_pmpaddr           => st_pmpaddr,

      bu_cacheflush => cacheflush,

      ext_nmi   => ext_nmi,
      ext_tint  => ext_tint,
      ext_sint  => ext_sint,
      ext_int   => ext_int,
      dbg_stall => dbg_stall,
      dbg_strb  => dbg_strb,
      dbg_we    => dbg_we,
      dbg_addr  => dbg_addr,
      dbg_dati  => dbg_dati,
      dbg_dato  => dbg_dato,
      dbg_ack   => dbg_ack,
      dbg_bp    => dbg_bp
    );

  -- Instantiate bus interfaces and optional caches

  -- Instruction Memory Access Block
  u_imem_ctrl : pu_riscv_imem_ctrl
    generic map (
      XLEN => XLEN,
      PLEN => PLEN,

      PARCEL_SIZE => PARCEL_SIZE,

      HAS_RVC => HAS_RVC,

      PMA_CNT => PMA_CNT,
      PMP_CNT => PMP_CNT,

      ICACHE_SIZE        => ICACHE_SIZE,
      ICACHE_BLOCK_SIZE  => ICACHE_BLOCK_SIZE,
      ICACHE_WAYS        => ICACHE_WAYS,
      ICACHE_REPLACE_ALG => ICACHE_REPLACE_ALG,
      ITCM_SIZE          => ITCM_SIZE,

      TECHNOLOGY => TECHNOLOGY
    )
    port map (
      rst_ni => hresetn,
      clk_i  => hclk,

      pma_cfg_i => pma_cfg_i,
      pma_adr_i => pma_adr_i,

      nxt_pc_i       => if_nxt_pc,
      stall_nxt_pc_o => if_stall_nxt_pc,
      stall_i        => if_stall,
      flush_i        => if_flush,
      parcel_pc_o    => if_parcel_pc,
      parcel_o       => if_parcel,
      parcel_valid_o => if_parcel_valid,
      err_o          => if_parcel_error,
      misaligned_o   => if_parcel_misaligned,
      page_fault_o   => if_parcel_page_fault,

      cache_flush_i => cacheflush,
      dcflush_rdy_i => dcflush_rdy,

      st_prv_i     => st_prv,
      vm_context_i => vm_context,
      st_pmpcfg_i  => st_pmpcfg,
      st_pmpaddr_i => st_pmpaddr,

      biu_stb_o     => ibiu_stb,
      biu_stb_ack_i => ibiu_stb_ack,
      biu_d_ack_i   => ibiu_d_ack,
      biu_adri_o    => ibiu_adri,
      biu_adro_i    => ibiu_adro,
      biu_size_o    => ibiu_size,
      biu_type_o    => ibiu_type,
      biu_we_o      => ibiu_we,
      biu_lock_o    => ibiu_lock,
      biu_prot_o    => ibiu_prot,
      biu_d_o       => ibiu_d,
      biu_q_i       => ibiu_q,
      biu_ack_i     => ibiu_ack,
      biu_err_i     => ibiu_err
    );

  -- Data Memory Access Block
  u_dmem_ctrl : pu_riscv_dmem_ctrl
    generic map (
      XLEN => XLEN,
      PLEN => PLEN,

      HAS_RVC => HAS_RVC,

      PMA_CNT => PMA_CNT,
      PMP_CNT => PMP_CNT,

      DCACHE_SIZE        => DCACHE_SIZE,
      DCACHE_BLOCK_SIZE  => DCACHE_BLOCK_SIZE,
      DCACHE_WAYS        => DCACHE_WAYS,
      DCACHE_REPLACE_ALG => DCACHE_REPLACE_ALG,
      DTCM_SIZE          => DTCM_SIZE,

      TECHNOLOGY => TECHNOLOGY
    )
    port map (
      rst_ni => hresetn,
      clk_i  => hclk,

      pma_cfg_i => pma_cfg_i,
      pma_adr_i => pma_adr_i,

      mem_req_i        => dmem_req,
      mem_adr_i        => dmem_adr,
      mem_size_i       => dmem_size,
      mem_lock_i       => '0',
      mem_we_i         => dmem_we,
      mem_d_i          => dmem_d,
      mem_q_o          => dmem_q,
      mem_ack_o        => dmem_ack,
      mem_err_o        => dmem_err,
      mem_misaligned_o => dmem_misaligned,
      mem_page_fault_o => dmem_page_fault,

      cache_flush_i => cacheflush,
      dcflush_rdy_o => dcflush_rdy,

      st_prv_i     => st_prv,
      vm_context_i => vm_context,
      st_pmpcfg_i  => st_pmpcfg,
      st_pmpaddr_i => st_pmpaddr,

      biu_stb_o     => dbiu_stb,
      biu_stb_ack_i => dbiu_stb_ack,
      biu_d_ack_i   => dbiu_d_ack,
      biu_adri_o    => dbiu_adri,
      biu_adro_i    => dbiu_adro,
      biu_size_o    => dbiu_size,
      biu_type_o    => dbiu_type,
      biu_we_o      => dbiu_we,
      biu_lock_o    => dbiu_lock,
      biu_prot_o    => dbiu_prot,
      biu_d_o       => dbiu_d,
      biu_q_i       => dbiu_q,
      biu_ack_i     => dbiu_ack,
      biu_err_i     => dbiu_err
    );

  -- Instantiate BIU
  u_ibiu : entity work.pu_riscv_biu2axi4
    generic map (
      XLEN => XLEN,
      PLEN => PLEN,

      AXI_ID_WIDTH   => AXI_ID_WIDTH,
      AXI_ADDR_WIDTH => AXI_ADDR_WIDTH,
      AXI_DATA_WIDTH => AXI_DATA_WIDTH,
      AXI_STRB_WIDTH => AXI_STRB_WIDTH,
      AXI_USER_WIDTH => AXI_USER_WIDTH,

      AHB_ADDR_WIDTH => AHB_ADDR_WIDTH,
      AHB_DATA_WIDTH => AHB_DATA_WIDTH
    )
    port map (
      hresetn => hresetn,
      hclk    => hclk,

      -- AXI4 instruction
      axi4_aw_id     => axi4_ins_aw_id,
      axi4_aw_addr   => axi4_ins_aw_addr,
      axi4_aw_len    => axi4_ins_aw_len,
      axi4_aw_size   => axi4_ins_aw_size,
      axi4_aw_burst  => axi4_ins_aw_burst,
      axi4_aw_lock   => axi4_ins_aw_lock,
      axi4_aw_cache  => axi4_ins_aw_cache,
      axi4_aw_prot   => axi4_ins_aw_prot,
      axi4_aw_qos    => axi4_ins_aw_qos,
      axi4_aw_region => axi4_ins_aw_region,
      axi4_aw_user   => axi4_ins_aw_user,
      axi4_aw_valid  => axi4_ins_aw_valid,
      axi4_aw_ready  => axi4_ins_aw_ready,
      axi4_ar_id     => axi4_ins_ar_id,
      axi4_ar_addr   => axi4_ins_ar_addr,
      axi4_ar_len    => axi4_ins_ar_len,
      axi4_ar_size   => axi4_ins_ar_size,
      axi4_ar_burst  => axi4_ins_ar_burst,
      axi4_ar_lock   => axi4_ins_ar_lock,
      axi4_ar_cache  => axi4_ins_ar_cache,
      axi4_ar_prot   => axi4_ins_ar_prot,
      axi4_ar_qos    => axi4_ins_ar_qos,
      axi4_ar_region => axi4_ins_ar_region,
      axi4_ar_user   => axi4_ins_ar_user,
      axi4_ar_valid  => axi4_ins_ar_valid,
      axi4_ar_ready  => axi4_ins_ar_ready,
      axi4_w_data    => axi4_ins_w_data,
      axi4_w_strb    => axi4_ins_w_strb,
      axi4_w_last    => axi4_ins_w_last,
      axi4_w_user    => axi4_ins_w_user,
      axi4_w_valid   => axi4_ins_w_valid,
      axi4_w_ready   => axi4_ins_w_ready,
      axi4_r_id      => axi4_ins_r_id,
      axi4_r_data    => axi4_ins_r_data,
      axi4_r_resp    => axi4_ins_r_resp,
      axi4_r_last    => axi4_ins_r_last,
      axi4_r_user    => axi4_ins_r_user,
      axi4_r_valid   => axi4_ins_r_valid,
      axi4_r_ready   => axi4_ins_r_ready,
      axi4_b_id      => axi4_ins_b_id,
      axi4_b_resp    => axi4_ins_b_resp,
      axi4_b_user    => axi4_ins_b_user,
      axi4_b_valid   => axi4_ins_b_valid,
      axi4_b_ready   => axi4_ins_b_ready,

      biu_stb_i     => ibiu_stb,
      biu_stb_ack_o => ibiu_stb_ack,
      biu_d_ack_o   => ibiu_d_ack,
      biu_adri_i    => ibiu_adri,
      biu_adro_o    => ibiu_adro,
      biu_size_i    => ibiu_size,
      biu_type_i    => ibiu_type,
      biu_prot_i    => ibiu_prot,
      biu_lock_i    => ibiu_lock,
      biu_we_i      => ibiu_we,
      biu_d_i       => ibiu_d,
      biu_q_o       => ibiu_q,
      biu_ack_o     => ibiu_ack,
      biu_err_o     => ibiu_err
    );

  -- Convert load and store requests to data bus transfers.
  u_dbiu : entity work.pu_riscv_biu2axi4
    generic map (
      XLEN => XLEN,
      PLEN => PLEN,

      AXI_ID_WIDTH   => AXI_ID_WIDTH,
      AXI_ADDR_WIDTH => AXI_ADDR_WIDTH,
      AXI_DATA_WIDTH => AXI_DATA_WIDTH,
      AXI_STRB_WIDTH => AXI_STRB_WIDTH,
      AXI_USER_WIDTH => AXI_USER_WIDTH,

      AHB_ADDR_WIDTH => AHB_ADDR_WIDTH,
      AHB_DATA_WIDTH => AHB_DATA_WIDTH
    )
    port map (
      hresetn => hresetn,
      hclk    => hclk,

      -- AXI4 data
      axi4_aw_id     => axi4_dat_aw_id,
      axi4_aw_addr   => axi4_dat_aw_addr,
      axi4_aw_len    => axi4_dat_aw_len,
      axi4_aw_size   => axi4_dat_aw_size,
      axi4_aw_burst  => axi4_dat_aw_burst,
      axi4_aw_lock   => axi4_dat_aw_lock,
      axi4_aw_cache  => axi4_dat_aw_cache,
      axi4_aw_prot   => axi4_dat_aw_prot,
      axi4_aw_qos    => axi4_dat_aw_qos,
      axi4_aw_region => axi4_dat_aw_region,
      axi4_aw_user   => axi4_dat_aw_user,
      axi4_aw_valid  => axi4_dat_aw_valid,
      axi4_aw_ready  => axi4_dat_aw_ready,
      axi4_ar_id     => axi4_dat_ar_id,
      axi4_ar_addr   => axi4_dat_ar_addr,
      axi4_ar_len    => axi4_dat_ar_len,
      axi4_ar_size   => axi4_dat_ar_size,
      axi4_ar_burst  => axi4_dat_ar_burst,
      axi4_ar_lock   => axi4_dat_ar_lock,
      axi4_ar_cache  => axi4_dat_ar_cache,
      axi4_ar_prot   => axi4_dat_ar_prot,
      axi4_ar_qos    => axi4_dat_ar_qos,
      axi4_ar_region => axi4_dat_ar_region,
      axi4_ar_user   => axi4_dat_ar_user,
      axi4_ar_valid  => axi4_dat_ar_valid,
      axi4_ar_ready  => axi4_dat_ar_ready,
      axi4_w_data    => axi4_dat_w_data,
      axi4_w_strb    => axi4_dat_w_strb,
      axi4_w_last    => axi4_dat_w_last,
      axi4_w_user    => axi4_dat_w_user,
      axi4_w_valid   => axi4_dat_w_valid,
      axi4_w_ready   => axi4_dat_w_ready,
      axi4_r_id      => axi4_dat_r_id,
      axi4_r_data    => axi4_dat_r_data,
      axi4_r_resp    => axi4_dat_r_resp,
      axi4_r_last    => axi4_dat_r_last,
      axi4_r_user    => axi4_dat_r_user,
      axi4_r_valid   => axi4_dat_r_valid,
      axi4_r_ready   => axi4_dat_r_ready,
      axi4_b_id      => axi4_dat_b_id,
      axi4_b_resp    => axi4_dat_b_resp,
      axi4_b_user    => axi4_dat_b_user,
      axi4_b_valid   => axi4_dat_b_valid,
      axi4_b_ready   => axi4_dat_b_ready,

      biu_stb_i     => dbiu_stb,
      biu_stb_ack_o => dbiu_stb_ack,
      biu_d_ack_o   => dbiu_d_ack,
      biu_adri_i    => dbiu_adri,
      biu_adro_o    => dbiu_adro,
      biu_size_i    => dbiu_size,
      biu_type_i    => dbiu_type,
      biu_prot_i    => dbiu_prot,
      biu_lock_i    => dbiu_lock,
      biu_we_i      => dbiu_we,
      biu_d_i       => dbiu_d,
      biu_q_o       => dbiu_q,
      biu_ack_o     => dbiu_ack,
      biu_err_o     => dbiu_err
    );

end architecture rtl;
