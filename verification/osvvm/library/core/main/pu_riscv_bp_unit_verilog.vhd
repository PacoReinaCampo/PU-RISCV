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
--              pu_riscv_bp Verilog binding                                   --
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
architecture verilog_target of pu_riscv_bp_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_bp is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN              : integer;
        HAS_BPU           : integer;
        BP_GLOBAL_BITS    : integer;
        BP_LOCAL_BITS     : integer;
        BP_LOCAL_BITS_LSB : integer;
        TECHNOLOGY        : string;
        AVOID_X           : integer;
        PC_INIT           : std_logic_vector(XLEN - 1 downto 0)
      );
      port (
        -- Clock, reset and component signals used by the directed scenario.
        rst_ni          : in  std_logic;
        clk_i           : in  std_logic;
        id_stall_i      : in  std_logic;
        if_parcel_pc_i  : in  std_logic_vector(XLEN-1 downto 0);
        bp_bp_predict_o : out std_logic_vector(1 downto 0);
        ex_pc_i         : in  std_logic_vector(XLEN-1 downto 0);
        bu_bp_history_i : in  std_logic_vector(BP_GLOBAL_BITS-1 downto 0);
        bu_bp_predict_i : in  std_logic_vector(1 downto 0);
        bu_bp_btaken_i  : in  std_logic;
        bu_bp_update_i  : in  std_logic
      );
    end component pu_riscv_bp;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_bp
      generic map (
        XLEN              => XLEN,
        HAS_BPU           => 1,
        BP_GLOBAL_BITS    => BP_GLOBAL_BITS,
        BP_LOCAL_BITS     => BP_LOCAL_BITS,
        BP_LOCAL_BITS_LSB => BP_LOCAL_BITS_LSB,
        TECHNOLOGY        => TECHNOLOGY,
        AVOID_X           => 0,
        PC_INIT           => PC_INIT(XLEN - 1 downto 0)
      )
      port map (
        rst_ni          => rst_ni,
        clk_i           => clk_i,
        id_stall_i      => id_stall_i,
        if_parcel_pc_i  => if_parcel_pc_i,
        bp_bp_predict_o => bp_bp_predict_o,
        ex_pc_i         => ex_pc_i,
        bu_bp_history_i => bu_bp_history_i,
        bu_bp_predict_i => bu_bp_predict_i,
        bu_bp_btaken_i  => bu_bp_btaken_i,
        bu_bp_update_i  => bu_bp_update_i
      );
end architecture verilog_target;
