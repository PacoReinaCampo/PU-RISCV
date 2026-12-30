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
--              AXI to AHB bridge testbench                                   --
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
  use work.riscv_axi2ahb_testbench_types_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_axi2ahb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_axi2ahb_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of riscv_axi2ahb_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_axi2ahb is
    generic (
      -- Address and data widths are in bits. Each byte has one strobe.
      AXI_ID_WIDTH   : positive := 10;
      AXI_ADDR_WIDTH : positive := 64;
      AXI_DATA_WIDTH : positive := 64;
      AXI_STRB_WIDTH : positive := AXI_DATA_WIDTH / 8;
      AXI_USER_WIDTH : positive := 10;
      AHB_ADDR_WIDTH : positive := 64;
      AHB_DATA_WIDTH : positive := 64
    );
    port (
      -- Shared rising clock and asynchronous active-low reset.
      clk          : in    std_logic;
      rst_l        : in    std_logic;
      scan_mode    : in    std_logic;
      bus_clk_en   : in    std_logic;
      clk_override : in    std_logic;
      -- AXI4 write address.
      axi4_aw_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_aw_addr   : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
      axi4_aw_len    : in    std_logic_vector(8 - 1 downto 0);
      axi4_aw_size   : in    std_logic_vector(3 - 1 downto 0);
      axi4_aw_burst  : in    std_logic_vector(2 - 1 downto 0);
      axi4_aw_lock   : in    std_logic;
      axi4_aw_cache  : in    std_logic_vector(4 - 1 downto 0);
      axi4_aw_prot   : in    std_logic_vector(3 - 1 downto 0);
      axi4_aw_qos    : in    std_logic_vector(4 - 1 downto 0);
      axi4_aw_region : in    std_logic_vector(4 - 1 downto 0);
      axi4_aw_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_aw_valid  : in    std_logic;
      axi4_aw_ready  : out   std_logic;
      -- AXI4 write data.
      axi4_w_data  : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
      axi4_w_strb  : in    std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
      axi4_w_last  : in    std_logic;
      axi4_w_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_w_valid : in    std_logic;
      axi4_w_ready : out   std_logic;
      -- AXI4 write response.
      axi4_b_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_b_resp  : out   std_logic_vector(2 - 1 downto 0);
      axi4_b_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_b_valid : out   std_logic;
      axi4_b_ready : in    std_logic;
      -- AXI4 read address.
      axi4_ar_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_ar_addr   : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
      axi4_ar_len    : in    std_logic_vector(8 - 1 downto 0);
      axi4_ar_size   : in    std_logic_vector(3 - 1 downto 0);
      axi4_ar_burst  : in    std_logic_vector(2 - 1 downto 0);
      axi4_ar_lock   : in    std_logic;
      axi4_ar_cache  : in    std_logic_vector(4 - 1 downto 0);
      axi4_ar_prot   : in    std_logic_vector(3 - 1 downto 0);
      axi4_ar_qos    : in    std_logic_vector(4 - 1 downto 0);
      axi4_ar_region : in    std_logic_vector(4 - 1 downto 0);
      axi4_ar_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_ar_valid  : in    std_logic;
      axi4_ar_ready  : out   std_logic;
      -- AXI4 read data.
      axi4_r_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_r_data  : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
      axi4_r_resp  : out   std_logic_vector(2 - 1 downto 0);
      axi4_r_last  : out   std_logic;
      axi4_r_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_r_valid : out   std_logic;
      axi4_r_ready : in    std_logic;
      -- AHB4 address and control.
      ahb4_hsel      : out   std_logic;
      ahb4_haddr     : out   std_logic_vector(AHB_ADDR_WIDTH - 1 downto 0);
      ahb4_htrans    : out   std_logic_vector(2 - 1 downto 0);
      ahb4_hwrite    : out   std_logic;
      ahb4_hsize     : out   std_logic_vector(3 - 1 downto 0);
      ahb4_hburst    : out   std_logic_vector(3 - 1 downto 0);
      ahb4_hprot     : out   std_logic_vector(4 - 1 downto 0);
      ahb4_hmastlock : out   std_logic;
      ahb4_hreadyin  : out   std_logic;
      -- AHB4 write data.
      ahb4_hwdata : out   std_logic_vector(AHB_DATA_WIDTH - 1 downto 0);
      -- AHB4 read data and response.
      ahb4_hrdata    : in    std_logic_vector(AHB_DATA_WIDTH - 1 downto 0);
      ahb4_hreadyout : in    std_logic;
      ahb4_hresp     : in    std_logic
    );
  end component riscv_axi2ahb;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Keep the reference payload, address and upper byte lane independent of the responder.
  constant LANES       : positive                             := XLEN / 8;
  constant TEST_ADDR   : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(resize(unsigned'(x"81A51030"), XLEN));
  constant WRITE_DATA  : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(resize(unsigned'(x"893D27FC140B56A9"), XLEN));
  constant READ_DATA   : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(resize(unsigned'(x"E0C5A23D1B96874F"), XLEN));
  constant ALL_LANES   : std_logic_vector(LANES - 1 downto 0) := (others => '1');
  constant LAST_LANE   : std_logic_vector(LANES - 1 downto 0) := std_logic_vector(shift_left(to_unsigned(1, LANES), LANES - 1));
  constant FULL_SIZE   : std_logic_vector(2 downto 0)         := std_logic_vector(to_unsigned(2 + XLEN / 64, 3));
  constant LAST_ADDR   : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(unsigned(TEST_ADDR) + (LANES - 1));
  constant AXI4_OKAY   : std_logic_vector(1 downto 0)         := "00";
  constant AXI4_SLVERR : std_logic_vector(1 downto 0)         := "10";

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
  signal scan_mode      : std_logic                            := '0';
  signal bus_clk_en     : std_logic                            := '1';
  signal clk_override   : std_logic                            := '0';
  signal axi4_aw_id     : std_logic_vector(9 downto 0)         := (others => '0');
  signal axi4_aw_addr   : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal axi4_aw_len    : std_logic_vector(7 downto 0)         := (others => '0');
  signal axi4_aw_size   : std_logic_vector(2 downto 0)         := (others => '0');
  signal axi4_aw_burst  : std_logic_vector(1 downto 0)         := (others => '0');
  signal axi4_aw_lock   : std_logic                            := '0';
  signal axi4_aw_cache  : std_logic_vector(3 downto 0)         := (others => '0');
  signal axi4_aw_prot   : std_logic_vector(2 downto 0)         := (others => '0');
  signal axi4_aw_qos    : std_logic_vector(3 downto 0)         := (others => '0');
  signal axi4_aw_region : std_logic_vector(3 downto 0)         := (others => '0');
  signal axi4_aw_user   : std_logic_vector(9 downto 0)         := (others => '0');
  signal axi4_aw_valid  : std_logic                            := '0';
  signal axi4_aw_ready  : std_logic;
  signal axi4_w_data    : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal axi4_w_strb    : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal axi4_w_last    : std_logic                            := '0';
  signal axi4_w_user    : std_logic_vector(9 downto 0)         := (others => '0');
  signal axi4_w_valid   : std_logic                            := '0';
  signal axi4_w_ready   : std_logic;
  signal axi4_b_id      : std_logic_vector(9 downto 0);
  signal axi4_b_resp    : std_logic_vector(1 downto 0);
  signal axi4_b_user    : std_logic_vector(9 downto 0);
  signal axi4_b_valid   : std_logic;
  signal axi4_b_ready   : std_logic                            := '0';
  signal axi4_ar_id     : std_logic_vector(9 downto 0)         := (others => '0');
  signal axi4_ar_addr   : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal axi4_ar_len    : std_logic_vector(7 downto 0)         := (others => '0');
  signal axi4_ar_size   : std_logic_vector(2 downto 0)         := (others => '0');
  signal axi4_ar_burst  : std_logic_vector(1 downto 0)         := (others => '0');
  signal axi4_ar_lock   : std_logic                            := '0';
  signal axi4_ar_cache  : std_logic_vector(3 downto 0)         := (others => '0');
  signal axi4_ar_prot   : std_logic_vector(2 downto 0)         := (others => '0');
  signal axi4_ar_qos    : std_logic_vector(3 downto 0)         := (others => '0');
  signal axi4_ar_region : std_logic_vector(3 downto 0)         := (others => '0');
  signal axi4_ar_user   : std_logic_vector(9 downto 0)         := (others => '0');
  signal axi4_ar_valid  : std_logic                            := '0';
  signal axi4_ar_ready  : std_logic;
  signal axi4_r_id      : std_logic_vector(9 downto 0);
  signal axi4_r_data    : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_r_resp    : std_logic_vector(1 downto 0);
  signal axi4_r_last    : std_logic;
  signal axi4_r_user    : std_logic_vector(9 downto 0);
  signal axi4_r_valid   : std_logic;
  signal axi4_r_ready   : std_logic                            := '0';
  signal ahb4_hsel      : std_logic;
  signal ahb4_haddr     : std_logic_vector(XLEN - 1 downto 0);
  signal ahb4_htrans    : std_logic_vector(1 downto 0);
  signal ahb4_hwrite    : std_logic;
  signal ahb4_hsize     : std_logic_vector(2 downto 0);
  signal ahb4_hburst    : std_logic_vector(2 downto 0);
  signal ahb4_hprot     : std_logic_vector(3 downto 0);
  signal ahb4_hmastlock : std_logic;
  signal ahb4_hreadyin  : std_logic;
  signal ahb4_hwdata    : std_logic_vector(XLEN - 1 downto 0);
  signal ahb4_hrdata    : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal ahb4_hreadyout : std_logic                            := '0';
  signal ahb4_hresp     : std_logic                            := '0';

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_axi2ahb
    generic map (
      AXI_ADDR_WIDTH => XLEN,
      AXI_DATA_WIDTH => XLEN,
      AHB_ADDR_WIDTH => XLEN,
      AHB_DATA_WIDTH => XLEN
    )
    port map (
      clk            => clk,
      rst_l          => rst_l,
      scan_mode      => scan_mode,
      bus_clk_en     => bus_clk_en,
      clk_override   => clk_override,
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
      ahb4_hsel      => ahb4_hsel,
      ahb4_haddr     => ahb4_haddr,
      ahb4_hwdata    => ahb4_hwdata,
      ahb4_hrdata    => ahb4_hrdata,
      ahb4_hwrite    => ahb4_hwrite,
      ahb4_hsize     => ahb4_hsize,
      ahb4_hburst    => ahb4_hburst,
      ahb4_hprot     => ahb4_hprot,
      ahb4_htrans    => ahb4_htrans,
      ahb4_hmastlock => ahb4_hmastlock,
      ahb4_hreadyin  => ahb4_hreadyin,
      ahb4_hreadyout => ahb4_hreadyout,
      ahb4_hresp     => ahb4_hresp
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
      if write_en = '1' then
        -- Present W before AW. The bridge must buffer the data until AW arrives.
        axi4_w_valid  <= '1';
        axi4_w_last   <= '1';
        axi4_w_strb   <= mask;
        axi4_w_data   <= WRITE_DATA;
        scoreboard.compare("axi4_w_ready", sample(TAG, '1'), sample(TAG, axi4_w_ready));
        tick;
        axi4_w_valid  <= '0';
        axi4_aw_valid <= '1';
        axi4_aw_id    <= std_logic_vector(to_unsigned(25, 10));
        axi4_aw_addr  <= address;
        axi4_aw_size  <= size_code;
        axi4_aw_burst <= std_logic_vector(to_unsigned(1, 2));
        scoreboard.compare("axi4_aw_ready", sample(TAG, '1'), sample(TAG, axi4_aw_ready));
        scoreboard.compare("axi4_b_valid", sample(TAG, '0'), sample(TAG, axi4_b_valid));
        tick;
        axi4_aw_valid <= '0';
      else
        axi4_ar_valid <= '1';
        axi4_ar_id    <= std_logic_vector(to_unsigned(37, 10));
        axi4_ar_addr  <= address;
        axi4_ar_size  <= size_code;
        axi4_ar_burst <= std_logic_vector(to_unsigned(1, 2));
        scoreboard.compare("axi4_ar_ready", sample(TAG, '1'), sample(TAG, axi4_ar_ready));
        tick;
        axi4_ar_valid <= '0';
      end if;
      tick;
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to 2 loop
        scoreboard.compare("axi4_b_valid", sample(TAG, '0'), sample(TAG, axi4_b_valid));
        scoreboard.compare("axi4_r_valid", sample(TAG, '0'), sample(TAG, axi4_r_valid));
        scoreboard.compare("ahb4_hsel", sample(TAG, '1'), sample(TAG, ahb4_hsel));
        scoreboard.compare("ahb4_htrans", sample(TAG, std_logic_vector(to_unsigned(2, 2))), sample(TAG, ahb4_htrans));
        scoreboard.compare("ahb4_haddr", sample(TAG, address), sample(TAG, ahb4_haddr));
        scoreboard.compare("ahb4_hwrite", sample(TAG, write_en), sample(TAG, ahb4_hwrite));
        scoreboard.compare("ahb4_hsize", sample(TAG, size_code), sample(TAG, ahb4_hsize));
        tick;
      end loop;
      ahb4_hreadyout <= '1';
      tick;
      ahb4_hreadyout <= '0';
      ahb4_hresp     <= failed;
      ahb4_hrdata    <= READ_DATA;
      scoreboard.compare("ahb4_hsel", sample(TAG, '0'), sample(TAG, ahb4_hsel));
      if write_en = '1' then
        scoreboard.compare("ahb4_hwdata", sample(TAG, WRITE_DATA), sample(TAG, ahb4_hwdata));
      end if;
      tick;
      scoreboard.compare("axi4_b_valid", sample(TAG, '0'), sample(TAG, axi4_b_valid));
      scoreboard.compare("axi4_r_valid", sample(TAG, '0'), sample(TAG, axi4_r_valid));
      ahb4_hreadyout <= '1';
      tick;
      ahb4_hreadyout <= '0';
      ahb4_hresp     <= '0';
      -- Check response identity, data and error propagation before consuming it.
      for cycle in 1 to 2 loop
        if write_en = '1' then
          scoreboard.compare("axi4_b_valid", sample(TAG, '1'), sample(TAG, axi4_b_valid));
          scoreboard.compare("axi4_b_id", sample(TAG, std_logic_vector(to_unsigned(25, 10))), sample(TAG, axi4_b_id));
          scoreboard.compare("axi4_b_resp", sample(TAG, choose(failed, AXI4_SLVERR, AXI4_OKAY)), sample(TAG, axi4_b_resp));
          scoreboard.compare("axi4_r_valid", sample(TAG, '0'), sample(TAG, axi4_r_valid));
        else
          scoreboard.compare("axi4_r_valid", sample(TAG, '1'), sample(TAG, axi4_r_valid));
          scoreboard.compare("axi4_r_id", sample(TAG, std_logic_vector(to_unsigned(37, 10))), sample(TAG, axi4_r_id));
          scoreboard.compare("axi4_r_resp", sample(TAG, choose(failed, AXI4_SLVERR, AXI4_OKAY)), sample(TAG, axi4_r_resp));
          scoreboard.compare("axi4_r_last", sample(TAG, '1'), sample(TAG, axi4_r_last));
          scoreboard.compare("axi4_b_valid", sample(TAG, '0'), sample(TAG, axi4_b_valid));
        end if;
        if write_en = '0' and failed = '0' then
          scoreboard.compare("axi4_r_data", sample(TAG, READ_DATA), sample(TAG, axi4_r_data));
        end if;
        tick;
      end loop;
      axi4_b_ready <= '1';
      axi4_r_ready <= '1';
      tick;
      axi4_b_ready <= '0';
      axi4_r_ready <= '0';
      scoreboard.compare("axi4_b_valid", sample(TAG, '0'), sample(TAG, axi4_b_valid));
      scoreboard.compare("axi4_r_valid", sample(TAG, '0'), sample(TAG, axi4_r_valid));
      scoreboard.compare("ahb4_hsel", sample(TAG, '0'), sample(TAG, ahb4_hsel));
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
    report "PASS riscv_axi2ahb_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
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
