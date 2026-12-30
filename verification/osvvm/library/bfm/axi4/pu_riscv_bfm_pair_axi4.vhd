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
--              Bus functional model package                                  --
--              OSVVM / AXI4                                                  --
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

library osvvm;
  use osvvm.AlertLogPkg.all;
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;

-- Exercise the complete AXI4 path from local command to memory and back.
entity pu_riscv_bfm_pair_axi4 is
  generic (
    -- Width in bits for addresses and data.
    XLEN : positive := 32
  );
end entity pu_riscv_bfm_pair_axi4;

-- Use a fixed replay sequence and an independent response monitor.
architecture test of pu_riscv_bfm_pair_axi4 is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- The address width follows the selected data width for this replay.
  constant PLEN           : positive := XLEN;
  constant MEMORY_DEPTH   : positive := 16;
  constant AXI_ID_WIDTH   : positive := 10;
  constant AXI_USER_WIDTH : positive := 10;
  constant LANES          : positive := XLEN / 8;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Size words and byte masks from the active data width.

  subtype word_t is std_logic_vector(XLEN - 1 downto 0);

  -- Each mask bit selects one byte of the data word.

  subtype mask_t is std_logic_vector(LANES - 1 downto 0);

  -- Retain the complete 64-bit pattern before selecting the active width.

  subtype pattern_t is std_logic_vector(63 downto 0);

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Use the low XLEN bits for both RV32 and RV64.
  constant FIRST_PATTERN : pattern_t := x"0123456789ABCDEF";
  constant LAST_PATTERN  : pattern_t := x"FEDCBA9876543210";
  constant BAD_PATTERN   : pattern_t := x"FFAADD0033445566";
  constant NEW_PATTERN   : pattern_t := x"CAFEF00D76543210";
  constant EMPTY_PATTERN : pattern_t := (others => '0');
  constant ALL_LANES     : mask_t    := (others => '1');
  constant BYTE_ONE      : mask_t    := std_logic_vector(to_unsigned(2, LANES));

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Resolve the master against the selected RTL library.
  component peripheral_bfm_master_axi4 is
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
  end component;

  -- Resolve the slave against the selected RTL library.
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

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives the local command and reset inputs.
  signal hreset_n       : std_logic                               := '0';
  signal hclk           : std_logic                               := '0';
  signal cmd_valid      : std_logic                               := '0';
  signal cmd_ready      : std_logic;
  signal cmd_write      : std_logic                               := '0';
  signal cmd_addr       : std_logic_vector(PLEN - 1 downto 0)     := (others => '0');
  signal cmd_wdata      : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal cmd_strb       : std_logic_vector(XLEN / 8 - 1 downto 0) := (others => '0');
  signal result_valid   : std_logic;
  signal result_ready   : std_logic                               := '0';
  signal result_rdata   : std_logic_vector(XLEN - 1 downto 0);
  signal result_error   : std_logic;
  signal axi4_aw_id     : std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
  signal axi4_aw_addr   : std_logic_vector(PLEN - 1 downto 0);
  signal axi4_aw_len    : std_logic_vector(7 downto 0);
  signal axi4_aw_size   : std_logic_vector(2 downto 0);
  signal axi4_aw_burst  : std_logic_vector(1 downto 0);
  signal axi4_aw_lock   : std_logic;
  signal axi4_aw_cache  : std_logic_vector(3 downto 0);
  signal axi4_aw_prot   : std_logic_vector(2 downto 0);
  signal axi4_aw_qos    : std_logic_vector(3 downto 0);
  signal axi4_aw_region : std_logic_vector(3 downto 0);
  signal axi4_aw_user   : std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
  signal axi4_aw_valid  : std_logic;
  signal axi4_aw_ready  : std_logic;
  signal axi4_w_data    : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_w_strb    : std_logic_vector(XLEN / 8 - 1 downto 0);
  signal axi4_w_last    : std_logic;
  signal axi4_w_user    : std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
  signal axi4_w_valid   : std_logic;
  signal axi4_w_ready   : std_logic;
  signal axi4_b_id      : std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
  signal axi4_b_resp    : std_logic_vector(1 downto 0);
  signal axi4_b_user    : std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
  signal axi4_b_valid   : std_logic;
  signal axi4_b_ready   : std_logic;
  signal axi4_ar_id     : std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
  signal axi4_ar_addr   : std_logic_vector(PLEN - 1 downto 0);
  signal axi4_ar_len    : std_logic_vector(7 downto 0);
  signal axi4_ar_size   : std_logic_vector(2 downto 0);
  signal axi4_ar_burst  : std_logic_vector(1 downto 0);
  signal axi4_ar_lock   : std_logic;
  signal axi4_ar_cache  : std_logic_vector(3 downto 0);
  signal axi4_ar_prot   : std_logic_vector(2 downto 0);
  signal axi4_ar_qos    : std_logic_vector(3 downto 0);
  signal axi4_ar_region : std_logic_vector(3 downto 0);
  signal axi4_ar_user   : std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
  signal axi4_ar_valid  : std_logic;
  signal axi4_ar_ready  : std_logic;
  signal axi4_r_id      : std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
  signal axi4_r_data    : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_r_resp    : std_logic_vector(1 downto 0);
  signal axi4_r_last    : std_logic;
  signal axi4_r_user    : std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
  signal axi4_r_valid   : std_logic;
  signal axi4_r_ready   : std_logic;
  signal finished       : boolean                                 := false;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Read values are fixed independently of bus encoding and target storage.
  pure function expected_data (
    -- Retired command number.
    constant STEP : natural
  ) return word_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Select a 64-bit pattern before restricting it to XLEN.
    variable pattern : pattern_t;
  begin
    case STEP is
      when 2 => pattern := x"0123456789ABCDEF";
      when 4 | 8 => pattern := x"0123456789AB32EF";
      when 5 | 9 => pattern := x"FEDCBA9876543210";
      when 11 => pattern := x"CAFEF00D76543210";
      when others => pattern := (others => '0');
    end case;
    return pattern(word_t'range);
  end function expected_data;

  -- Both the read and write one word past the end must fail.
  pure function expected_error (
    -- Retired command number.
    constant STEP : natural
  ) return std_logic is
  begin
    if STEP = 6 or STEP = 7 then
      return '1';
    end if;
    return '0';
  end function expected_error;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  hclk <= not hclk after 5 ns;

  -- Bound command acceptance, result latency and end-of-test drain.
  p_watchdog : process
  begin
    wait for 100 us;
    assert false report "BFM pair timeout" severity failure;
    wait;
  end process p_watchdog;

  -- Convert local command handshakes into bus transactions.
  u_master : peripheral_bfm_master_axi4
    generic map (
      XLEN           => XLEN,
      PLEN           => PLEN,
      AXI_ID_WIDTH   => AXI_ID_WIDTH,
      AXI_USER_WIDTH => AXI_USER_WIDTH
    )
    port map (
      hreset_n       => hreset_n,
      hclk           => hclk,
      cmd_valid      => cmd_valid,
      cmd_ready      => cmd_ready,
      cmd_write      => cmd_write,
      cmd_addr       => cmd_addr,
      cmd_wdata      => cmd_wdata,
      cmd_strb       => cmd_strb,
      result_valid   => result_valid,
      result_ready   => result_ready,
      result_rdata   => result_rdata,
      result_error   => result_error,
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

  -- Return status and data through the selected bus protocol.
  u_slave : peripheral_bfm_slave_axi4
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

  -- All local inputs change on falling edges, away from the sample edge.
  p_stimulus : process
    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Hold reset for three samples, then release it between clock edges.
    procedure reset_bus is
    begin
      wait until falling_edge(hclk);
      hreset_n <= '0';
      for cycle in 1 to 3 loop
        wait until rising_edge(hclk);
      end loop;
      assert result_valid = '0' and cmd_ready = '0' report "Active during reset" severity failure;
      wait until falling_edge(hclk);
      hreset_n <= '1';
    end procedure reset_bus;

    -- Change the command after acceptance to detect late payload capture.
    procedure transfer (
      -- Command direction, word position and write payload.
      constant WR         : in std_logic;
      constant WORD_INDEX : in natural;
      constant DATA       : in pattern_t;
      constant MASK       : in mask_t
    ) is
    begin
      wait until falling_edge(hclk);
      cmd_valid <= '1';
      cmd_write <= WR;
      cmd_addr  <= std_logic_vector(to_unsigned(WORD_INDEX * LANES, PLEN));
      cmd_wdata <= DATA(word_t'range);
      cmd_strb  <= MASK;
      wait until rising_edge(hclk) and cmd_ready = '1';
      wait until falling_edge(hclk);
      cmd_valid <= '0';
      cmd_write <= not WR;
      cmd_addr  <= (others => '1');
      cmd_wdata <= not DATA(word_t'range);
      cmd_strb  <= (others => '0');

      -- Leave the first sample and the next two samples unacknowledged.
      wait until rising_edge(hclk) and result_valid = '1';
      wait until rising_edge(hclk);
      wait until rising_edge(hclk);
      wait until falling_edge(hclk);
      result_ready <= '1';
      wait until rising_edge(hclk);
      wait until falling_edge(hclk);
      result_ready <= '0';
      wait until rising_edge(hclk);
      assert result_valid = '0' report "Response repeated after acceptance" severity failure;
    end procedure transfer;

    -- Verify full and partial writes across both ends of the memory.
    procedure exercise_endpoints is
    begin
      transfer('1', 0, FIRST_PATTERN, ALL_LANES);
      transfer('1', 15, LAST_PATTERN, ALL_LANES);
      transfer('0', 0, EMPTY_PATTERN, ALL_LANES);
      transfer('1', 0, LAST_PATTERN, BYTE_ONE);
      transfer('0', 0, EMPTY_PATTERN, ALL_LANES);
      transfer('0', 15, EMPTY_PATTERN, ALL_LANES);
    end procedure exercise_endpoints;

    -- Rejected commands must leave both valid endpoints unchanged.
    procedure exercise_errors is
    begin
      transfer('1', 16, BAD_PATTERN, ALL_LANES);
      transfer('0', 16, BAD_PATTERN, ALL_LANES);
      transfer('0', 0, EMPTY_PATTERN, ALL_LANES);
      transfer('0', 15, EMPTY_PATTERN, ALL_LANES);
    end procedure exercise_errors;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    reset_bus;
    exercise_endpoints;
    exercise_errors;
    reset_bus;
    transfer('1', 0, NEW_PATTERN, ALL_LANES);
    transfer('0', 0, EMPTY_PATTERN, ALL_LANES);
    finished <= true;
    wait;
  end process p_stimulus;

  -- Own all accounting here and sample only the externally visible handshakes.
  p_monitor : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Track handshakes, checked results and response stalls.
    variable accepted    : natural := 0;
    variable checked     : natural := 0;
    variable errors_seen : natural := 0;
    variable stalled     : natural := 0;
    variable holding     : boolean := false;
    variable held_data   : word_t;
    variable held_error  : std_logic;
    variable scoreboard  : ScoreboardIDType;
    variable points      : CoverageIDType;
    variable reference   : word_t;
  begin
    -- Each response contributes XLEN/16 unsigned lanes and a status check.
    scoreboard := NewID("Expected data lanes");
    points     := NewID("Directed response coverage");
    for step in 0 to 11 loop
      AddBins(points, "Response " & natural'image(step), GenBin(step));
      reference := expected_data(step);
      for lane in 0 to XLEN / 16 - 1 loop
        Push(scoreboard, to_integer(unsigned(reference(16 * lane + 15 downto 16 * lane))));
      end loop;
    end loop;
    loop
      wait until rising_edge(hclk);
      exit when finished;
      if hreset_n = '1' then
        assert not is_x(cmd_ready) and not is_x(result_valid)
          report "Unknown handshake signal" severity failure;
        if cmd_valid = '1' and cmd_ready = '1' then
          accepted := accepted + 1;
        end if;
        if holding then
          assert result_valid = '1' and result_rdata = held_data and result_error = held_error
            report "Stalled response changed before retirement" severity failure;
        end if;
        if result_valid = '1' then
          assert accepted = checked + 1 and checked < 12 report "Unexpected result" severity failure;
          assert not is_x(result_rdata) and not is_x(result_error)
            report "Unknown response payload" severity failure;
          if result_ready = '1' then
            for lane in 0 to XLEN / 16 - 1 loop
              Check(scoreboard, to_integer(unsigned(result_rdata(16 * lane + 15 downto 16 * lane))));
            end loop;
            AffirmIf(result_error = expected_error(checked), "Status at step " & natural'image(checked));
            ICover(points, checked);
            checked := checked + 1;
            if result_error = '1' then
              errors_seen := errors_seen + 1;
            end if;
            holding := false;
          else
            held_data  := result_rdata;
            held_error := result_error;
            holding    := true;
            stalled    := stalled + 1;
          end if;
        end if;
      end if;
    end loop;
    assert accepted = 12 and checked = accepted and errors_seen = 2 and stalled = 36 and not holding
      report "Incomplete BFM coverage" severity failure;
    AffirmIf(Empty(scoreboard) and GetCheckCount(scoreboard) = checked * (XLEN / 16), "Scoreboard drain");
    AffirmIf(IsCovered(points), "Every directed response was observed");
    ReportAlerts;
    assert GetAlertCount = 0 and GetAffirmCount >= checked
      report "OSVVM pair verification failed" severity failure;
    report "BFM PAIR PASSED checked=" & natural'image(checked) &
           " errors_seen=" & natural'image(errors_seen) & " stalled=" & natural'image(stalled);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_monitor;

end architecture test;
