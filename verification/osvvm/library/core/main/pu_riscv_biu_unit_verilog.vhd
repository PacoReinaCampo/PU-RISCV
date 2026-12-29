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
--              pu_riscv_biu Verilog binding                                  --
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
architecture verilog_target of pu_riscv_biu_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_biu is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN                  : integer;
        PLEN                  : integer;
        PC_INIT               : std_logic_vector(XLEN - 1 downto 0);
        HAS_USER              : integer;
        HAS_SUPER             : integer;
        HAS_HYPER             : integer;
        HAS_BPU               : integer;
        HAS_FPU               : integer;
        HAS_MMU               : integer;
        HAS_RVM               : integer;
        HAS_RVA               : integer;
        HAS_RVC               : integer;
        IS_RV32E              : integer;
        MULT_LATENCY          : integer;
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
        MNMIVEC_DEFAULT       : std_logic_vector(XLEN - 1 downto 0);
        MTVEC_DEFAULT         : std_logic_vector(XLEN - 1 downto 0);
        HTVEC_DEFAULT         : std_logic_vector(XLEN - 1 downto 0);
        STVEC_DEFAULT         : std_logic_vector(XLEN - 1 downto 0);
        UTVEC_DEFAULT         : std_logic_vector(XLEN - 1 downto 0);
        JEDEC_BANK            : integer;
        JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0);
        HARTID                : integer;
        PARCEL_SIZE           : integer
      );
      port (
        -- Clock, reset and bus transactions for the selected processor interface.
        hresetn      : in  std_logic;
        hclk         : in  std_logic;
        pma_cfg_i    : in  std_logic_vector(PMA_CNT * 14 - 1 downto 0);
        pma_adr_i    : in  std_logic_vector(PMA_CNT * XLEN - 1 downto 0);
        ibiu_stb     : out std_logic;
        ibiu_stb_ack : in  std_logic;
        ibiu_d_ack   : in  std_logic;
        ibiu_adri    : out std_logic_vector(PLEN-1 downto 0);
        ibiu_adro    : in  std_logic_vector(PLEN-1 downto 0);
        ibiu_size    : out std_logic_vector(2 downto 0);
        ibiu_type    : out std_logic_vector(2 downto 0);
        ibiu_we      : out std_logic;
        ibiu_lock    : out std_logic;
        ibiu_prot    : out std_logic_vector(2 downto 0);
        ibiu_d       : out std_logic_vector(XLEN-1 downto 0);
        ibiu_q       : in  std_logic_vector(XLEN-1 downto 0);
        ibiu_ack     : in  std_logic;
        ibiu_err     : in  std_logic;
        dbiu_stb     : out std_logic;
        dbiu_stb_ack : in  std_logic;
        dbiu_d_ack   : in  std_logic;
        dbiu_adri    : out std_logic_vector(PLEN-1 downto 0);
        dbiu_adro    : in  std_logic_vector(PLEN-1 downto 0);
        dbiu_size    : out std_logic_vector(2 downto 0);
        dbiu_type    : out std_logic_vector(2 downto 0);
        dbiu_we      : out std_logic;
        dbiu_lock    : out std_logic;
        dbiu_prot    : out std_logic_vector(2 downto 0);
        dbiu_d       : out std_logic_vector(XLEN-1 downto 0);
        dbiu_q       : in  std_logic_vector(XLEN-1 downto 0);
        dbiu_ack     : in  std_logic;
        dbiu_err     : in  std_logic;
        ext_nmi      : in  std_logic;
        ext_tint     : in  std_logic;
        ext_sint     : in  std_logic;
        ext_int      : in  std_logic_vector(3 downto 0);
        dbg_stall    : in  std_logic;
        dbg_strb     : in  std_logic;
        dbg_we       : in  std_logic;
        dbg_addr     : in  std_logic_vector(PLEN-1 downto 0);
        dbg_dati     : in  std_logic_vector(XLEN-1 downto 0);
        dbg_dato     : out std_logic_vector(XLEN-1 downto 0);
        dbg_ack      : out std_logic;
        dbg_bp       : out std_logic
      );
    end component pu_riscv_biu;

    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- The interface adapter preserves the component pin order.
    signal packed_pma_cfg_i : std_logic_vector(PMA_CNT * 14 - 1 downto 0);
    signal packed_pma_adr_i : std_logic_vector(PMA_CNT * XLEN - 1 downto 0);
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

    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_biu
      generic map (
        XLEN                  => XLEN,
        PLEN                  => PLEN,
        PC_INIT               => PC_INIT(XLEN - 1 downto 0),
        HAS_USER              => 1,
        HAS_SUPER             => 1,
        HAS_HYPER             => 1,
        HAS_BPU               => 1,
        HAS_FPU               => 1,
        HAS_MMU               => 1,
        HAS_RVM               => 1,
        HAS_RVA               => 1,
        HAS_RVC               => 1,
        IS_RV32E              => 0,
        MULT_LATENCY          => 1,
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
        MNMIVEC_DEFAULT       => MNMIVEC_DEFAULT(XLEN - 1 downto 0),
        MTVEC_DEFAULT         => MTVEC_DEFAULT(XLEN - 1 downto 0),
        HTVEC_DEFAULT         => HTVEC_DEFAULT(XLEN - 1 downto 0),
        STVEC_DEFAULT         => STVEC_DEFAULT(XLEN - 1 downto 0),
        UTVEC_DEFAULT         => UTVEC_DEFAULT(XLEN - 1 downto 0),
        JEDEC_BANK            => JEDEC_BANK,
        JEDEC_MANUFACTURER_ID => JEDEC_MANUFACTURER_ID,
        HARTID                => HARTID,
        PARCEL_SIZE           => PARCEL_SIZE
      )
      port map (
        hresetn      => hreset_n,
        hclk         => hclk,
        pma_cfg_i    => packed_pma_cfg_i,
        pma_adr_i    => packed_pma_adr_i,
        ibiu_stb     => ibiu_stb,
        ibiu_stb_ack => ibiu_stb_ack,
        ibiu_d_ack   => ibiu_d_ack,
        ibiu_adri    => ibiu_adri,
        ibiu_adro    => ibiu_adro,
        ibiu_size    => ibiu_size,
        ibiu_type    => ibiu_type,
        ibiu_we      => ibiu_we,
        ibiu_lock    => ibiu_lock,
        ibiu_prot    => ibiu_prot,
        ibiu_d       => ibiu_d,
        ibiu_q       => ibiu_q,
        ibiu_ack     => ibiu_ack,
        ibiu_err     => ibiu_err,
        dbiu_stb     => dbiu_stb,
        dbiu_stb_ack => dbiu_stb_ack,
        dbiu_d_ack   => dbiu_d_ack,
        dbiu_adri    => dbiu_adri,
        dbiu_adro    => dbiu_adro,
        dbiu_size    => dbiu_size,
        dbiu_type    => dbiu_type,
        dbiu_we      => dbiu_we,
        dbiu_lock    => dbiu_lock,
        dbiu_prot    => dbiu_prot,
        dbiu_d       => dbiu_d,
        dbiu_q       => dbiu_q,
        dbiu_ack     => dbiu_ack,
        dbiu_err     => dbiu_err,
        ext_nmi      => ext_nmi,
        ext_tint     => ext_tint,
        ext_sint     => ext_sint,
        ext_int      => ext_int,
        dbg_stall    => dbg_stall,
        dbg_strb     => dbg_strb,
        dbg_we       => dbg_we,
        dbg_addr     => dbg_addr,
        dbg_dati     => dbg_dati,
        dbg_dato     => dbg_dato,
        dbg_ack      => dbg_ack,
        dbg_bp       => dbg_bp
      );
end architecture verilog_target;
