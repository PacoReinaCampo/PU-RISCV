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
--              OSVVM / Wishbone                                              --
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
  component pu_riscv_wb is
    generic (
      -- Match the word width and implementation parameters to the selected DUT.
      XLEN             : integer;
      PLEN             : integer;
      PARCEL_SIZE      : integer;
      MULT_LATENCY     : integer;
      HAS_FPU          : integer;
      HAS_MMU          : integer;
      IS_RV32E         : integer;
      ICACHE_SIZE      : integer;
      DCACHE_SIZE      : integer;
      ICACHE_WAYS      : integer;
      WRITEBUFFER_SIZE : integer;
      MTVEC_DEFAULT    : std_logic_vector(XLEN - 1 downto 0)
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk      : in    std_logic;
      hresetn   : in    std_logic;
      pma_cfg_i : in    std_logic_vector(4 * 14 - 1 downto 0);
      pma_adr_i : in    std_logic_vector(4 * XLEN - 1 downto 0);
      -- Instruction WishBone control and address.
      wb_ins_cyc_o : out   std_logic;
      wb_ins_stb_o : out   std_logic;
      wb_ins_we_o  : out   std_logic;
      wb_ins_adr_o : out   std_logic_vector(XLEN - 1 downto 0);
      wb_ins_sel_o : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      wb_ins_cti_o : out   std_logic_vector(3 - 1 downto 0);
      wb_ins_bte_o : out   std_logic_vector(2 - 1 downto 0);
      -- Instruction WishBone data.
      wb_ins_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
      wb_ins_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
      -- Instruction WishBone termination and flow control.
      wb_ins_ack_i : in    std_logic;
      wb_ins_err_i : in    std_logic;
      wb_ins_rty_i : in    std_logic_vector(3 - 1 downto 0);
      -- Data WishBone control and address.
      wb_dat_cyc_o : out   std_logic;
      wb_dat_stb_o : out   std_logic;
      wb_dat_we_o  : out   std_logic;
      wb_dat_adr_o : out   std_logic_vector(XLEN - 1 downto 0);
      wb_dat_sel_o : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      wb_dat_cti_o : out   std_logic_vector(3 - 1 downto 0);
      wb_dat_bte_o : out   std_logic_vector(2 - 1 downto 0);
      -- Data WishBone data.
      wb_dat_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
      wb_dat_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
      -- Data WishBone termination and flow control.
      wb_dat_ack_i : in    std_logic;
      wb_dat_err_i : in    std_logic;
      wb_dat_rty_i : in    std_logic_vector(3 - 1 downto 0);
      ext_nmi      : in    std_logic;
      ext_tint     : in    std_logic;
      ext_sint     : in    std_logic;
      ext_int      : in    std_logic_vector(4 - 1 downto 0);
      dbg_stall    : in    std_logic;
      dbg_strb     : in    std_logic;
      dbg_we       : in    std_logic;
      dbg_addr     : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dati     : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dato     : out   std_logic_vector(XLEN - 1 downto 0);
      dbg_ack      : out   std_logic;
      dbg_bp       : out   std_logic
    );
  end component;

  component pu_riscv_module_wb is
    generic (
      -- Match the word width and implementation parameters to the selected DUT.
      XLEN              : integer;
      PLEN              : integer;
      PARCEL_SIZE       : integer;
      MULT_LATENCY      : integer;
      HAS_FPU           : integer;
      HAS_MMU           : integer;
      IS_RV32E          : integer;
      ICACHE_SIZE       : integer;
      DCACHE_SIZE       : integer;
      ICACHE_BLOCK_SIZE : integer;
      DCACHE_BLOCK_SIZE : integer;
      ICACHE_WAYS       : integer;
      WRITEBUFFER_SIZE  : integer;
      MTVEC_DEFAULT     : std_logic_vector(XLEN - 1 downto 0)
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk      : in    std_logic;
      hresetn   : in    std_logic;
      pma_cfg_i : in    std_logic_vector(4 * 14 - 1 downto 0);
      pma_adr_i : in    std_logic_vector(4 * XLEN - 1 downto 0);
      -- Instruction WishBone control and address.
      wb_ins_cyc_o : out   std_logic;
      wb_ins_stb_o : out   std_logic;
      wb_ins_we_o  : out   std_logic;
      wb_ins_adr_o : out   std_logic_vector(XLEN - 1 downto 0);
      wb_ins_sel_o : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      wb_ins_cti_o : out   std_logic_vector(3 - 1 downto 0);
      wb_ins_bte_o : out   std_logic_vector(2 - 1 downto 0);
      -- Instruction WishBone data.
      wb_ins_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
      wb_ins_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
      -- Instruction WishBone termination and flow control.
      wb_ins_ack_i : in    std_logic;
      wb_ins_err_i : in    std_logic;
      wb_ins_rty_i : in    std_logic_vector(3 - 1 downto 0);
      -- Data WishBone control and address.
      wb_dat_cyc_o : out   std_logic;
      wb_dat_stb_o : out   std_logic;
      wb_dat_we_o  : out   std_logic;
      wb_dat_adr_o : out   std_logic_vector(XLEN - 1 downto 0);
      wb_dat_sel_o : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      wb_dat_cti_o : out   std_logic_vector(3 - 1 downto 0);
      wb_dat_bte_o : out   std_logic_vector(2 - 1 downto 0);
      -- Data WishBone data.
      wb_dat_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
      wb_dat_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
      -- Data WishBone termination and flow control.
      wb_dat_ack_i : in    std_logic;
      wb_dat_err_i : in    std_logic;
      wb_dat_rty_i : in    std_logic_vector(3 - 1 downto 0);
      ext_nmi      : in    std_logic;
      ext_tint     : in    std_logic;
      ext_sint     : in    std_logic;
      ext_int      : in    std_logic_vector(4 - 1 downto 0);
      dbg_stall    : in    std_logic;
      dbg_strb     : in    std_logic;
      dbg_we       : in    std_logic;
      dbg_addr     : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dati     : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dato     : out   std_logic_vector(XLEN - 1 downto 0);
      dbg_ack      : out   std_logic;
      dbg_bp       : out   std_logic
    );
  end component;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Bind the processor directly for a processor-level test.
  gen_pu : if not WRAPPER generate
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_wb
      generic map (
        XLEN             => XLEN,
        PLEN             => XLEN,
        PARCEL_SIZE      => 32,
        MULT_LATENCY     => MULT_LATENCY,
        HAS_FPU          => HAS_FPU,
        HAS_MMU          => HAS_MMU,
        IS_RV32E         => 0,
        ICACHE_SIZE      => ICACHE_SIZE,
        DCACHE_SIZE      => DCACHE_SIZE,
        ICACHE_WAYS      => 1,
        WRITEBUFFER_SIZE => WRITEBUFFER_SIZE,
        MTVEC_DEFAULT    => std_logic_vector(resize(unsigned'(x"80000004"), XLEN))
      )
      port map (
        hresetn      => hresetn,
        hclk         => hclk,
        pma_cfg_i    => pma_cfg_i,
        pma_adr_i    => pma_adr_i,
        wb_ins_adr_o => wb_ins_adr_o,
        wb_ins_dat_o => wb_ins_dat_o,
        wb_ins_sel_o => wb_ins_sel_o,
        wb_ins_we_o  => wb_ins_we_o,
        wb_ins_cyc_o => wb_ins_cyc_o,
        wb_ins_stb_o => wb_ins_stb_o,
        wb_ins_cti_o => wb_ins_cti_o,
        wb_ins_bte_o => wb_ins_bte_o,
        wb_ins_dat_i => wb_ins_dat_i,
        wb_ins_ack_i => wb_ins_ack_i,
        wb_ins_err_i => wb_ins_err_i,
        wb_ins_rty_i => wb_ins_rty_i,
        wb_dat_adr_o => wb_dat_adr_o,
        wb_dat_dat_o => wb_dat_dat_o,
        wb_dat_sel_o => wb_dat_sel_o,
        wb_dat_we_o  => wb_dat_we_o,
        wb_dat_stb_o => wb_dat_stb_o,
        wb_dat_cyc_o => wb_dat_cyc_o,
        wb_dat_cti_o => wb_dat_cti_o,
        wb_dat_bte_o => wb_dat_bte_o,
        wb_dat_dat_i => wb_dat_dat_i,
        wb_dat_ack_i => wb_dat_ack_i,
        wb_dat_err_i => wb_dat_err_i,
        wb_dat_rty_i => wb_dat_rty_i,
        ext_nmi      => '0',
        ext_tint     => '0',
        ext_sint     => '0',
        ext_int      => (others => '0'),
        dbg_stall    => dbg_stall,
        dbg_strb     => dbg_strb,
        dbg_we       => dbg_we,
        dbg_addr     => dbg_addr,
        dbg_dati     => dbg_dati,
        dbg_dato     => dbg_dato,
        dbg_ack      => dbg_ack,
        dbg_bp       => open
      );

  end generate gen_pu;

  -- Exercise the module wrapper when selected at elaboration.
  gen_module : if WRAPPER generate
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_module_wb
      generic map (
        XLEN         => XLEN,
        PLEN         => XLEN,
        PARCEL_SIZE  => 32,
        MULT_LATENCY => MULT_LATENCY,
        HAS_FPU      => HAS_FPU,
        HAS_MMU      => HAS_MMU,
        IS_RV32E     => 0,
        ICACHE_SIZE  => ICACHE_SIZE,
        DCACHE_SIZE  => DCACHE_SIZE,
        -- Match the line size used by the direct processor and VHDL wrappers.
        ICACHE_BLOCK_SIZE => 64,
        DCACHE_BLOCK_SIZE => 64,
        ICACHE_WAYS       => 1,
        WRITEBUFFER_SIZE  => WRITEBUFFER_SIZE,
        MTVEC_DEFAULT     => std_logic_vector(resize(unsigned'(x"80000004"), XLEN))
      )
      port map (
        hresetn      => hresetn,
        hclk         => hclk,
        pma_cfg_i    => pma_cfg_i,
        pma_adr_i    => pma_adr_i,
        wb_ins_adr_o => wb_ins_adr_o,
        wb_ins_dat_o => wb_ins_dat_o,
        wb_ins_sel_o => wb_ins_sel_o,
        wb_ins_we_o  => wb_ins_we_o,
        wb_ins_cyc_o => wb_ins_cyc_o,
        wb_ins_stb_o => wb_ins_stb_o,
        wb_ins_cti_o => wb_ins_cti_o,
        wb_ins_bte_o => wb_ins_bte_o,
        wb_ins_dat_i => wb_ins_dat_i,
        wb_ins_ack_i => wb_ins_ack_i,
        wb_ins_err_i => wb_ins_err_i,
        wb_ins_rty_i => wb_ins_rty_i,
        wb_dat_adr_o => wb_dat_adr_o,
        wb_dat_dat_o => wb_dat_dat_o,
        wb_dat_sel_o => wb_dat_sel_o,
        wb_dat_we_o  => wb_dat_we_o,
        wb_dat_stb_o => wb_dat_stb_o,
        wb_dat_cyc_o => wb_dat_cyc_o,
        wb_dat_cti_o => wb_dat_cti_o,
        wb_dat_bte_o => wb_dat_bte_o,
        wb_dat_dat_i => wb_dat_dat_i,
        wb_dat_ack_i => wb_dat_ack_i,
        wb_dat_err_i => wb_dat_err_i,
        wb_dat_rty_i => wb_dat_rty_i,
        ext_nmi      => '0',
        ext_tint     => '0',
        ext_sint     => '0',
        ext_int      => (others => '0'),
        dbg_stall    => dbg_stall,
        dbg_strb     => dbg_strb,
        dbg_we       => dbg_we,
        dbg_addr     => dbg_addr,
        dbg_dati     => dbg_dati,
        dbg_dato     => dbg_dato,
        dbg_ack      => dbg_ack,
        dbg_bp       => open
      );

  end generate gen_module;

end architecture;
