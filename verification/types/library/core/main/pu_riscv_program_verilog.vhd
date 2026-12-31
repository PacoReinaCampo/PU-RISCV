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
--              Verilog program target binding                                --
--              VHDL types                                                    --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2020-2021 by the author(s)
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
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Keep the component declaration local to the selected RTL interface.
architecture mixed of pu_riscv_program_dut is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_core is
    generic (
      -- Match the word width and implementation parameters to the selected DUT.
      XLEN          : integer;
      PLEN          : integer;
      PARCEL_SIZE   : integer;
      MULT_LATENCY  : integer;
      IS_RV32E      : integer;
      PC_INIT       : std_logic_vector(XLEN - 1 downto 0);
      MTVEC_DEFAULT : std_logic_vector(XLEN - 1 downto 0)
    );
    port (
      -- The selected DUT and the stimulus process share these reset, clock and data pins.
      rstn                 : in    std_logic;
      clk                  : in    std_logic;
      if_stall_nxt_pc      : in    std_logic;
      if_nxt_pc            : out   std_logic_vector(XLEN - 1 downto 0);
      if_stall             : out   std_logic;
      if_flush             : out   std_logic;
      if_parcel            : in    std_logic_vector(PARCEL_SIZE - 1 downto 0);
      if_parcel_pc         : in    std_logic_vector(XLEN - 1 downto 0);
      if_parcel_valid      : in    std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
      if_parcel_misaligned : in    std_logic;
      if_parcel_error      : in    std_logic;
      if_parcel_page_fault : in    std_logic;
      dmem_adr             : out   std_logic_vector(XLEN - 1 downto 0);
      dmem_d               : out   std_logic_vector(XLEN - 1 downto 0);
      dmem_q               : in    std_logic_vector(XLEN - 1 downto 0);
      dmem_we              : out   std_logic;
      dmem_size            : out   std_logic_vector(3 - 1 downto 0);
      dmem_req             : out   std_logic;
      dmem_ack             : in    std_logic;
      dmem_err             : in    std_logic;
      dmem_misaligned      : in    std_logic;
      dmem_page_fault      : in    std_logic;
      st_prv               : out   std_logic_vector(2 - 1 downto 0);
      st_pmpcfg            : out   std_logic_vector(16 * 8 - 1 downto 0);
      st_pmpaddr           : out   std_logic_vector(16 * XLEN - 1 downto 0);
      bu_cacheflush        : out   std_logic;
      ext_nmi              : in    std_logic;
      ext_tint             : in    std_logic;
      ext_sint             : in    std_logic;
      ext_int              : in    std_logic_vector(4 - 1 downto 0);
      dbg_stall            : in    std_logic;
      dbg_strb             : in    std_logic;
      dbg_we               : in    std_logic;
      dbg_addr             : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dati             : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dato             : out   std_logic_vector(XLEN - 1 downto 0);
      dbg_ack              : out   std_logic;
      dbg_bp               : out   std_logic
    );
  end component;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Connect the selected RTL implementation to the test interface.
  u_dut : pu_riscv_core
    generic map (
      XLEN          => XLEN,
      PLEN          => XLEN,
      PARCEL_SIZE   => FETCH_BITS,
      MULT_LATENCY  => MULT_LATENCY,
      IS_RV32E      => 0,
      PC_INIT       => std_logic_vector(resize(unsigned'(x"80000000"), XLEN)),
      MTVEC_DEFAULT => std_logic_vector(resize(unsigned'(x"80000004"), XLEN))
    )
    port map (
      rstn                 => rstn,
      clk                  => clk,
      if_stall_nxt_pc      => if_stall_nxt_pc,
      if_nxt_pc            => if_nxt_pc,
      if_stall             => if_stall,
      if_flush             => if_flush,
      if_parcel            => if_parcel,
      if_parcel_pc         => if_parcel_pc,
      if_parcel_valid      => if_parcel_valid,
      if_parcel_misaligned => if_parcel_misaligned,
      if_parcel_error      => '0',
      if_parcel_page_fault => if_parcel_page_fault,
      dmem_adr             => dmem_adr,
      dmem_d               => dmem_d,
      dmem_q               => dmem_q,
      dmem_we              => dmem_we,
      dmem_size            => dmem_size,
      dmem_req             => dmem_req,
      dmem_ack             => dmem_ack,
      dmem_err             => dmem_err,
      dmem_misaligned      => dmem_misaligned,
      dmem_page_fault      => dmem_page_fault,
      st_prv               => open,
      st_pmpcfg            => open,
      st_pmpaddr           => open,
      bu_cacheflush        => open,
      ext_nmi              => ext_nmi,
      ext_tint             => '0',
      ext_sint             => '0',
      ext_int              => (others => '0'),
      dbg_stall            => dbg_stall,
      dbg_strb             => dbg_strb,
      dbg_we               => dbg_strb,
      dbg_addr             => std_logic_vector(to_unsigned(16#1000#, XLEN)),
      dbg_dati             => (others => '0'),
      dbg_dato             => open,
      dbg_ack              => dbg_ack,
      dbg_bp               => open
    );

end architecture;
