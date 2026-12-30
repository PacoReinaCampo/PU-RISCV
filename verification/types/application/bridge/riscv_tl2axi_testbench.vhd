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
--              TL to AXI bridge testbench                                    --
--              Type-oriented verification                                    --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.riscv_tl2axi_testbench_types_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_tl2axi_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_tl2axi_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of riscv_tl2axi_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_tl2axi is
    generic (
      -- Address and data widths are in bits. Each byte has one strobe.
      PLEN            : positive := 64;
      XLEN            : positive := 64;
      AXI_ID_WIDTH    : positive := 10;
      AXI_USER_WIDTH  : positive := 10;
      TL_SOURCE_WIDTH : positive := 10
    );
    port (
      -- Shared rising clock and asynchronous active-low reset.
      clk   : in    std_logic;
      rst_l : in    std_logic;
      -- TileLink request a.
      tl_a_valid   : in    std_logic;
      tl_a_ready   : out   std_logic;
      tl_a_opcode  : in    std_logic_vector(3 - 1 downto 0);
      tl_a_param   : in    std_logic_vector(3 - 1 downto 0);
      tl_a_size    : in    std_logic_vector(3 - 1 downto 0);
      tl_a_source  : in    std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
      tl_a_address : in    std_logic_vector(PLEN - 1 downto 0);
      tl_a_mask    : in    std_logic_vector(XLEN / 8 - 1 downto 0);
      tl_a_data    : in    std_logic_vector(XLEN - 1 downto 0);
      tl_a_corrupt : in    std_logic;
      -- TileLink response d.
      tl_d_valid   : out   std_logic;
      tl_d_ready   : in    std_logic;
      tl_d_opcode  : out   std_logic_vector(3 - 1 downto 0);
      tl_d_param   : out   std_logic_vector(2 - 1 downto 0);
      tl_d_size    : out   std_logic_vector(3 - 1 downto 0);
      tl_d_source  : out   std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
      tl_d_sink    : out   std_logic;
      tl_d_denied  : out   std_logic;
      tl_d_data    : out   std_logic_vector(XLEN - 1 downto 0);
      tl_d_corrupt : out   std_logic;
      -- AXI4 write address.
      axi4_aw_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_aw_addr   : out   std_logic_vector(PLEN - 1 downto 0);
      axi4_aw_len    : out   std_logic_vector(8 - 1 downto 0);
      axi4_aw_size   : out   std_logic_vector(3 - 1 downto 0);
      axi4_aw_burst  : out   std_logic_vector(2 - 1 downto 0);
      axi4_aw_lock   : out   std_logic;
      axi4_aw_cache  : out   std_logic_vector(4 - 1 downto 0);
      axi4_aw_prot   : out   std_logic_vector(3 - 1 downto 0);
      axi4_aw_qos    : out   std_logic_vector(4 - 1 downto 0);
      axi4_aw_region : out   std_logic_vector(4 - 1 downto 0);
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
      axi4_b_resp  : in    std_logic_vector(2 - 1 downto 0);
      axi4_b_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_b_valid : in    std_logic;
      axi4_b_ready : out   std_logic;
      -- AXI4 read address.
      axi4_ar_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_ar_addr   : out   std_logic_vector(PLEN - 1 downto 0);
      axi4_ar_len    : out   std_logic_vector(8 - 1 downto 0);
      axi4_ar_size   : out   std_logic_vector(3 - 1 downto 0);
      axi4_ar_burst  : out   std_logic_vector(2 - 1 downto 0);
      axi4_ar_lock   : out   std_logic;
      axi4_ar_cache  : out   std_logic_vector(4 - 1 downto 0);
      axi4_ar_prot   : out   std_logic_vector(3 - 1 downto 0);
      axi4_ar_qos    : out   std_logic_vector(4 - 1 downto 0);
      axi4_ar_region : out   std_logic_vector(4 - 1 downto 0);
      axi4_ar_user   : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_ar_valid  : out   std_logic;
      axi4_ar_ready  : in    std_logic;
      -- AXI4 read data.
      axi4_r_id    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_r_data  : in    std_logic_vector(XLEN - 1 downto 0);
      axi4_r_resp  : in    std_logic_vector(2 - 1 downto 0);
      axi4_r_last  : in    std_logic;
      axi4_r_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_r_valid : in    std_logic;
      axi4_r_ready : out   std_logic
    );
  end component riscv_tl2axi;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Keep the reference payload, address and upper byte lane independent of the responder.
  constant LANES              : positive                             := XLEN / 8;
  constant TEST_ADDR          : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(resize(unsigned'(x"81A51030"), XLEN));
  constant WRITE_DATA         : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(resize(unsigned'(x"893D27FC140B56A9"), XLEN));
  constant READ_DATA          : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(resize(unsigned'(x"E0C5A23D1B96874F"), XLEN));
  constant ALL_LANES          : std_logic_vector(LANES - 1 downto 0) := (others => '1');
  constant LAST_LANE          : std_logic_vector(LANES - 1 downto 0) := std_logic_vector(shift_left(to_unsigned(1, LANES), LANES - 1));
  constant FULL_SIZE          : std_logic_vector(2 downto 0)         := std_logic_vector(to_unsigned(2 + XLEN / 64, 3));
  constant LAST_ADDR          : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(unsigned(TEST_ADDR) + (LANES - 1));
  constant TL_GET             : std_logic_vector(2 downto 0)         := "100";
  constant TL_PUT_FULL        : std_logic_vector(2 downto 0)         := "000";
  constant TL_ACCESS_ACK      : std_logic_vector(2 downto 0)         := "000";
  constant TL_ACCESS_ACK_DATA : std_logic_vector(2 downto 0)         := "001";
  constant AXI4_OKAY          : std_logic_vector(1 downto 0)         := "00";
  constant AXI4_DECERR        : std_logic_vector(1 downto 0)         := "11";

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------
  -- Only protected methods can update the test's transaction counts.
  shared variable scoreboard : scoreboard_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk            : std_logic                            := '0';
  signal rst_l          : std_logic                            := '0';
  signal tl_a_valid     : std_logic                            := '0';
  signal tl_a_ready     : std_logic;
  signal tl_a_opcode    : std_logic_vector(2 downto 0)         := (others => '0');
  signal tl_a_param     : std_logic_vector(2 downto 0)         := (others => '0');
  signal tl_a_size      : std_logic_vector(2 downto 0)         := (others => '0');
  signal tl_a_source    : std_logic_vector(9 downto 0)         := (others => '0');
  signal tl_a_address   : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal tl_a_mask      : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal tl_a_data      : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal tl_a_corrupt   : std_logic                            := '0';
  signal tl_d_valid     : std_logic;
  signal tl_d_ready     : std_logic                            := '0';
  signal tl_d_opcode    : std_logic_vector(2 downto 0);
  signal tl_d_param     : std_logic_vector(1 downto 0);
  signal tl_d_size      : std_logic_vector(2 downto 0);
  signal tl_d_source    : std_logic_vector(9 downto 0);
  signal tl_d_sink      : std_logic;
  signal tl_d_denied    : std_logic;
  signal tl_d_data      : std_logic_vector(XLEN - 1 downto 0);
  signal tl_d_corrupt   : std_logic;
  signal axi4_aw_id     : std_logic_vector(9 downto 0);
  signal axi4_aw_addr   : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_aw_len    : std_logic_vector(7 downto 0);
  signal axi4_aw_size   : std_logic_vector(2 downto 0);
  signal axi4_aw_burst  : std_logic_vector(1 downto 0);
  signal axi4_aw_lock   : std_logic;
  signal axi4_aw_cache  : std_logic_vector(3 downto 0);
  signal axi4_aw_prot   : std_logic_vector(2 downto 0);
  signal axi4_aw_qos    : std_logic_vector(3 downto 0);
  signal axi4_aw_region : std_logic_vector(3 downto 0);
  signal axi4_aw_user   : std_logic_vector(9 downto 0);
  signal axi4_aw_valid  : std_logic;
  signal axi4_aw_ready  : std_logic                            := '0';
  signal axi4_w_data    : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_w_strb    : std_logic_vector(LANES - 1 downto 0);
  signal axi4_w_last    : std_logic;
  signal axi4_w_user    : std_logic_vector(9 downto 0);
  signal axi4_w_valid   : std_logic;
  signal axi4_w_ready   : std_logic                            := '0';
  signal axi4_b_id      : std_logic_vector(9 downto 0)         := (others => '0');
  signal axi4_b_resp    : std_logic_vector(1 downto 0)         := (others => '0');
  signal axi4_b_user    : std_logic_vector(9 downto 0)         := (others => '0');
  signal axi4_b_valid   : std_logic                            := '0';
  signal axi4_b_ready   : std_logic;
  signal axi4_ar_id     : std_logic_vector(9 downto 0);
  signal axi4_ar_addr   : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_ar_len    : std_logic_vector(7 downto 0);
  signal axi4_ar_size   : std_logic_vector(2 downto 0);
  signal axi4_ar_burst  : std_logic_vector(1 downto 0);
  signal axi4_ar_lock   : std_logic;
  signal axi4_ar_cache  : std_logic_vector(3 downto 0);
  signal axi4_ar_prot   : std_logic_vector(2 downto 0);
  signal axi4_ar_qos    : std_logic_vector(3 downto 0);
  signal axi4_ar_region : std_logic_vector(3 downto 0);
  signal axi4_ar_user   : std_logic_vector(9 downto 0);
  signal axi4_ar_valid  : std_logic;
  signal axi4_ar_ready  : std_logic                            := '0';
  signal axi4_r_id      : std_logic_vector(9 downto 0)         := (others => '0');
  signal axi4_r_data    : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal axi4_r_resp    : std_logic_vector(1 downto 0)         := (others => '0');
  signal axi4_r_last    : std_logic                            := '0';
  signal axi4_r_user    : std_logic_vector(9 downto 0)         := (others => '0');
  signal axi4_r_valid   : std_logic                            := '0';
  signal axi4_r_ready   : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_tl2axi
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk            => clk,
      rst_l          => rst_l,
      tl_a_valid     => tl_a_valid,
      tl_a_ready     => tl_a_ready,
      tl_a_opcode    => tl_a_opcode,
      tl_a_param     => tl_a_param,
      tl_a_size      => tl_a_size,
      tl_a_source    => tl_a_source,
      tl_a_address   => tl_a_address,
      tl_a_mask      => tl_a_mask,
      tl_a_data      => tl_a_data,
      tl_a_corrupt   => tl_a_corrupt,
      tl_d_valid     => tl_d_valid,
      tl_d_ready     => tl_d_ready,
      tl_d_opcode    => tl_d_opcode,
      tl_d_param     => tl_d_param,
      tl_d_size      => tl_d_size,
      tl_d_source    => tl_d_source,
      tl_d_sink      => tl_d_sink,
      tl_d_denied    => tl_d_denied,
      tl_d_data      => tl_d_data,
      tl_d_corrupt   => tl_d_corrupt,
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

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Hold reset for two ticks before exercising the stalled and error cases.
  p_stimulus : process
    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Select the expected bus response without reading the DUT output.
    function choose (
      -- The condition chooses between two equally sized transfer fields.
      flag     : std_logic;
      on_true  : std_logic_vector;
      on_false : std_logic_vector
    ) return std_logic_vector is
    begin
      if flag = '1' then
        return on_true;
      end if;
      return on_false;
    end function choose;

    -- Drive requests while the clock is low and sample after all registered updates.
    procedure tick is
    begin
      wait for 5 ns;
      clk <= '1';
      wait for 5 ns;
      clk <= '0';
    end procedure tick;

    -- One outstanding request, a stalled destination and exactly one response.
    procedure transfer (
      -- Identify the transfer and select the directed response.
      constant TAG      : in scenario_t;
      constant WRITE_EN : in std_logic;
      constant FAILED   : in std_logic;
      constant PARTIAL  : in std_logic
    ) is
      -- Derive enabled bytes independently of the outgoing bus mask.
      variable mask      : std_logic_vector(LANES - 1 downto 0);
      variable address   : std_logic_vector(XLEN - 1 downto 0);
      variable size_code : std_logic_vector(2 downto 0);
    begin
      mask      := ALL_LANES;
      address   := TEST_ADDR;
      size_code := FULL_SIZE;
      if partial = '1' then
        mask      := LAST_LANE;
        address   := LAST_ADDR;
        size_code := std_logic_vector(to_unsigned(0, 3));
      end if;
      -- Issue the upstream request with a nonzero tag where supported.
      tl_a_valid   <= '1';
      tl_a_address <= address;
      tl_a_source  <= std_logic_vector(to_unsigned(11, 10));
      tl_a_size    <= size_code;
      tl_a_opcode  <= choose(write_en, TL_PUT_FULL, TL_GET);
      tl_a_mask    <= mask;
      tl_a_data    <= WRITE_DATA;
      scoreboard.compare("tl_a_ready", sample(TAG, '1'), sample(TAG, tl_a_ready));
      tick;
      tl_a_valid   <= '0';
      -- Check payload and control on consecutive cycles under backpressure.
      if write_en = '1' then
        for cycle in 1 to 2 loop
          scoreboard.compare("tl_d_valid", sample(TAG, '0'), sample(TAG, tl_d_valid));
          scoreboard.compare("axi4_aw_valid", sample(TAG, '1'), sample(TAG, axi4_aw_valid));
          scoreboard.compare("axi4_aw_id", sample(TAG, std_logic_vector(to_unsigned(0, 10))), sample(TAG, axi4_aw_id));
          scoreboard.compare("axi4_aw_len", sample(TAG, std_logic_vector(to_unsigned(0, 8))), sample(TAG, axi4_aw_len));
          scoreboard.compare("axi4_aw_addr", sample(TAG, address), sample(TAG, axi4_aw_addr));
          scoreboard.compare("axi4_aw_size", sample(TAG, size_code), sample(TAG, axi4_aw_size));
          scoreboard.compare("axi4_w_valid", sample(TAG, '1'), sample(TAG, axi4_w_valid));
          scoreboard.compare("axi4_w_data", sample(TAG, WRITE_DATA), sample(TAG, axi4_w_data));
          scoreboard.compare("axi4_w_strb", sample(TAG, mask), sample(TAG, axi4_w_strb));
          scoreboard.compare("axi4_w_last", sample(TAG, '1'), sample(TAG, axi4_w_last));
          scoreboard.compare("axi4_b_ready", sample(TAG, '0'), sample(TAG, axi4_b_ready));
          tick;
        end loop;
        axi4_aw_ready <= '1';
        tick;
        axi4_aw_ready <= '0';
        scoreboard.compare("axi4_aw_valid", sample(TAG, '0'), sample(TAG, axi4_aw_valid));
        scoreboard.compare("axi4_w_valid", sample(TAG, '1'), sample(TAG, axi4_w_valid));
        scoreboard.compare("axi4_w_data", sample(TAG, WRITE_DATA), sample(TAG, axi4_w_data));
        scoreboard.compare("axi4_w_strb", sample(TAG, mask), sample(TAG, axi4_w_strb));
        scoreboard.compare("axi4_b_ready", sample(TAG, '0'), sample(TAG, axi4_b_ready));
        axi4_w_ready  <= '1';
        tick;
        axi4_w_ready  <= '0';
        scoreboard.compare("axi4_w_valid", sample(TAG, '0'), sample(TAG, axi4_w_valid));
        scoreboard.compare("axi4_b_ready", sample(TAG, '1'), sample(TAG, axi4_b_ready));
        axi4_b_valid  <= '1';
        axi4_b_resp   <= choose(failed, AXI4_DECERR, AXI4_OKAY);
        tick;
        axi4_b_valid  <= '0';
      else
        for cycle in 1 to 2 loop
          scoreboard.compare("tl_d_valid", sample(TAG, '0'), sample(TAG, tl_d_valid));
          scoreboard.compare("axi4_ar_valid", sample(TAG, '1'), sample(TAG, axi4_ar_valid));
          scoreboard.compare("axi4_ar_addr", sample(TAG, address), sample(TAG, axi4_ar_addr));
          scoreboard.compare("axi4_ar_size", sample(TAG, size_code), sample(TAG, axi4_ar_size));
          scoreboard.compare("axi4_ar_id", sample(TAG, std_logic_vector(to_unsigned(0, 10))), sample(TAG, axi4_ar_id));
          scoreboard.compare("axi4_ar_len", sample(TAG, std_logic_vector(to_unsigned(0, 8))), sample(TAG, axi4_ar_len));
          tick;
        end loop;
        axi4_ar_ready <= '1';
        tick;
        axi4_ar_ready <= '0';
        scoreboard.compare("axi4_ar_valid", sample(TAG, '0'), sample(TAG, axi4_ar_valid));
        scoreboard.compare("axi4_r_ready", sample(TAG, '1'), sample(TAG, axi4_r_ready));
        axi4_r_valid  <= '1';
        axi4_r_data   <= READ_DATA;
        axi4_r_last   <= '1';
        axi4_r_resp   <= choose(failed, AXI4_DECERR, AXI4_OKAY);
        tick;
        axi4_r_valid  <= '0';
      end if;
      -- Check response identity, data and error propagation before consuming it.
      for cycle in 1 to 2 loop
        scoreboard.compare("tl_d_valid", sample(TAG, '1'), sample(TAG, tl_d_valid));
        scoreboard.compare("tl_d_opcode", sample(TAG, choose(write_en, TL_ACCESS_ACK, TL_ACCESS_ACK_DATA)), sample(TAG, tl_d_opcode));
        scoreboard.compare("tl_d_source", sample(TAG, std_logic_vector(to_unsigned(11, 10))), sample(TAG, tl_d_source));
        scoreboard.compare("tl_d_size", sample(TAG, size_code), sample(TAG, tl_d_size));
        scoreboard.compare("tl_d_denied", sample(TAG, failed), sample(TAG, tl_d_denied));
        scoreboard.compare("tl_d_corrupt", sample(TAG, (failed and not write_en)), sample(TAG, tl_d_corrupt));
        if write_en = '0' and failed = '0' then
          scoreboard.compare("tl_d_data", sample(TAG, READ_DATA), sample(TAG, tl_d_data));
        end if;
        tick;
      end loop;
      tl_d_ready <= '1';
      tick;
      tl_d_ready <= '0';
      scoreboard.compare("tl_d_valid", sample(TAG, '0'), sample(TAG, tl_d_valid));
      scoreboard.compare("axi4_aw_valid", sample(TAG, '0'), sample(TAG, axi4_aw_valid));
      scoreboard.compare("axi4_w_valid", sample(TAG, '0'), sample(TAG, axi4_w_valid));
      scoreboard.compare("axi4_ar_valid", sample(TAG, '0'), sample(TAG, axi4_ar_valid));
      scoreboard.complete(TAG);
    end procedure transfer;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    assert XLEN = 32 or XLEN = 64 report "Invalid XLEN" severity failure;
    tick;
    tick;
    rst_l <= '1';
    tick;
    -- Full read and write, top byte write, failed read and failed write.
    for item in scenario_t loop
      transfer(item, REPLAY(item).write_en, REPLAY(item).failed, REPLAY(item).partial);
    end loop;
    scoreboard.finish;
    tick;
    report "PASS riscv_tl2axi_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
    std.env.finish;
  end process p_stimulus;

  -- Bound the test independently of handshake progress.
  p_timeout : process
  begin
    wait for 20 us;
    assert false report "Testbench timeout" severity failure;
    wait;
  end process p_timeout;

end architecture test;
