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
--              AHB to AXI bridge testbench                                   --
--              OSVVM verification                                            --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library osvvm;
  use osvvm.AlertLogPkg.all;
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;
  use osvvm.RandomPkg.all;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.riscv_ahb2axi_osvvm_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_ahb2axi_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_ahb2axi_testbench;

-- Drive transactions and sample functional coverage only on verified completions.
architecture test of riscv_ahb2axi_testbench is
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
  constant AXI4_DECERR : std_logic_vector(1 downto 0)         := "11";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk            : std_logic                           := '0';
  signal rst_l          : std_logic                           := '0';
  signal scan_mode      : std_logic                           := '0';
  signal bus_clk_en     : std_logic                           := '1';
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
  signal axi4_aw_ready  : std_logic                           := '0';
  signal axi4_w_data    : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_w_strb    : std_logic_vector(LANES - 1 downto 0);
  signal axi4_w_last    : std_logic;
  signal axi4_w_user    : std_logic_vector(9 downto 0);
  signal axi4_w_valid   : std_logic;
  signal axi4_w_ready   : std_logic                           := '0';
  signal axi4_b_id      : std_logic_vector(9 downto 0)        := (others => '0');
  signal axi4_b_resp    : std_logic_vector(1 downto 0)        := (others => '0');
  signal axi4_b_user    : std_logic_vector(9 downto 0)        := (others => '0');
  signal axi4_b_valid   : std_logic                           := '0';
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
  signal axi4_ar_ready  : std_logic                           := '0';
  signal axi4_r_id      : std_logic_vector(9 downto 0)        := (others => '0');
  signal axi4_r_data    : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal axi4_r_resp    : std_logic_vector(1 downto 0)        := (others => '0');
  signal axi4_r_last    : std_logic                           := '0';
  signal axi4_r_user    : std_logic_vector(9 downto 0)        := (others => '0');
  signal axi4_r_valid   : std_logic                           := '0';
  signal axi4_r_ready   : std_logic;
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

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_ahb2axi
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
  p_transactions : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Keep an ordered prediction for every response plus the successful read data.
    variable responses  : ScoreboardIDType;
    variable coverage   : CoverageIDType;
    variable timing     : RandomPType;
    variable completed  : natural := 0;
    variable pin_checks : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Account for every observed pin, including controls held during wait cycles.
    procedure observe (
      -- Values tested against a reference derived only from the upstream request.
      constant MATCHES  : in boolean;
      constant PIN_NAME : in string
    ) is
    begin
      AffirmIf(MATCHES, PIN_NAME & " transfer " & integer'image(completed + 1));
      pin_checks := pin_checks + 1;
    end procedure observe;

    -- One outstanding request, a stalled destination and exactly one response.
    procedure transfer (
      -- Select the transfer direction, injected error and single-lane mode.
      write_en : std_logic;
      failed   : std_logic;
      partial  : std_logic
    ) is
      -- Derive enabled bytes independently of the outgoing bus mask.
      variable mask      : std_logic_vector(LANES - 1 downto 0);
      variable address   : std_logic_vector(XLEN - 1 downto 0);
      variable size_code : std_logic_vector(2 downto 0);
      -- Operation classes distinguish full writes from high-lane writes.
      variable operation    : natural range 0 to 2;
      variable stall_cycles : natural range 2 to 5;
      variable status       : std_logic;
    begin
      operation    := boolean'pos(write_en = '1') + boolean'pos(partial = '1');
      stall_cycles := timing.RandInt(2, 5);
      Push(responses, boolean'pos(failed = '1'));
      if write_en = '0' and failed = '0' then
        for lane in 0 to XLEN / 16 - 1 loop
          Push(responses, to_integer(unsigned(READ_DATA(16 * lane + 15 downto 16 * lane))));
        end loop;
      end if;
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
      observe(ahb4_hreadyout = '1', "riscv_ahb2axi mismatch on ahb4_hreadyout");
      tick(clk);
      ahb4_hsel     <= '0';
      ahb4_htrans   <= std_logic_vector(to_unsigned(0, 2));
      ahb4_hreadyin <= '0';
      if write_en = '1' then
        ahb4_hwdata <= WRITE_DATA;
        tick(clk);
      end if;
      -- Check payload and control on consecutive cycles under backpressure.
      if write_en = '1' then
        for cycle in 1 to stall_cycles loop
          observe(ahb4_hreadyout = '0', "riscv_ahb2axi mismatch on ahb4_hreadyout");
          observe(axi4_aw_valid = '1', "riscv_ahb2axi mismatch on axi4_aw_valid");
          observe(axi4_aw_id = std_logic_vector(to_unsigned(0, 10)), "riscv_ahb2axi mismatch on axi4_aw_id");
          observe(axi4_aw_len = std_logic_vector(to_unsigned(0, 8)), "riscv_ahb2axi mismatch on axi4_aw_len");
          observe(axi4_aw_addr = address, "riscv_ahb2axi mismatch on axi4_aw_addr");
          observe(axi4_aw_size = size_code, "riscv_ahb2axi mismatch on axi4_aw_size");
          observe(axi4_w_valid = '1', "riscv_ahb2axi mismatch on axi4_w_valid");
          observe(axi4_w_data = WRITE_DATA, "riscv_ahb2axi mismatch on axi4_w_data");
          observe(axi4_w_strb = mask, "riscv_ahb2axi mismatch on axi4_w_strb");
          observe(axi4_w_last = '1', "riscv_ahb2axi mismatch on axi4_w_last");
          observe(axi4_b_ready = '0', "riscv_ahb2axi mismatch on axi4_b_ready");
          tick(clk);
        end loop;
        axi4_aw_ready <= '1';
        tick(clk);
        axi4_aw_ready <= '0';
        observe(axi4_aw_valid = '0', "riscv_ahb2axi mismatch on axi4_aw_valid");
        observe(axi4_w_valid = '1', "riscv_ahb2axi mismatch on axi4_w_valid");
        observe(axi4_w_data = WRITE_DATA, "riscv_ahb2axi mismatch on axi4_w_data");
        observe(axi4_w_strb = mask, "riscv_ahb2axi mismatch on axi4_w_strb");
        observe(axi4_b_ready = '0', "riscv_ahb2axi mismatch on axi4_b_ready");
        axi4_w_ready  <= '1';
        tick(clk);
        axi4_w_ready  <= '0';
        observe(axi4_w_valid = '0', "riscv_ahb2axi mismatch on axi4_w_valid");
        observe(axi4_b_ready = '1', "riscv_ahb2axi mismatch on axi4_b_ready");
        axi4_b_valid  <= '1';
        axi4_b_resp   <= choose(failed, AXI4_DECERR, AXI4_OKAY);
        tick(clk);
        axi4_b_valid  <= '0';
      else
        for cycle in 1 to stall_cycles loop
          observe(ahb4_hreadyout = '0', "riscv_ahb2axi mismatch on ahb4_hreadyout");
          observe(axi4_ar_valid = '1', "riscv_ahb2axi mismatch on axi4_ar_valid");
          observe(axi4_ar_addr = address, "riscv_ahb2axi mismatch on axi4_ar_addr");
          observe(axi4_ar_size = size_code, "riscv_ahb2axi mismatch on axi4_ar_size");
          observe(axi4_ar_id = std_logic_vector(to_unsigned(0, 10)), "riscv_ahb2axi mismatch on axi4_ar_id");
          observe(axi4_ar_len = std_logic_vector(to_unsigned(0, 8)), "riscv_ahb2axi mismatch on axi4_ar_len");
          tick(clk);
        end loop;
        axi4_ar_ready <= '1';
        tick(clk);
        axi4_ar_ready <= '0';
        observe(axi4_ar_valid = '0', "riscv_ahb2axi mismatch on axi4_ar_valid");
        observe(axi4_r_ready = '1', "riscv_ahb2axi mismatch on axi4_r_ready");
        axi4_r_valid  <= '1';
        axi4_r_data   <= READ_DATA;
        axi4_r_last   <= '1';
        axi4_r_resp   <= choose(failed, AXI4_DECERR, AXI4_OKAY);
        tick(clk);
        axi4_r_valid  <= '0';
      end if;
      -- Check response identity, data and error propagation before consuming it.
      status := ahb4_hresp;
      AffirmIf(not is_x(status), "Unknown response status");
      Check(responses, boolean'pos(status = '1'));
      if write_en = '0' and failed = '0' then
        AffirmIf(not is_x(ahb4_hrdata), "Unknown response payload");
        if not is_x(ahb4_hrdata) then
          for lane in 0 to XLEN / 16 - 1 loop
            Check(responses, to_integer(unsigned(ahb4_hrdata(16 * lane + 15 downto 16 * lane))));
          end loop;
        end if;
      end if;
      if failed = '1' then
        observe(ahb4_hreadyout = '0', "riscv_ahb2axi mismatch on ahb4_hreadyout");
        observe(ahb4_hresp = '1', "riscv_ahb2axi mismatch on ahb4_hresp");
        tick(clk);
      end if;
      observe(ahb4_hreadyout = '1', "riscv_ahb2axi mismatch on ahb4_hreadyout");
      observe(ahb4_hresp = failed, "riscv_ahb2axi mismatch on ahb4_hresp");
      ahb4_hreadyin <= '1';
      if write_en = '0' and failed = '0' then
        observe(ahb4_hrdata = READ_DATA, "riscv_ahb2axi mismatch on ahb4_hrdata");
      end if;
      tick(clk);
      observe(ahb4_hreadyout = '1', "riscv_ahb2axi mismatch on ahb4_hreadyout");
      observe(ahb4_hresp = '0', "riscv_ahb2axi mismatch on ahb4_hresp");
      observe(axi4_aw_valid = '0', "riscv_ahb2axi mismatch on axi4_aw_valid");
      observe(axi4_w_valid = '0', "riscv_ahb2axi mismatch on axi4_w_valid");
      observe(axi4_ar_valid = '0', "riscv_ahb2axi mismatch on axi4_ar_valid");
      -- A stale, reordered or incorrect response cannot close a coverage goal.
      AffirmIf(Empty(responses), "Response queue not drained");
      if GetAlertCount = 0 then
        ICover(coverage, integer_vector'(operation, boolean'pos(status = '1')));
        completed := completed + 1;
        report "OSVVM transaction=" & integer'image(completed) & " stalls=" & integer'image(stall_cycles);
      end if;
    end procedure transfer;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    assert XLEN = 32 or XLEN = 64 report "Unsupported bridge width" severity failure;
    timing.InitSeed(2680 + XLEN);
    responses := NewID("Ordered status and read lanes");
    coverage  := NewID("Operation by observed response");
    AddCross(coverage, "Read and full write by status", GenBin(0, 1), GenBin(0, 1));
    AddCross(coverage, "Upper byte write succeeds", GenBin(2), GenBin(0));
    tick(clk);
    tick(clk);
    rst_l     <= '1';
    tick(clk);
    -- Full read and write, top byte write, failed read and failed write.
    transfer('0', '0', '0');
    transfer('1', '0', '0');
    transfer('1', '0', '1');
    transfer('0', '1', '0');
    transfer('1', '1', '0');
    tick(clk);
    AffirmIf(completed = 5 and pin_checks > 0, "Incomplete bridge traffic");
    AffirmIf(Empty(responses) and GetCheckCount(responses) = 5 + XLEN / 16, "Unexpected response count");
    AffirmIf(IsCovered(coverage), "Missing operation or response outcome");
    ReportAlerts;
    assert GetAlertCount = 0 and GetAffirmCount >= pin_checks and completed = 5
      report "OSVVM bridge verification failed" severity failure;
    report "PASS riscv_ahb2axi_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
    std.env.finish;
    -- Keep this one-shot process suspended if the simulator resumes after finish.
    wait;
  end process p_transactions;

  -- Bound the test independently of protocol progress.
  p_timeout : process
  begin
    wait for 10 us;
    assert false report "OSVVM bridge timeout" severity failure;
  end process p_timeout;

end architecture test;
