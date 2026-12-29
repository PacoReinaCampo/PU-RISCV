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
--              pu_riscv_biu VHDL binding                                     --
--              VHDL types                                                    --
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

-- Bind the VHDL implementation and verify the build selection.
architecture vhdl_target of pu_riscv_biu_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_biu is
      generic (
        -- Match the processor parameters used by the local BIU instance.
        XLEN                  : integer;
        PLEN                  : integer;
        PC_INIT               : std_logic_vector(63 downto 0);
        HAS_USER              : std_logic;
        HAS_SUPER             : std_logic;
        HAS_HYPER             : std_logic;
        HAS_BPU               : std_logic;
        HAS_FPU               : std_logic;
        HAS_MMU               : std_logic;
        HAS_RVM               : std_logic;
        HAS_RVA               : std_logic;
        HAS_RVC               : std_logic;
        IS_RV32E              : std_logic;
        MULT_LATENCY          : std_logic;
        BREAKPOINTS           : integer;
        PMA_CNT               : integer;
        PMP_CNT               : integer;
        BP_GLOBAL_BITS        : integer;
        BP_LOCAL_BITS         : integer;
        BP_LOCAL_BITS_LSB     : integer;
        ICACHE_SIZE           : integer;
        ICACHE_BLOCK_SIZE     : integer;
        ICACHE_WAYS           : integer;
        ICACHE_REPLACE_ALG    : integer;
        ITCM_SIZE             : integer;
        DCACHE_SIZE           : integer;
        DCACHE_BLOCK_SIZE     : integer;
        DCACHE_WAYS           : integer;
        DCACHE_REPLACE_ALG    : integer;
        DTCM_SIZE             : integer;
        WRITEBUFFER_SIZE      : integer;
        TECHNOLOGY            : string;
        MNMIVEC_DEFAULT       : std_logic_vector(63 downto 0);
        MTVEC_DEFAULT         : std_logic_vector(63 downto 0);
        HTVEC_DEFAULT         : std_logic_vector(63 downto 0);
        STVEC_DEFAULT         : std_logic_vector(63 downto 0);
        UTVEC_DEFAULT         : std_logic_vector(63 downto 0);
        JEDEC_BANK            : integer;
        JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0);
        HARTID                : integer;
        PARCEL_SIZE           : integer
      );
      port (
        -- Drive AHB reset and clock and observe address and data phases.
        hresetn       : in  std_logic;
        hclk          : in  std_logic;
        pma_cfg_i     : std_logic_matrix(PMA_CNT-1 downto 0)(13 downto 0);
        pma_adr_i     : std_logic_matrix(PMA_CNT-1 downto 0)(PLEN-1 downto 0);
        ins_hsel      : out std_logic;
        ins_haddr     : out std_logic_vector(PLEN-1 downto 0);
        ins_hwdata    : out std_logic_vector(XLEN-1 downto 0);
        ins_hrdata    : in  std_logic_vector(XLEN-1 downto 0);
        ins_hwrite    : out std_logic;
        ins_hsize     : out std_logic_vector(2 downto 0);
        ins_hburst    : out std_logic_vector(2 downto 0);
        ins_hprot     : out std_logic_vector(3 downto 0);
        ins_htrans    : out std_logic_vector(1 downto 0);
        ins_hmastlock : out std_logic;
        ins_hready    : in  std_logic;
        ins_hresp     : in  std_logic;
        dat_hsel      : out std_logic;
        dat_haddr     : out std_logic_vector(PLEN-1 downto 0);
        dat_hwdata    : out std_logic_vector(XLEN-1 downto 0);
        dat_hrdata    : in  std_logic_vector(XLEN-1 downto 0);
        dat_hwrite    : out std_logic;
        dat_hsize     : out std_logic_vector(2 downto 0);
        dat_hburst    : out std_logic_vector(2 downto 0);
        dat_hprot     : out std_logic_vector(3 downto 0);
        dat_htrans    : out std_logic_vector(1 downto 0);
        dat_hmastlock : out std_logic;
        dat_hready    : in  std_logic;
        dat_hresp     : in  std_logic;
        ext_nmi       : in  std_logic;
        ext_tint      : in  std_logic;
        ext_sint      : in  std_logic;
        ext_int       : in  std_logic_vector(3 downto 0);
        dbg_stall     : in  std_logic;
        dbg_strb      : in  std_logic;
        dbg_we        : in  std_logic;
        dbg_addr      : in  std_logic_vector(PLEN-1 downto 0);
        dbg_dati      : in  std_logic_vector(XLEN-1 downto 0);
        dbg_dato      : out std_logic_vector(XLEN-1 downto 0);
        dbg_ack       : out std_logic;
        dbg_bp        : out std_logic
      );
    end component pu_riscv_biu;

    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- The interface adapter preserves the component pin order.
    -- An address phase must select its target throughout the sampled transfer.
    signal ins_selected : std_logic;
    signal dat_selected : std_logic;
    signal ins_transfer : std_logic_vector(1 downto 0);
    signal dat_transfer : std_logic_vector(1 downto 0);
    -- Recover the three BIU protection attributes from the four AHB bits.
    signal ins_attributes : std_logic_vector(3 downto 0);
    signal dat_attributes : std_logic_vector(3 downto 0);
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    ibiu_prot <= ins_attributes(3) & ins_attributes(1 downto 0);
    dbiu_prot <= dat_attributes(3) & dat_attributes(1 downto 0);
    assert RTL_VHDL report "Wrong RTL selected" severity failure;
    -- SEQ beats continue the same BIU request. Count only its NONSEQ address.
    ibiu_stb <= ins_transfer(1) and not ins_transfer(0);
    dbiu_stb <= dat_transfer(1);
    -- Require a selected slave for every active instruction or data phase.
    p_check_select : process (hclk)
    begin
      if rising_edge(hclk) and hreset_n = '1' then
        assert ins_transfer(1) /= '1' or ins_selected = '1'
          report "Instruction transfer without select" severity failure;
        assert dat_transfer(1) /= '1' or dat_selected = '1'
          report "Data transfer without select" severity failure;
      end if;
    end process p_check_select;
    -- Observe AHB responses through the native BIU implementation.
    u_dut : pu_riscv_biu
      generic map (
        XLEN                  => XLEN,
        PLEN                  => PLEN,
        PC_INIT               => PC_INIT,
        HAS_USER              => HAS_USER,
        HAS_SUPER             => HAS_SUPER,
        HAS_HYPER             => HAS_HYPER,
        HAS_BPU               => HAS_BPU,
        HAS_FPU               => HAS_FPU,
        HAS_MMU               => HAS_MMU,
        HAS_RVM               => HAS_RVM,
        HAS_RVA               => HAS_RVA,
        HAS_RVC               => HAS_RVC,
        IS_RV32E              => IS_RV32E,
        MULT_LATENCY          => MULT_LATENCY,
        BREAKPOINTS           => BREAKPOINTS,
        PMA_CNT               => PMA_CNT,
        PMP_CNT               => PMP_CNT,
        BP_GLOBAL_BITS        => BP_GLOBAL_BITS,
        BP_LOCAL_BITS         => BP_LOCAL_BITS,
        BP_LOCAL_BITS_LSB     => BP_LOCAL_BITS_LSB,
        ICACHE_SIZE           => ICACHE_SIZE,
        ICACHE_BLOCK_SIZE     => ICACHE_BLOCK_SIZE,
        ICACHE_WAYS           => ICACHE_WAYS,
        ICACHE_REPLACE_ALG    => ICACHE_REPLACE_ALG,
        ITCM_SIZE             => ITCM_SIZE,
        DCACHE_SIZE           => DCACHE_SIZE,
        DCACHE_BLOCK_SIZE     => DCACHE_BLOCK_SIZE,
        DCACHE_WAYS           => DCACHE_WAYS,
        DCACHE_REPLACE_ALG    => DCACHE_REPLACE_ALG,
        DTCM_SIZE             => DTCM_SIZE,
        WRITEBUFFER_SIZE      => WRITEBUFFER_SIZE,
        TECHNOLOGY            => TECHNOLOGY,
        MNMIVEC_DEFAULT       => MNMIVEC_DEFAULT,
        MTVEC_DEFAULT         => MTVEC_DEFAULT,
        HTVEC_DEFAULT         => HTVEC_DEFAULT,
        STVEC_DEFAULT         => STVEC_DEFAULT,
        UTVEC_DEFAULT         => UTVEC_DEFAULT,
        JEDEC_BANK            => JEDEC_BANK,
        JEDEC_MANUFACTURER_ID => JEDEC_MANUFACTURER_ID,
        HARTID                => HARTID,
        PARCEL_SIZE           => PARCEL_SIZE
      )
      port map (
        hresetn       => hreset_n,
        hclk          => hclk,
        pma_cfg_i     => pma_cfg_i,
        pma_adr_i     => pma_adr_i,
        ins_hsel      => ins_selected,
        ins_haddr     => ibiu_adri,
        ins_hwdata    => ibiu_d,
        ins_hrdata    => ibiu_q,
        ins_hwrite    => ibiu_we,
        ins_hsize     => ibiu_size,
        ins_hburst    => ibiu_type,
        ins_hprot     => ins_attributes,
        ins_htrans    => ins_transfer,
        ins_hmastlock => ibiu_lock,
        ins_hready    => ibiu_stb_ack,
        ins_hresp     => ibiu_err,
        dat_hsel      => dat_selected,
        dat_haddr     => dbiu_adri,
        dat_hwdata    => dbiu_d,
        dat_hrdata    => dbiu_q,
        dat_hwrite    => dbiu_we,
        dat_hsize     => dbiu_size,
        dat_hburst    => dbiu_type,
        dat_hprot     => dat_attributes,
        dat_htrans    => dat_transfer,
        dat_hmastlock => dbiu_lock,
        dat_hready    => dbiu_stb_ack,
        dat_hresp     => dbiu_err,
        ext_nmi       => ext_nmi,
        ext_tint      => ext_tint,
        ext_sint      => ext_sint,
        ext_int       => ext_int,
        dbg_stall     => dbg_stall,
        dbg_strb      => dbg_strb,
        dbg_we        => dbg_we,
        dbg_addr      => dbg_addr,
        dbg_dati      => dbg_dati,
        dbg_dato      => dbg_dato,
        dbg_ack       => dbg_ack,
        dbg_bp        => dbg_bp
      );
end architecture vhdl_target;
