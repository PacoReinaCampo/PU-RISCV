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
--              pu_riscv_core Verilog binding                                 --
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
architecture verilog_target of pu_riscv_core_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_core is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN                  : integer;
        PLEN                  : integer;
        ILEN                  : integer;
        EXCEPTION_SIZE        : integer;
        PC_INIT               : std_logic_vector(XLEN - 1 downto 0);
        HAS_USER              : integer;
        HAS_SUPER             : integer;
        HAS_HYPER             : integer;
        HAS_BPU               : integer;
        HAS_FPU               : integer;
        HAS_MMU               : integer;
        HAS_RVA               : integer;
        HAS_RVM               : integer;
        HAS_RVC               : integer;
        IS_RV32E              : integer;
        MULT_LATENCY          : integer;
        BREAKPOINTS           : integer;
        PMA_CNT               : integer;
        PMP_CNT               : integer;
        BP_GLOBAL_BITS        : integer;
        BP_LOCAL_BITS         : integer;
        BP_LOCAL_BITS_LSB     : integer;
        DU_ADDR_SIZE          : integer;
        MAX_BREAKPOINTS       : integer;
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
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn                 : in  std_logic;
        clk                  : in  std_logic;
        if_stall_nxt_pc      : in  std_logic;
        if_nxt_pc            : out std_logic_vector(XLEN-1 downto 0);
        if_stall             : out std_logic;
        if_flush             : out std_logic;
        if_parcel            : in  std_logic_vector(PARCEL_SIZE-1 downto 0);
        if_parcel_pc         : in  std_logic_vector(XLEN-1 downto 0);
        if_parcel_valid      : in  std_logic_vector(PARCEL_SIZE/16-1 downto 0);
        if_parcel_misaligned : in  std_logic;
        if_parcel_error      : in std_logic;
        if_parcel_page_fault : in  std_logic;
        dmem_adr             : out std_logic_vector(XLEN-1 downto 0);
        dmem_d               : out std_logic_vector(XLEN-1 downto 0);
        dmem_q               : in  std_logic_vector(XLEN-1 downto 0);
        dmem_we              : out std_logic;
        dmem_size            : out std_logic_vector(2 downto 0);
        dmem_req             : out std_logic;
        dmem_ack             : in  std_logic;
        dmem_err             : in  std_logic;
        dmem_misaligned      : in  std_logic;
        dmem_page_fault      : in  std_logic;
        st_prv               : out std_logic_vector(1 downto 0);
        st_pmpcfg            : out std_logic_vector(PMP_CNT * 8 - 1 downto 0);
        st_pmpaddr           : out std_logic_vector(PMP_CNT * XLEN - 1 downto 0);
        bu_cacheflush        : out std_logic;
        ext_nmi              : in  std_logic;
        ext_tint             : in  std_logic;
        ext_sint             : in  std_logic;
        ext_int              : in  std_logic_vector(3 downto 0);
        dbg_stall            : in  std_logic;
        dbg_strb             : in  std_logic;
        dbg_we               : in  std_logic;
        dbg_addr             : in  std_logic_vector(PLEN-1 downto 0);
        dbg_dati             : in  std_logic_vector(XLEN-1 downto 0);
        dbg_dato             : out std_logic_vector(XLEN-1 downto 0);
        dbg_ack              : out std_logic;
        dbg_bp               : out std_logic
      );
    end component pu_riscv_core;

    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- The interface adapter preserves the component pin order.
    signal packed_st_pmpcfg  : std_logic_vector(PMP_CNT * 8 - 1 downto 0);
    signal packed_st_pmpaddr : std_logic_vector(PMP_CNT * XLEN - 1 downto 0);
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Preserve the least significant lane at array index zero.
    gen_st_pmpcfg : for lane in st_pmpcfg'range generate
      st_pmpcfg(lane) <= packed_st_pmpcfg((lane + 1) * 8 - 1 downto lane * 8);
    end generate gen_st_pmpcfg;

    -- Preserve the least significant lane at array index zero.
    gen_st_pmpaddr : for lane in st_pmpaddr'range generate
      st_pmpaddr(lane) <= packed_st_pmpaddr((lane + 1) * XLEN - 1 downto lane * XLEN);
    end generate gen_st_pmpaddr;

    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_core
      generic map (
        XLEN                  => XLEN,
        PLEN                  => PLEN,
        ILEN                  => ILEN,
        EXCEPTION_SIZE        => EXCEPTION_SIZE,
        PC_INIT               => PC_INIT(XLEN - 1 downto 0),
        HAS_USER              => 1,
        HAS_SUPER             => 1,
        HAS_HYPER             => 1,
        HAS_BPU               => 1,
        HAS_FPU               => 1,
        HAS_MMU               => 1,
        HAS_RVA               => 1,
        HAS_RVM               => 1,
        HAS_RVC               => 1,
        IS_RV32E              => 1,
        MULT_LATENCY          => 1,
        BREAKPOINTS           => BREAKPOINTS,
        PMA_CNT               => PMA_CNT,
        PMP_CNT               => PMP_CNT,
        BP_GLOBAL_BITS        => BP_GLOBAL_BITS,
        BP_LOCAL_BITS         => BP_LOCAL_BITS,
        BP_LOCAL_BITS_LSB     => BP_LOCAL_BITS_LSB,
        DU_ADDR_SIZE          => DU_ADDR_SIZE,
        MAX_BREAKPOINTS       => MAX_BREAKPOINTS,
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
        rstn                 => rstn,
        clk                  => clk,
        if_stall_nxt_pc      => if_stall_nxt_pc,
        if_nxt_pc            => if_nxt_pc,
        if_stall             => if_stall,
        if_flush             => if_flush,
        if_parcel            => if_parcel,
        if_parcel_pc         => if_parcel_pc,
        if_parcel_valid      => if_parcel_valid,
        if_parcel_misaligned => if_parcel_misaligned,
        if_parcel_error      => '0',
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
        st_pmpcfg            => packed_st_pmpcfg,
        st_pmpaddr           => packed_st_pmpaddr,
        bu_cacheflush        => bu_cacheflush,
        ext_nmi              => ext_nmi,
        ext_tint             => ext_tint,
        ext_sint             => ext_sint,
        ext_int              => ext_int,
        dbg_stall            => dbg_stall,
        dbg_strb             => dbg_strb,
        dbg_we               => dbg_we,
        dbg_addr             => dbg_addr,
        dbg_dati             => dbg_dati,
        dbg_dato             => dbg_dato,
        dbg_ack              => dbg_ack,
        dbg_bp               => dbg_bp
      );
end architecture verilog_target;
