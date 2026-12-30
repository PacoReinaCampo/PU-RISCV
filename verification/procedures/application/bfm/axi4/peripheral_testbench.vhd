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
--              Bus functional model - Testbench                              --
--              VHDL procedures / AXI4                                        --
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
  use work.pu_riscv_bfm_pkg.all;
  use work.pu_riscv_bfm_procedures_pkg.all;

-- Read back four distinct locations through the real BIU adapter.
entity pu_riscv_bfm_axi4 is
  generic (
    -- Match the processor word and address widths.
    XLEN : positive := 32;
    PLEN : positive := XLEN;
    -- Apply this many wait cycles to the target after request acceptance.
    MEM_LATENCY : natural := 1
  );
end entity pu_riscv_bfm_axi4;

-- A component declaration permits binding either the VHDL or SystemVerilog adapter.
architecture test of pu_riscv_bfm_axi4 is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the same public interface to either language in the selected RTL library.
  component pu_riscv_biu2axi4 is
    generic (
      -- Match the word width and implementation parameters to the selected DUT.
      XLEN           : integer := 64;
      PLEN           : integer := 64;
      AXI_ID_WIDTH   : integer := 10;
      AXI_ADDR_WIDTH : integer := PLEN;
      AXI_DATA_WIDTH : integer := XLEN;
      AXI_STRB_WIDTH : integer := AXI_DATA_WIDTH / 8;
      AXI_USER_WIDTH : integer := 10;
      AHB_ADDR_WIDTH : integer := 64;
      AHB_DATA_WIDTH : integer := 64
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk    : in    std_logic;
      hresetn : in    std_logic;
      -- AXI4 write address.
      axi4_aw_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_aw_addr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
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
      axi4_w_data  : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
      axi4_w_strb  : out   std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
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
      axi4_ar_addr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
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
      axi4_r_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_r_data   : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
      axi4_r_resp   : in    std_logic_vector(1 downto 0);
      axi4_r_last   : in    std_logic;
      axi4_r_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_r_valid  : in    std_logic;
      axi4_r_ready  : out   std_logic;
      biu_stb_i     : in    std_logic;
      biu_stb_ack_o : out   std_logic;
      biu_d_ack_o   : out   std_logic;
      biu_adri_i    : in    std_logic_vector(PLEN - 1 downto 0);
      biu_adro_o    : out   std_logic_vector(PLEN - 1 downto 0);
      biu_size_i    : in    std_logic_vector(2 downto 0);
      biu_type_i    : in    std_logic_vector(2 downto 0);
      biu_prot_i    : in    std_logic_vector(2 downto 0);
      biu_lock_i    : in    std_logic;
      biu_we_i      : in    std_logic;
      biu_d_i       : in    std_logic_vector(XLEN - 1 downto 0);
      biu_q_o       : out   std_logic_vector(XLEN - 1 downto 0);
      biu_ack_o     : out   std_logic;
      biu_err_o     : out   std_logic
    );
  end component pu_riscv_biu2axi4;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Ten-nanosecond clock with falling-edge stimulus.
  signal hclk : std_logic := '0';

  -- Adapter pins connect a single BIU port to its native protocol responder.
  signal hresetn        : std_logic;
  signal axi4_aw_id     : std_logic_vector(10 - 1 downto 0);
  signal axi4_aw_addr   : std_logic_vector(PLEN - 1 downto 0);
  signal axi4_aw_len    : std_logic_vector(7 downto 0);
  signal axi4_aw_size   : std_logic_vector(2 downto 0);
  signal axi4_aw_burst  : std_logic_vector(1 downto 0);
  signal axi4_aw_lock   : std_logic;
  signal axi4_aw_cache  : std_logic_vector(3 downto 0);
  signal axi4_aw_prot   : std_logic_vector(2 downto 0);
  signal axi4_aw_qos    : std_logic_vector(3 downto 0);
  signal axi4_aw_region : std_logic_vector(3 downto 0);
  signal axi4_aw_user   : std_logic_vector(10 - 1 downto 0);
  signal axi4_aw_valid  : std_logic;
  signal axi4_aw_ready  : std_logic;
  signal axi4_w_data    : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_w_strb    : std_logic_vector(XLEN / 8 - 1 downto 0);
  signal axi4_w_last    : std_logic;
  signal axi4_w_user    : std_logic_vector(10 - 1 downto 0);
  signal axi4_w_valid   : std_logic;
  signal axi4_w_ready   : std_logic;
  signal axi4_b_id      : std_logic_vector(10 - 1 downto 0);
  signal axi4_b_resp    : std_logic_vector(1 downto 0);
  signal axi4_b_user    : std_logic_vector(10 - 1 downto 0);
  signal axi4_b_valid   : std_logic;
  signal axi4_b_ready   : std_logic;
  signal axi4_ar_id     : std_logic_vector(10 - 1 downto 0);
  signal axi4_ar_addr   : std_logic_vector(PLEN - 1 downto 0);
  signal axi4_ar_len    : std_logic_vector(7 downto 0);
  signal axi4_ar_size   : std_logic_vector(2 downto 0);
  signal axi4_ar_burst  : std_logic_vector(1 downto 0);
  signal axi4_ar_lock   : std_logic;
  signal axi4_ar_cache  : std_logic_vector(3 downto 0);
  signal axi4_ar_prot   : std_logic_vector(2 downto 0);
  signal axi4_ar_qos    : std_logic_vector(3 downto 0);
  signal axi4_ar_region : std_logic_vector(3 downto 0);
  signal axi4_ar_user   : std_logic_vector(10 - 1 downto 0);
  signal axi4_ar_valid  : std_logic;
  signal axi4_ar_ready  : std_logic;
  signal axi4_r_id      : std_logic_vector(10 - 1 downto 0);
  signal axi4_r_data    : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_r_resp    : std_logic_vector(1 downto 0);
  signal axi4_r_last    : std_logic;
  signal axi4_r_user    : std_logic_vector(10 - 1 downto 0);
  signal axi4_r_valid   : std_logic;
  signal axi4_r_ready   : std_logic;
  signal biu_stb_i      : std_logic;
  signal biu_stb_ack_o  : std_logic;
  signal biu_d_ack_o    : std_logic;
  signal biu_adri_i     : std_logic_vector(PLEN - 1 downto 0);
  signal biu_adro_o     : std_logic_vector(PLEN - 1 downto 0);
  signal biu_size_i     : std_logic_vector(2 downto 0);
  signal biu_type_i     : std_logic_vector(2 downto 0);
  signal biu_prot_i     : std_logic_vector(2 downto 0);
  signal biu_lock_i     : std_logic;
  signal biu_we_i       : std_logic;
  signal biu_d_i        : std_logic_vector(XLEN - 1 downto 0);
  signal biu_q_o        : std_logic_vector(XLEN - 1 downto 0);
  signal biu_ack_o      : std_logic;
  signal biu_err_o      : std_logic;

  -- Keep the responder and adapter handshakes consistent during wait cycles.
  signal available            : std_logic;
  signal delay_left           : natural range 0 to MEM_LATENCY := 0;
  signal cycle                : natural                        := 0;
  signal target_axi4_aw_valid : std_logic;
  signal target_axi4_aw_ready : std_logic;
  signal target_axi4_ar_valid : std_logic;
  signal target_axi4_ar_ready : std_logic;
  signal target_axi4_w_valid  : std_logic;
  signal target_axi4_w_ready  : std_logic;

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the responder from either the VHDL or the SystemVerilog RTL library.
  component peripheral_bfm_slave_axi4 is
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
  end component;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Require an architectural word width and a matching address width.
  a_width : assert (XLEN = 32 or XLEN = 64) and PLEN = XLEN
    report "Unsupported BIU widths" severity failure;
  hclk                 <= not hclk after 5 ns;
  biu_size_i           <= "011" when XLEN = 64 else "010";
  biu_type_i           <= "000";
  biu_prot_i           <= "000";
  biu_lock_i           <= '0';
  available            <= '1' when delay_left = 0 else '0';
  target_axi4_aw_valid <= axi4_aw_valid and available;
  axi4_aw_ready        <= target_axi4_aw_ready and available;
  target_axi4_ar_valid <= axi4_ar_valid and available;
  axi4_ar_ready        <= target_axi4_ar_ready and available;
  target_axi4_w_valid  <= axi4_w_valid and available;
  axi4_w_ready         <= target_axi4_w_ready and available;

  -- Observe accepted requests before imposing a bounded target delay.
  p_delay : process (hclk)
  begin
    if rising_edge(hclk) then
      if hresetn = '0' then
        cycle      <= 0;
        delay_left <= 0;
      else
        cycle <= cycle + 1;
        if biu_stb_ack_o = '1' then
          delay_left <= MEM_LATENCY;
        elsif delay_left /= 0 then
          delay_left <= delay_left - 1;
        end if;
      end if;
    end if;
  end process p_delay;

  -- No response may stall the test indefinitely.
  p_watchdog : process
  begin
    wait for (128 + 8 * MEM_LATENCY) * 10 ns;
    assert false report "BIU readback timeout" severity failure;
    wait;
  end process p_watchdog;

  -- Each pin is mapped explicitly so a changed interface fails elaboration.
  u_adapter : pu_riscv_biu2axi4
    generic map (
      XLEN => XLEN,
      PLEN => PLEN
    )
    port map (
      hresetn        => hresetn,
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
      axi4_b_ready   => axi4_b_ready,
      biu_stb_i      => biu_stb_i,
      biu_stb_ack_o  => biu_stb_ack_o,
      biu_d_ack_o    => biu_d_ack_o,
      biu_adri_i     => biu_adri_i,
      biu_adro_o     => biu_adro_o,
      biu_size_i     => biu_size_i,
      biu_type_i     => biu_type_i,
      biu_prot_i     => biu_prot_i,
      biu_lock_i     => biu_lock_i,
      biu_we_i       => biu_we_i,
      biu_d_i        => biu_d_i,
      biu_q_o        => biu_q_o,
      biu_ack_o      => biu_ack_o,
      biu_err_o      => biu_err_o
    );

  -- Actual storage is an independent VHDL responder from the RTL hierarchy.
  u_responder : peripheral_bfm_slave_axi4
    generic map (
      XLEN => XLEN,
      PLEN => PLEN
    )
    port map (
      hreset_n       => hresetn,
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
      axi4_aw_valid  => target_axi4_aw_valid,
      axi4_aw_ready  => target_axi4_aw_ready,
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
      axi4_ar_valid  => target_axi4_ar_valid,
      axi4_ar_ready  => target_axi4_ar_ready,
      axi4_w_data    => axi4_w_data,
      axi4_w_strb    => axi4_w_strb,
      axi4_w_last    => axi4_w_last,
      axi4_w_user    => axi4_w_user,
      axi4_w_valid   => target_axi4_w_valid,
      axi4_w_ready   => target_axi4_w_ready,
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

  -- Separate the request, acceptance and completion phases of every transfer.
  p_scenarios : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate independent observations and exact completion counts.
    variable results : responses_t;
    variable writes  : natural := 0;
    variable reads   : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Reject duplicate, stale and unknown completion events between transfers.
    procedure check_idle is
    begin
      assert biu_ack_o = '0' and biu_err_o = '0' and biu_stb_ack_o = '0'
        report "Unexpected response between BIU requests" severity failure;
    end procedure check_idle;

    -- Keep address and write data stable through split address and data phases.
    procedure transfer (
      -- Transfer direction and the reference pattern index.
      constant ACTION : in direction_t;
      constant SLOT   : in slot_t
    ) is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- Use variables to evaluate argument-dependent fields on every invocation.
      variable address  : std_logic_vector(PLEN - 1 downto 0);
      variable expected : word_t;
      variable observed : word_t;
    begin
      address    := std_logic_vector(to_unsigned((SLOT + 1) * (XLEN / 8), PLEN));
      wait until falling_edge(hclk);
      biu_adri_i <= address;
      if ACTION = STORE_WORD then
        biu_d_i  <= PATTERNS(SLOT)(XLEN - 1 downto 0);
        biu_we_i <= '1';
      else
        biu_d_i  <= (others => '0');
        biu_we_i <= '0';
      end if;
      biu_stb_i <= '1';
      loop
        wait until rising_edge(hclk);
        assert biu_err_o = '0' and biu_ack_o = '0' and not is_x(biu_stb_ack_o)
          report "Illegal response before BIU acceptance" severity failure;
        exit when biu_stb_ack_o = '1';
      end loop;
      wait until falling_edge(hclk);
      biu_stb_i <= '0';
      loop
        wait until rising_edge(hclk);
        assert biu_err_o = '0' and biu_stb_ack_o = '0' and not is_x(biu_ack_o)
          report "Duplicate BIU acceptance or error response" severity failure;
        exit when biu_ack_o = '1';
      end loop;
      assert biu_adro_o = address report "BIU response address mismatch" severity failure;
      if ACTION = STORE_WORD then
        writes := writes + 1;
      else
        assert not is_x(biu_q_o) report "Unknown BIU readback" severity failure;
        expected                    := (others => '0');
        observed                    := (others => '0');
        expected(XLEN - 1 downto 0) := PATTERNS(SLOT)(XLEN - 1 downto 0);
        observed(XLEN - 1 downto 0) := biu_q_o;
        results(SLOT)               := (cycle, std_logic_vector(resize(unsigned(biu_adro_o), 64)), expected, observed);
        reads                       := reads + 1;
      end if;
      wait until rising_edge(hclk);
      check_idle;
    end procedure transfer;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    hresetn    <= '0';
    biu_stb_i  <= '0';
    biu_we_i   <= '0';
    biu_adri_i <= (others => '0');
    biu_d_i    <= (others => '0');
    wait until falling_edge(hclk);
    wait until falling_edge(hclk);
    hresetn    <= '1';
    wait until rising_edge(hclk);
    check_idle;

    -- Complete all writes before reading so address aliasing is observable.
    for slot in slot_t loop
      transfer(STORE_WORD, slot);
    end loop;
    for slot in slot_t loop
      transfer(FETCH_WORD, slot);
    end loop;
    assert writes = PATTERNS'length and reads = PATTERNS'length
      report "Incomplete BIU transaction stream" severity failure;
    check_bfm(results);
    report "BFM writes=4 reads=4 latency=" & natural'image(MEM_LATENCY) &
           " cycles=" & natural'image(cycle);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_scenarios;

end architecture test;
