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
--              VHDL program target binding                                   --
--              OSVVM                                                         --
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
  use work.vhdl_pkg.all;

-- Keep the component declaration local to the selected RTL interface.
architecture native of pu_riscv_program_dut is
  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- The native decoder has a 64-bit instruction port, even for RV32I.
  signal parcel : std_logic_vector(63 downto 0);
  signal valid  : std_logic_vector(3 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert MULT_LATENCY <= 3 report "Multiplier latency exceeds the hardware limit" severity failure;
  -- One zero-extended instruction is presented for each four-byte PC step.
  parcel <= x"00000000" & if_parcel;
  valid  <= if_parcel_valid & if_parcel_valid;

  -- Connect the selected RTL implementation to the test interface.
  u_dut : entity work.pu_riscv_core
    generic map (
      XLEN          => XLEN,
      PLEN          => XLEN,
      PARCEL_SIZE   => 64,
      MULT_LATENCY  => MULT_LATENCY,
      IS_RV32E      => '0',
      MTVEC_DEFAULT => x"0000000080000004",
      ILEN          => 64
    )
    port map (
      rstn                 => rstn,
      clk                  => clk,
      if_stall_nxt_pc      => if_stall_nxt_pc,
      if_nxt_pc            => if_nxt_pc,
      if_stall             => if_stall,
      if_flush             => if_flush,
      if_parcel            => parcel,
      if_parcel_pc         => if_parcel_pc,
      if_parcel_valid      => valid,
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
      dbg_stall            => '0',
      dbg_strb             => '0',
      dbg_we               => '0',
      dbg_addr             => (others => '0'),
      dbg_dati             => (others => '0'),
      dbg_dato             => open,
      dbg_ack              => open,
      dbg_bp               => open
    );

end architecture;
