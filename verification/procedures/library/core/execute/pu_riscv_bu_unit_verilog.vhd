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
--              pu_riscv_bu Verilog binding                                   --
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
architecture verilog_target of pu_riscv_bu_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_bu is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN           : integer;
        ILEN           : integer;
        EXCEPTION_SIZE : integer;
        PC_INIT        : std_logic_vector(XLEN - 1 downto 0);
        BP_GLOBAL_BITS : integer;
        HAS_RVC        : integer
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn          : in  std_logic;
        clk           : in  std_logic;
        ex_stall      : in  std_logic;
        st_flush      : in  std_logic;
        id_pc         : in  std_logic_vector(XLEN-1 downto 0);
        bu_nxt_pc     : out std_logic_vector(XLEN-1 downto 0);
        bu_flush      : out std_logic;
        bu_cacheflush : out std_logic;
        id_bp_predict : in  std_logic_vector(1 downto 0);
        bu_bp_predict : out std_logic_vector(1 downto 0);
        bu_bp_history : out std_logic_vector(BP_GLOBAL_BITS-1 downto 0);
        bu_bp_btaken  : out std_logic;
        bu_bp_update  : out std_logic;
        id_bubble     : in  std_logic;
        id_instr      : in  std_logic_vector(ILEN-1 downto 0);
        id_exception  : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        ex_exception  : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        mem_exception : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        wb_exception  : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        bu_exception  : out std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        opa           : in  std_logic_vector(XLEN-1 downto 0);
        opb           : in  std_logic_vector(XLEN-1 downto 0);
        du_stall      : in  std_logic;
        du_flush      : in  std_logic;
        du_we_pc      : in  std_logic;
        du_dato       : in  std_logic_vector(XLEN-1 downto 0);
        du_ie         : in  std_logic_vector(31 downto 0)
      );
    end component pu_riscv_bu;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_bu
      generic map (
        XLEN           => XLEN,
        ILEN           => ILEN,
        EXCEPTION_SIZE => EXCEPTION_SIZE,
        PC_INIT        => PC_INIT(XLEN - 1 downto 0),
        BP_GLOBAL_BITS => BP_GLOBAL_BITS,
        HAS_RVC        => 1
      )
      port map (
        rstn          => rstn,
        clk           => clk,
        ex_stall      => ex_stall,
        st_flush      => st_flush,
        id_pc         => id_pc,
        bu_nxt_pc     => bu_nxt_pc,
        bu_flush      => bu_flush,
        bu_cacheflush => bu_cacheflush,
        id_bp_predict => id_bp_predict,
        bu_bp_predict => bu_bp_predict,
        bu_bp_history => bu_bp_history,
        bu_bp_btaken  => bu_bp_btaken,
        bu_bp_update  => bu_bp_update,
        id_bubble     => id_bubble,
        id_instr      => id_instr,
        id_exception  => id_exception,
        ex_exception  => ex_exception,
        mem_exception => mem_exception,
        wb_exception  => wb_exception,
        bu_exception  => bu_exception,
        opa           => op_a,
        opb           => op_b,
        du_stall      => du_stall,
        du_flush      => du_flush,
        du_we_pc      => du_we_pc,
        du_dato       => du_dato,
        du_ie         => du_ie
      );
end architecture verilog_target;
