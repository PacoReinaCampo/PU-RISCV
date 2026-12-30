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
--              APB to AHB bridge testbench                                   --
--              Procedure-based verification                                  --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.riscv_apb2ahb_procedures_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_apb2ahb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_apb2ahb_testbench;

-- Drive timed requests and check responses with local procedures.
architecture test of riscv_apb2ahb_testbench is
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
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk            : std_logic                            := '0';
  signal rst_l          : std_logic                            := '0';
  signal psel           : std_logic                            := '0';
  signal penable        : std_logic                            := '0';
  signal pwrite         : std_logic                            := '0';
  signal pprot          : std_logic_vector(2 downto 0)         := (others => '0');
  signal paddr          : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal pwdata         : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal pstrb          : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal prdata         : std_logic_vector(XLEN - 1 downto 0);
  signal pready         : std_logic;
  signal pslverr        : std_logic;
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
  u_dut : component riscv_apb2ahb
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk            => clk,
      rst_l          => rst_l,
      psel           => psel,
      penable        => penable,
      paddr          => paddr,
      pprot          => pprot,
      pwrite         => pwrite,
      pstrb          => pstrb,
      pwdata         => pwdata,
      prdata         => prdata,
      pready         => pready,
      pslverr        => pslverr,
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
    -- Variables
    ----------------------------------------------------------------------------
    -- Each bit records one distinct request after its response has been checked.
    variable scenarios_seen : std_logic_vector(4 downto 0) := (others => '0');
    variable checked_count  : natural                      := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- One outstanding request, a stalled destination and exactly one response.
    procedure transfer (
      -- Select the transfer direction, injected error and single-lane mode.
      write_en : std_logic;
      failed   : std_logic;
      partial  : std_logic
    ) is
      -- Encode the request from the original stimulus, independently of DUT pins.
      variable scenario : std_logic_vector(2 downto 0);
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
      psel    <= '1';
      paddr   <= TEST_ADDR;
      pwrite  <= write_en;
      pstrb   <= choose(write_en, mask, (LANES - 1 downto 0 => '0'));
      pwdata  <= WRITE_DATA;
      tick(clk);
      penable <= '1';
      tick(clk);
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to 2 loop
        assert pready = '0' report "riscv_apb2ahb mismatch on pready" severity failure;
        assert ahb4_hsel = '1' report "riscv_apb2ahb mismatch on ahb4_hsel" severity failure;
        assert ahb4_htrans = std_logic_vector(to_unsigned(2, 2)) report "riscv_apb2ahb mismatch on ahb4_htrans" severity failure;
        assert ahb4_haddr = address report "riscv_apb2ahb mismatch on ahb4_haddr" severity failure;
        assert ahb4_hwrite = write_en report "riscv_apb2ahb mismatch on ahb4_hwrite" severity failure;
        assert ahb4_hsize = size_code report "riscv_apb2ahb mismatch on ahb4_hsize" severity failure;
        tick(clk);
      end loop;
      ahb4_hreadyout <= '1';
      tick(clk);
      ahb4_hreadyout <= '0';
      ahb4_hresp     <= failed;
      ahb4_hrdata    <= READ_DATA;
      assert ahb4_hsel = '0' report "riscv_apb2ahb mismatch on ahb4_hsel" severity failure;
      if write_en = '1' then
        assert ahb4_hwdata = WRITE_DATA report "riscv_apb2ahb mismatch on ahb4_hwdata" severity failure;
      end if;
      tick(clk);
      assert pready = '0' report "riscv_apb2ahb mismatch on pready" severity failure;
      ahb4_hreadyout <= '1';
      tick(clk);
      ahb4_hreadyout <= '0';
      ahb4_hresp     <= '0';
      -- Check response identity, data and error propagation before consuming it.
      assert pready = '1' report "riscv_apb2ahb mismatch on pready" severity failure;
      assert pslverr = failed report "riscv_apb2ahb mismatch on pslverr" severity failure;
      if write_en = '0' and failed = '0' then
        assert prdata = READ_DATA report "riscv_apb2ahb mismatch on prdata" severity failure;
      end if;
      tick(clk);
      psel    <= '0';
      penable <= '0';
      assert pready = '0' report "riscv_apb2ahb mismatch on pready" severity failure;
      assert ahb4_hsel = '0' report "riscv_apb2ahb mismatch on ahb4_hsel" severity failure;
      -- Count only completed transfers. A repeated scenario cannot replace a missing one.
      scenario := write_en & failed & partial;
      case scenario is
        when "000" => scenarios_seen(0) := '1'; -- Full read
        when "100" => scenarios_seen(1) := '1'; -- Full write
        when "101" => scenarios_seen(2) := '1'; -- Highest byte write
        when "010" => scenarios_seen(3) := '1'; -- Read error
        when "110" => scenarios_seen(4) := '1'; -- Write error
        when others => assert false report "Unexpected bridge scenario" severity failure;
      end case;
      checked_count := checked_count + 1;
    end procedure transfer;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    tick(clk);
    tick(clk);
    rst_l <= '1';
    tick(clk);
    -- Full read and write, top byte write, failed read and failed write.
    transfer('0', '0', '0');
    transfer('1', '0', '0');
    transfer('1', '0', '1');
    transfer('0', '1', '0');
    transfer('1', '1', '0');
    tick(clk);
    assert checked_count = 5 report "Unexpected checked bridge transaction count" severity failure;
    assert scenarios_seen = "11111" report "Missing bridge scenario" severity failure;
    report "PASS riscv_apb2ahb_testbench XLEN=" & integer'image(XLEN) & " transactions=" & integer'image(checked_count) severity note;
    std.env.finish;
    -- Keep this one-shot process suspended if the simulator resumes after finish.
    wait;
  end process p_stimulus;

end architecture test;
