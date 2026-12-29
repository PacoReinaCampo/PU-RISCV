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
--              pu_riscv_id Verilog binding                                   --
--              VHDL procedures                                               --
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

-- Bind the VERILOG implementation and verify the build selection.
architecture verilog_target of pu_riscv_id_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_id is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN           : integer;
        ILEN           : integer;
        EXCEPTION_SIZE : integer
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn          : in  std_logic;
        clk           : in  std_logic;
        id_stall      : out std_logic;
        ex_stall      : in  std_logic;
        du_stall      : in  std_logic;
        bu_flush      : in  std_logic;
        st_flush      : in  std_logic;
        du_flush      : in  std_logic;
        bu_nxt_pc     : in  std_logic_vector(XLEN-1 downto 0);
        st_nxt_pc     : in  std_logic_vector(XLEN-1 downto 0);
        if_pc         : in  std_logic_vector(XLEN-1 downto 0);
        id_pc         : out std_logic_vector(XLEN-1 downto 0);
        if_bp_predict : in  std_logic_vector(1 downto 0);
        id_bp_predict : out std_logic_vector(1 downto 0);
        if_instr      : in  std_logic_vector(ILEN-1 downto 0);
        if_bubble     : in  std_logic;
        id_instr      : out std_logic_vector(ILEN-1 downto 0);
        id_bubble     : out std_logic;
        ex_instr      : in  std_logic_vector(ILEN-1 downto 0);
        ex_bubble     : in  std_logic;
        mem_instr     : in  std_logic_vector(ILEN-1 downto 0);
        mem_bubble    : in  std_logic;
        wb_instr      : in  std_logic_vector(ILEN-1 downto 0);
        wb_bubble     : in  std_logic;
        if_exception  : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        ex_exception  : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        mem_exception : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        wb_exception  : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        id_exception  : out std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        st_prv        : in  std_logic_vector(1 downto 0);
        st_xlen       : in  std_logic_vector(1 downto 0);
        st_tvm        : in  std_logic;
        st_tw         : in  std_logic;
        st_tsr        : in  std_logic;
        st_mcounteren : in  std_logic_vector(XLEN-1 downto 0);
        st_scounteren : in  std_logic_vector(XLEN-1 downto 0);
        id_src1       : out std_logic_vector(4 downto 0);
        id_src2       : out std_logic_vector(4 downto 0);
        id_opa        : out std_logic_vector(XLEN-1 downto 0);
        id_opb        : out std_logic_vector(XLEN-1 downto 0);
        id_userf_opa  : out std_logic;
        id_userf_opb  : out std_logic;
        id_bypex_opa  : out std_logic;
        id_bypex_opb  : out std_logic;
        id_bypmem_opa : out std_logic;
        id_bypmem_opb : out std_logic;
        id_bypwb_opa  : out std_logic;
        id_bypwb_opb  : out std_logic;
        mem_r         : in  std_logic_vector(XLEN-1 downto 0);
        wb_r          : in  std_logic_vector(XLEN-1 downto 0);
        -- Bind the same memory and floating-point sidebands on both RTL targets.
        fp_control : in std_logic_vector(4 downto 0)
      );
    end component pu_riscv_id;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_id
      generic map (
        XLEN           => XLEN,
        ILEN           => ILEN,
        EXCEPTION_SIZE => EXCEPTION_SIZE
      )
      port map (
        rstn          => rstn,
        clk           => clk,
        id_stall      => id_stall,
        ex_stall      => ex_stall,
        du_stall      => du_stall,
        bu_flush      => bu_flush,
        st_flush      => st_flush,
        du_flush      => du_flush,
        bu_nxt_pc     => bu_nxt_pc,
        st_nxt_pc     => st_nxt_pc,
        if_pc         => if_pc,
        id_pc         => id_pc,
        if_bp_predict => if_bp_predict,
        id_bp_predict => id_bp_predict,
        if_instr      => if_instr,
        if_bubble     => if_bubble,
        id_instr      => id_instr,
        id_bubble     => id_bubble,
        ex_instr      => ex_instr,
        ex_bubble     => ex_bubble,
        mem_instr     => mem_instr,
        mem_bubble    => mem_bubble,
        wb_instr      => wb_instr,
        wb_bubble     => wb_bubble,
        if_exception  => if_exception,
        ex_exception  => ex_exception,
        mem_exception => mem_exception,
        wb_exception  => wb_exception,
        id_exception  => id_exception,
        st_prv        => st_prv,
        st_xlen       => st_xlen,
        st_tvm        => st_tvm,
        st_tw         => st_tw,
        st_tsr        => st_tsr,
        st_mcounteren => st_mcounteren,
        st_scounteren => st_scounteren,
        id_src1       => id_src1,
        id_src2       => id_src2,
        id_opa        => id_op_a,
        id_opb        => id_op_b,
        id_userf_opa  => id_userf_op_a,
        id_userf_opb  => id_userf_op_b,
        id_bypex_opa  => id_bypex_op_a,
        id_bypex_opb  => id_bypex_op_b,
        id_bypmem_opa => id_bypmem_op_a,
        id_bypmem_opb => id_bypmem_op_b,
        id_bypwb_opa  => id_bypwb_op_a,
        id_bypwb_opb  => id_bypwb_op_b,
        mem_r         => mem_r,
        wb_r          => wb_r,
        -- Isolated unit vectors do not drive a second pipeline stage.
        fp_control => "00000"
      );
end architecture verilog_target;
