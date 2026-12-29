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
--              pu_riscv_memory Verilog binding                               --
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

-- Bind the VERILOG implementation and verify the build selection.
architecture verilog_target of pu_riscv_memory_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_memory is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN           : integer;
        ILEN           : integer;
        EXCEPTION_SIZE : integer;
        PC_INIT        : std_logic_vector(XLEN - 1 downto 0)
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn          : in  std_logic;
        clk           : in  std_logic;
        wb_stall      : in  std_logic;
        ex_pc         : in  std_logic_vector(XLEN-1 downto 0);
        mem_pc        : out std_logic_vector(XLEN-1 downto 0);
        ex_bubble     : in  std_logic;
        ex_instr      : in  std_logic_vector(ILEN-1 downto 0);
        mem_bubble    : out std_logic;
        mem_instr     : out std_logic_vector(ILEN-1 downto 0);
        ex_exception  : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        wb_exception  : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        mem_exception : out std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        ex_r          : in  std_logic_vector(XLEN-1 downto 0);
        dmem_adr      : in  std_logic_vector(XLEN-1 downto 0);
        mem_r         : out std_logic_vector(XLEN-1 downto 0);
        mem_memadr    : out std_logic_vector(XLEN-1 downto 0)
      );
    end component pu_riscv_memory;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_memory
      generic map (
        XLEN           => XLEN,
        ILEN           => ILEN,
        EXCEPTION_SIZE => EXCEPTION_SIZE,
        PC_INIT        => PC_INIT(XLEN - 1 downto 0)
      )
      port map (
        rstn          => rstn,
        clk           => clk,
        wb_stall      => wb_stall,
        ex_pc         => ex_pc,
        mem_pc        => mem_pc,
        ex_bubble     => ex_bubble,
        ex_instr      => ex_instr,
        mem_bubble    => mem_bubble,
        mem_instr     => mem_instr,
        ex_exception  => ex_exception,
        wb_exception  => wb_exception,
        mem_exception => mem_exception,
        ex_r          => ex_r,
        dmem_adr      => dmem_adr,
        mem_r         => mem_r,
        mem_memadr    => mem_memadr
      );
end architecture verilog_target;
