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
--              pu_riscv_pmachk Verilog binding                               --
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
architecture verilog_target of pu_riscv_pmachk_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_pmachk is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN    : integer;
        PLEN    : integer;
        PMA_CNT : integer
      );
      port (
        -- Memory attributes and physical address ranges supplied by the test.
        pma_cfg_i         : in  std_logic_vector(PMA_CNT * 14 - 1 downto 0);
        pma_adr_i         : in  std_logic_vector(PMA_CNT * XLEN - 1 downto 0);
        instruction_i     : in  std_logic;
        req_i             : in  std_logic;
        adr_i             : in  std_logic_vector(PLEN-1 downto 0);
        size_i            : in  std_logic_vector(2 downto 0);
        lock_i            : in  std_logic;
        we_i              : in  std_logic;
        misaligned_i      : in  std_logic;
        pma_o             : out std_logic_vector(13 downto 0);
        exception_o       : out std_logic;
        misaligned_o      : out std_logic;
        is_cache_access_o : out std_logic;
        is_ext_access_o   : out std_logic;
        is_tcm_access_o   : out std_logic
      );
    end component pu_riscv_pmachk;

    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- The interface adapter preserves the component pin order.
    signal packed_pma_cfg_i : std_logic_vector(PMA_CNT * 14 - 1 downto 0);
    signal packed_pma_adr_i : std_logic_vector(PMA_CNT * XLEN - 1 downto 0);
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Preserve the least significant lane at array index zero.
    gen_pma_cfg_i : for lane in pma_cfg_i'range generate
      packed_pma_cfg_i((lane + 1) * 14 - 1 downto lane * 14) <= pma_cfg_i(lane);
    end generate gen_pma_cfg_i;

    -- Preserve the least significant lane at array index zero.
    gen_pma_adr_i : for lane in pma_adr_i'range generate
      packed_pma_adr_i((lane + 1) * XLEN - 1 downto lane * XLEN) <= pma_adr_i(lane);
    end generate gen_pma_adr_i;

    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_pmachk
      generic map (
        XLEN    => XLEN,
        PLEN    => PLEN,
        PMA_CNT => PMA_CNT
      )
      port map (
        pma_cfg_i         => packed_pma_cfg_i,
        pma_adr_i         => packed_pma_adr_i,
        instruction_i     => instruction_i,
        req_i             => req_i,
        adr_i             => adr_i,
        size_i            => size_i,
        lock_i            => lock_i,
        we_i              => we_i,
        misaligned_i      => misaligned_i,
        pma_o             => pma_o,
        exception_o       => exception_o,
        misaligned_o      => misaligned_o,
        is_cache_access_o => is_cache_access_o,
        is_ext_access_o   => is_ext_access_o,
        is_tcm_access_o   => is_tcm_access_o
      );
end architecture verilog_target;
