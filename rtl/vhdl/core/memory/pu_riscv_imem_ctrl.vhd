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
--              Core - Instruction Memory Access Block                        --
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
  use work.peripheral_biu_vhdl_pkg.all;
  use work.vhdl_pkg.all;

-- Check fetch addresses and return instruction parcels with their program counters.

entity pu_riscv_imem_ctrl is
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
    vm_context_i  : in    std_logic_vector(XLEN + 4 downto 0) := (others => '0')
  );
end entity pu_riscv_imem_ctrl;

-- Route requests and queue completed fetches for the front end.

architecture rtl of pu_riscv_imem_ctrl is

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_membuf
    generic (
      -- Storage depth and queue dimensions.
      DEPTH : integer := 2;
      DBITS : integer := 32
    );
    port (
      -- Active-low reset and rising-edge clock.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      clr_i : in    std_logic; -- clear pending requests
      ena_i : in    std_logic;

      -- CPU side
      req_i : in    std_logic;
      d_i   : in    std_logic_vector(DBITS - 1 downto 0);

      -- Memory system side
      req_o : out   std_logic;
      ack_i : in    std_logic;
      q_o   : out   std_logic_vector(DBITS - 1 downto 0);

      -- Queue status flags.
      empty_o : out   std_logic;
      full_o  : out   std_logic
    );
  end component;

  component pu_riscv_memmisaligned
    generic (
      -- Processor word width in bits.
      XLEN    : integer   := 64;
      HAS_RVC : std_logic := '1'
    );
    port (
      -- Clock and control signals.
      clk_i : in    std_logic;

      -- CPU side
      instruction_i : in    std_logic;
      req_i         : in    std_logic;
      adr_i         : in    std_logic_vector(XLEN - 1 downto 0);
      size_i        : in    std_logic_vector(2 downto 0);

      -- To memory subsystem
      misaligned_o : out   std_logic
    );
  end component;

  component pu_riscv_page_walk
    generic (
      -- Set both address widths and select instruction fetch permission checks.
      XLEN        : positive := 64;
      PLEN        : positive := 64;
      INSTRUCTION : natural  := 0
    );
    port (
      -- Submit translations and service physical reads of page table entries.
      clk_i          : in    std_logic;
      rst_ni         : in    std_logic;
      clear_i        : in    std_logic;
      fence_i        : in    std_logic;
      context_i      : in    std_logic_vector(XLEN + 4 downto 0);
      privilege_i    : in    std_logic_vector(1 downto 0);
      request_i      : in    std_logic;
      payload_i      : in    std_logic_vector(2 * XLEN + 4 downto 0);
      valid_o        : out   std_logic;
      payload_o      : out   std_logic_vector(2 * XLEN + 4 downto 0);
      address_o      : out   std_logic_vector(PLEN - 1 downto 0);
      fault_o        : out   std_logic;
      access_error_o : out   std_logic;
      denied_i       : in    std_logic;
      read_o         : out   std_logic;
      pointer_o      : out   std_logic_vector(PLEN - 1 downto 0);
      grant_i        : in    std_logic;
      done_i         : in    std_logic;
      error_i        : in    std_logic;
      entry_i        : in    std_logic_vector(XLEN - 1 downto 0)
    );
  end component;

  component pu_riscv_mmu
    generic (
      -- Processor word width in bits.
      XLEN : integer := 64;
      PLEN : integer := 64
    );
    port (
      -- Active-low reset and rising-edge clock.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;
      clr_i  : in    std_logic; -- clear pending request

      -- Mode
      -- input  logic [XLEN-1:0] st_satp;

      -- CPU side
      vreq_i  : in    std_logic;                           -- Request from CPU
      vadr_i  : in    std_logic_vector(PLEN - 1 downto 0); -- Translated physical address from the page walker
      vsize_i : in    std_logic_vector(2 downto 0);
      vlock_i : in    std_logic;
      vprot_i : in    std_logic_vector(2 downto 0);
      vwe_i   : in    std_logic;
      vd_i    : in    std_logic_vector(XLEN - 1 downto 0);

      -- Memory system side
      preq_o  : out   std_logic;
      padr_o  : out   std_logic_vector(PLEN - 1 downto 0); -- Physical Memory Address
      psize_o : out   std_logic_vector(2 downto 0);
      plock_o : out   std_logic;
      pprot_o : out   std_logic_vector(2 downto 0);
      pwe_o   : out   std_logic;
      pd_o    : out   std_logic_vector(XLEN - 1 downto 0);
      pq_i    : in    std_logic_vector(XLEN - 1 downto 0);
      pack_i  : in    std_logic;

      -- Translation fault indication.
      page_fault_o : out   std_logic
    );
  end component;

  component pu_riscv_pmachk
    generic (
      -- Processor word width in bits.
      XLEN : integer := 64;
      PLEN : integer := 64;
      -- Physical memory attribute region count.
      PMA_CNT : integer := 4
    );
    port (
      -- PMA  configuration
      pma_cfg_i : std_logic_matrix_t(PMA_CNT - 1 downto 0)(13 downto 0);
      pma_adr_i : std_logic_matrix_t(PMA_CNT - 1 downto 0)(PLEN - 1 downto 0);

      -- Memory Access
      instruction_i : in    std_logic;                           -- This is an instruction access
      req_i         : in    std_logic;                           -- Memory access requested
      adr_i         : in    std_logic_vector(PLEN - 1 downto 0); -- Physical Memory address (i.e. after translation)
      size_i        : in    std_logic_vector(2 downto 0);        -- Transfer size
      lock_i        : in    std_logic;                           -- AMO : TO-DO: specify AMO type
      we_i          : in    std_logic;

      misaligned_i : in    std_logic; -- Misaligned access

      -- Output
      -- Decoded memory attributes.
      pma_o             : out   std_logic_vector(13 downto 0);
      exception_o       : out   std_logic;
      misaligned_o      : out   std_logic;
      is_cache_access_o : out   std_logic;
      is_ext_access_o   : out   std_logic;
      is_tcm_access_o   : out   std_logic
    );
  end component;

  component pu_riscv_pmpchk
    generic (
      -- Processor word width in bits.
      XLEN    : integer := 64;
      PLEN    : integer := 64;
      PMP_CNT : integer := 16
    );
    port (
      -- From State
      st_pmpcfg_i  : in    std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
      st_pmpaddr_i : in    std_logic_matrix_t(PMP_CNT - 1 downto 0)(PLEN - 1 downto 0);
      st_prv_i     : in    std_logic_vector(1 downto 0);

      -- Memory Access
      instruction_i : in    std_logic;                           -- This is an instruction access
      req_i         : in    std_logic;                           -- Memory access requested
      adr_i         : in    std_logic_vector(PLEN - 1 downto 0); -- Physical Memory address (i.e. after translation)
      size_i        : in    std_logic_vector(2 downto 0);        -- Transfer size
      we_i          : in    std_logic;                           -- Read/Write enable

      -- Output
      -- Access exception indication.
      exception_o : out   std_logic
    );
  end component;

  component pu_riscv_icache_core
    generic (
      -- Processor word width in bits.
      XLEN : integer := 64;
      PLEN : integer := 64;

      -- Instruction fetch width in bits.
      PARCEL_SIZE : integer := 64;

      -- Instruction cache capacity in KiB.
      ICACHE_SIZE        : integer := 64;
      ICACHE_BLOCK_SIZE  : integer := 64;
      ICACHE_WAYS        : integer := 2;
      ICACHE_REPLACE_ALG : integer := 0;

      -- Memory implementation selected by the platform.
      TECHNOLOGY : string := "GENERIC"
    );
    port (
      -- Active-low reset and rising-edge clock.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;
      clr_i  : in    std_logic; -- clear any pending request

      -- CPU side
      mem_vreq_i : in    std_logic;
      mem_preq_i : in    std_logic;
      mem_vadr_i : in    std_logic_vector(XLEN - 1 downto 0);
      mem_padr_i : in    std_logic_vector(PLEN - 1 downto 0);
      mem_size_i : in    std_logic_vector(2 downto 0);
      mem_lock_i : in    std_logic;
      mem_prot_i : in    std_logic_vector(2 downto 0);
      mem_q_o    : out   std_logic_vector(PARCEL_SIZE - 1 downto 0);
      mem_ack_o  : out   std_logic;
      mem_err_o  : out   std_logic;
      flush_i    : in    std_logic;
      flushrdy_i : in    std_logic;

      -- To BIU
      biu_stb_o     : out   std_logic;                           -- access request
      biu_stb_ack_i : in    std_logic;                           -- access acknowledge
      biu_d_ack_i   : in    std_logic;                           -- BIU needs new data (biu_d_o)
      biu_adri_o    : out   std_logic_vector(PLEN - 1 downto 0); -- access start address
      biu_adro_i    : in    std_logic_vector(PLEN - 1 downto 0);
      biu_size_o    : out   std_logic_vector(2 downto 0);        -- transfer size
      biu_type_o    : out   std_logic_vector(2 downto 0);        -- burst type
      biu_lock_o    : out   std_logic;                           -- locked transfer
      biu_prot_o    : out   std_logic_vector(2 downto 0);        -- protection bits
      biu_we_o      : out   std_logic;                           -- write enable
      biu_d_o       : out   std_logic_vector(XLEN - 1 downto 0); -- write data
      biu_q_i       : in    std_logic_vector(XLEN - 1 downto 0); -- read data
      biu_ack_i     : in    std_logic;                           -- transfer acknowledge
      biu_err_i     : in    std_logic                            -- transfer error
    );
  end component;

  component pu_riscv_dext
    generic (
      -- Processor word width in bits.
      XLEN  : integer := 64;
      PLEN  : integer := 64; -- Physical address bus size
      DEPTH : integer := 2   -- number of instructions in flight
    );
    port (
      -- Active-low reset and rising-edge clock.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;
      clr_i  : in    std_logic;

      -- CPU side
      mem_req_i     : in    std_logic;
      mem_adr_i     : in    std_logic_vector(PLEN - 1 downto 0);
      mem_size_i    : in    std_logic_vector(2 downto 0);
      mem_type_i    : in    std_logic_vector(2 downto 0);
      mem_lock_i    : in    std_logic;
      mem_prot_i    : in    std_logic_vector(2 downto 0);
      mem_we_i      : in    std_logic;
      mem_d_i       : in    std_logic_vector(XLEN - 1 downto 0);
      mem_adr_ack_o : out   std_logic; -- acknowledge address phase
      mem_adr_o     : out   std_logic_vector(PLEN - 1 downto 0);
      mem_q_o       : out   std_logic_vector(XLEN - 1 downto 0);
      mem_ack_o     : out   std_logic; -- acknowledge data transfer
      mem_err_o     : out   std_logic; -- data transfer error

      -- To BIU
      biu_stb_o     : out   std_logic;
      biu_stb_ack_i : in    std_logic;
      biu_adri_o    : out   std_logic_vector(PLEN - 1 downto 0);
      biu_adro_i    : in    std_logic_vector(PLEN - 1 downto 0);
      biu_size_o    : out   std_logic_vector(2 downto 0); -- transfer size
      biu_type_o    : out   std_logic_vector(2 downto 0); -- burst type
      biu_lock_o    : out   std_logic;
      biu_prot_o    : out   std_logic_vector(2 downto 0);
      biu_we_o      : out   std_logic;
      biu_d_o       : out   std_logic_vector(XLEN - 1 downto 0);
      biu_q_i       : in    std_logic_vector(XLEN - 1 downto 0);
      biu_ack_i     : in    std_logic;                    -- data acknowledge, 1 per data
      biu_err_i     : in    std_logic                     -- data error
    );
  end component;

  component pu_riscv_ram_queue
    generic (
      -- Storage depth and queue dimensions.
      DEPTH                  : integer := 8;
      DBITS                  : integer := 64;
      ALMOST_FULL_THRESHOLD  : integer := 4;
      ALMOST_EMPTY_THRESHOLD : integer := 0
    );
    port (
      rst_ni : in    std_logic; -- asynchronous, active low reset
      clk_i  : in    std_logic; -- rising edge triggered clock

      clr_i : in    std_logic; -- clear all queue entries (synchronous reset)
      ena_i : in    std_logic; -- clock enable

      -- Queue Write
      we_i : in    std_logic;                            -- Queue write enable
      d_i  : in    std_logic_vector(DBITS - 1 downto 0); -- Queue write data

      -- Queue Read
      re_i : in    std_logic;                            -- Queue read enable
      q_o  : out   std_logic_vector(DBITS - 1 downto 0); -- Queue read data

      -- Status signals
      empty_o        : out   std_logic; -- Queue is empty
      full_o         : out   std_logic; -- Queue is full
      almost_empty_o : out   std_logic; -- Programmable almost empty
      almost_full_o  : out   std_logic  -- Programmable almost full
    );
  end component;

  component pu_riscv_mux
    generic (
      -- Processor word width in bits.
      XLEN  : integer := 64;
      PLEN  : integer := 64;
      PORTS : integer := 2
    );
    port (
      -- Active-low reset and rising-edge clock.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      -- Input Ports
      biu_req_i     : in    std_logic_vector(PORTS - 1 downto 0);                      -- access request
      biu_req_ack_o : out   std_logic_vector(PORTS - 1 downto 0);                      -- biu access acknowledge
      biu_d_ack_o   : out   std_logic_vector(PORTS - 1 downto 0);                      -- biu early data acknowledge
      biu_adri_i    : in    std_logic_matrix_t(PORTS - 1 downto 0)(PLEN - 1 downto 0); -- access start address
      biu_adro_o    : out   std_logic_matrix_t(PORTS - 1 downto 0)(PLEN - 1 downto 0); -- biu response address
      biu_size_i    : in    std_logic_matrix_t(PORTS - 1 downto 0)(2 downto 0);        -- access data size
      biu_type_i    : in    std_logic_matrix_t(PORTS - 1 downto 0)(2 downto 0);        -- access burst type
      biu_lock_i    : in    std_logic_vector(PORTS - 1 downto 0);                      -- access locked access
      biu_prot_i    : in    std_logic_matrix_t(PORTS - 1 downto 0)(2 downto 0);        -- access protection
      biu_we_i      : in    std_logic_vector(PORTS - 1 downto 0);                      -- access write enable
      biu_d_i       : in    std_logic_matrix_t(PORTS - 1 downto 0)(XLEN - 1 downto 0); -- access write data
      biu_q_o       : out   std_logic_matrix_t(PORTS - 1 downto 0)(XLEN - 1 downto 0); -- access read data
      biu_ack_o     : out   std_logic_vector(PORTS - 1 downto 0);                      -- access acknowledge
      biu_err_o     : out   std_logic_vector(PORTS - 1 downto 0);                      -- access error

      -- Output (to BIU)
      biu_req_o     : out   std_logic;                           -- BIU access request
      biu_req_ack_i : in    std_logic;                           -- BIU ackowledge
      biu_d_ack_i   : in    std_logic;                           -- BIU early data acknowledge
      biu_adri_o    : out   std_logic_vector(PLEN - 1 downto 0); -- address into BIU
      biu_adro_i    : in    std_logic_vector(PLEN - 1 downto 0); -- address from BIU
      biu_size_o    : out   std_logic_vector(2 downto 0);        -- transfer size
      biu_type_o    : out   std_logic_vector(2 downto 0);        -- burst type
      biu_lock_o    : out   std_logic;
      biu_prot_o    : out   std_logic_vector(2 downto 0);
      biu_we_o      : out   std_logic;
      biu_d_o       : out   std_logic_vector(XLEN - 1 downto 0); -- data into BIU
      biu_q_i       : in    std_logic_vector(XLEN - 1 downto 0); -- data from BIU
      biu_ack_i     : in    std_logic;                           -- data acknowledge, 1 per data
      biu_err_i     : in    std_logic                            -- data error
    );
  end component;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Transaction identifier width.
  constant TID_SIZE : integer := 3;

  -- Number of multiplexed request ports.
  constant MUX_PORTS : integer := 3;

  -- External memory selection.
  constant EXT       : integer := 0;
  constant CACHE     : integer := 1;
  constant TCM       : integer := 2;
  constant SEL_EXT   : integer := 2 ** EXT;
  constant SEL_CACHE : integer := 2 ** CACHE;
  constant SEL_TCM   : integer := 2 ** TCM;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Buffered memory request signals
  -- Virtual memory access signals
  signal buf_req     : std_logic;
  signal buf_ack     : std_logic;
  signal buf_adr     : std_logic_vector(XLEN - 1 downto 0);
  signal buf_adr_dly : std_logic_vector(XLEN - 1 downto 0);
  signal buf_size    : std_logic_vector(2 downto 0);
  signal buf_lock    : std_logic;
  signal buf_prot    : std_logic_vector(2 downto 0);

  -- Next address queue handshake.
  signal nxt_pc_queue_req   : std_logic;
  signal nxt_pc_queue_empty : std_logic;
  signal nxt_pc_queue_full  : std_logic;

  -- Misalignment check
  signal misaligned : std_logic;

  -- MMU signals
  -- Physical memory access signals
  signal preq       : std_logic;
  signal padr       : std_logic_vector(PLEN - 1 downto 0);
  signal psize      : std_logic_vector(2 downto 0);
  signal plock      : std_logic;
  signal pprot      : std_logic_vector(2 downto 0);
  signal page_fault : std_logic;

  -- from PMA check
  signal pma_exception   : std_logic;
  signal pma_misaligned  : std_logic;
  signal is_cache_access : std_logic;
  signal is_ext_access   : std_logic;
  signal ext_access_req  : std_logic;
  signal is_tcm_access   : std_logic;

  -- from PMP check
  signal pmp_exception : std_logic;

  -- From Cache Controller Core
  signal cache_q   : std_logic_vector(PARCEL_SIZE - 1 downto 0);
  signal cache_ack : std_logic;
  signal cache_err : std_logic;

  -- From TCM
  signal tcm_q   : std_logic_vector(XLEN - 1 downto 0);
  signal tcm_ack : std_logic;

  -- From IO
  signal ext_vadr       : std_logic_vector(XLEN - 1 downto 0);
  signal ext_q          : std_logic_vector(XLEN - 1 downto 0);
  signal ext_access_ack : std_logic; -- address transfer acknowledge
  signal ext_ack        : std_logic; -- data transfer acknowledge
  signal ext_err        : std_logic;

  -- BIU ports
  signal biu_stb     : std_logic_vector(MUX_PORTS - 1 downto 0);
  signal biu_stb_ack : std_logic_vector(MUX_PORTS - 1 downto 0);
  signal biu_d_ack   : std_logic_vector(MUX_PORTS - 1 downto 0);
  signal biu_adro    : std_logic_matrix_t(MUX_PORTS - 1 downto 0)(PLEN - 1 downto 0);
  signal biu_adri    : std_logic_matrix_t(MUX_PORTS - 1 downto 0)(PLEN - 1 downto 0);
  signal biu_size    : std_logic_matrix_t(MUX_PORTS - 1 downto 0)(2 downto 0);
  signal biu_type    : std_logic_matrix_t(MUX_PORTS - 1 downto 0)(2 downto 0);
  signal biu_we      : std_logic_vector(MUX_PORTS - 1 downto 0);
  signal biu_lock    : std_logic_vector(MUX_PORTS - 1 downto 0);
  signal biu_prot    : std_logic_matrix_t(MUX_PORTS - 1 downto 0)(2 downto 0);
  signal biu_d       : std_logic_matrix_t(MUX_PORTS - 1 downto 0)(XLEN - 1 downto 0);
  signal biu_q       : std_logic_matrix_t(MUX_PORTS - 1 downto 0)(XLEN - 1 downto 0);
  signal biu_ack     : std_logic_vector(MUX_PORTS - 1 downto 0);
  signal biu_err     : std_logic_vector(MUX_PORTS - 1 downto 0);

  -- to CPU
  signal parcel_valid : std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);

  -- Address entering the fetch queue.
  signal parcel_queue_d_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal parcel_queue_d_parcel     : std_logic_vector(PARCEL_SIZE - 1 downto 0);
  signal parcel_queue_d_valid      : std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
  signal parcel_queue_d_misaligned : std_logic;
  signal parcel_queue_d_page_fault : std_logic;
  signal parcel_queue_d_error      : std_logic;

  -- Address returned by the fetch queue.
  signal parcel_queue_q_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal parcel_queue_q_parcel     : std_logic_vector(PARCEL_SIZE - 1 downto 0);
  signal parcel_queue_q_valid      : std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
  signal parcel_queue_q_misaligned : std_logic;
  signal parcel_queue_q_page_fault : std_logic;
  signal parcel_queue_q_error      : std_logic;

  -- Parcel payload and validity.
  signal parcel_queue_d : std_logic_vector(XLEN + PARCEL_SIZE + PARCEL_SIZE / 16 + 3 - 1 downto 0);
  signal parcel_queue_q : std_logic_vector(XLEN + PARCEL_SIZE + PARCEL_SIZE / 16 + 3 - 1 downto 0);

  -- Fetch queue occupancy state.
  signal parcel_queue_empty : std_logic;
  signal parcel_queue_full  : std_logic;

  -- Next address advance control.
  -- Check and acknowledge both words independently through the memory controller.
  signal queue_ready   : std_logic;
  signal upper_pending : std_logic;
  signal direct_lower  : std_logic;
  signal send_upper    : std_logic;
  signal pair_hit      : std_logic;
  signal upper_address : std_logic_vector(XLEN - 1 downto 0);
  signal queue_address : std_logic_vector(XLEN - 1 downto 0);

  -- Queue read enable.
  signal we_i_queue : std_logic;
  signal re_i_queue : std_logic;

  -- Payloads retain the virtual address while the walker reads physical PTEs.
  signal raw_req            : std_logic;
  signal raw_data           : std_logic_vector(2 * XLEN + 4 downto 0);
  signal translated_data    : std_logic_vector(2 * XLEN + 4 downto 0);
  signal walk_clear         : std_logic;
  signal walk_pointer       : std_logic_vector(PLEN - 1 downto 0);
  signal walk_data          : std_logic_vector(XLEN - 1 downto 0);
  signal translated_address : std_logic_vector(PLEN - 1 downto 0);
  signal translation_fault  : std_logic;
  signal walk_access_error  : std_logic;
  signal walk_request       : std_logic;
  signal walk_pmp_error     : std_logic;
  signal walk_pma_error     : std_logic;
  signal walk_denied        : std_logic;
  signal walk_size          : std_logic_vector(2 downto 0);
  signal access_mode        : std_logic_vector(1 downto 0);
  signal raw_pc             : std_logic_vector(XLEN - 1 downto 0);

  -- Keep the permission result aligned with its physical request.
  signal check_preq            : std_logic;
  signal check_padr            : std_logic_vector(PLEN - 1 downto 0);
  signal check_psize           : std_logic_vector(2 downto 0);
  signal check_plock           : std_logic;
  signal check_pprot           : std_logic_vector(2 downto 0);
  signal check_misaligned      : std_logic;
  signal check_pma_exception   : std_logic;
  signal check_pmp_exception   : std_logic;
  signal check_is_cache_access : std_logic;
  signal check_is_tcm_access   : std_logic;
  signal check_is_ext_access   : std_logic;
  signal check_pma_misaligned  : std_logic;
  signal probe_request         : std_logic;
  signal probe_address         : std_logic_vector(PLEN - 1 downto 0);
  signal probe_size            : std_logic_vector(2 downto 0);
  signal probe_lock            : std_logic;
  signal check_instruction     : std_logic;
  signal check_mode            : std_logic_vector(1 downto 0);
  signal probe_walk            : std_logic;
  signal checking_walk         : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  parcel_queue_d <= (parcel_queue_d_pc & parcel_queue_d_parcel & parcel_queue_d_valid &
                     parcel_queue_d_misaligned & parcel_queue_d_page_fault & parcel_queue_d_error);

  parcel_queue_q_pc         <= parcel_queue_q(parcel_queue_q'high downto PARCEL_SIZE + PARCEL_SIZE / 16 + 3);
  parcel_queue_q_parcel     <= parcel_queue_q(PARCEL_SIZE + PARCEL_SIZE / 16 + 2 downto PARCEL_SIZE / 16 + 3);
  parcel_queue_q_valid      <= parcel_queue_q(PARCEL_SIZE / 16 + 2 downto 3);
  parcel_queue_q_misaligned <= parcel_queue_q(2);
  parcel_queue_q_page_fault <= parcel_queue_q(1);
  parcel_queue_q_error      <= parcel_queue_q(0);

  --  // For debugging
  --  int fd;
  --  initial fd = $fopen("memtrace.dat");
  --
  --  logic [XLEN-1:0] adr_dly, d_dly;
  --  logic            we_dly;
  --  int n = 0;
  --
  --  always @(posedge clk_i) begin
  --    if (buf_req) begin
  --      adr_dly <= buf_adr;
  --    end
  --
  --    else if (mem_ack_o) begin
  --      n++;
  --      if (we_dly) $fdisplay (fd, "%0d, [%0x] <= %x", n, adr_dly, d_dly);
  --      else        $fdisplay (fd, "%0d, [%0x] == %x", n, adr_dly, mem_q_o);
  --    end
  --  end

  -- Hookup Access Buffer
  u_nxt_pc_queue : pu_riscv_membuf
    generic map (
      DEPTH => 2,
      DBITS => XLEN
    )
    port map (
      rst_ni => rst_ni,
      clk_i  => clk_i,

      clr_i => flush_i,
      ena_i => '1',

      req_i => queue_ready,
      d_i   => queue_address,

      req_o => raw_req,
      q_o   => raw_pc,
      ack_i => buf_ack,

      empty_o => open,
      full_o  => nxt_pc_queue_full
    );

  -- stall nxt_pc when queues full, or when DCACHE is flushing
  queue_ready    <= not (nxt_pc_queue_full or parcel_queue_full or not dcflush_rdy_i);
  stall_nxt_pc_o <= not queue_ready or send_upper;
  send_upper     <= upper_pending and not pair_hit;

  -- Coalesce only direct aligned hits with full-range execute permission.
  -- Split crossings into independently protected words.
  gen_wide_permission : if gen_pair_access : PARCEL_SIZE = 64 and ICACHE_SIZE > 0 and ICACHE_BLOCK_SIZE >= 8 generate
    -- Permission for the full cache pair is independent of the first word.
    signal range_cached : std_logic;
    signal range_denied : std_logic;
    signal range_fault  : std_logic;

  begin
    -- Verify that the entire pair is cacheable and fault-free.
    u_range_pma : pu_riscv_pmachk
      generic map (
        XLEN    => XLEN,
        PLEN    => PLEN,
        PMA_CNT => PMA_CNT
      )
      port map (
        pma_cfg_i         => pma_cfg_i,
        pma_adr_i         => pma_adr_i,
        misaligned_i      => '0',
        instruction_i     => '1',
        req_i             => preq,
        adr_i             => padr,
        size_i            => DWORD,
        lock_i            => '0',
        we_i              => '0',
        pma_o             => open,
        exception_o       => range_fault,
        misaligned_o      => open,
        is_cache_access_o => range_cached,
        is_ext_access_o   => open,
        is_tcm_access_o   => open
      );

    -- Reject the pair if execute permission covers only one word.
    u_range_pmp : pu_riscv_pmpchk
      generic map (
        XLEN    => XLEN,
        PLEN    => PLEN,
        PMP_CNT => PMP_CNT
      )
      port map (
        st_pmpcfg_i   => st_pmpcfg_i,
        st_pmpaddr_i  => st_pmpaddr_i,
        st_prv_i      => access_mode,
        instruction_i => '1',
        req_i         => preq,
        adr_i         => padr,
        size_i        => DWORD,
        we_i          => '0',
        exception_o   => range_denied
      );

    pair_hit <= direct_lower and upper_pending and queue_ready and preq and cache_ack and not biu_ack(CACHE) and
                is_cache_access and range_cached and not range_fault and not range_denied and
                not parcel_queue_d_error and not flush_i;
  -- Narrow paths always issue separate word accesses.
  else gen_word_access : generate
    pair_hit <= '0';
  end generate gen_wide_permission;

  -- Exclude queued addresses, page walks and late responses from coalescing.
  p_direct_lower : process (clk_i, rst_ni)
  begin
    if rst_ni = '0' then
      direct_lower <= '0';
    elsif rising_edge(clk_i) then
      direct_lower <= '0';
      if queue_ready = '1' and send_upper = '0' and raw_req = '1' and raw_pc = nxt_pc_i and
         nxt_pc_i(2 downto 0) = "000" and flush_i = '0' then
        direct_lower <= '1';
      end if;
    end if;
  end process p_direct_lower;

  queue_address <= upper_address when send_upper = '1' else nxt_pc_i;

  -- IF1 accepts eight bytes once. Insert the second word without advancing IF1.
  p_upper_request : process (clk_i, rst_ni)
  begin
    if rst_ni = '0' then
      upper_pending <= '0';
      upper_address <= (others => '0');
    elsif rising_edge(clk_i) then
      if flush_i = '1' or PARCEL_SIZE /= 64 then
        upper_pending <= '0';
      elsif queue_ready = '1' then
        upper_pending <= not send_upper;
        if send_upper = '0' then
          upper_address <= nxt_pc_i(XLEN - 1 downto 3) & "100";
        end if;
      end if;
    end if;
  end process p_upper_request;

  page_fault <= translation_fault;
  buf_ack    <= parcel_queue_d_error or page_fault or ext_access_ack or cache_ack or tcm_ack;
  buf_size   <= WORD;
  buf_lock   <= '0';
  buf_prot   <= (PROT_INSTRUCTION or PROT_USER) when access_mode = PRV_U else
                (PROT_INSTRUCTION or PROT_PRIVILEGED);

  -- Hookup misalignment check
  raw_data    <= raw_pc & WORD & "00" & (XLEN - 1 downto 0 => '0');
  buf_adr     <= translated_data(2 * XLEN + 4 downto XLEN + 5);
  access_mode <= st_prv_i;

  -- Software manages the accessed and dirty bits through page faults.
  biu_adri(2) <= walk_pointer;
  walk_data   <= biu_q(2);
  walk_clear  <= flush_i;
  -- Translate the fetch address and check execute permissions.
  u_page_walk : pu_riscv_page_walk
    generic map (
      XLEN        => XLEN,
      PLEN        => PLEN,
      INSTRUCTION => 1
    )
    port map (
      clk_i          => clk_i,
      rst_ni         => rst_ni,
      clear_i        => walk_clear,
      fence_i        => cache_flush_i,
      context_i      => vm_context_i,
      privilege_i    => st_prv_i,
      request_i      => raw_req,
      payload_i      => raw_data,
      valid_o        => buf_req,
      payload_o      => translated_data,
      address_o      => translated_address,
      fault_o        => translation_fault,
      access_error_o => walk_access_error,
      denied_i       => walk_denied,
      read_o         => walk_request,
      pointer_o      => walk_pointer,
      grant_i        => biu_stb_ack(2),
      done_i         => biu_ack(2),
      error_i        => biu_err(2),
      entry_i        => walk_data
    );

  -- The dedicated arbitration input reads a single naturally aligned PTE.
  walk_size   <= WORD when XLEN = 32 else DWORD;
  walk_denied <= walk_pma_error or walk_pmp_error;
  biu_size(2) <= walk_size;
  biu_type(2) <= SINGLE;
  biu_we(2)   <= '0';
  biu_lock(2) <= '0';
  biu_prot(2) <= PROT_DATA or PROT_PRIVILEGED;
  biu_d(2)    <= (others => '0');

  -- The uncached RV64 path multiplexes PTE probes onto the MMU input.
  probe_request     <= buf_req or probe_walk;
  probe_address     <= walk_pointer when probe_walk = '1' else translated_address;
  probe_size        <= walk_size when probe_walk = '1' else buf_size;
  probe_lock        <= not probe_walk and buf_lock;
  check_mode        <= PRV_S when checking_walk = '1' else access_mode;
  check_instruction <= not checking_walk;

  -- Use the configured instruction alignment for the fetch request.
  u_misaligned : pu_riscv_memmisaligned
    generic map (
      XLEN    => XLEN,
      HAS_RVC => HAS_RVC
    )
    port map (
      clk_i         => clk_i,
      instruction_i => '1',             -- instruction access
      req_i         => buf_req,
      adr_i         => buf_adr,
      size_i        => buf_size,
      misaligned_o  => check_misaligned
    );

  -- Hookup MMU
  u_mmu : pu_riscv_mmu
    generic map (
      XLEN => XLEN,
      PLEN => PLEN
    )
    port map (
      rst_ni => rst_ni,
      clk_i  => clk_i,
      clr_i  => flush_i,

      vreq_i  => probe_request,
      vadr_i  => probe_address,
      vsize_i => probe_size,
      vlock_i => probe_lock,
      vprot_i => buf_prot,
      vwe_i   => '0',             -- instructions only read
      vd_i    => (others => '0'), -- no write data

      preq_o  => check_preq,
      padr_o  => check_padr,
      psize_o => check_psize,
      plock_o => check_plock,
      pprot_o => check_pprot,
      pwe_o   => open,
      pd_o    => open,
      pq_i    => (others => '0'),
      pack_i  => '0',

      page_fault_o => open
    );

  -- Select the physical memory region and its access attributes.
  u_pmachk : pu_riscv_pmachk
    generic map (
      XLEN    => XLEN,
      PLEN    => PLEN,
      PMA_CNT => PMA_CNT
    )
    port map (
      -- Configuration
      pma_cfg_i => pma_cfg_i,
      pma_adr_i => pma_adr_i,

      -- misaligned
      misaligned_i => check_misaligned,

      -- Memory Access
      instruction_i => check_instruction, -- Implicit PTE reads use data permissions.
      req_i         => check_preq,
      adr_i         => check_padr,
      size_i        => check_psize,
      lock_i        => check_plock,
      we_i          => '0',

      -- Output
      pma_o             => open,
      exception_o       => check_pma_exception,
      misaligned_o      => check_pma_misaligned,
      is_cache_access_o => check_is_cache_access,
      is_ext_access_o   => check_is_ext_access,
      is_tcm_access_o   => check_is_tcm_access
    );

  -- Check execute and data permissions at the effective privilege.
  u_pmpchk : pu_riscv_pmpchk
    generic map (
      XLEN    => XLEN,
      PLEN    => PLEN,
      PMP_CNT => PMP_CNT
    )
    port map (
      st_pmpcfg_i  => st_pmpcfg_i,
      st_pmpaddr_i => st_pmpaddr_i,
      st_prv_i     => check_mode,

      instruction_i => check_instruction, -- Implicit PTE reads use data permissions.
      req_i         => check_preq,        -- Memory access request
      adr_i         => check_padr,        -- Physical Memory address (i.e. after translation)
      size_i        => check_psize,       -- Transfer size
      we_i          => '0',               -- Read/Write enable

      exception_o => check_pmp_exception
    );

  -- Share the MMU and register the permission decision on the uncached RV64 path.
  gen_access : if gen_registered_access : XLEN = 64 and ICACHE_SIZE = 0 generate
    -- Retain the permission decision while the bus is stalled.
    signal walk_ready : std_logic;

  begin
    probe_walk <= walk_request and not checking_walk and not walk_ready and not buf_req;
    biu_stb(2) <= walk_request and walk_ready and not walk_denied;

    -- A killed walk cannot authorize a later request.
    p_walk_permission : process (clk_i, rst_ni)
    begin
      if rst_ni = '0' then
        checking_walk  <= '0';
        walk_ready     <= '0';
        walk_pma_error <= '0';
        walk_pmp_error <= '0';
      elsif rising_edge(clk_i) then
        if walk_request = '0' or biu_stb_ack(2) = '1' then
          checking_walk  <= '0';
          walk_ready     <= '0';
          walk_pma_error <= '0';
          walk_pmp_error <= '0';
        else
          checking_walk <= probe_walk;
          if checking_walk = '1' and check_preq = '1' then
            walk_ready     <= '1';
            walk_pma_error <= check_pma_exception;
            walk_pmp_error <= check_pmp_exception;
          end if;
        end if;
      end if;
    end process p_walk_permission;

    -- Data and controls cross the permission boundary on the same edge.
    p_access_payload : process (clk_i)
    begin
      if rising_edge(clk_i) then
        padr  <= check_padr;
        psize <= check_psize;
        plock <= check_plock;
        pprot <= check_pprot;
      end if;
    end process p_access_payload;

    -- Suppress a flushed transfer and never deliver a PTE as a CPU response.
    p_access_valid : process (clk_i, rst_ni)
    begin
      if rst_ni = '0' then
        preq            <= '0';
        misaligned      <= '0';
        pma_exception   <= '0';
        pmp_exception   <= '0';
        is_cache_access <= '0';
        is_tcm_access   <= '0';
        is_ext_access   <= '0';
        pma_misaligned  <= '0';
      elsif rising_edge(clk_i) then
        if flush_i = '1' or checking_walk = '1' or check_preq = '0' then
          preq            <= '0';
          misaligned      <= '0';
          pma_exception   <= '0';
          pmp_exception   <= '0';
          is_cache_access <= '0';
          is_tcm_access   <= '0';
          is_ext_access   <= '0';
          pma_misaligned  <= '0';
        else
          preq            <= check_preq;
          misaligned      <= check_misaligned;
          pma_exception   <= check_pma_exception;
          pmp_exception   <= check_pmp_exception;
          is_cache_access <= check_is_cache_access;
          is_tcm_access   <= check_is_tcm_access;
          is_ext_access   <= check_is_ext_access;
          pma_misaligned  <= check_pma_misaligned;
        end if;
      end if;
    end process p_access_valid;

  else gen_direct_access : generate
    -- Cached and RV32 requests keep their original response latency.
    probe_walk      <= '0';
    checking_walk   <= '0';
    biu_stb(2)      <= walk_request and not walk_denied;
    preq            <= check_preq;
    padr            <= check_padr;
    psize           <= check_psize;
    plock           <= check_plock;
    pprot           <= check_pprot;
    misaligned      <= check_misaligned;
    pma_exception   <= check_pma_exception;
    pmp_exception   <= check_pmp_exception;
    is_cache_access <= check_is_cache_access;
    is_tcm_access   <= check_is_tcm_access;
    is_ext_access   <= check_is_ext_access;
    pma_misaligned  <= check_pma_misaligned;

    -- Independent supervisor read checks for the direct path.
    u_walk_pmp : pu_riscv_pmpchk
      generic map (
        XLEN    => XLEN,
        PLEN    => PLEN,
        PMP_CNT => PMP_CNT
      )
      port map (
        st_pmpcfg_i  => st_pmpcfg_i,
        st_pmpaddr_i => st_pmpaddr_i,
        st_prv_i     => PRV_S,
        -- The PTE itself is data, including during instruction fetch.
        instruction_i => '0',
        req_i         => walk_request,
        adr_i         => walk_pointer,
        size_i        => walk_size,
        we_i          => '0',
        exception_o   => walk_pmp_error
      );

    -- The walker uses the permission result only. It never writes or locks a PTE.
    u_walk_pma : pu_riscv_pmachk
      generic map (
        XLEN    => XLEN,
        PLEN    => PLEN,
        PMA_CNT => PMA_CNT
      )
      port map (
        pma_cfg_i     => pma_cfg_i,
        pma_adr_i     => pma_adr_i,
        misaligned_i  => '0',
        instruction_i => '0',
        req_i         => walk_request,
        adr_i         => walk_pointer,
        size_i        => walk_size,
        lock_i        => '0',
        we_i          => '0',
        exception_o   => walk_pma_error,
        -- Routing and alignment are established by the walker.
        pma_o             => open,
        misaligned_o      => open,
        is_cache_access_o => open,
        is_ext_access_o   => open,
        is_tcm_access_o   => open
      );

  end generate gen_access;

  -- Hookup Cache, TCM, external-interface

  gen_instruction_cache : if gen_cache_enabled : (ICACHE_SIZE > 0) generate
    -- Instantiate Data Cache Core
    u_icache : pu_riscv_icache_core
      generic map (
        XLEN => XLEN,
        PLEN => PLEN,

        PARCEL_SIZE => PARCEL_SIZE,

        ICACHE_SIZE        => ICACHE_SIZE,
        ICACHE_BLOCK_SIZE  => ICACHE_BLOCK_SIZE,
        ICACHE_WAYS        => ICACHE_WAYS,
        ICACHE_REPLACE_ALG => ICACHE_REPLACE_ALG,

        TECHNOLOGY => TECHNOLOGY
      )
      port map (
        -- common signals
        rst_ni => rst_ni,
        clk_i  => clk_i,
        clr_i  => flush_i,

        -- from MMU/PMA
        mem_vreq_i => buf_req,
        mem_preq_i => is_cache_access and not pmp_exception,
        mem_vadr_i => buf_adr,
        mem_padr_i => padr,
        mem_size_i => buf_size,
        mem_lock_i => buf_lock,
        mem_prot_i => buf_prot,
        mem_q_o    => cache_q,
        mem_ack_o  => cache_ack,
        mem_err_o  => cache_err,
        flush_i    => cache_flush_i,
        flushrdy_i => '1',              -- handled by stall_nxt_pc

        -- To BIU
        biu_stb_o     => biu_stb (CACHE),
        biu_stb_ack_i => biu_stb_ack (CACHE),
        biu_d_ack_i   => biu_d_ack (CACHE),
        biu_adri_o    => biu_adri (CACHE),
        biu_adro_i    => biu_adro (CACHE),
        biu_size_o    => biu_size (CACHE),
        biu_type_o    => biu_type (CACHE),
        biu_lock_o    => biu_lock (CACHE),
        biu_prot_o    => biu_prot (CACHE),
        biu_we_o      => biu_we (CACHE),
        biu_d_o       => biu_d (CACHE),
        biu_q_i       => biu_q (CACHE),
        biu_ack_i     => biu_ack (CACHE),
        biu_err_i     => biu_err (CACHE)
      );

  -- Bypass the instruction cache when no cache storage is configured.
  elsif gen_cache_disabled : (ICACHE_SIZE <= 0) generate     -- No cache
    cache_q   <= (others => '0');
    cache_ack <= '0';
    -- Drive every input of the disabled cache port of the BIU multiplexer.
    biu_stb(CACHE)  <= '0';
    biu_adri(CACHE) <= (others => '0');
    biu_size(CACHE) <= (others => '0');
    biu_type(CACHE) <= (others => '0');
    biu_we(CACHE)   <= '0';
    biu_lock(CACHE) <= '0';
    biu_prot(CACHE) <= (others => '0');
    biu_d(CACHE)    <= (others => '0');
    cache_err       <= '0';
  end generate gen_instruction_cache;

  -- Keep the optional response inactive until a TCM is implemented.
  a_no_tcm : assert ITCM_SIZE = 0
    report "ITCM_SIZE must be zero. TCM is not implemented." severity failure;
  tcm_q          <= (others => '0');
  tcm_ack        <= '0';
  ext_access_req <= is_ext_access or is_tcm_access when ICACHE_SIZE > 0 else
                    is_ext_access or is_tcm_access or is_cache_access;

  -- Connect the dext interface.
  u_dext : pu_riscv_dext
    generic map (
      XLEN  => XLEN,
      PLEN  => PLEN, -- Physical address bus size
      DEPTH => 2     -- number of instructions in flight
    )
    port map (
      rst_ni => rst_ni,
      clk_i  => clk_i,
      clr_i  => flush_i,

      mem_req_i     => ext_access_req and not pmp_exception,
      mem_adr_i     => padr,
      mem_size_i    => psize,
      mem_type_i    => SINGLE,
      mem_lock_i    => plock,
      mem_prot_i    => pprot,
      mem_we_i      => '0',
      mem_d_i       => (others => '0'),
      mem_adr_ack_o => ext_access_ack,
      mem_adr_o     => open,
      mem_q_o       => ext_q,
      mem_ack_o     => ext_ack,
      mem_err_o     => ext_err,

      biu_stb_o     => biu_stb (EXT),
      biu_stb_ack_i => biu_stb_ack (EXT),
      biu_adri_o    => biu_adri (EXT),
      biu_adro_i    => biu_adro (EXT),
      biu_size_o    => biu_size (EXT),
      biu_type_o    => biu_type (EXT),
      biu_lock_o    => biu_lock (EXT),
      biu_prot_o    => biu_prot (EXT),
      biu_we_o      => biu_we (EXT),
      biu_d_o       => biu_d (EXT),
      biu_q_i       => biu_q (EXT),
      biu_ack_i     => biu_ack (EXT),
      biu_err_i     => biu_err (EXT)
    );

  -- store virtual addresses for external access
  u_ext_vadr_queue : pu_riscv_ram_queue
    generic map (
      DEPTH                  => 8,
      DBITS                  => XLEN,
      ALMOST_FULL_THRESHOLD  => 4,
      ALMOST_EMPTY_THRESHOLD => 0
    )
    port map (
      rst_ni => rst_ni,
      clk_i  => clk_i,

      clr_i => flush_i,
      ena_i => '1',

      we_i => ext_access_req and not pmp_exception,
      d_i  => buf_adr_dly,

      re_i => ext_ack,
      q_o  => ext_vadr,

      almost_empty_o => open,
      almost_full_o  => open,
      empty_o        => open,
      full_o         => open
    );

  -- stall access requests when full (AXI bus ...)

  -- Hookup BIU mux
  u_pu_riscv_mux : pu_riscv_mux
    generic map (
      XLEN  => XLEN,
      PLEN  => PLEN,
      PORTS => MUX_PORTS
    )
    port map (
      rst_ni => rst_ni,
      clk_i  => clk_i,

      biu_req_i     => biu_stb,     -- access request
      biu_req_ack_o => biu_stb_ack, -- access request acknowledge
      biu_d_ack_o   => biu_d_ack,
      biu_adri_i    => biu_adri,    -- access start address
      biu_adro_o    => biu_adro,    -- transfer addresss
      biu_size_i    => biu_size,    -- access data size
      biu_type_i    => biu_type,    -- access burst type
      biu_lock_i    => biu_lock,    -- access locked access
      biu_prot_i    => biu_prot,    -- access protection bits
      biu_we_i      => biu_we,      -- access write enable
      biu_d_i       => biu_d,       -- access write data
      biu_q_o       => biu_q,       -- access read data
      biu_ack_o     => biu_ack,     -- transfer acknowledge
      biu_err_o     => biu_err,     -- transfer error

      biu_req_o     => biu_stb_o,
      biu_req_ack_i => biu_stb_ack_i,
      biu_d_ack_i   => biu_d_ack_i,
      biu_adri_o    => biu_adri_o,
      biu_adro_i    => biu_adro_i,
      biu_size_o    => biu_size_o,
      biu_type_o    => biu_type_o,
      biu_lock_o    => biu_lock_o,
      biu_prot_o    => biu_prot_o,
      biu_we_o      => biu_we_o,
      biu_d_o       => biu_d_o,
      biu_q_i       => biu_q_i,
      biu_ack_i     => biu_ack_i,
      biu_err_i     => biu_err_i
    );

  -- Results back to CPU
  -- Each fetch requests one 32-bit instruction, even on a wider bus.
  parcel_valid <= (others => '1') when pair_hit = '1' else
                  std_logic_vector(resize(unsigned'(1 downto 0 => ext_ack or cache_ack or tcm_ack or page_fault or
                                                     parcel_queue_d_error), parcel_valid'length));

  -- Instruction Queue
  p_delay_fetch_address : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      if (buf_req = '1') then
        buf_adr_dly <= buf_adr;
      end if;
    end if;
  end process p_delay_fetch_address;

  parcel_queue_d_pc <= buf_adr when page_fault = '1' or walk_access_error = '1' else ext_vadr
                       when ext_ack = '1' else buf_adr_dly;

  -- Select the returning instruction parcel for the fetch queue.
  p_select_parcel : process (cache_ack, cache_q, ext_ack, ext_q, parcel_queue_d_pc, tcm_ack, tcm_q)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Current transfer phase and captured request fields.
    variable state : std_logic_vector(2 downto 0);
  begin
    state := ext_ack & cache_ack & tcm_ack;
    case (state) is
      when "001" =>
        parcel_queue_d_parcel <= std_logic_vector(resize(unsigned(tcm_q), PARCEL_SIZE));
      when "010" =>
        parcel_queue_d_parcel <= cache_q;
      when "100" =>
        -- Align the external data only for an acknowledged return.
        parcel_queue_d_parcel <=
                                 std_logic_vector(resize(
                                                          shift_right(unsigned(ext_q),
                                                                       16 * to_integer(unsigned(
                                                                                                 parcel_queue_d_pc(integer(log2(real(XLEN / 16))) downto 1)))),
                                                          PARCEL_SIZE));
      when others =>
        parcel_queue_d_parcel <= (others => '0');
    end case;
  end process p_select_parcel;

  parcel_queue_d_valid      <= parcel_valid;
  parcel_queue_d_misaligned <= pma_misaligned;
  parcel_queue_d_page_fault <= page_fault;
  parcel_queue_d_error      <= ext_err or cache_err or pma_exception or pmp_exception or walk_access_error;

  -- Instruction queue
  -- Add some extra words for inflight instructions
  we_i_queue <= reduce_or(parcel_valid);
  -- Queue each accepted parcel with its PC and access fault indicators.
  u_parcel_queue : pu_riscv_ram_queue
    generic map (
      DEPTH                  => 4 + 4,
      DBITS                  => XLEN + PARCEL_SIZE + PARCEL_SIZE / 16 + 3,
      ALMOST_FULL_THRESHOLD  => 4,
      ALMOST_EMPTY_THRESHOLD => 0
    )
    port map (
      rst_ni => rst_ni,
      clk_i  => clk_i,

      clr_i => flush_i,
      ena_i => '1',

      we_i => we_i_queue,
      d_i  => parcel_queue_d,

      re_i => re_i_queue,
      q_o  => parcel_queue_q,

      almost_empty_o => open,
      almost_full_o  => parcel_queue_full,
      empty_o        => parcel_queue_empty,
      full_o         => open
    );

  re_i_queue <= not parcel_queue_empty and not stall_i;

  -- CPU signals
  parcel_pc_o    <= parcel_queue_q_pc;
  parcel_o       <= parcel_queue_q_parcel;
  parcel_valid_o <= parcel_queue_q_valid and not (PARCEL_SIZE / 16 - 1 downto 0 => parcel_queue_empty);
  misaligned_o   <= parcel_queue_q_misaligned;
  page_fault_o   <= parcel_queue_q_page_fault;
  err_o          <= parcel_queue_q_error;

end architecture rtl;
