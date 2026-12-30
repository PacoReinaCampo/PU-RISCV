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
--              pu_riscv_state VHDL binding                                   --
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
architecture vhdl_target of pu_riscv_state_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_state is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN                  : integer;
        FLEN                  : integer;
        ILEN                  : integer;
        EXCEPTION_SIZE        : integer;
        PC_INIT               : std_logic_vector(63 downto 0);
        IS_RV32E              : std_logic;
        HAS_RVN               : std_logic;
        HAS_RVC               : std_logic;
        HAS_FPU               : std_logic;
        HAS_MMU               : std_logic;
        HAS_RVM               : std_logic;
        HAS_RVA               : std_logic;
        HAS_RVB               : std_logic;
        HAS_RVT               : std_logic;
        HAS_RVP               : std_logic;
        HAS_EXT               : std_logic;
        HAS_USER              : std_logic;
        HAS_SUPER             : std_logic;
        HAS_HYPER             : std_logic;
        MNMIVEC_DEFAULT       : std_logic_vector(63 downto 0);
        MTVEC_DEFAULT         : std_logic_vector(63 downto 0);
        HTVEC_DEFAULT         : std_logic_vector(63 downto 0);
        STVEC_DEFAULT         : std_logic_vector(63 downto 0);
        UTVEC_DEFAULT         : std_logic_vector(63 downto 0);
        JEDEC_BANK            : integer;
        JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0);
        PMP_CNT               : integer;
        HARTID                : integer
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn          : in  std_logic;
        clk           : in  std_logic;
        id_pc         : in  std_logic_vector(XLEN-1 downto 0);
        id_bubble     : in  std_logic;
        id_instr      : in  std_logic_vector(63 downto 0);
        id_stall      : in  std_logic;
        bu_flush      : in  std_logic;
        bu_nxt_pc     : in  std_logic_vector(XLEN-1 downto 0);
        st_flush      : out std_logic;
        st_nxt_pc     : out std_logic_vector(XLEN-1 downto 0);
        wb_pc         : in  std_logic_vector(XLEN-1 downto 0);
        wb_bubble     : in  std_logic;
        wb_instr      : in  std_logic_vector(ILEN-1 downto 0);
        wb_exception  : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        wb_badaddr    : in  std_logic_vector(XLEN-1 downto 0);
        st_interrupt  : out std_logic;
        st_prv        : out std_logic_vector(1 downto 0);
        st_xlen       : out std_logic_vector(1 downto 0);
        st_tvm        : out std_logic;
        st_tw         : out std_logic;
        st_tsr        : out std_logic;
        st_mcounteren : out std_logic_vector(XLEN-1 downto 0);
        st_scounteren : out std_logic_vector(XLEN-1 downto 0);
        st_pmpcfg     : out std_logic_matrix(PMP_CNT-1 downto 0)(7 downto 0);
        st_pmpaddr    : out std_logic_matrix(PMP_CNT-1 downto 0)(63 downto 0);
        ext_int       : in  std_logic_vector(3 downto 0);
        ext_tint      : in  std_logic;
        ext_sint      : in  std_logic;
        ext_nmi       : in  std_logic;
        ex_csr_reg    : in  std_logic_vector(11 downto 0);
        ex_csr_we     : in  std_logic;
        ex_csr_wval   : in  std_logic_vector(XLEN-1 downto 0);
        st_csr_rval   : out std_logic_vector(XLEN-1 downto 0);
        du_stall      : in  std_logic;
        du_flush      : in  std_logic;
        du_we_csr     : in  std_logic;
        du_dato       : in  std_logic_vector(XLEN-1 downto 0);
        du_addr       : in  std_logic_vector(11 downto 0);
        du_ie         : in  std_logic_vector(31 downto 0);
        du_exceptions : out std_logic_vector(31 downto 0);
        -- Bind the same memory and floating-point sidebands on both RTL targets.
        vm_context_o : out std_logic_vector(XLEN+4 downto 0);
        fp_flags     : in  std_logic_vector(4 downto 0);
        fp_dirty     : in  std_logic;
        fp_control   : out std_logic_vector(4 downto 0);
        irq_hold : out std_logic;
        trigger_enable : out std_logic
      );
    end component pu_riscv_state;

    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- The interface adapter preserves the component pin order.
    signal pmp_addresses : std_logic_matrix(PMP_CNT-1 downto 0)(63 downto 0);
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Adapt the protection address lanes to the selected RTL representation.
    gen_pmp : for lane in pmp_addresses'range generate
      st_pmpaddr(lane) <= pmp_addresses(lane)(XLEN - 1 downto 0);
    end generate gen_pmp;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_state
      generic map (
        XLEN                  => XLEN,
        FLEN                  => FLEN,
        ILEN                  => ILEN,
        EXCEPTION_SIZE        => EXCEPTION_SIZE,
        PC_INIT               => PC_INIT,
        IS_RV32E              => IS_RV32E,
        HAS_RVN               => HAS_RVN,
        HAS_RVC               => HAS_RVC,
        HAS_FPU               => HAS_FPU,
        HAS_MMU               => HAS_MMU,
        HAS_RVM               => HAS_RVM,
        HAS_RVA               => HAS_RVA,
        HAS_RVB               => HAS_RVB,
        HAS_RVT               => HAS_RVT,
        HAS_RVP               => HAS_RVP,
        HAS_EXT               => HAS_EXT,
        HAS_USER              => HAS_USER,
        HAS_SUPER             => HAS_SUPER,
        HAS_HYPER             => HAS_HYPER,
        MNMIVEC_DEFAULT       => MNMIVEC_DEFAULT,
        MTVEC_DEFAULT         => MTVEC_DEFAULT,
        HTVEC_DEFAULT         => HTVEC_DEFAULT,
        STVEC_DEFAULT         => STVEC_DEFAULT,
        UTVEC_DEFAULT         => UTVEC_DEFAULT,
        JEDEC_BANK            => JEDEC_BANK,
        JEDEC_MANUFACTURER_ID => JEDEC_MANUFACTURER_ID,
        PMP_CNT               => PMP_CNT,
        HARTID                => HARTID
      )
      port map (
        rstn          => rstn,
        clk           => clk,
        id_pc         => id_pc,
        id_bubble     => id_bubble,
        id_instr      => id_instr,
        id_stall      => id_stall,
        bu_flush      => bu_flush,
        bu_nxt_pc     => bu_nxt_pc,
        st_flush      => st_flush,
        st_nxt_pc     => st_nxt_pc,
        wb_pc         => wb_pc,
        wb_bubble     => wb_bubble,
        wb_instr      => wb_instr,
        wb_exception  => wb_exception,
        wb_badaddr    => wb_badaddr,
        st_interrupt  => st_interrupt,
        st_prv        => st_prv,
        st_xlen       => st_xlen,
        st_tvm        => st_tvm,
        st_tw         => st_tw,
        st_tsr        => st_tsr,
        st_mcounteren => st_mcounteren,
        st_scounteren => st_scounteren,
        st_pmpcfg     => st_pmpcfg,
        st_pmpaddr    => pmp_addresses,
        ext_int       => ext_int,
        ext_tint      => ext_tint,
        ext_sint      => ext_sint,
        ext_nmi       => ext_nmi,
        ex_csr_reg    => ex_csr_reg,
        ex_csr_we     => ex_csr_we,
        ex_csr_wval   => ex_csr_wval,
        st_csr_rval   => st_csr_rval,
        du_stall      => du_stall,
        du_flush      => du_flush,
        du_we_csr     => du_we_csr,
        du_dato       => du_dato,
        du_addr       => du_addr,
        du_ie         => du_ie,
        du_exceptions => du_exceptions,
        -- Isolated unit vectors do not drive a second pipeline stage.
        vm_context_o => open,
        fp_flags     => "00000",
        fp_dirty     => '0',
        fp_control   => open,
        irq_hold => open,
        trigger_enable => open
      );
end architecture vhdl_target;
