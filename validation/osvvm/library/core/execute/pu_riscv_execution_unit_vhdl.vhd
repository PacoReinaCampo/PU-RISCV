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
--              pu_riscv_execution VHDL binding                               --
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

-- Bind the VHDL implementation and verify the build selection.
architecture vhdl_target of pu_riscv_execution_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_execution is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN           : integer;
        ILEN           : integer;
        EXCEPTION_SIZE : integer;
        BP_GLOBAL_BITS : integer;
        HAS_RVC        : std_logic;
        HAS_RVA        : std_logic;
        HAS_RVM        : std_logic;
        HAS_FPU : std_logic := '1';
        MULT_LATENCY   : integer;
        PC_INIT        : std_logic_vector(63 downto 0)
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn            : in  std_logic;
        clk             : in  std_logic;
        wb_stall        : in  std_logic;
        ex_stall        : out std_logic;
        id_pc           : in  std_logic_vector(XLEN-1 downto 0);
        ex_pc           : out std_logic_vector(XLEN-1 downto 0);
        bu_nxt_pc       : out std_logic_vector(XLEN-1 downto 0);
        bu_flush        : out std_logic;
        bu_cacheflush   : out std_logic;
        id_bp_predict   : in  std_logic_vector(1 downto 0);
        bu_bp_predict   : out std_logic_vector(1 downto 0);
        bu_bp_history   : out std_logic_vector(BP_GLOBAL_BITS-1 downto 0);
        bu_bp_btaken    : out std_logic;
        bu_bp_update    : out std_logic;
        id_bubble       : in  std_logic;
        id_instr        : in  std_logic_vector(ILEN-1 downto 0);
        ex_bubble       : out std_logic;
        ex_instr        : out std_logic_vector(ILEN-1 downto 0);
        id_exception    : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        mem_exception   : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        wb_exception    : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        ex_exception    : out std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        id_userf_opa    : in  std_logic;
        id_userf_opb    : in  std_logic;
        id_bypex_opa    : in  std_logic;
        id_bypex_opb    : in  std_logic;
        id_bypmem_opa   : in  std_logic;
        id_bypmem_opb   : in  std_logic;
        id_bypwb_opa    : in  std_logic;
        id_bypwb_opb    : in  std_logic;
        id_opa          : in  std_logic_vector(XLEN-1 downto 0);
        id_opb          : in  std_logic_vector(XLEN-1 downto 0);
        rf_srcv1        : in  std_logic_vector(XLEN-1 downto 0);
        rf_srcv2        : in  std_logic_vector(XLEN-1 downto 0);
        ex_r            : out std_logic_vector(XLEN-1 downto 0);
        mem_r           : in  std_logic_vector(XLEN-1 downto 0);
        wb_r            : in  std_logic_vector(XLEN-1 downto 0);
        ex_csr_reg      : out std_logic_vector(11 downto 0);
        ex_csr_wval     : out std_logic_vector(XLEN-1 downto 0);
        ex_csr_we       : out std_logic;
        st_prv          : in  std_logic_vector(1 downto 0);
        st_xlen         : in  std_logic_vector(1 downto 0);
        st_flush        : in  std_logic;
        st_csr_rval     : in  std_logic_vector(XLEN-1 downto 0);
        dmem_adr        : out std_logic_vector(XLEN-1 downto 0);
        dmem_d          : out std_logic_vector(XLEN-1 downto 0);
        dmem_req        : out std_logic;
        dmem_we         : out std_logic;
        dmem_size       : out std_logic_vector(2 downto 0);
        dmem_ack        : in  std_logic;
        dmem_q          : in  std_logic_vector(XLEN-1 downto 0);
        dmem_misaligned : in  std_logic;
        dmem_page_fault : in  std_logic;
        du_stall        : in  std_logic;
        du_stall_dly    : in  std_logic;
        du_flush        : in  std_logic;
        du_we_pc        : in  std_logic;
        du_dato         : in  std_logic_vector(XLEN-1 downto 0);
        du_ie           : in  std_logic_vector(31 downto 0);
        -- Bind the same memory and floating-point sidebands on both RTL targets.
        dmem_err : in  std_logic;
        fp_rm    : in  std_logic_vector(2 downto 0);
        fp_flags : out std_logic_vector(4 downto 0);
        fp_dirty : out std_logic;
        du_we_frf : in std_logic;
        du_faddr : in std_logic_vector(4 downto 0);
        du_frdata : out std_logic_vector(XLEN-1 downto 0)
      );
    end component pu_riscv_execution;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_execution
      generic map (
        XLEN           => XLEN,
        ILEN           => ILEN,
        EXCEPTION_SIZE => EXCEPTION_SIZE,
        BP_GLOBAL_BITS => BP_GLOBAL_BITS,
        HAS_RVC        => HAS_RVC,
        HAS_RVA        => HAS_RVA,
        HAS_RVM        => HAS_RVM,
        MULT_LATENCY   => MULT_LATENCY,
        PC_INIT        => PC_INIT
      )
      port map (
        rstn            => rstn,
        clk             => clk,
        wb_stall        => wb_stall,
        ex_stall        => ex_stall,
        id_pc           => id_pc,
        ex_pc           => ex_pc,
        bu_nxt_pc       => bu_nxt_pc,
        bu_flush        => bu_flush,
        bu_cacheflush   => bu_cacheflush,
        id_bp_predict   => id_bp_predict,
        bu_bp_predict   => bu_bp_predict,
        bu_bp_history   => bu_bp_history,
        bu_bp_btaken    => bu_bp_btaken,
        bu_bp_update    => bu_bp_update,
        id_bubble       => id_bubble,
        id_instr        => id_instr,
        ex_bubble       => ex_bubble,
        ex_instr        => ex_instr,
        id_exception    => id_exception,
        mem_exception   => mem_exception,
        wb_exception    => wb_exception,
        ex_exception    => ex_exception,
        id_userf_opa    => id_userf_op_a,
        id_userf_opb    => id_userf_op_b,
        id_bypex_opa    => id_bypex_op_a,
        id_bypex_opb    => id_bypex_op_b,
        id_bypmem_opa   => id_bypmem_op_a,
        id_bypmem_opb   => id_bypmem_op_b,
        id_bypwb_opa    => id_bypwb_op_a,
        id_bypwb_opb    => id_bypwb_op_b,
        id_opa          => id_op_a,
        id_opb          => id_op_b,
        rf_srcv1        => rf_srcv1,
        rf_srcv2        => rf_srcv2,
        ex_r            => ex_r,
        mem_r           => mem_r,
        wb_r            => wb_r,
        ex_csr_reg      => ex_csr_reg,
        ex_csr_wval     => ex_csr_wval,
        ex_csr_we       => ex_csr_we,
        st_prv          => st_prv,
        st_xlen         => st_xlen,
        st_flush        => st_flush,
        st_csr_rval     => st_csr_rval,
        dmem_adr        => dmem_adr,
        dmem_d          => dmem_d,
        dmem_req        => dmem_req,
        dmem_we         => dmem_we,
        dmem_size       => dmem_size,
        dmem_ack        => dmem_ack,
        dmem_q          => dmem_q,
        dmem_misaligned => dmem_misaligned,
        dmem_page_fault => dmem_page_fault,
        du_stall        => du_stall,
        du_stall_dly    => du_stall_dly,
        du_flush        => du_flush,
        du_we_pc        => du_we_pc,
        du_dato         => du_dato,
        du_ie           => du_ie,
        -- Isolated unit vectors do not drive a second pipeline stage.
        dmem_err => '0',
        fp_rm    => "000",
        fp_flags => open,
        fp_dirty => open,
        du_we_frf => '0',
        du_faddr => (others => '0'),
        du_frdata => open
      );
end architecture vhdl_target;
