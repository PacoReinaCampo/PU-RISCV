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
--              VHDL procedures / AHB4                                        --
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
  -- Each row is a PMA entry in the VHDL processor interface.
  signal cfg : std_logic_matrix_t(3 downto 0)(13 downto 0);
  signal adr : std_logic_matrix_t(3 downto 0)(XLEN - 1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert MULT_LATENCY <= 3 report "Multiplier latency exceeds the hardware limit" severity failure;
  -- Connect the physical memory attributes by region index.
  gen_pma : for i in 0 to 3 generate
    cfg(i) <= pma_cfg_i((i + 1) * 14 - 1 downto i * 14);
    adr(i) <= pma_adr_i((i + 1) * XLEN - 1 downto i * XLEN);
  end generate gen_pma;

  -- Connect the selected RTL implementation to the test interface.
  u_dut : entity work.pu_riscv_ahb4
    generic map (
      XLEN             => XLEN,
      PLEN             => XLEN,
      PARCEL_SIZE      => FETCH_BITS,
      MULT_LATENCY     => MULT_LATENCY,
      HAS_FPU          => std_logic'val(2 + HAS_FPU),
      HAS_MMU          => std_logic'val(2 + HAS_MMU),
      IS_RV32E         => '0',
      ICACHE_SIZE      => ICACHE_SIZE,
      DCACHE_SIZE      => DCACHE_SIZE,
      ICACHE_WAYS      => 1,
      WRITEBUFFER_SIZE => WRITEBUFFER_SIZE,
      MTVEC_DEFAULT    => x"0000000080000004"
    )
    port map (
      hresetn       => hresetn,
      hclk          => hclk,
      pma_cfg_i     => cfg,
      pma_adr_i     => adr,
      ins_hsel      => ins_hsel,
      ins_haddr     => ins_haddr,
      ins_hwdata    => ins_hwdata,
      ins_hrdata    => ins_hrdata,
      ins_hwrite    => ins_hwrite,
      ins_hsize     => ins_hsize,
      ins_hburst    => ins_hburst,
      ins_hprot     => ins_hprot,
      ins_htrans    => ins_htrans,
      ins_hmastlock => ins_hmastlock,
      ins_hready    => ins_hready,
      ins_hresp     => ins_hresp,
      dat_hsel      => dat_hsel,
      dat_haddr     => dat_haddr,
      dat_hwdata    => dat_hwdata,
      dat_hrdata    => dat_hrdata,
      dat_hwrite    => dat_hwrite,
      dat_hsize     => dat_hsize,
      dat_hburst    => dat_hburst,
      dat_hprot     => dat_hprot,
      dat_htrans    => dat_htrans,
      dat_hmastlock => dat_hmastlock,
      dat_hready    => dat_hready,
      dat_hresp     => dat_hresp,
      ext_nmi       => '0',
      ext_tint      => '0',
      ext_sint      => '0',
      ext_int       => (others => '0'),
      dbg_stall     => dbg_stall,
      dbg_strb      => dbg_strb,
      dbg_we        => dbg_we,
      dbg_addr      => dbg_addr,
      dbg_dati      => dbg_dati,
      dbg_dato      => dbg_dato,
      dbg_ack       => dbg_ack,
      dbg_bp        => open
    );

end architecture;
