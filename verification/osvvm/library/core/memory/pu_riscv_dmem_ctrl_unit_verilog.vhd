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
--              pu_riscv_dmem_ctrl Verilog binding                            --
--              OSVVM                                                         --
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
use work.vhdl_pkg.std_logic_matrix;

-- Bind the VERILOG implementation and verify the build selection.
architecture verilog_target of pu_riscv_dmem_ctrl_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_dmem_ctrl is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN               : integer;
        PLEN               : integer;
        HAS_RVC            : integer;
        PMA_CNT            : integer;
        PMP_CNT            : integer;
        DCACHE_SIZE        : integer;
        DCACHE_BLOCK_SIZE  : integer;
        DCACHE_WAYS        : integer;
        DCACHE_REPLACE_ALG : integer;
        DTCM_SIZE          : integer;
        TECHNOLOGY         : string
      );
      port (
        -- Clock, reset and component signals used by the directed scenario.
        rst_ni           : in  std_logic;
        clk_i            : in  std_logic;
        pma_cfg_i        : in  std_logic_vector(PMA_CNT * 14 - 1 downto 0);
        pma_adr_i        : in  std_logic_vector(PMA_CNT * XLEN - 1 downto 0);
        mem_req_i        : in  std_logic;
        mem_adr_i        : in  std_logic_vector(XLEN-1 downto 0);
        mem_size_i       : in  std_logic_vector(2 downto 0);
        mem_lock_i       : in  std_logic;
        mem_we_i         : in  std_logic;
        mem_d_i          : in  std_logic_vector(XLEN-1 downto 0);
        mem_q_o          : out std_logic_vector(XLEN-1 downto 0);
        mem_ack_o        : out std_logic;
        mem_err_o        : out std_logic;
        mem_misaligned_o : out std_logic;
        mem_page_fault_o : out std_logic;
        cache_flush_i    : in  std_logic;
        dcflush_rdy_o    : out std_logic;
        st_pmpcfg_i      : in  std_logic_vector(PMP_CNT * 8 - 1 downto 0);
        st_pmpaddr_i     : in  std_logic_vector(PMP_CNT * XLEN - 1 downto 0);
        st_prv_i         : in  std_logic_vector(1 downto 0);
        biu_stb_o        : out std_logic;
        biu_stb_ack_i    : in  std_logic;
        biu_d_ack_i      : in  std_logic;
        biu_adri_o       : out std_logic_vector(PLEN-1 downto 0);
        biu_adro_i       : in  std_logic_vector(PLEN-1 downto 0);
        biu_size_o       : out std_logic_vector(2 downto 0);
        biu_type_o       : out std_logic_vector(2 downto 0);
        biu_we_o         : out std_logic;
        biu_lock_o       : out std_logic;
        biu_prot_o       : out std_logic_vector(2 downto 0);
        biu_d_o          : out std_logic_vector(XLEN-1 downto 0);
        biu_q_i          : in  std_logic_vector(XLEN-1 downto 0);
        biu_ack_i        : in  std_logic;
        vm_context_i : in  std_logic_vector(XLEN+4 downto 0);
        biu_err_i : in  std_logic
      );
    end component pu_riscv_dmem_ctrl;

    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- The interface adapter preserves the component pin order.
    signal packed_pma_cfg_i    : std_logic_vector(PMA_CNT * 14 - 1 downto 0);
    signal packed_pma_adr_i    : std_logic_vector(PMA_CNT * XLEN - 1 downto 0);
    signal packed_st_pmpcfg_i  : std_logic_vector(PMP_CNT * 8 - 1 downto 0);
    signal packed_st_pmpaddr_i : std_logic_vector(PMP_CNT * XLEN - 1 downto 0);
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Preserve the least significant lane at array index zero.
    gen_pma_cfg_i : for lane in pma_cfg_i'range generate
      packed_pma_cfg_i((lane + 1) * 14 - 1 downto lane * 14) <= pma_cfg_i(lane);
    end generate gen_pma_cfg_i;

    -- Preserve the least significant lane at array index zero.
    gen_pma_adr_i : for lane in pma_adr_i'range generate
      packed_pma_adr_i((lane + 1) * XLEN - 1 downto lane * XLEN) <= pma_adr_i(lane);
    end generate gen_pma_adr_i;

    -- Preserve the least significant lane at array index zero.
    gen_st_pmpcfg_i : for lane in st_pmpcfg_i'range generate
      packed_st_pmpcfg_i((lane + 1) * 8 - 1 downto lane * 8) <= st_pmpcfg_i(lane);
    end generate gen_st_pmpcfg_i;

    -- Preserve the least significant lane at array index zero.
    gen_st_pmpaddr_i : for lane in st_pmpaddr_i'range generate
      packed_st_pmpaddr_i((lane + 1) * XLEN - 1 downto lane * XLEN) <= st_pmpaddr_i(lane);
    end generate gen_st_pmpaddr_i;

    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_dmem_ctrl
      generic map (
        XLEN               => XLEN,
        PLEN               => PLEN,
        HAS_RVC            => 1,
        PMA_CNT            => PMA_CNT,
        PMP_CNT            => PMP_CNT,
        DCACHE_SIZE        => DCACHE_SIZE,
        DCACHE_BLOCK_SIZE  => DCACHE_BLOCK_SIZE,
        DCACHE_WAYS        => DCACHE_WAYS,
        DCACHE_REPLACE_ALG => DCACHE_REPLACE_ALG,
        DTCM_SIZE          => DTCM_SIZE,
        TECHNOLOGY         => TECHNOLOGY
      )
      port map (
        rst_ni           => rst_ni,
        clk_i            => clk_i,
        pma_cfg_i        => packed_pma_cfg_i,
        pma_adr_i        => packed_pma_adr_i,
        mem_req_i        => mem_req_i,
        mem_adr_i        => mem_adr_i,
        mem_size_i       => mem_size_i,
        mem_lock_i       => mem_lock_i,
        mem_we_i         => mem_we_i,
        mem_d_i          => mem_d_i,
        mem_q_o          => mem_q_o,
        mem_ack_o        => mem_ack_o,
        mem_err_o        => mem_err_o,
        mem_misaligned_o => mem_misaligned_o,
        mem_page_fault_o => mem_page_fault_o,
        cache_flush_i    => cache_flush_i,
        dcflush_rdy_o    => dcflush_rdy_o,
        st_pmpcfg_i      => packed_st_pmpcfg_i,
        st_pmpaddr_i     => packed_st_pmpaddr_i,
        st_prv_i         => st_prv_i,
        biu_stb_o        => biu_stb_o,
        biu_stb_ack_i    => biu_stb_ack_i,
        biu_d_ack_i      => biu_d_ack_i,
        biu_adri_o       => biu_adri_o,
        biu_adro_i       => biu_adro_i,
        biu_size_o       => biu_size_o,
        biu_type_o       => biu_type_o,
        biu_we_o         => biu_we_o,
        biu_lock_o       => biu_lock_o,
        biu_prot_o       => biu_prot_o,
        biu_d_o          => biu_d_o,
        biu_q_i          => biu_q_i,
        biu_ack_i        => biu_ack_i,
        vm_context_i => (others => '0'),
        biu_err_i => biu_err_i
      );
end architecture verilog_target;
