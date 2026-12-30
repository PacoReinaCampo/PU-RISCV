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
--              AHB to APB bridge testbench                                   --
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
  use work.riscv_ahb2apb_testbench_types_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_ahb2apb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_ahb2apb_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of riscv_ahb2apb_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_ahb2apb is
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
      -- APB4 selection and control.
      psel    : out   std_logic;
      penable : out   std_logic;
      pwrite  : out   std_logic;
      pprot   : out   std_logic_vector(3 - 1 downto 0);
      -- APB4 address, write data and byte strobes.
      paddr  : out   std_logic_vector(PLEN - 1 downto 0);
      pwdata : out   std_logic_vector(XLEN - 1 downto 0);
      pstrb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      -- APB4 read data and response.
      prdata  : in    std_logic_vector(XLEN - 1 downto 0);
      pready  : in    std_logic;
      pslverr : in    std_logic
    );
  end component riscv_ahb2apb;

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
  signal psel           : std_logic;
  signal penable        : std_logic;
  signal pwrite         : std_logic;
  signal pprot          : std_logic_vector(2 downto 0);
  signal paddr          : std_logic_vector(XLEN - 1 downto 0);
  signal pwdata         : std_logic_vector(XLEN - 1 downto 0);
  signal pstrb          : std_logic_vector(LANES - 1 downto 0);
  signal prdata         : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal pready         : std_logic                           := '0';
  signal pslverr        : std_logic                           := '0';

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_ahb2apb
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
      psel           => psel,
      penable        => penable,
      paddr          => paddr,
      pprot          => pprot,
      pwrite         => pwrite,
      pstrb          => pstrb,
      pwdata         => pwdata,
      prdata         => prdata,
      pready         => pready,
      pslverr        => pslverr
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
      scoreboard.compare("psel", sample(TAG, '1'), sample(TAG, psel));
      scoreboard.compare("penable", sample(TAG, '0'), sample(TAG, penable));
      scoreboard.compare("paddr", sample(TAG, TEST_ADDR), sample(TAG, paddr));
      scoreboard.compare("pwrite", sample(TAG, write_en), sample(TAG, pwrite));
      scoreboard.compare("pstrb", sample(TAG, choose(write_en, mask, (LANES - 1 downto 0 => '0'))), sample(TAG, pstrb));
      tick;
      for cycle in 1 to 2 loop
        scoreboard.compare("ahb4_hreadyout", sample(TAG, '0'), sample(TAG, ahb4_hreadyout));
        scoreboard.compare("psel", sample(TAG, '1'), sample(TAG, psel));
        scoreboard.compare("penable", sample(TAG, '1'), sample(TAG, penable));
        scoreboard.compare("paddr", sample(TAG, TEST_ADDR), sample(TAG, paddr));
        scoreboard.compare("pwrite", sample(TAG, write_en), sample(TAG, pwrite));
        scoreboard.compare("pstrb", sample(TAG, choose(write_en, mask, (LANES - 1 downto 0 => '0'))), sample(TAG, pstrb));
        if write_en = '1' then
          scoreboard.compare("pwdata", sample(TAG, WRITE_DATA), sample(TAG, pwdata));
        end if;
        tick;
      end loop;
      pready  <= '1';
      pslverr <= failed;
      prdata  <= READ_DATA;
      tick;
      pready  <= '0';
      pslverr <= '0';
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
      scoreboard.compare("psel", sample(TAG, '0'), sample(TAG, psel));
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
    report "PASS riscv_ahb2apb_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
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
