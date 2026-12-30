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
--              pu_riscv_if Verilog binding                                   --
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
architecture verilog_target of pu_riscv_if_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_if is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN           : integer;
        ILEN           : integer;
        PARCEL_SIZE    : integer;
        EXCEPTION_SIZE : integer;
        PC_INIT        : std_logic_vector(XLEN - 1 downto 0)
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn                 : in  std_logic;
        clk                  : in  std_logic;
        id_stall             : in  std_logic;
        if_stall_nxt_pc      : in  std_logic;
        if_parcel            : in  std_logic_vector(PARCEL_SIZE-1 downto 0);
        if_parcel_pc         : in  std_logic_vector(XLEN-1 downto 0);
        if_parcel_valid      : in  std_logic_vector(PARCEL_SIZE/16-1 downto 0);
        if_parcel_misaligned : in  std_logic;
        if_parcel_error : in  std_logic;
        if_parcel_page_fault : in  std_logic;
        if_instr             : out std_logic_vector(ILEN-1 downto 0);
        if_bubble            : out std_logic;
        if_exception         : out std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        bp_bp_predict        : in  std_logic_vector(1 downto 0);
        if_bp_predict        : out std_logic_vector(1 downto 0);
        bu_flush             : in  std_logic;
        st_flush             : in  std_logic;
        du_flush             : in  std_logic;
        bu_nxt_pc            : in  std_logic_vector(XLEN-1 downto 0);
        st_nxt_pc            : in  std_logic_vector(XLEN-1 downto 0);
        if_nxt_pc            : out std_logic_vector(XLEN-1 downto 0);
        if_stall             : out std_logic;
        if_flush             : out std_logic;
        if_pc                : out std_logic_vector(XLEN-1 downto 0)
      );
    end component pu_riscv_if;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_if
      generic map (
        XLEN           => XLEN,
        ILEN           => ILEN,
        PARCEL_SIZE    => PARCEL_SIZE,
        EXCEPTION_SIZE => EXCEPTION_SIZE,
        PC_INIT        => PC_INIT(XLEN - 1 downto 0)
      )
      port map (
        rstn                 => rstn,
        clk                  => clk,
        id_stall             => id_stall,
        if_stall_nxt_pc      => if_stall_nxt_pc,
        if_parcel            => if_parcel,
        if_parcel_pc         => if_parcel_pc,
        if_parcel_valid      => if_parcel_valid,
        if_parcel_misaligned => if_parcel_misaligned,
        if_parcel_error => if_parcel_error,
        if_parcel_page_fault => if_parcel_page_fault,
        if_instr             => if_instr,
        if_bubble            => if_bubble,
        if_exception         => if_exception,
        bp_bp_predict        => bp_bp_predict,
        if_bp_predict        => if_bp_predict,
        bu_flush             => bu_flush,
        st_flush             => st_flush,
        du_flush             => du_flush,
        bu_nxt_pc            => bu_nxt_pc,
        st_nxt_pc            => st_nxt_pc,
        if_nxt_pc            => if_nxt_pc,
        if_stall             => if_stall,
        if_flush             => if_flush,
        if_pc                => if_pc
      );
end architecture verilog_target;
