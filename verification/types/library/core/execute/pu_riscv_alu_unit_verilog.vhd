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
--              pu_riscv_alu Verilog binding                                  --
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
architecture verilog_target of pu_riscv_alu_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_alu is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN    : integer;
        ILEN    : integer;
        HAS_RVC : integer
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn        : in  std_logic;
        clk         : in  std_logic;
        ex_stall    : in  std_logic;
        id_pc       : in  std_logic_vector(XLEN-1 downto 0);
        id_bubble   : in  std_logic;
        id_instr    : in  std_logic_vector(ILEN-1 downto 0);
        opa         : in  std_logic_vector(XLEN-1 downto 0);
        opb         : in  std_logic_vector(XLEN-1 downto 0);
        alu_bubble  : out std_logic;
        alu_r       : out std_logic_vector(XLEN-1 downto 0);
        ex_csr_reg  : out std_logic_vector(11 downto 0);
        ex_csr_wval : out std_logic_vector(XLEN-1 downto 0);
        ex_csr_we   : out std_logic;
        st_csr_rval : in  std_logic_vector(XLEN-1 downto 0);
        st_xlen     : in  std_logic_vector(1 downto 0)
      );
    end component pu_riscv_alu;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_alu
      generic map (
        XLEN    => XLEN,
        ILEN    => ILEN,
        HAS_RVC => 1
      )
      port map (
        rstn        => rstn,
        clk         => clk,
        ex_stall    => ex_stall,
        id_pc       => id_pc,
        id_bubble   => id_bubble,
        id_instr    => id_instr,
        opa         => op_a,
        opb         => op_b,
        alu_bubble  => alu_bubble,
        alu_r       => alu_r,
        ex_csr_reg  => ex_csr_reg,
        ex_csr_wval => ex_csr_wval,
        ex_csr_we   => ex_csr_we,
        st_csr_rval => st_csr_rval,
        st_xlen     => st_xlen
      );
end architecture verilog_target;
