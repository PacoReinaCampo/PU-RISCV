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
--              pu_riscv_rf Verilog binding                                   --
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
architecture verilog_target of pu_riscv_rf_unit_dut is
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
        rf_src1    : in  std_logic_vector(RDPORTS * AR_BITS - 1 downto 0);
        rf_src2    : in  std_logic_vector(RDPORTS * AR_BITS - 1 downto 0);
        rf_srcv1   : out std_logic_vector(RDPORTS * XLEN - 1 downto 0);
        rf_srcv2   : out std_logic_vector(RDPORTS * XLEN - 1 downto 0);
        rf_dst     : in  std_logic_vector(WRPORTS * AR_BITS - 1 downto 0);
        rf_dstv    : in  std_logic_vector(WRPORTS * XLEN - 1 downto 0);
        rf_we      : in  std_logic_vector(WRPORTS-1 downto 0);
        du_stall   : in  std_logic;
        du_we_rf   : in  std_logic;
        du_dato    : in  std_logic_vector(XLEN-1 downto 0);
        du_dati_rf : out std_logic_vector(XLEN-1 downto 0);
        du_addr    : in  std_logic_vector(11 downto 0)
      );
    end component pu_riscv_rf;

    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- The interface adapter preserves the component pin order.
    signal packed_rf_src1  : std_logic_vector(RDPORTS * AR_BITS - 1 downto 0);
    signal packed_rf_src2  : std_logic_vector(RDPORTS * AR_BITS - 1 downto 0);
    signal packed_rf_srcv1 : std_logic_vector(RDPORTS * XLEN - 1 downto 0);
    signal packed_rf_srcv2 : std_logic_vector(RDPORTS * XLEN - 1 downto 0);
    signal packed_rf_dst   : std_logic_vector(WRPORTS * AR_BITS - 1 downto 0);
    signal packed_rf_dstv  : std_logic_vector(WRPORTS * XLEN - 1 downto 0);
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Preserve the least significant lane at array index zero.
    gen_rf_src1 : for lane in rf_src1'range generate
      packed_rf_src1((lane + 1) * AR_BITS - 1 downto lane * AR_BITS) <= rf_src1(lane);
    end generate gen_rf_src1;

    -- Preserve the least significant lane at array index zero.
    gen_rf_src2 : for lane in rf_src2'range generate
      packed_rf_src2((lane + 1) * AR_BITS - 1 downto lane * AR_BITS) <= rf_src2(lane);
    end generate gen_rf_src2;

    -- Preserve the least significant lane at array index zero.
    gen_rf_srcv1 : for lane in rf_srcv1'range generate
      rf_srcv1(lane) <= packed_rf_srcv1((lane + 1) * XLEN - 1 downto lane * XLEN);
    end generate gen_rf_srcv1;

    -- Preserve the least significant lane at array index zero.
    gen_rf_srcv2 : for lane in rf_srcv2'range generate
      rf_srcv2(lane) <= packed_rf_srcv2((lane + 1) * XLEN - 1 downto lane * XLEN);
    end generate gen_rf_srcv2;

    -- Preserve the least significant lane at array index zero.
    gen_rf_dst : for lane in rf_dst'range generate
      packed_rf_dst((lane + 1) * AR_BITS - 1 downto lane * AR_BITS) <= rf_dst(lane);
    end generate gen_rf_dst;

    -- Preserve the least significant lane at array index zero.
    gen_rf_dstv : for lane in rf_dstv'range generate
      packed_rf_dstv((lane + 1) * XLEN - 1 downto lane * XLEN) <= rf_dstv(lane);
    end generate gen_rf_dstv;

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
        rf_src1    => packed_rf_src1,
        rf_src2    => packed_rf_src2,
        rf_srcv1   => packed_rf_srcv1,
        rf_srcv2   => packed_rf_srcv2,
        rf_dst     => packed_rf_dst,
        rf_dstv    => packed_rf_dstv,
        rf_we      => rf_we,
        du_stall   => du_stall,
        du_we_rf   => du_we_rf,
        du_dato    => du_dato,
        du_dati_rf => du_dati_rf,
        du_addr    => du_addr
      );
end architecture verilog_target;
