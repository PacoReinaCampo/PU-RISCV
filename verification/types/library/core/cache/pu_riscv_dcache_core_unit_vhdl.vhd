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
--              pu_riscv_dcache_core VHDL binding                             --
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

-- Bind the VHDL implementation and verify the build selection.
architecture vhdl_target of pu_riscv_dcache_core_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_dcache_core is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN               : integer;
        PLEN               : integer;
        DCACHE_SIZE        : integer;
        DCACHE_BLOCK_SIZE  : integer;
        DCACHE_WAYS        : integer;
        DCACHE_REPLACE_ALG : integer;
        TECHNOLOGY         : string
      );
      port (
        -- Clock, reset and component signals used by the directed scenario.
        rst_ni        : in  std_logic;
        clk_i         : in  std_logic;
        mem_vreq_i    : in  std_logic;
        mem_preq_i    : in  std_logic;
        mem_vadr_i    : in  std_logic_vector(XLEN - 1 downto 0);
        mem_padr_i    : in  std_logic_vector(PLEN - 1 downto 0);
        mem_size_i    : in  std_logic_vector(2 downto 0);
        mem_lock_i    : in  std_logic;
        mem_prot_i    : in  std_logic_vector(2 downto 0);
        mem_d_i       : in  std_logic_vector(XLEN - 1 downto 0);
        mem_we_i      : in  std_logic;
        mem_q_o       : out std_logic_vector(XLEN - 1 downto 0);
        mem_ack_o     : out std_logic;
        mem_err_o     : out std_logic;
        flush_i       : in  std_logic;
        flushrdy_o    : out std_logic;
        biu_stb_o     : out std_logic;
        biu_stb_ack_i : in  std_logic;
        biu_d_ack_i   : in  std_logic;
        biu_adri_o    : out std_logic_vector(PLEN - 1 downto 0);
        biu_adro_i    : in  std_logic_vector(PLEN - 1 downto 0);
        biu_size_o    : out std_logic_vector(2 downto 0);
        biu_type_o    : out std_logic_vector(2 downto 0);
        biu_lock_o    : out std_logic;
        biu_prot_o    : out std_logic_vector(2 downto 0);
        biu_we_o      : out std_logic;
        biu_d_o       : out std_logic_vector(XLEN - 1 downto 0);
        biu_q_i       : in  std_logic_vector(XLEN - 1 downto 0);
        biu_ack_i     : in  std_logic;
        biu_err_i     : in  std_logic
      );
    end component pu_riscv_dcache_core;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_dcache_core
      generic map (
        XLEN               => XLEN,
        PLEN               => PLEN,
        DCACHE_SIZE        => DCACHE_SIZE,
        DCACHE_BLOCK_SIZE  => DCACHE_BLOCK_SIZE,
        DCACHE_WAYS        => DCACHE_WAYS,
        DCACHE_REPLACE_ALG => DCACHE_REPLACE_ALG,
        TECHNOLOGY         => TECHNOLOGY
      )
      port map (
        rst_ni        => rst_ni,
        clk_i         => clk_i,
        mem_vreq_i    => mem_vreq_i,
        mem_preq_i    => mem_preq_i,
        mem_vadr_i    => mem_vadr_i,
        mem_padr_i    => mem_padr_i,
        mem_size_i    => mem_size_i,
        mem_lock_i    => mem_lock_i,
        mem_prot_i    => mem_prot_i,
        mem_d_i       => mem_d_i,
        mem_we_i      => mem_we_i,
        mem_q_o       => mem_q_o,
        mem_ack_o     => mem_ack_o,
        mem_err_o     => mem_err_o,
        flush_i       => flush_i,
        flushrdy_o    => flushrdy_o,
        biu_stb_o     => biu_stb_o,
        biu_stb_ack_i => biu_stb_ack_i,
        biu_d_ack_i   => biu_d_ack_i,
        biu_adri_o    => biu_adri_o,
        biu_adro_i    => biu_adro_i,
        biu_size_o    => biu_size_o,
        biu_type_o    => biu_type_o,
        biu_lock_o    => biu_lock_o,
        biu_prot_o    => biu_prot_o,
        biu_we_o      => biu_we_o,
        biu_d_o       => biu_d_o,
        biu_q_i       => biu_q_i,
        biu_ack_i     => biu_ack_i,
        biu_err_i     => biu_err_i
      );
end architecture vhdl_target;
