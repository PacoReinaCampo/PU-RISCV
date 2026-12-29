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
--              pu_riscv_du VHDL binding                                      --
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
architecture vhdl_target of pu_riscv_du_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_du is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN            : integer;
        PLEN            : integer;
        ILEN            : integer;
        EXCEPTION_SIZE  : integer;
        DU_ADDR_SIZE    : integer;
        MAX_BREAKPOINTS : integer;
        BREAKPOINTS     : integer
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn          : in  std_logic;
        clk           : in  std_logic;
        dbg_stall     : in  std_logic;
        dbg_strb      : in  std_logic;
        dbg_we        : in  std_logic;
        dbg_addr      : in  std_logic_vector(63 downto 0);
        dbg_dati      : in  std_logic_vector(XLEN-1 downto 0);
        dbg_dato      : out std_logic_vector(XLEN-1 downto 0);
        dbg_ack       : out std_logic;
        dbg_bp        : out std_logic;
        du_stall      : out std_logic;
        du_stall_dly  : out std_logic;
        du_flush      : out std_logic;
        du_we_rf      : out std_logic;
        du_we_frf     : out std_logic;
        du_we_csr     : out std_logic;
        du_we_pc      : out std_logic;
        du_addr       : out std_logic_vector(DU_ADDR_SIZE-1 downto 0);
        du_dato       : out std_logic_vector(XLEN-1 downto 0);
        du_ie         : out std_logic_vector(31 downto 0);
        du_dati_rf    : in  std_logic_vector(XLEN-1 downto 0);
        du_dati_frf   : in  std_logic_vector(XLEN-1 downto 0);
        st_csr_rval   : in  std_logic_vector(XLEN-1 downto 0);
        if_pc         : in  std_logic_vector(XLEN-1 downto 0);
        id_pc         : in  std_logic_vector(XLEN-1 downto 0);
        ex_pc         : in  std_logic_vector(XLEN-1 downto 0);
        bu_nxt_pc     : in  std_logic_vector(XLEN-1 downto 0);
        bu_flush      : in  std_logic;
        st_flush      : in  std_logic;
        if_instr      : in  std_logic_vector(ILEN-1 downto 0);
        mem_instr     : in  std_logic_vector(ILEN-1 downto 0);
        if_bubble     : in  std_logic;
        mem_bubble    : in  std_logic;
        mem_exception : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        mem_memadr    : in  std_logic_vector(XLEN-1 downto 0);
        dmem_ack      : in  std_logic;
        ex_stall      : in  std_logic;
        du_exceptions : in  std_logic_vector(31 downto 0)
      );
    end component pu_riscv_du;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_du
      generic map (
        XLEN            => XLEN,
        PLEN            => PLEN,
        ILEN            => ILEN,
        EXCEPTION_SIZE  => EXCEPTION_SIZE,
        DU_ADDR_SIZE    => DU_ADDR_SIZE,
        MAX_BREAKPOINTS => MAX_BREAKPOINTS,
        BREAKPOINTS     => BREAKPOINTS
      )
      port map (
        rstn          => rstn,
        clk           => clk,
        dbg_stall     => dbg_stall,
        dbg_strb      => dbg_strb,
        dbg_we        => dbg_we,
        dbg_addr      => std_logic_vector(resize(unsigned(dbg_addr), 64)),
        dbg_dati      => dbg_dati,
        dbg_dato      => dbg_dato,
        dbg_ack       => dbg_ack,
        dbg_bp        => dbg_bp,
        du_stall      => du_stall,
        du_stall_dly  => du_stall_dly,
        du_flush      => du_flush,
        du_we_rf      => du_we_rf,
        du_we_frf     => du_we_frf,
        du_we_csr     => du_we_csr,
        du_we_pc      => du_we_pc,
        du_addr       => du_addr,
        du_dato       => du_dato,
        du_ie         => du_ie,
        du_dati_rf    => du_dati_rf,
        du_dati_frf   => du_dati_frf,
        st_csr_rval   => st_csr_rval,
        if_pc         => if_pc,
        id_pc         => id_pc,
        ex_pc         => ex_pc,
        bu_nxt_pc     => bu_nxt_pc,
        bu_flush      => bu_flush,
        st_flush      => st_flush,
        if_instr      => if_instr,
        mem_instr     => mem_instr,
        if_bubble     => if_bubble,
        mem_bubble    => mem_bubble,
        mem_exception => mem_exception,
        mem_memadr    => mem_memadr,
        dmem_ack      => dmem_ack,
        ex_stall      => ex_stall,
        du_exceptions => du_exceptions
      );
end architecture vhdl_target;
