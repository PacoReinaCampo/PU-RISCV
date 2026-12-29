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
--              pu_riscv_pmpchk Verilog binding                               --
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
use work.vhdl_pkg.std_logic_matrix;

-- Bind the VERILOG implementation and verify the build selection.
architecture verilog_target of pu_riscv_pmpchk_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_pmpchk is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN    : integer;
        PLEN    : integer;
        PMP_CNT : integer
      );
      port (
        -- Protection settings, access attributes and fault indication.
        st_pmpcfg_i   : in  std_logic_vector(PMP_CNT * 8 - 1 downto 0);
        st_pmpaddr_i  : in  std_logic_vector(PMP_CNT * XLEN - 1 downto 0);
        st_prv_i      : in  std_logic_vector(1 downto 0);
        instruction_i : in  std_logic;
        req_i         : in  std_logic;
        adr_i         : in  std_logic_vector(PLEN-1 downto 0);
        size_i        : in  std_logic_vector(2 downto 0);
        we_i          : in  std_logic;
        exception_o   : out std_logic
      );
    end component pu_riscv_pmpchk;

    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- The interface adapter preserves the component pin order.
    signal packed_st_pmpcfg_i  : std_logic_vector(PMP_CNT * 8 - 1 downto 0);
    signal packed_st_pmpaddr_i : std_logic_vector(PMP_CNT * XLEN - 1 downto 0);
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Preserve the least significant lane at array index zero.
    gen_st_pmpcfg_i : for lane in st_pmpcfg_i'range generate
      packed_st_pmpcfg_i((lane + 1) * 8 - 1 downto lane * 8) <= st_pmpcfg_i(lane);
    end generate gen_st_pmpcfg_i;

    -- Preserve the least significant lane at array index zero.
    gen_st_pmpaddr_i : for lane in st_pmpaddr_i'range generate
      packed_st_pmpaddr_i((lane + 1) * XLEN - 1 downto lane * XLEN) <= st_pmpaddr_i(lane);
    end generate gen_st_pmpaddr_i;

    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_pmpchk
      generic map (
        XLEN    => XLEN,
        PLEN    => PLEN,
        PMP_CNT => PMP_CNT
      )
      port map (
        st_pmpcfg_i   => packed_st_pmpcfg_i,
        st_pmpaddr_i  => packed_st_pmpaddr_i,
        st_prv_i      => st_prv_i,
        instruction_i => instruction_i,
        req_i         => req_i,
        adr_i         => adr_i,
        size_i        => size_i,
        we_i          => we_i,
        exception_o   => exception_o
      );
end architecture verilog_target;
