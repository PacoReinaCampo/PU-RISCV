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
--              AHB to WB bridge testbench                                    --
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
  use work.riscv_ahb2wb_testbench_types_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_ahb2wb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_ahb2wb_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of riscv_ahb2wb_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_ahb2wb is
    generic (
      -- Address and data widths are in bits. Each byte has one strobe.
      PLEN : positive := 64;
      XLEN : positive := 64
    );
    port (
      -- Shared rising clock and asynchronous active-low reset.
      clk   : in    std_logic;
      rst_l : in    std_logic;
      -- AHB4 address and control.
      ahb4_hsel      : in    std_logic;
      ahb4_haddr     : in    std_logic_vector(PLEN - 1 downto 0);
      ahb4_htrans    : in    std_logic_vector(2 - 1 downto 0);
      ahb4_hwrite    : in    std_logic;
      ahb4_hsize     : in    std_logic_vector(3 - 1 downto 0);
      ahb4_hburst    : in    std_logic_vector(3 - 1 downto 0);
      ahb4_hprot     : in    std_logic_vector(4 - 1 downto 0);
      ahb4_hmastlock : in    std_logic;
      ahb4_hreadyin  : in    std_logic;
      -- AHB4 write data.
      ahb4_hwdata : in    std_logic_vector(XLEN - 1 downto 0);
      -- AHB4 read data and response.
      ahb4_hrdata    : out   std_logic_vector(XLEN - 1 downto 0);
      ahb4_hreadyout : out   std_logic;
      ahb4_hresp     : out   std_logic;
      -- WishBone control and address.
      wb_cyc_o : out   std_logic;
      wb_stb_o : out   std_logic;
      wb_we_o  : out   std_logic;
      wb_adr_o : out   std_logic_vector(PLEN - 1 downto 0);
      wb_sel_o : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      wb_cti_o : out   std_logic_vector(3 - 1 downto 0);
      wb_bte_o : out   std_logic_vector(2 - 1 downto 0);
      -- WishBone data.
      wb_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
      wb_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
      -- WishBone termination and flow control.
      wb_ack_i : in    std_logic;
      wb_err_i : in    std_logic;
      wb_rty_i : in    std_logic_vector(3 - 1 downto 0)
    );
  end component riscv_ahb2wb;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Keep the reference payload, address and upper byte lane independent of the responder.
  constant LANES      : positive                             := XLEN / 8;
  constant TEST_ADDR  : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(resize(unsigned'(x"81A51030"), XLEN));
  constant WRITE_DATA : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(resize(unsigned'(x"893D27FC140B56A9"), XLEN));
  constant READ_DATA  : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(resize(unsigned'(x"E0C5A23D1B96874F"), XLEN));
  constant ALL_LANES  : std_logic_vector(LANES - 1 downto 0) := (others => '1');
  constant LAST_LANE  : std_logic_vector(LANES - 1 downto 0) := std_logic_vector(shift_left(to_unsigned(1, LANES), LANES - 1));
  constant FULL_SIZE  : std_logic_vector(2 downto 0)         := std_logic_vector(to_unsigned(2 + XLEN / 64, 3));
  constant LAST_ADDR  : std_logic_vector(XLEN - 1 downto 0)  := std_logic_vector(unsigned(TEST_ADDR) + (LANES - 1));

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------
  -- Only protected methods can update the test's transaction counts.
  shared variable scoreboard : scoreboard_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk            : std_logic                           := '0';
  signal rst_l          : std_logic                           := '0';
  signal ahb4_hsel      : std_logic                           := '0';
  signal ahb4_haddr     : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal ahb4_htrans    : std_logic_vector(1 downto 0)        := (others => '0');
  signal ahb4_hwrite    : std_logic                           := '0';
  signal ahb4_hsize     : std_logic_vector(2 downto 0)        := (others => '0');
  signal ahb4_hburst    : std_logic_vector(2 downto 0)        := (others => '0');
  signal ahb4_hprot     : std_logic_vector(3 downto 0)        := (others => '0');
  signal ahb4_hmastlock : std_logic                           := '0';
  signal ahb4_hreadyin  : std_logic                           := '1';
  signal ahb4_hwdata    : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal ahb4_hrdata    : std_logic_vector(XLEN - 1 downto 0);
  signal ahb4_hreadyout : std_logic;
  signal ahb4_hresp     : std_logic;
  signal wb_cyc_o       : std_logic;
  signal wb_stb_o       : std_logic;
  signal wb_we_o        : std_logic;
  signal wb_adr_o       : std_logic_vector(XLEN - 1 downto 0);
  signal wb_sel_o       : std_logic_vector(LANES - 1 downto 0);
  signal wb_cti_o       : std_logic_vector(2 downto 0);
  signal wb_bte_o       : std_logic_vector(1 downto 0);
  signal wb_dat_i       : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal wb_dat_o       : std_logic_vector(XLEN - 1 downto 0);
  signal wb_ack_i       : std_logic                           := '0';
  signal wb_err_i       : std_logic                           := '0';
  signal wb_rty_i       : std_logic_vector(2 downto 0)        := (others => '0');

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_ahb2wb
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk            => clk,
      rst_l          => rst_l,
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
      ahb4_hresp     => ahb4_hresp,
      wb_adr_o       => wb_adr_o,
      wb_dat_o       => wb_dat_o,
      wb_sel_o       => wb_sel_o,
      wb_we_o        => wb_we_o,
      wb_cyc_o       => wb_cyc_o,
      wb_stb_o       => wb_stb_o,
      wb_cti_o       => wb_cti_o,
      wb_bte_o       => wb_bte_o,
      wb_dat_i       => wb_dat_i,
      wb_ack_i       => wb_ack_i,
      wb_err_i       => wb_err_i,
      wb_rty_i       => wb_rty_i
    );

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Hold reset for two ticks before exercising the stalled and error cases.
  p_stimulus : process
    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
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
      ahb4_hsel     <= '1';
      ahb4_haddr    <= address;
      ahb4_hwrite   <= write_en;
      ahb4_htrans   <= std_logic_vector(to_unsigned(2, 2));
      ahb4_hsize    <= size_code;
      ahb4_hprot    <= std_logic_vector(to_unsigned(1, 4));
      scoreboard.compare("ahb4_hreadyout", sample(TAG, '1'), sample(TAG, ahb4_hreadyout));
      tick;
      ahb4_hsel     <= '0';
      ahb4_htrans   <= std_logic_vector(to_unsigned(0, 2));
      ahb4_hreadyin <= '0';
      if write_en = '1' then
        ahb4_hwdata <= WRITE_DATA;
        tick;
      end if;
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to 2 loop
        scoreboard.compare("ahb4_hreadyout", sample(TAG, '0'), sample(TAG, ahb4_hreadyout));
        scoreboard.compare("wb_cyc_o", sample(TAG, '1'), sample(TAG, wb_cyc_o));
        scoreboard.compare("wb_stb_o", sample(TAG, '1'), sample(TAG, wb_stb_o));
        scoreboard.compare("wb_adr_o", sample(TAG, TEST_ADDR), sample(TAG, wb_adr_o));
        scoreboard.compare("wb_we_o", sample(TAG, write_en), sample(TAG, wb_we_o));
        scoreboard.compare("wb_sel_o", sample(TAG, mask), sample(TAG, wb_sel_o));
        scoreboard.compare("wb_cti_o", sample(TAG, std_logic_vector(to_unsigned(0, 3))), sample(TAG, wb_cti_o));
        if write_en = '1' then
          scoreboard.compare("wb_dat_o", sample(TAG, WRITE_DATA), sample(TAG, wb_dat_o));
        end if;
        tick;
      end loop;
      wb_ack_i <= not failed;
      wb_err_i <= failed;
      wb_dat_i <= READ_DATA;
      tick;
      wb_ack_i <= '0';
      wb_err_i <= '0';
      -- Check response identity, data and error propagation before consuming it.
      if failed = '1' then
        scoreboard.compare("ahb4_hreadyout", sample(TAG, '0'), sample(TAG, ahb4_hreadyout));
        scoreboard.compare("ahb4_hresp", sample(TAG, '1'), sample(TAG, ahb4_hresp));
        tick;
      end if;
      scoreboard.compare("ahb4_hreadyout", sample(TAG, '1'), sample(TAG, ahb4_hreadyout));
      scoreboard.compare("ahb4_hresp", sample(TAG, failed), sample(TAG, ahb4_hresp));
      ahb4_hreadyin <= '1';
      if write_en = '0' and failed = '0' then
        scoreboard.compare("ahb4_hrdata", sample(TAG, READ_DATA), sample(TAG, ahb4_hrdata));
      end if;
      tick;
      scoreboard.compare("ahb4_hreadyout", sample(TAG, '1'), sample(TAG, ahb4_hreadyout));
      scoreboard.compare("ahb4_hresp", sample(TAG, '0'), sample(TAG, ahb4_hresp));
      scoreboard.compare("wb_cyc_o", sample(TAG, '0'), sample(TAG, wb_cyc_o));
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
    report "PASS riscv_ahb2wb_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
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
