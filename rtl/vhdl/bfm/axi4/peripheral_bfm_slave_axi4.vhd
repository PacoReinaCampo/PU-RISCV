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
--              Bus functional model for the slave                            --
--              AMBA4 AXI4 Bus Interface                                      --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2022-2025 by the author(s)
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

-- Expose the parameterized AXI target at the processor bus boundary.
entity peripheral_bfm_slave_axi4 is
  generic (
    -- Data width, address width and AXI sideband dimensions.
    XLEN           : positive := 64;
    PLEN           : positive := 64;
    MEMORY_DEPTH   : positive := 256;
    AXI_ID_WIDTH   : positive := 10;
    AXI_USER_WIDTH : positive := 10
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk     : in    std_logic;
    hreset_n : in    std_logic;
    -- AXI4 write address.
    axi4_aw_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_aw_addr   : in    std_logic_vector(PLEN - 1 downto 0);
    axi4_aw_len    : in    std_logic_vector(7 downto 0);
    axi4_aw_size   : in    std_logic_vector(2 downto 0);
    axi4_aw_burst  : in    std_logic_vector(1 downto 0);
    axi4_aw_lock   : in    std_logic;
    axi4_aw_cache  : in    std_logic_vector(3 downto 0);
    axi4_aw_prot   : in    std_logic_vector(2 downto 0);
    axi4_aw_qos    : in    std_logic_vector(3 downto 0);
    axi4_aw_region : in    std_logic_vector(3 downto 0);
    axi4_aw_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_aw_valid  : in    std_logic;
    axi4_aw_ready  : out   std_logic;
    -- AXI4 write data.
    axi4_w_data  : in    std_logic_vector(XLEN - 1 downto 0);
    axi4_w_strb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    axi4_w_last  : in    std_logic;
    axi4_w_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_w_valid : in    std_logic;
    axi4_w_ready : out   std_logic;
    -- AXI4 write response.
    axi4_b_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_b_resp  : out   std_logic_vector(1 downto 0);
    axi4_b_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_b_valid : out   std_logic;
    axi4_b_ready : in    std_logic;
    -- AXI4 read address.
    axi4_ar_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_ar_addr   : in    std_logic_vector(PLEN - 1 downto 0);
    axi4_ar_len    : in    std_logic_vector(7 downto 0);
    axi4_ar_size   : in    std_logic_vector(2 downto 0);
    axi4_ar_burst  : in    std_logic_vector(1 downto 0);
    axi4_ar_lock   : in    std_logic;
    axi4_ar_cache  : in    std_logic_vector(3 downto 0);
    axi4_ar_prot   : in    std_logic_vector(2 downto 0);
    axi4_ar_qos    : in    std_logic_vector(3 downto 0);
    axi4_ar_region : in    std_logic_vector(3 downto 0);
    axi4_ar_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ar_valid  : in    std_logic;
    axi4_ar_ready  : out   std_logic;
    -- AXI4 read data.
    axi4_r_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_r_data  : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_r_resp  : out   std_logic_vector(1 downto 0);
    axi4_r_last  : out   std_logic;
    axi4_r_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_r_valid : out   std_logic;
    axi4_r_ready : in    std_logic
  );
end entity peripheral_bfm_slave_axi4;

-- Expose the parameterized AXI target at the processor bus boundary.
architecture rtl of peripheral_bfm_slave_axi4 is
begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Keep the responder interface identical to the configurable model.
  u_target : entity work.peripheral_bfm_slave_generic_axi4
    generic map (
      XLEN           => XLEN,
      PLEN           => PLEN,
      MEMORY_DEPTH   => MEMORY_DEPTH,
      AXI_ID_WIDTH   => AXI_ID_WIDTH,
      AXI_USER_WIDTH => AXI_USER_WIDTH
    )
    port map (
      hreset_n       => hreset_n,
      hclk           => hclk,
      axi4_aw_id     => axi4_aw_id,
      axi4_aw_addr   => axi4_aw_addr,
      axi4_aw_len    => axi4_aw_len,
      axi4_aw_size   => axi4_aw_size,
      axi4_aw_burst  => axi4_aw_burst,
      axi4_aw_lock   => axi4_aw_lock,
      axi4_aw_cache  => axi4_aw_cache,
      axi4_aw_prot   => axi4_aw_prot,
      axi4_aw_qos    => axi4_aw_qos,
      axi4_aw_region => axi4_aw_region,
      axi4_aw_user   => axi4_aw_user,
      axi4_aw_valid  => axi4_aw_valid,
      axi4_aw_ready  => axi4_aw_ready,
      axi4_ar_id     => axi4_ar_id,
      axi4_ar_addr   => axi4_ar_addr,
      axi4_ar_len    => axi4_ar_len,
      axi4_ar_size   => axi4_ar_size,
      axi4_ar_burst  => axi4_ar_burst,
      axi4_ar_lock   => axi4_ar_lock,
      axi4_ar_cache  => axi4_ar_cache,
      axi4_ar_prot   => axi4_ar_prot,
      axi4_ar_qos    => axi4_ar_qos,
      axi4_ar_region => axi4_ar_region,
      axi4_ar_user   => axi4_ar_user,
      axi4_ar_valid  => axi4_ar_valid,
      axi4_ar_ready  => axi4_ar_ready,
      axi4_w_data    => axi4_w_data,
      axi4_w_strb    => axi4_w_strb,
      axi4_w_last    => axi4_w_last,
      axi4_w_user    => axi4_w_user,
      axi4_w_valid   => axi4_w_valid,
      axi4_w_ready   => axi4_w_ready,
      axi4_r_id      => axi4_r_id,
      axi4_r_data    => axi4_r_data,
      axi4_r_resp    => axi4_r_resp,
      axi4_r_last    => axi4_r_last,
      axi4_r_user    => axi4_r_user,
      axi4_r_valid   => axi4_r_valid,
      axi4_r_ready   => axi4_r_ready,
      axi4_b_id      => axi4_b_id,
      axi4_b_resp    => axi4_b_resp,
      axi4_b_user    => axi4_b_user,
      axi4_b_valid   => axi4_b_valid,
      axi4_b_ready   => axi4_b_ready
    );

end architecture rtl;
