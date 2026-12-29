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
--              pu_riscv_writeback Verilog binding                            --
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

-- Bind the VERILOG implementation and verify the build selection.
architecture verilog_target of pu_riscv_writeback_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_writeback is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN           : integer;
        ILEN           : integer;
        EXCEPTION_SIZE : integer;
        PC_INIT        : std_logic_vector(XLEN - 1 downto 0)
      );
      port (
        -- Clock, reset and component signals used by the directed scenario.
        rst_ni            : in  std_logic;
        clk_i             : in  std_logic;
        wb_stall_o        : out std_logic;
        mem_pc_i          : in  std_logic_vector(XLEN-1 downto 0);
        wb_pc_o           : out std_logic_vector(XLEN-1 downto 0);
        mem_instr_i       : in  std_logic_vector(ILEN-1 downto 0);
        mem_bubble_i      : in  std_logic;
        wb_instr_o        : out std_logic_vector(ILEN-1 downto 0);
        wb_bubble_o       : out std_logic;
        mem_exception_i   : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        wb_exception_o    : out std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        wb_badaddr_o      : out std_logic_vector(XLEN-1 downto 0);
        mem_r_i           : in  std_logic_vector(XLEN-1 downto 0);
        mem_memadr_i      : in  std_logic_vector(XLEN-1 downto 0);
        dmem_ack_i        : in  std_logic;
        dmem_err_i        : in  std_logic;
        dmem_q_i          : in  std_logic_vector(XLEN-1 downto 0);
        dmem_misaligned_i : in  std_logic;
        dmem_page_fault_i : in  std_logic;
        wb_dst_o          : out std_logic_vector(4 downto 0);
        wb_r_o            : out std_logic_vector(XLEN-1 downto 0);
        wb_we_o           : out std_logic
      );
    end component pu_riscv_writeback;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_writeback
      generic map (
        XLEN           => XLEN,
        ILEN           => ILEN,
        EXCEPTION_SIZE => EXCEPTION_SIZE,
        PC_INIT        => PC_INIT(XLEN - 1 downto 0)
      )
      port map (
        rst_ni            => rst_ni,
        clk_i             => clk_i,
        wb_stall_o        => wb_stall_o,
        mem_pc_i          => mem_pc_i,
        wb_pc_o           => wb_pc_o,
        mem_instr_i       => mem_instr_i,
        mem_bubble_i      => mem_bubble_i,
        wb_instr_o        => wb_instr_o,
        wb_bubble_o       => wb_bubble_o,
        mem_exception_i   => mem_exception_i,
        wb_exception_o    => wb_exception_o,
        wb_badaddr_o      => wb_badaddr_o,
        mem_r_i           => mem_r_i,
        mem_memadr_i      => mem_memadr_i,
        dmem_ack_i        => dmem_ack_i,
        dmem_err_i        => dmem_err_i,
        dmem_q_i          => dmem_q_i,
        dmem_misaligned_i => dmem_misaligned_i,
        dmem_page_fault_i => dmem_page_fault_i,
        wb_dst_o          => wb_dst_o,
        wb_r_o            => wb_r_o,
        wb_we_o           => wb_we_o
      );
end architecture verilog_target;
