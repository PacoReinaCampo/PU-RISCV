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
--              Core - Data Memory Access Block                               --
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
  use work.peripheral_biu_vhdl_pkg.all;
  use work.vhdl_pkg.all;

-- Data memory buffering, access checks and cache selection.
entity pu_riscv_dmem_ctrl is
  generic (
    -- Processor word size and interface dimensions.
    XLEN : integer := 64;
    PLEN : integer := 64;

    -- Instruction set feature switches.
    HAS_RVC : std_logic := '1';

    -- Number of physical memory attribute regions.
    PMA_CNT : integer := 4;
    PMP_CNT : integer := 16;

    -- Data cache geometry and replacement policy.
    DCACHE_SIZE        : integer := 64;
    DCACHE_BLOCK_SIZE  : integer := 64;
    DCACHE_WAYS        : integer := 2;
    DCACHE_REPLACE_ALG : integer := 2;
    DTCM_SIZE          : integer := 0;

    -- Implementation technology selection.
    TECHNOLOGY : string := "GENERIC"
  );
  port (
    -- Reset and clock connections.
    rst_ni : in    std_logic;
    clk_i  : in    std_logic;

    -- Configuration
    -- Physical memory attribute configuration.
    pma_cfg_i : std_logic_matrix_t(PMA_CNT - 1 downto 0)(13 downto 0);
    pma_adr_i : std_logic_matrix_t(PMA_CNT - 1 downto 0)(PLEN - 1 downto 0);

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
    vm_context_i  : in    std_logic_vector(XLEN + 4 downto 0) := (others => '0')
  );
end pu_riscv_dmem_ctrl;

-- Route physical requests to the configured data memory interfaces.
architecture rtl of pu_riscv_dmem_ctrl is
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
      -- Reset and clock connections.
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
      -- Processor word size and interface dimensions.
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
      -- Set both address widths and select data access permission checks.
      XLEN        : positive := 64;
      PLEN        : positive := 64;
      INSTRUCTION : natural  := 0
    );
    port (
      -- Submit translations and service the page walker through the physical read port.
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
      -- Processor word size and interface dimensions.
      XLEN : integer := 64;
      PLEN : integer := 64
    );
    port (
      -- Reset and clock connections.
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
      -- Processor word size and interface dimensions.
      XLEN    : integer := 64;
      PLEN    : integer := 64;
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
      -- Processor word size and interface dimensions.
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

  component pu_riscv_dcache_core
    generic (
      -- Processor word size and interface dimensions.
      XLEN : integer := 64;
      PLEN : integer := 64;

      -- Data cache geometry and replacement policy.
      DCACHE_SIZE        : integer := 64;
      DCACHE_BLOCK_SIZE  : integer := 64;
      DCACHE_WAYS        : integer := 2;
      DCACHE_REPLACE_ALG : integer := 0;

      -- Implementation technology selection.
      TECHNOLOGY : string := "GENERIC"
    );
    port (
      -- Reset and clock connections.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      -- CPU side
      mem_vreq_i : in    std_logic;
      mem_preq_i : in    std_logic;
      mem_vadr_i : in    std_logic_vector(XLEN - 1 downto 0);
      mem_padr_i : in    std_logic_vector(PLEN - 1 downto 0);
      mem_size_i : in    std_logic_vector(2 downto 0);
      mem_lock_i : in    std_logic;
      mem_prot_i : in    std_logic_vector(2 downto 0);
      mem_d_i    : in    std_logic_vector(XLEN - 1 downto 0);
      mem_we_i   : in    std_logic;
      mem_q_o    : out   std_logic_vector(XLEN - 1 downto 0);
      mem_ack_o  : out   std_logic;
      mem_err_o  : out   std_logic;
      flush_i    : in    std_logic;
      flushrdy_o : out   std_logic;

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
      -- Processor word size and interface dimensions.
      XLEN  : integer := 64;
      PLEN  : integer := 64; -- Physical address bus size
      DEPTH : integer := 2   -- number of instructions in flight
    );
    port (
      -- Reset and clock connections.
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

  component pu_riscv_mux
    generic (
      -- Processor word size and interface dimensions.
      XLEN  : integer := 64;
      PLEN  : integer := 64;
      PORTS : integer := 2
    );
    port (
      -- Reset and clock connections.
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
  signal queue_d : std_logic_vector(2 * XLEN + 5 - 1 downto 0);
  signal queue_q : std_logic_vector(2 * XLEN + 5 - 1 downto 0);

  -- Buffered request handshake.
  -- Hold unaligned transactions in the queue until all bytes complete.
  signal attributes      : std_logic_vector(13 downto 0);
  signal split_active    : std_logic;
  signal split_probe     : std_logic;
  signal split_issue     : std_logic;
  signal split_write     : std_logic;
  signal split_base      : unsigned(PLEN - 1 downto 0);
  signal split_payload   : unsigned(XLEN - 1 downto 0);
  signal split_data      : unsigned(XLEN - 1 downto 0);
  signal split_prot      : std_logic_vector(2 downto 0);
  signal split_index     : natural range 0 to 7;
  signal split_last      : natural range 0 to 7;
  signal response        : std_logic_vector(XLEN - 1 downto 0);
  signal beat_ack        : std_logic;
  signal split_address   : unsigned(PLEN - 1 downto 0);
  signal lane            : natural range 0 to XLEN / 8 - 1;
  signal store_byte      : unsigned(7 downto 0);
  signal load_byte       : unsigned(7 downto 0);
  signal assembled       : unsigned(XLEN - 1 downto 0);
  signal last_byte       : natural range 0 to 7;
  signal end_offset      : natural range 0 to 4102;
  signal main_memory     : std_logic;
  signal assist          : std_logic;
  signal pass_request    : std_logic;
  signal ext_cancel      : std_logic;
  signal ext_request     : std_logic;
  signal request_valid   : std_logic;
  signal request_address : std_logic_vector(PLEN - 1 downto 0);
  signal request_size    : std_logic_vector(2 downto 0);
  signal request_lock    : std_logic;
  signal request_prot    : std_logic_vector(2 downto 0);
  signal request_write   : std_logic;
  signal request_data    : std_logic_vector(XLEN - 1 downto 0);

  -- Keep the buffered request address and controls together until acceptance.
  signal buf_req  : std_logic;
  signal buf_adr  : std_logic_vector(XLEN - 1 downto 0);
  signal buf_size : std_logic_vector(2 downto 0);
  signal buf_lock : std_logic;
  signal buf_prot : std_logic_vector(2 downto 0);
  signal buf_we   : std_logic;
  signal buf_d    : std_logic_vector(XLEN - 1 downto 0);

  -- Misalignment check
  signal misaligned : std_logic;

  -- MMU signals
  -- Physical memory access signals
  signal preq  : std_logic;
  signal padr  : std_logic_vector(PLEN - 1 downto 0);
  signal psize : std_logic_vector(2 downto 0);
  signal plock : std_logic;
  signal pprot : std_logic_vector(2 downto 0);
  signal pwe   : std_logic;
  signal pd    : std_logic_vector(XLEN - 1 downto 0);

  -- from PMA check
  signal pma_exception   : std_logic;
  signal is_cache_access : std_logic;
  signal is_ext_access   : std_logic;
  signal ext_access_req  : std_logic;
  signal is_tcm_access   : std_logic;

  -- from PMP check
  signal pmp_exception : std_logic;

  -- all exceptions
  signal exception : std_logic;

  -- From Cache Controller Core
  signal cache_q   : std_logic_vector(XLEN - 1 downto 0);
  signal cache_ack : std_logic;
  signal cache_err : std_logic;

  -- From TCM
  signal tcm_q   : std_logic_vector(XLEN - 1 downto 0);
  signal tcm_ack : std_logic;

  -- From IO
  signal ext_q   : std_logic_vector(XLEN - 1 downto 0);
  signal ext_ack : std_logic;
  signal ext_err : std_logic;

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

  -- Memory response and status.
  signal mem_ack        : std_logic;
  signal mem_err        : std_logic;
  signal mem_misaligned : std_logic;
  signal mem_page_fault : std_logic;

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
  signal check_pwe             : std_logic;
  signal check_pd              : std_logic_vector(XLEN - 1 downto 0);
  signal check_attributes      : std_logic_vector(13 downto 0);
  signal probe_request         : std_logic;
  signal probe_address         : std_logic_vector(PLEN - 1 downto 0);
  signal probe_size            : std_logic_vector(2 downto 0);
  signal probe_lock            : std_logic;
  signal probe_write           : std_logic;
  signal check_mode            : std_logic_vector(1 downto 0);
  signal probe_walk            : std_logic;
  signal checking_walk         : std_logic;

begin
  --  //For debugging
  --  int fd;
  --  initial fd = $fopen("memtrace.dat");
  --  logic [XLEN-1:0] adr_dly, d_dly;
  --  logic            we_dly;
  --  int n = 0;
  --  always @(posedge clk_i) begin
  --    if (buf_req) begin
  --      adr_dly <= buf_adr;
  --      d_dly   <= buf_d;
  --      we_dly  <= buf_we;
  --    end
  --    else if (mem_ack_o) begin
  --      n++;
  --      if (we_dly) $fdisplay (fd, "%0d, [%0x] <= %x", n, adr_dly, d_dly);
  --      else        $fdisplay (fd, "%0d, [%0x] == %x", n, adr_dly, mem_q_o);
  --    end
  --  end

  -- Hookup Access Buffer

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Queue Input Data
  queue_d(2 * XLEN + 4 downto XLEN + 5) <= mem_adr_i;
  queue_d(XLEN + 4 downto XLEN + 2)     <= mem_size_i;
  queue_d(XLEN + 1)                     <= mem_lock_i;
  queue_d(XLEN)                         <= mem_we_i;
  queue_d(XLEN - 1 downto 0)            <= mem_d_i;

  -- Connect the membuf interface.
  u_membuf : pu_riscv_membuf
    generic map (
      DEPTH => 2,
      DBITS => 2 * XLEN + 5
    )
    port map (
      rst_ni => rst_ni,
      clk_i  => clk_i,

      clr_i => exception,
      ena_i => '1',

      req_i => mem_req_i,
      d_i   => queue_d,

      req_o => raw_req,
      q_o   => raw_data,
      ack_i => mem_ack,

      empty_o => open,
      full_o  => open
    );

  buf_adr  <= queue_q(2 * XLEN + 4 downto XLEN + 5);
  buf_size <= queue_q(XLEN + 4 downto XLEN + 2);
  buf_lock <= queue_q(XLEN + 1);
  buf_we   <= queue_q(XLEN);
  buf_d    <= queue_q(XLEN - 1 downto 0);
  buf_prot <= (PROT_DATA or PROT_USER) when access_mode = PRV_U else
              (PROT_DATA or PROT_PRIVILEGED);

  -- Hookup misalignment check
  queue_q     <= translated_data;
  access_mode <= vm_context_i(3 downto 2) when vm_context_i(4) = '1' else st_prv_i;

  -- Software manages the accessed and dirty bits through page faults.
  biu_adri(2) <= walk_pointer;
  walk_data   <= biu_q(2);
  walk_clear  <= mem_misaligned or mem_err;
  -- Translate a data request using the effective privilege mode.
  u_page_walk : pu_riscv_page_walk
    generic map (
      XLEN        => XLEN,
      PLEN        => PLEN,
      INSTRUCTION => 0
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

  -- Never split device, locked, unsupported-width or cross-page operations.
  -- Probe every byte first to exclude overlapping IO mappings before issuing
  -- any bus request. PMP and PMA checks stay active for each actual transfer.
  -- Derive the byte lane from the same address as the request. On the first
  -- beat split_active and split_base change together in a single delta cycle.
  p_split_address : process (all)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Compute the address and byte lane from one snapshot of the split access.
    variable byte_address : unsigned(PLEN - 1 downto 0);
  begin
    byte_address  := split_base + split_index;
    split_address <= byte_address;
    lane          <= 0;
    if split_active = '1' then
      lane <= to_integer(byte_address(2 downto 0)) mod (XLEN / 8);
    end if;
  end process p_split_address;

  store_byte <= resize(shift_right(split_payload, 8 * split_index), 8);
  load_byte  <= resize(shift_right(unsigned(response), 8 * lane), 8);
  assembled  <= split_data or shift_left(resize(load_byte, XLEN), 8 * split_index);
  -- Decode supported sizes once for both the page check and the byte loop.
  with psize select last_byte <=
    1 when HWORD,
    3 when WORD,
    7 when DWORD,
    0 when others;
  end_offset      <= to_integer(unsigned(padr(11 downto 0))) + last_byte when preq = '1' else 0;
  main_memory     <= to_stdlogic(attributes(13 downto 12) = MEM_TYPE_MAIN);
  assist          <= preq and misaligned and main_memory and not plock and
                     to_stdlogic(end_offset < 4096 and (psize = HWORD or psize = WORD or
                                                         (XLEN = 64 and psize = DWORD)));
  pass_request    <= not misaligned and not split_probe and not exception;
  request_valid   <= split_issue when split_active = '1' else buf_req;
  request_address <= std_logic_vector(split_address) when split_active = '1' else translated_address;
  request_size    <= BYTE when split_active = '1' else buf_size;
  request_lock    <= '0' when split_active = '1' else buf_lock;
  request_prot    <= split_prot when split_active = '1' else buf_prot;
  request_write   <= split_write when split_active = '1' else buf_we;
  request_data    <= std_logic_vector(shift_left(resize(store_byte, XLEN), 8 * lane))
                     when split_active = '1' else buf_d;

  mem_misaligned <= (misaligned and not assist) or (split_active and preq and not main_memory);
  beat_ack       <= ext_ack or cache_ack or tcm_ack;
  mem_ack        <= beat_ack and (not split_active or to_stdlogic(split_index = split_last));
  mem_q_o        <= std_logic_vector(assembled) when split_active = '1' else response;

  -- Byte requests reuse the translated physical pipeline. No partial result
  -- is returned if a protection fault or bus error aborts the sequence.
  p_split_access : process (clk_i, rst_ni)
  begin
    if rst_ni = '0' then
      split_active <= '0';
      split_probe  <= '0';
      split_issue  <= '0';
      split_index  <= 0;
    elsif rising_edge(clk_i) then
      split_issue <= '0';
      if exception = '1' then
        split_active <= '0';
        split_probe  <= '0';
      elsif assist = '1' then
        split_active  <= '1';
        split_probe   <= '1';
        split_issue   <= '1';
        split_base    <= unsigned(padr);
        split_last    <= last_byte;
        split_index   <= 0;
        split_write   <= pwe;
        split_payload <= unsigned(pd);
        split_prot    <= pprot;
        split_data    <= (others => '0');
      elsif split_active = '1' and ((split_probe = '1' and preq = '1') or beat_ack = '1') then
        if split_probe = '0' then
          split_data <= assembled;
        end if;
        if split_index /= split_last then
          split_issue <= '1';
          split_index <= split_index + 1;
        elsif split_probe = '1' then
          split_probe <= '0';
          split_issue <= '1';
          split_index <= 0;
        else
          split_active <= '0';
        end if;
      end if;
    end if;
  end process p_split_access;

  -- The uncached RV64 path multiplexes PTE probes onto the MMU input.
  probe_request <= request_valid or probe_walk;
  probe_address <= walk_pointer when probe_walk = '1' else request_address;
  probe_size    <= walk_size when probe_walk = '1' else request_size;
  probe_lock    <= not probe_walk and request_lock;
  check_mode    <= PRV_S when checking_walk = '1' else access_mode;
  probe_write   <= not probe_walk and request_write;

  -- Classify the data request before selecting a transfer or a fault.
  u_misaligned : pu_riscv_memmisaligned
    generic map (
      XLEN    => XLEN,
      HAS_RVC => HAS_RVC
    )
    port map (
      clk_i         => clk_i,
      instruction_i => '0',             -- data cache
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
      clr_i  => exception,

      vreq_i  => probe_request,
      vadr_i  => probe_address,
      vsize_i => probe_size,
      vlock_i => probe_lock,
      vprot_i => request_prot,
      vwe_i   => probe_write,
      vd_i    => request_data,

      preq_o  => check_preq,
      padr_o  => check_padr,
      psize_o => check_psize,
      plock_o => check_plock,
      pprot_o => check_pprot,
      pwe_o   => check_pwe,
      pd_o    => check_pd,
      pq_i    => (others => '0'),
      pack_i  => '0',

      page_fault_o => open
    );

  mem_page_fault   <= translation_fault;
  mem_page_fault_o <= mem_page_fault;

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
      instruction_i => '0',             -- Data access
      req_i         => check_preq,
      adr_i         => check_padr,
      size_i        => check_psize,
      lock_i        => check_plock,
      we_i          => check_pwe,

      -- Output
      pma_o             => check_attributes,
      exception_o       => check_pma_exception,
      misaligned_o      => open,
      is_cache_access_o => check_is_cache_access,
      is_ext_access_o   => check_is_ext_access,
      is_tcm_access_o   => check_is_tcm_access
    );

  mem_misaligned_o <= mem_misaligned;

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

      instruction_i => '0',         -- This is a data access
      req_i         => check_preq,  -- Memory access request
      adr_i         => check_padr,  -- Physical Memory address (i.e. after translation)
      size_i        => check_psize, -- Transfer size
      we_i          => check_pwe,   -- Read/Write enable

      exception_o => check_pmp_exception
    );

  -- Share the MMU and register the permission decision on the uncached RV64 path.
  gen_access : if gen_registered_access : XLEN = 64 and DCACHE_SIZE = 0 generate
    -- Retain the permission decision while the bus is stalled.
    signal walk_ready : std_logic;

  begin
    probe_walk <= walk_request and not checking_walk and not walk_ready and not request_valid;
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
        padr       <= check_padr;
        psize      <= check_psize;
        plock      <= check_plock;
        pprot      <= check_pprot;
        pwe        <= check_pwe;
        pd         <= check_pd;
        attributes <= check_attributes;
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
      elsif rising_edge(clk_i) then
        if exception = '1' or checking_walk = '1' or check_preq = '0' then
          preq            <= '0';
          misaligned      <= '0';
          pma_exception   <= '0';
          pmp_exception   <= '0';
          is_cache_access <= '0';
          is_tcm_access   <= '0';
          is_ext_access   <= '0';
        else
          preq            <= check_preq;
          misaligned      <= check_misaligned;
          pma_exception   <= check_pma_exception;
          pmp_exception   <= check_pmp_exception;
          is_cache_access <= check_is_cache_access;
          is_tcm_access   <= check_is_tcm_access;
          is_ext_access   <= check_is_ext_access;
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
    pwe             <= check_pwe;
    pd              <= check_pd;
    attributes      <= check_attributes;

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
  gen_data_cache : if gen_with_cache : (DCACHE_SIZE > 0) generate
    -- Instantiate Data Cache Core
    u_dcache : pu_riscv_dcache_core
      generic map (
        XLEN => XLEN,
        PLEN => PLEN,

        DCACHE_SIZE        => DCACHE_SIZE,
        DCACHE_BLOCK_SIZE  => DCACHE_BLOCK_SIZE,
        DCACHE_WAYS        => DCACHE_WAYS,
        DCACHE_REPLACE_ALG => DCACHE_REPLACE_ALG,

        TECHNOLOGY => TECHNOLOGY
      )
      port map (
        -- common signals
        rst_ni => rst_ni,
        clk_i  => clk_i,

        -- from MMU/PMA
        mem_vreq_i => request_valid,
        mem_preq_i => is_cache_access and pass_request,
        mem_vadr_i => buf_adr,
        mem_padr_i => padr,
        mem_size_i => request_size,
        mem_lock_i => request_lock,
        mem_prot_i => request_prot,
        mem_we_i   => request_write,
        mem_d_i    => request_data,
        mem_q_o    => cache_q,
        mem_ack_o  => cache_ack,
        mem_err_o  => cache_err,
        flush_i    => cache_flush_i,
        flushrdy_o => dcflush_rdy_o,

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

  -- Bypass the data cache when no cache storage is configured.
  elsif gen_without_cache : (DCACHE_SIZE <= 0) generate     -- No cache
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
    dcflush_rdy_o   <= '1';
  end generate gen_data_cache;

  -- Keep the optional response inactive until a TCM is implemented.
  a_no_tcm : assert DTCM_SIZE = 0
    report "DTCM_SIZE must be zero. TCM is not implemented." severity failure;
  tcm_q          <= (others => '0');
  tcm_ack        <= '0';
  ext_access_req <= is_ext_access or is_tcm_access when DCACHE_SIZE > 0 else
                    is_ext_access or is_tcm_access or is_cache_access;

  -- A translation fault never advances to the registered physical request.
  -- Only upstream faults can cancel that request. Feeding the external
  -- response back into its own strobe or clear would form a logic loop.
  ext_cancel  <= mem_misaligned or pma_exception or pmp_exception or cache_err or walk_access_error;
  ext_request <= ext_access_req and not misaligned and not split_probe and not ext_cancel;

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
      clr_i  => ext_cancel,

      mem_req_i     => ext_request,
      mem_adr_i     => padr,
      mem_size_i    => psize,
      mem_type_i    => SINGLE,
      mem_lock_i    => plock,
      mem_prot_i    => pprot,
      mem_we_i      => pwe,
      mem_d_i       => pd,
      mem_adr_ack_o => open,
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

  mem_err <= ext_err or cache_err or pma_exception or pmp_exception or walk_access_error;

  mem_ack_o <= mem_ack;
  mem_err_o <= mem_err;

  -- Select memory response.
  response <= cache_q when cache_ack = '1' else tcm_q when tcm_ack = '1' else ext_q;

  -- All exceptions
  exception <= mem_misaligned or mem_err or mem_page_fault;
end rtl;
