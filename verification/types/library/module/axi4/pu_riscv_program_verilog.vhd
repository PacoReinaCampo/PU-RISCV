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
--              VHDL types / AXI4                                             --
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
  component pu_riscv_axi4 is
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
      AXI_ADDR_WIDTH   : integer;
      AXI_DATA_WIDTH   : integer;
      AXI_STRB_WIDTH   : integer;
      MTVEC_DEFAULT    : std_logic_vector(XLEN - 1 downto 0)
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk      : in    std_logic;
      hresetn   : in    std_logic;
      pma_cfg_i : in    std_logic_vector(4 * 14 - 1 downto 0);
      pma_adr_i : in    std_logic_vector(4 * XLEN - 1 downto 0);
      -- Instruction AXI4 write address.
      axi4_ins_aw_id     : out   std_logic_vector(10 - 1 downto 0);
      axi4_ins_aw_addr   : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_ins_aw_len    : out   std_logic_vector(8 - 1 downto 0);
      axi4_ins_aw_size   : out   std_logic_vector(3 - 1 downto 0);
      axi4_ins_aw_burst  : out   std_logic_vector(2 - 1 downto 0);
      axi4_ins_aw_lock   : out   std_logic;
      axi4_ins_aw_cache  : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_aw_prot   : out   std_logic_vector(3 - 1 downto 0);
      axi4_ins_aw_qos    : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_aw_region : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_aw_user   : out   std_logic_vector(10 - 1 downto 0);
      axi4_ins_aw_valid  : out   std_logic;
      axi4_ins_aw_ready  : in    std_logic;
      -- Instruction AXI4 write data.
      axi4_ins_w_data  : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_ins_w_strb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      axi4_ins_w_last  : out   std_logic;
      axi4_ins_w_user  : out   std_logic_vector(10 - 1 downto 0);
      axi4_ins_w_valid : out   std_logic;
      axi4_ins_w_ready : in    std_logic;
      -- Instruction AXI4 write response.
      axi4_ins_b_id    : in    std_logic_vector(10 - 1 downto 0);
      axi4_ins_b_resp  : in    std_logic_vector(2 - 1 downto 0);
      axi4_ins_b_user  : in    std_logic_vector(10 - 1 downto 0);
      axi4_ins_b_valid : in    std_logic;
      axi4_ins_b_ready : out   std_logic;
      -- Instruction AXI4 read address.
      axi4_ins_ar_id     : out   std_logic_vector(10 - 1 downto 0);
      axi4_ins_ar_addr   : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_ins_ar_len    : out   std_logic_vector(8 - 1 downto 0);
      axi4_ins_ar_size   : out   std_logic_vector(3 - 1 downto 0);
      axi4_ins_ar_burst  : out   std_logic_vector(2 - 1 downto 0);
      axi4_ins_ar_lock   : out   std_logic;
      axi4_ins_ar_cache  : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_ar_prot   : out   std_logic_vector(3 - 1 downto 0);
      axi4_ins_ar_qos    : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_ar_region : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_ar_user   : out   std_logic_vector(10 - 1 downto 0);
      axi4_ins_ar_valid  : out   std_logic;
      axi4_ins_ar_ready  : in    std_logic;
      -- Instruction AXI4 read data.
      axi4_ins_r_id    : in    std_logic_vector(10 - 1 downto 0);
      axi4_ins_r_data  : in    std_logic_vector(XLEN - 1 downto 0);
      axi4_ins_r_resp  : in    std_logic_vector(2 - 1 downto 0);
      axi4_ins_r_last  : in    std_logic;
      axi4_ins_r_user  : in    std_logic_vector(10 - 1 downto 0);
      axi4_ins_r_valid : in    std_logic;
      axi4_ins_r_ready : out   std_logic;
      -- Data AXI4 write address.
      axi4_dat_aw_id     : out   std_logic_vector(10 - 1 downto 0);
      axi4_dat_aw_addr   : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_dat_aw_len    : out   std_logic_vector(8 - 1 downto 0);
      axi4_dat_aw_size   : out   std_logic_vector(3 - 1 downto 0);
      axi4_dat_aw_burst  : out   std_logic_vector(2 - 1 downto 0);
      axi4_dat_aw_lock   : out   std_logic;
      axi4_dat_aw_cache  : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_aw_prot   : out   std_logic_vector(3 - 1 downto 0);
      axi4_dat_aw_qos    : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_aw_region : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_aw_user   : out   std_logic_vector(10 - 1 downto 0);
      axi4_dat_aw_valid  : out   std_logic;
      axi4_dat_aw_ready  : in    std_logic;
      -- Data AXI4 write data.
      axi4_dat_w_data  : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_dat_w_strb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      axi4_dat_w_last  : out   std_logic;
      axi4_dat_w_user  : out   std_logic_vector(10 - 1 downto 0);
      axi4_dat_w_valid : out   std_logic;
      axi4_dat_w_ready : in    std_logic;
      -- Data AXI4 write response.
      axi4_dat_b_id    : in    std_logic_vector(10 - 1 downto 0);
      axi4_dat_b_resp  : in    std_logic_vector(2 - 1 downto 0);
      axi4_dat_b_user  : in    std_logic_vector(10 - 1 downto 0);
      axi4_dat_b_valid : in    std_logic;
      axi4_dat_b_ready : out   std_logic;
      -- Data AXI4 read address.
      axi4_dat_ar_id     : out   std_logic_vector(10 - 1 downto 0);
      axi4_dat_ar_addr   : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_dat_ar_len    : out   std_logic_vector(8 - 1 downto 0);
      axi4_dat_ar_size   : out   std_logic_vector(3 - 1 downto 0);
      axi4_dat_ar_burst  : out   std_logic_vector(2 - 1 downto 0);
      axi4_dat_ar_lock   : out   std_logic;
      axi4_dat_ar_cache  : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_ar_prot   : out   std_logic_vector(3 - 1 downto 0);
      axi4_dat_ar_qos    : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_ar_region : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_ar_user   : out   std_logic_vector(10 - 1 downto 0);
      axi4_dat_ar_valid  : out   std_logic;
      axi4_dat_ar_ready  : in    std_logic;
      -- Data AXI4 read data.
      axi4_dat_r_id    : in    std_logic_vector(10 - 1 downto 0);
      axi4_dat_r_data  : in    std_logic_vector(XLEN - 1 downto 0);
      axi4_dat_r_resp  : in    std_logic_vector(2 - 1 downto 0);
      axi4_dat_r_last  : in    std_logic;
      axi4_dat_r_user  : in    std_logic_vector(10 - 1 downto 0);
      axi4_dat_r_valid : in    std_logic;
      axi4_dat_r_ready : out   std_logic;
      ext_nmi          : in    std_logic;
      ext_tint         : in    std_logic;
      ext_sint         : in    std_logic;
      ext_int          : in    std_logic_vector(4 - 1 downto 0);
      dbg_stall        : in    std_logic;
      dbg_strb         : in    std_logic;
      dbg_we           : in    std_logic;
      dbg_addr         : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dati         : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dato         : out   std_logic_vector(XLEN - 1 downto 0);
      dbg_ack          : out   std_logic;
      dbg_bp           : out   std_logic
    );
  end component;

  component pu_riscv_module_axi4 is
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
      AXI_ADDR_WIDTH    : integer;
      AXI_DATA_WIDTH    : integer;
      AXI_STRB_WIDTH    : integer;
      MTVEC_DEFAULT     : std_logic_vector(XLEN - 1 downto 0)
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk      : in    std_logic;
      hresetn   : in    std_logic;
      pma_cfg_i : in    std_logic_vector(4 * 14 - 1 downto 0);
      pma_adr_i : in    std_logic_vector(4 * XLEN - 1 downto 0);
      -- Instruction AXI4 write address.
      axi4_ins_aw_id     : out   std_logic_vector(10 - 1 downto 0);
      axi4_ins_aw_addr   : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_ins_aw_len    : out   std_logic_vector(8 - 1 downto 0);
      axi4_ins_aw_size   : out   std_logic_vector(3 - 1 downto 0);
      axi4_ins_aw_burst  : out   std_logic_vector(2 - 1 downto 0);
      axi4_ins_aw_lock   : out   std_logic;
      axi4_ins_aw_cache  : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_aw_prot   : out   std_logic_vector(3 - 1 downto 0);
      axi4_ins_aw_qos    : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_aw_region : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_aw_user   : out   std_logic_vector(10 - 1 downto 0);
      axi4_ins_aw_valid  : out   std_logic;
      axi4_ins_aw_ready  : in    std_logic;
      -- Instruction AXI4 write data.
      axi4_ins_w_data  : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_ins_w_strb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      axi4_ins_w_last  : out   std_logic;
      axi4_ins_w_user  : out   std_logic_vector(10 - 1 downto 0);
      axi4_ins_w_valid : out   std_logic;
      axi4_ins_w_ready : in    std_logic;
      -- Instruction AXI4 write response.
      axi4_ins_b_id    : in    std_logic_vector(10 - 1 downto 0);
      axi4_ins_b_resp  : in    std_logic_vector(2 - 1 downto 0);
      axi4_ins_b_user  : in    std_logic_vector(10 - 1 downto 0);
      axi4_ins_b_valid : in    std_logic;
      axi4_ins_b_ready : out   std_logic;
      -- Instruction AXI4 read address.
      axi4_ins_ar_id     : out   std_logic_vector(10 - 1 downto 0);
      axi4_ins_ar_addr   : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_ins_ar_len    : out   std_logic_vector(8 - 1 downto 0);
      axi4_ins_ar_size   : out   std_logic_vector(3 - 1 downto 0);
      axi4_ins_ar_burst  : out   std_logic_vector(2 - 1 downto 0);
      axi4_ins_ar_lock   : out   std_logic;
      axi4_ins_ar_cache  : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_ar_prot   : out   std_logic_vector(3 - 1 downto 0);
      axi4_ins_ar_qos    : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_ar_region : out   std_logic_vector(4 - 1 downto 0);
      axi4_ins_ar_user   : out   std_logic_vector(10 - 1 downto 0);
      axi4_ins_ar_valid  : out   std_logic;
      axi4_ins_ar_ready  : in    std_logic;
      -- Instruction AXI4 read data.
      axi4_ins_r_id    : in    std_logic_vector(10 - 1 downto 0);
      axi4_ins_r_data  : in    std_logic_vector(XLEN - 1 downto 0);
      axi4_ins_r_resp  : in    std_logic_vector(2 - 1 downto 0);
      axi4_ins_r_last  : in    std_logic;
      axi4_ins_r_user  : in    std_logic_vector(10 - 1 downto 0);
      axi4_ins_r_valid : in    std_logic;
      axi4_ins_r_ready : out   std_logic;
      -- Data AXI4 write address.
      axi4_dat_aw_id     : out   std_logic_vector(10 - 1 downto 0);
      axi4_dat_aw_addr   : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_dat_aw_len    : out   std_logic_vector(8 - 1 downto 0);
      axi4_dat_aw_size   : out   std_logic_vector(3 - 1 downto 0);
      axi4_dat_aw_burst  : out   std_logic_vector(2 - 1 downto 0);
      axi4_dat_aw_lock   : out   std_logic;
      axi4_dat_aw_cache  : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_aw_prot   : out   std_logic_vector(3 - 1 downto 0);
      axi4_dat_aw_qos    : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_aw_region : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_aw_user   : out   std_logic_vector(10 - 1 downto 0);
      axi4_dat_aw_valid  : out   std_logic;
      axi4_dat_aw_ready  : in    std_logic;
      -- Data AXI4 write data.
      axi4_dat_w_data  : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_dat_w_strb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      axi4_dat_w_last  : out   std_logic;
      axi4_dat_w_user  : out   std_logic_vector(10 - 1 downto 0);
      axi4_dat_w_valid : out   std_logic;
      axi4_dat_w_ready : in    std_logic;
      -- Data AXI4 write response.
      axi4_dat_b_id    : in    std_logic_vector(10 - 1 downto 0);
      axi4_dat_b_resp  : in    std_logic_vector(2 - 1 downto 0);
      axi4_dat_b_user  : in    std_logic_vector(10 - 1 downto 0);
      axi4_dat_b_valid : in    std_logic;
      axi4_dat_b_ready : out   std_logic;
      -- Data AXI4 read address.
      axi4_dat_ar_id     : out   std_logic_vector(10 - 1 downto 0);
      axi4_dat_ar_addr   : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_dat_ar_len    : out   std_logic_vector(8 - 1 downto 0);
      axi4_dat_ar_size   : out   std_logic_vector(3 - 1 downto 0);
      axi4_dat_ar_burst  : out   std_logic_vector(2 - 1 downto 0);
      axi4_dat_ar_lock   : out   std_logic;
      axi4_dat_ar_cache  : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_ar_prot   : out   std_logic_vector(3 - 1 downto 0);
      axi4_dat_ar_qos    : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_ar_region : out   std_logic_vector(4 - 1 downto 0);
      axi4_dat_ar_user   : out   std_logic_vector(10 - 1 downto 0);
      axi4_dat_ar_valid  : out   std_logic;
      axi4_dat_ar_ready  : in    std_logic;
      -- Data AXI4 read data.
      axi4_dat_r_id    : in    std_logic_vector(10 - 1 downto 0);
      axi4_dat_r_data  : in    std_logic_vector(XLEN - 1 downto 0);
      axi4_dat_r_resp  : in    std_logic_vector(2 - 1 downto 0);
      axi4_dat_r_last  : in    std_logic;
      axi4_dat_r_user  : in    std_logic_vector(10 - 1 downto 0);
      axi4_dat_r_valid : in    std_logic;
      axi4_dat_r_ready : out   std_logic;
      ext_nmi          : in    std_logic;
      ext_tint         : in    std_logic;
      ext_sint         : in    std_logic;
      ext_int          : in    std_logic_vector(4 - 1 downto 0);
      dbg_stall        : in    std_logic;
      dbg_strb         : in    std_logic;
      dbg_we           : in    std_logic;
      dbg_addr         : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dati         : in    std_logic_vector(XLEN - 1 downto 0);
      dbg_dato         : out   std_logic_vector(XLEN - 1 downto 0);
      dbg_ack          : out   std_logic;
      dbg_bp           : out   std_logic
    );
  end component;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Bind the processor directly for a processor-level test.
  gen_pu : if not WRAPPER generate
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_axi4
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
        AXI_ADDR_WIDTH   => XLEN,
        AXI_DATA_WIDTH   => XLEN,
        AXI_STRB_WIDTH   => XLEN / 8,
        MTVEC_DEFAULT    => std_logic_vector(resize(unsigned'(x"80000004"), XLEN))
      )
      port map (
        hresetn            => hresetn,
        hclk               => hclk,
        pma_cfg_i          => pma_cfg_i,
        pma_adr_i          => pma_adr_i,
        axi4_ins_aw_id     => axi4_ins_aw_id,
        axi4_ins_aw_addr   => axi4_ins_aw_addr,
        axi4_ins_aw_len    => axi4_ins_aw_len,
        axi4_ins_aw_size   => axi4_ins_aw_size,
        axi4_ins_aw_burst  => axi4_ins_aw_burst,
        axi4_ins_aw_lock   => axi4_ins_aw_lock,
        axi4_ins_aw_cache  => axi4_ins_aw_cache,
        axi4_ins_aw_prot   => axi4_ins_aw_prot,
        axi4_ins_aw_qos    => axi4_ins_aw_qos,
        axi4_ins_aw_region => axi4_ins_aw_region,
        axi4_ins_aw_user   => axi4_ins_aw_user,
        axi4_ins_aw_valid  => axi4_ins_aw_valid,
        axi4_ins_aw_ready  => axi4_ins_aw_ready,
        axi4_ins_ar_id     => axi4_ins_ar_id,
        axi4_ins_ar_addr   => axi4_ins_ar_addr,
        axi4_ins_ar_len    => axi4_ins_ar_len,
        axi4_ins_ar_size   => axi4_ins_ar_size,
        axi4_ins_ar_burst  => axi4_ins_ar_burst,
        axi4_ins_ar_lock   => axi4_ins_ar_lock,
        axi4_ins_ar_cache  => axi4_ins_ar_cache,
        axi4_ins_ar_prot   => axi4_ins_ar_prot,
        axi4_ins_ar_qos    => axi4_ins_ar_qos,
        axi4_ins_ar_region => axi4_ins_ar_region,
        axi4_ins_ar_user   => axi4_ins_ar_user,
        axi4_ins_ar_valid  => axi4_ins_ar_valid,
        axi4_ins_ar_ready  => axi4_ins_ar_ready,
        axi4_ins_w_data    => axi4_ins_w_data,
        axi4_ins_w_strb    => axi4_ins_w_strb,
        axi4_ins_w_last    => axi4_ins_w_last,
        axi4_ins_w_user    => axi4_ins_w_user,
        axi4_ins_w_valid   => axi4_ins_w_valid,
        axi4_ins_w_ready   => axi4_ins_w_ready,
        axi4_ins_r_id      => axi4_ins_r_id,
        axi4_ins_r_data    => axi4_ins_r_data,
        axi4_ins_r_resp    => axi4_ins_r_resp,
        axi4_ins_r_last    => axi4_ins_r_last,
        axi4_ins_r_user    => axi4_ins_r_user,
        axi4_ins_r_valid   => axi4_ins_r_valid,
        axi4_ins_r_ready   => axi4_ins_r_ready,
        axi4_ins_b_id      => axi4_ins_b_id,
        axi4_ins_b_resp    => axi4_ins_b_resp,
        axi4_ins_b_user    => axi4_ins_b_user,
        axi4_ins_b_valid   => axi4_ins_b_valid,
        axi4_ins_b_ready   => axi4_ins_b_ready,
        axi4_dat_aw_id     => axi4_dat_aw_id,
        axi4_dat_aw_addr   => axi4_dat_aw_addr,
        axi4_dat_aw_len    => axi4_dat_aw_len,
        axi4_dat_aw_size   => axi4_dat_aw_size,
        axi4_dat_aw_burst  => axi4_dat_aw_burst,
        axi4_dat_aw_lock   => axi4_dat_aw_lock,
        axi4_dat_aw_cache  => axi4_dat_aw_cache,
        axi4_dat_aw_prot   => axi4_dat_aw_prot,
        axi4_dat_aw_qos    => axi4_dat_aw_qos,
        axi4_dat_aw_region => axi4_dat_aw_region,
        axi4_dat_aw_user   => axi4_dat_aw_user,
        axi4_dat_aw_valid  => axi4_dat_aw_valid,
        axi4_dat_aw_ready  => axi4_dat_aw_ready,
        axi4_dat_ar_id     => axi4_dat_ar_id,
        axi4_dat_ar_addr   => axi4_dat_ar_addr,
        axi4_dat_ar_len    => axi4_dat_ar_len,
        axi4_dat_ar_size   => axi4_dat_ar_size,
        axi4_dat_ar_burst  => axi4_dat_ar_burst,
        axi4_dat_ar_lock   => axi4_dat_ar_lock,
        axi4_dat_ar_cache  => axi4_dat_ar_cache,
        axi4_dat_ar_prot   => axi4_dat_ar_prot,
        axi4_dat_ar_qos    => axi4_dat_ar_qos,
        axi4_dat_ar_region => axi4_dat_ar_region,
        axi4_dat_ar_user   => axi4_dat_ar_user,
        axi4_dat_ar_valid  => axi4_dat_ar_valid,
        axi4_dat_ar_ready  => axi4_dat_ar_ready,
        axi4_dat_w_data    => axi4_dat_w_data,
        axi4_dat_w_strb    => axi4_dat_w_strb,
        axi4_dat_w_last    => axi4_dat_w_last,
        axi4_dat_w_user    => axi4_dat_w_user,
        axi4_dat_w_valid   => axi4_dat_w_valid,
        axi4_dat_w_ready   => axi4_dat_w_ready,
        axi4_dat_r_id      => axi4_dat_r_id,
        axi4_dat_r_data    => axi4_dat_r_data,
        axi4_dat_r_resp    => axi4_dat_r_resp,
        axi4_dat_r_last    => axi4_dat_r_last,
        axi4_dat_r_user    => axi4_dat_r_user,
        axi4_dat_r_valid   => axi4_dat_r_valid,
        axi4_dat_r_ready   => axi4_dat_r_ready,
        axi4_dat_b_id      => axi4_dat_b_id,
        axi4_dat_b_resp    => axi4_dat_b_resp,
        axi4_dat_b_user    => axi4_dat_b_user,
        axi4_dat_b_valid   => axi4_dat_b_valid,
        axi4_dat_b_ready   => axi4_dat_b_ready,
        ext_nmi            => '0',
        ext_tint           => '0',
        ext_sint           => '0',
        ext_int            => (others => '0'),
        dbg_stall          => dbg_stall,
        dbg_strb           => dbg_strb,
        dbg_we             => dbg_we,
        dbg_addr           => dbg_addr,
        dbg_dati           => dbg_dati,
        dbg_dato           => dbg_dato,
        dbg_ack            => dbg_ack,
        dbg_bp             => open
      );

  end generate gen_pu;

  -- Exercise the module wrapper when selected at elaboration.
  gen_module : if WRAPPER generate
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_module_axi4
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
        AXI_ADDR_WIDTH    => XLEN,
        AXI_DATA_WIDTH    => XLEN,
        AXI_STRB_WIDTH    => XLEN / 8,
        MTVEC_DEFAULT     => std_logic_vector(resize(unsigned'(x"80000004"), XLEN))
      )
      port map (
        hresetn            => hresetn,
        hclk               => hclk,
        pma_cfg_i          => pma_cfg_i,
        pma_adr_i          => pma_adr_i,
        axi4_ins_aw_id     => axi4_ins_aw_id,
        axi4_ins_aw_addr   => axi4_ins_aw_addr,
        axi4_ins_aw_len    => axi4_ins_aw_len,
        axi4_ins_aw_size   => axi4_ins_aw_size,
        axi4_ins_aw_burst  => axi4_ins_aw_burst,
        axi4_ins_aw_lock   => axi4_ins_aw_lock,
        axi4_ins_aw_cache  => axi4_ins_aw_cache,
        axi4_ins_aw_prot   => axi4_ins_aw_prot,
        axi4_ins_aw_qos    => axi4_ins_aw_qos,
        axi4_ins_aw_region => axi4_ins_aw_region,
        axi4_ins_aw_user   => axi4_ins_aw_user,
        axi4_ins_aw_valid  => axi4_ins_aw_valid,
        axi4_ins_aw_ready  => axi4_ins_aw_ready,
        axi4_ins_ar_id     => axi4_ins_ar_id,
        axi4_ins_ar_addr   => axi4_ins_ar_addr,
        axi4_ins_ar_len    => axi4_ins_ar_len,
        axi4_ins_ar_size   => axi4_ins_ar_size,
        axi4_ins_ar_burst  => axi4_ins_ar_burst,
        axi4_ins_ar_lock   => axi4_ins_ar_lock,
        axi4_ins_ar_cache  => axi4_ins_ar_cache,
        axi4_ins_ar_prot   => axi4_ins_ar_prot,
        axi4_ins_ar_qos    => axi4_ins_ar_qos,
        axi4_ins_ar_region => axi4_ins_ar_region,
        axi4_ins_ar_user   => axi4_ins_ar_user,
        axi4_ins_ar_valid  => axi4_ins_ar_valid,
        axi4_ins_ar_ready  => axi4_ins_ar_ready,
        axi4_ins_w_data    => axi4_ins_w_data,
        axi4_ins_w_strb    => axi4_ins_w_strb,
        axi4_ins_w_last    => axi4_ins_w_last,
        axi4_ins_w_user    => axi4_ins_w_user,
        axi4_ins_w_valid   => axi4_ins_w_valid,
        axi4_ins_w_ready   => axi4_ins_w_ready,
        axi4_ins_r_id      => axi4_ins_r_id,
        axi4_ins_r_data    => axi4_ins_r_data,
        axi4_ins_r_resp    => axi4_ins_r_resp,
        axi4_ins_r_last    => axi4_ins_r_last,
        axi4_ins_r_user    => axi4_ins_r_user,
        axi4_ins_r_valid   => axi4_ins_r_valid,
        axi4_ins_r_ready   => axi4_ins_r_ready,
        axi4_ins_b_id      => axi4_ins_b_id,
        axi4_ins_b_resp    => axi4_ins_b_resp,
        axi4_ins_b_user    => axi4_ins_b_user,
        axi4_ins_b_valid   => axi4_ins_b_valid,
        axi4_ins_b_ready   => axi4_ins_b_ready,
        axi4_dat_aw_id     => axi4_dat_aw_id,
        axi4_dat_aw_addr   => axi4_dat_aw_addr,
        axi4_dat_aw_len    => axi4_dat_aw_len,
        axi4_dat_aw_size   => axi4_dat_aw_size,
        axi4_dat_aw_burst  => axi4_dat_aw_burst,
        axi4_dat_aw_lock   => axi4_dat_aw_lock,
        axi4_dat_aw_cache  => axi4_dat_aw_cache,
        axi4_dat_aw_prot   => axi4_dat_aw_prot,
        axi4_dat_aw_qos    => axi4_dat_aw_qos,
        axi4_dat_aw_region => axi4_dat_aw_region,
        axi4_dat_aw_user   => axi4_dat_aw_user,
        axi4_dat_aw_valid  => axi4_dat_aw_valid,
        axi4_dat_aw_ready  => axi4_dat_aw_ready,
        axi4_dat_ar_id     => axi4_dat_ar_id,
        axi4_dat_ar_addr   => axi4_dat_ar_addr,
        axi4_dat_ar_len    => axi4_dat_ar_len,
        axi4_dat_ar_size   => axi4_dat_ar_size,
        axi4_dat_ar_burst  => axi4_dat_ar_burst,
        axi4_dat_ar_lock   => axi4_dat_ar_lock,
        axi4_dat_ar_cache  => axi4_dat_ar_cache,
        axi4_dat_ar_prot   => axi4_dat_ar_prot,
        axi4_dat_ar_qos    => axi4_dat_ar_qos,
        axi4_dat_ar_region => axi4_dat_ar_region,
        axi4_dat_ar_user   => axi4_dat_ar_user,
        axi4_dat_ar_valid  => axi4_dat_ar_valid,
        axi4_dat_ar_ready  => axi4_dat_ar_ready,
        axi4_dat_w_data    => axi4_dat_w_data,
        axi4_dat_w_strb    => axi4_dat_w_strb,
        axi4_dat_w_last    => axi4_dat_w_last,
        axi4_dat_w_user    => axi4_dat_w_user,
        axi4_dat_w_valid   => axi4_dat_w_valid,
        axi4_dat_w_ready   => axi4_dat_w_ready,
        axi4_dat_r_id      => axi4_dat_r_id,
        axi4_dat_r_data    => axi4_dat_r_data,
        axi4_dat_r_resp    => axi4_dat_r_resp,
        axi4_dat_r_last    => axi4_dat_r_last,
        axi4_dat_r_user    => axi4_dat_r_user,
        axi4_dat_r_valid   => axi4_dat_r_valid,
        axi4_dat_r_ready   => axi4_dat_r_ready,
        axi4_dat_b_id      => axi4_dat_b_id,
        axi4_dat_b_resp    => axi4_dat_b_resp,
        axi4_dat_b_user    => axi4_dat_b_user,
        axi4_dat_b_valid   => axi4_dat_b_valid,
        axi4_dat_b_ready   => axi4_dat_b_ready,
        ext_nmi            => '0',
        ext_tint           => '0',
        ext_sint           => '0',
        ext_int            => (others => '0'),
        dbg_stall          => dbg_stall,
        dbg_strb           => dbg_strb,
        dbg_we             => dbg_we,
        dbg_addr           => dbg_addr,
        dbg_dati           => dbg_dati,
        dbg_dato           => dbg_dato,
        dbg_ack            => dbg_ack,
        dbg_bp             => open
      );

  end generate gen_module;

end architecture;
