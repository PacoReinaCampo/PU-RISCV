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
--              pu_riscv_rf VHDL binding                                      --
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

-- Bind the VHDL implementation and verify the build selection.
architecture vhdl_target of pu_riscv_rf_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_rf is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN    : integer;
        AR_BITS : integer;
        RDPORTS : integer;
        WRPORTS : integer
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn       : in  std_logic;
        clk        : in  std_logic;
        rf_src1    : in  std_logic_matrix(RDPORTS-1 downto 0)(AR_BITS-1 downto 0);
        rf_src2    : in  std_logic_matrix(RDPORTS-1 downto 0)(AR_BITS-1 downto 0);
        rf_srcv1   : out std_logic_matrix(RDPORTS-1 downto 0)(XLEN-1 downto 0);
        rf_srcv2   : out std_logic_matrix(RDPORTS-1 downto 0)(XLEN-1 downto 0);
        rf_dst     : in  std_logic_matrix(WRPORTS-1 downto 0)(AR_BITS-1 downto 0);
        rf_dstv    : in  std_logic_matrix(WRPORTS-1 downto 0)(XLEN-1 downto 0);
        rf_we      : in  std_logic_vector(WRPORTS-1 downto 0);
        du_stall   : in  std_logic;
        du_we_rf   : in  std_logic;
        du_dato    : in  std_logic_vector(XLEN-1 downto 0);
        du_dati_rf : out std_logic_vector(XLEN-1 downto 0);
        du_addr    : in  std_logic_vector(11 downto 0)
      );
    end component pu_riscv_rf;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_rf
      generic map (
        XLEN    => XLEN,
        AR_BITS => AR_BITS,
        RDPORTS => RDPORTS,
        WRPORTS => WRPORTS
      )
      port map (
        rstn       => rstn,
        clk        => clk,
        rf_src1    => rf_src1,
        rf_src2    => rf_src2,
        rf_srcv1   => rf_srcv1,
        rf_srcv2   => rf_srcv2,
        rf_dst     => rf_dst,
        rf_dstv    => rf_dstv,
        rf_we      => rf_we,
        du_stall   => du_stall,
        du_we_rf   => du_we_rf,
        du_dato    => du_dato,
        du_dati_rf => du_dati_rf,
        du_addr    => du_addr
      );
end architecture vhdl_target;
