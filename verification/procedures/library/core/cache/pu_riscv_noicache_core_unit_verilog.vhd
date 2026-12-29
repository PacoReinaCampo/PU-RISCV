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
--              pu_riscv_noicache_core Verilog binding                        --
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
architecture verilog_target of pu_riscv_noicache_core_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_noicache_core is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN        : integer;
        PLEN        : integer;
        PARCEL_SIZE : integer
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn                 : in  std_logic;
        clk                  : in  std_logic;
        if_stall_nxt_pc      : out std_logic;
        if_stall             : in  std_logic;
        if_flush             : in  std_logic;
        if_nxt_pc            : in  std_logic_vector(XLEN-1 downto 0);
        if_parcel_pc         : out std_logic_vector(XLEN-1 downto 0);
        if_parcel            : out std_logic_vector(PARCEL_SIZE-1 downto 0);
        if_parcel_valid      : out std_logic;
        if_parcel_misaligned : out std_logic;
        bu_cacheflush        : in  std_logic;
        dcflush_rdy          : in  std_logic;
        st_prv               : in  std_logic_vector(1 downto 0);
        biu_stb              : out std_logic;
        biu_stb_ack          : in  std_logic;
        biu_adri             : out std_logic_vector(PLEN-1 downto 0);
        biu_adro             : in  std_logic_vector(PLEN-1 downto 0);
        biu_size             : out std_logic_vector(2 downto 0);
        biu_type             : out std_logic_vector(2 downto 0);
        biu_lock             : out std_logic;
        biu_we               : out std_logic;
        biu_di               : out std_logic_vector(XLEN-1 downto 0);
        biu_do               : in  std_logic_vector(XLEN-1 downto 0);
        biu_ack              : in  std_logic;
        biu_err              : in  std_logic;
        biu_is_cacheable     : out std_logic;
        biu_is_instruction   : out std_logic;
        biu_prv              : out std_logic_vector(1 downto 0)
      );
    end component pu_riscv_noicache_core;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_noicache_core
      generic map (
        XLEN        => XLEN,
        PLEN        => PLEN,
        PARCEL_SIZE => PARCEL_SIZE
      )
      port map (
        rstn                 => rstn,
        clk                  => clk,
        if_stall_nxt_pc      => if_stall_nxt_pc,
        if_stall             => if_stall,
        if_flush             => if_flush,
        if_nxt_pc            => if_nxt_pc,
        if_parcel_pc         => if_parcel_pc,
        if_parcel            => if_parcel,
        if_parcel_valid      => if_parcel_valid,
        if_parcel_misaligned => if_parcel_misaligned,
        bu_cacheflush        => bu_cacheflush,
        dcflush_rdy          => dcflush_rdy,
        st_prv               => st_prv,
        biu_stb              => biu_stb,
        biu_stb_ack          => biu_stb_ack,
        biu_adri             => biu_adri,
        biu_adro             => biu_adro,
        biu_size             => biu_size,
        biu_type             => biu_type,
        biu_lock             => biu_lock,
        biu_we               => biu_we,
        biu_di               => biu_di,
        biu_do               => biu_do,
        biu_ack              => biu_ack,
        biu_err              => biu_err,
        biu_is_cacheable     => biu_is_cacheable,
        biu_is_instruction   => biu_is_instruction,
        biu_prv              => biu_prv
      );
end architecture verilog_target;
