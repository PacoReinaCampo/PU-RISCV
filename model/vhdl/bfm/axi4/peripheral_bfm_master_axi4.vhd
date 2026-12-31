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
--              Bus functional model for the master                           --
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

-- Serialize command requests while allowing independent AXI write channel handshakes.
entity peripheral_bfm_master_axi4 is
  generic (
    -- Data width, address width and AXI sideband dimensions.
    XLEN           : positive := 64;
    PLEN           : positive := 64;
    AXI_ID_WIDTH   : positive := 10;
    AXI_USER_WIDTH : positive := 10
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk         : in    std_logic;
    hreset_n     : in    std_logic;
    cmd_valid    : in    std_logic;
    cmd_ready    : out   std_logic;
    cmd_write    : in    std_logic;
    cmd_addr     : in    std_logic_vector(PLEN - 1 downto 0);
    cmd_wdata    : in    std_logic_vector(XLEN - 1 downto 0);
    cmd_strb     : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    result_valid : out   std_logic;
    result_ready : in    std_logic;
    result_rdata : out   std_logic_vector(XLEN - 1 downto 0);
    result_error : out   std_logic;
    -- AXI4 write address.
    axi4_aw_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_aw_addr   : out   std_logic_vector(PLEN - 1 downto 0);
    axi4_aw_len    : out   std_logic_vector(7 downto 0);
    axi4_aw_size   : out   std_logic_vector(2 downto 0);
    axi4_aw_burst  : out   std_logic_vector(1 downto 0);
    axi4_aw_lock   : out   std_logic;
    axi4_aw_cache  : out   std_logic_vector(3 downto 0);
    axi4_aw_prot   : out   std_logic_vector(2 downto 0);
    axi4_aw_qos    : out   std_logic_vector(3 downto 0);
    axi4_aw_region : out   std_logic_vector(3 downto 0);
    axi4_aw_user   : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_aw_valid  : out   std_logic;
    axi4_aw_ready  : in    std_logic;
    -- AXI4 write data.
    axi4_w_data  : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_w_strb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    axi4_w_last  : out   std_logic;
    axi4_w_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_w_valid : out   std_logic;
    axi4_w_ready : in    std_logic;
    -- AXI4 write response.
    axi4_b_id    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_b_resp  : in    std_logic_vector(1 downto 0);
    axi4_b_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_b_valid : in    std_logic;
    axi4_b_ready : out   std_logic;
    -- AXI4 read address.
    axi4_ar_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_ar_addr   : out   std_logic_vector(PLEN - 1 downto 0);
    axi4_ar_len    : out   std_logic_vector(7 downto 0);
    axi4_ar_size   : out   std_logic_vector(2 downto 0);
    axi4_ar_burst  : out   std_logic_vector(1 downto 0);
    axi4_ar_lock   : out   std_logic;
    axi4_ar_cache  : out   std_logic_vector(3 downto 0);
    axi4_ar_prot   : out   std_logic_vector(2 downto 0);
    axi4_ar_qos    : out   std_logic_vector(3 downto 0);
    axi4_ar_region : out   std_logic_vector(3 downto 0);
    axi4_ar_user   : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ar_valid  : out   std_logic;
    axi4_ar_ready  : in    std_logic;
    -- AXI4 read data.
    axi4_r_id    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_r_data  : in    std_logic_vector(XLEN - 1 downto 0);
    axi4_r_resp  : in    std_logic_vector(1 downto 0);
    axi4_r_last  : in    std_logic;
    axi4_r_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_r_valid : in    std_logic;
    axi4_r_ready : out   std_logic
  );
end entity peripheral_bfm_master_axi4;

-- Serialize command requests while allowing independent AXI write channel handshakes.
architecture rtl of peripheral_bfm_master_axi4 is
begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64
    report "Expected a 32-bit or 64-bit data bus" severity failure;

  -- Commands use aligned words. A single outstanding command has transaction ID zero.
  axi4_aw_id     <= (others => '0');
  axi4_aw_len    <= (others => '0');
  axi4_aw_size   <= "010" when XLEN = 32 else "011";
  axi4_aw_burst  <= "01";
  axi4_aw_lock   <= '0';
  axi4_aw_cache  <= (others => '0');
  axi4_aw_prot   <= (others => '0');
  axi4_aw_qos    <= (others => '0');
  axi4_aw_region <= (others => '0');
  axi4_aw_user   <= (others => '0');
  axi4_w_last    <= '1';
  axi4_w_user    <= (others => '0');
  axi4_ar_id     <= (others => '0');
  axi4_ar_len    <= (others => '0');
  axi4_ar_size   <= "010" when XLEN = 32 else "011";
  axi4_ar_burst  <= "01";
  axi4_ar_lock   <= '0';
  axi4_ar_cache  <= (others => '0');
  axi4_ar_prot   <= (others => '0');
  axi4_ar_qos    <= (others => '0');
  axi4_ar_region <= (others => '0');
  axi4_ar_user   <= (others => '0');

  -- Registered channel enables isolate the command interface from bus backpressure.
  cmd_ready <= hreset_n and not (axi4_aw_valid or axi4_w_valid or axi4_ar_valid or
                                 axi4_b_ready or axi4_r_ready or result_valid);

  -- Retire each outgoing channel on its own handshake and hold results until consumed.
  p_transfer : process (hclk, hreset_n)
  begin
    if hreset_n = '0' then
      axi4_aw_valid <= '0';
      axi4_aw_addr  <= (others => '0');
      axi4_w_valid  <= '0';
      axi4_w_data   <= (others => '0');
      axi4_w_strb   <= (others => '0');
      axi4_b_ready  <= '0';
      axi4_ar_valid <= '0';
      axi4_ar_addr  <= (others => '0');
      axi4_r_ready  <= '0';
      result_valid  <= '0';
      result_error  <= '0';
      result_rdata  <= (others => '0');
    elsif rising_edge(hclk) then
      if result_valid = '1' and result_ready = '1' then
        result_valid <= '0';
      end if;
      if cmd_valid = '1' and cmd_ready = '1' then
        result_error <= '0';
        result_rdata <= (others => '0');
        if cmd_write = '1' then
          axi4_aw_valid <= '1';
          axi4_aw_addr  <= cmd_addr;
          axi4_w_valid  <= '1';
          axi4_w_data   <= cmd_wdata;
          axi4_w_strb   <= cmd_strb;
        else
          axi4_ar_valid <= '1';
          axi4_ar_addr  <= cmd_addr;
        end if;
      end if;
      if axi4_aw_valid = '1' and axi4_aw_ready = '1' then
        axi4_aw_valid <= '0';
        if axi4_w_valid = '0' or axi4_w_ready = '1' then
          axi4_b_ready <= '1';
        end if;
      end if;
      if axi4_w_valid = '1' and axi4_w_ready = '1' then
        axi4_w_valid <= '0';
        if axi4_aw_valid = '0' or axi4_aw_ready = '1' then
          axi4_b_ready <= '1';
        end if;
      end if;
      if axi4_b_ready = '1' and axi4_b_valid = '1' then
        axi4_b_ready <= '0';
        result_valid <= '1';
        result_error <= (or axi4_b_resp) or (or axi4_b_id);
      end if;
      if axi4_ar_valid = '1' and axi4_ar_ready = '1' then
        axi4_ar_valid <= '0';
        axi4_r_ready  <= '1';
      end if;
      if axi4_r_ready = '1' and axi4_r_valid = '1' then
        -- Drain unexpected extra beats and report a single failed command.
        result_error <= result_error or (or axi4_r_resp) or (or axi4_r_id) or not axi4_r_last;
        if axi4_r_last = '1' then
          axi4_r_ready <= '0';
          result_rdata <= axi4_r_data;
          result_valid <= '1';
        end if;
      end if;
    end if;
  end process p_transfer;

end architecture rtl;
