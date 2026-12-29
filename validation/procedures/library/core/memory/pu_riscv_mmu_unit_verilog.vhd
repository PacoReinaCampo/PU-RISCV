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
--              pu_riscv_mmu Verilog binding                                  --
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
architecture verilog_target of pu_riscv_mmu_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_mmu is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN : integer;
        PLEN : integer
      );
      port (
        -- Clock, reset and component signals used by the directed scenario.
        rst_ni       : in  std_logic;
        clk_i        : in  std_logic;
        clr_i        : in  std_logic;
        vreq_i       : in  std_logic;
        vadr_i       : in  std_logic_vector(XLEN-1 downto 0);
        vsize_i      : in  std_logic_vector(2 downto 0);
        vlock_i      : in  std_logic;
        vprot_i      : in  std_logic_vector(2 downto 0);
        vwe_i        : in  std_logic;
        vd_i         : in  std_logic_vector(XLEN-1 downto 0);
        preq_o       : out std_logic;
        padr_o       : out std_logic_vector(PLEN-1 downto 0);
        psize_o      : out std_logic_vector(2 downto 0);
        plock_o      : out std_logic;
        pprot_o      : out std_logic_vector(2 downto 0);
        pwe_o        : out std_logic;
        pd_o         : out std_logic_vector(XLEN-1 downto 0);
        pq_i         : in  std_logic_vector(XLEN-1 downto 0);
        pack_i       : in  std_logic;
        page_fault_o : out std_logic
      );
    end component pu_riscv_mmu;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_mmu
      generic map (
        XLEN => XLEN,
        PLEN => PLEN
      )
      port map (
        rst_ni       => rst_ni,
        clk_i        => clk_i,
        clr_i        => clr_i,
        vreq_i       => vreq_i,
        vadr_i       => vadr_i,
        vsize_i      => vsize_i,
        vlock_i      => vlock_i,
        vprot_i      => vprot_i,
        vwe_i        => vwe_i,
        vd_i         => vd_i,
        preq_o       => preq_o,
        padr_o       => padr_o,
        psize_o      => psize_o,
        plock_o      => plock_o,
        pprot_o      => pprot_o,
        pwe_o        => pwe_o,
        pd_o         => pd_o,
        pq_i         => pq_i,
        pack_i       => pack_i,
        page_fault_o => page_fault_o
      );
end architecture verilog_target;
