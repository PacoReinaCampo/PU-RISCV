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
--              AHB to TL bridge testbench                                    --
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
  use work.riscv_ahb2tl_osvvm_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_ahb2tl_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_ahb2tl_testbench;

-- Drive transactions and sample functional coverage only on verified completions.
architecture test of riscv_ahb2tl_testbench is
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
  signal tl_a_valid     : std_logic;
  signal tl_a_ready     : std_logic                           := '0';
  signal tl_a_opcode    : std_logic_vector(2 downto 0);
  signal tl_a_param     : std_logic_vector(2 downto 0);
  signal tl_a_size      : std_logic_vector(2 downto 0);
  signal tl_a_source    : std_logic_vector(9 downto 0);
  signal tl_a_address   : std_logic_vector(XLEN - 1 downto 0);
  signal tl_a_mask      : std_logic_vector(LANES - 1 downto 0);
  signal tl_a_data      : std_logic_vector(XLEN - 1 downto 0);
  signal tl_a_corrupt   : std_logic;
  signal tl_d_valid     : std_logic                           := '0';
  signal tl_d_ready     : std_logic;
  signal tl_d_opcode    : std_logic_vector(2 downto 0)        := (others => '0');
  signal tl_d_param     : std_logic_vector(1 downto 0)        := (others => '0');
  signal tl_d_size      : std_logic_vector(2 downto 0)        := (others => '0');
  signal tl_d_source    : std_logic_vector(9 downto 0)        := (others => '0');
  signal tl_d_sink      : std_logic                           := '0';
  signal tl_d_denied    : std_logic                           := '0';
  signal tl_d_data      : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal tl_d_corrupt   : std_logic                           := '0';

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_ahb2tl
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
      tl_d_corrupt   => tl_d_corrupt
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
      observe(ahb4_hreadyout = '1', "riscv_ahb2tl mismatch on ahb4_hreadyout");
      tick(clk);
      ahb4_hsel     <= '0';
      ahb4_htrans   <= std_logic_vector(to_unsigned(0, 2));
      ahb4_hreadyin <= '0';
      if write_en = '1' then
        ahb4_hwdata <= WRITE_DATA;
        tick(clk);
      end if;
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to stall_cycles loop
        observe(ahb4_hreadyout = '0', "riscv_ahb2tl mismatch on ahb4_hreadyout");
        observe(tl_a_valid = '1', "riscv_ahb2tl mismatch on tl_a_valid");
        observe(tl_a_address = address, "riscv_ahb2tl mismatch on tl_a_address");
        observe(tl_a_size = size_code, "riscv_ahb2tl mismatch on tl_a_size");
        observe(tl_a_opcode = choose(write_en, TL_PUT_FULL, TL_GET), "riscv_ahb2tl mismatch on tl_a_opcode");
        observe(tl_a_mask = mask, "riscv_ahb2tl mismatch on tl_a_mask");
        observe(tl_a_source = std_logic_vector(to_unsigned(0, 10)), "riscv_ahb2tl mismatch on tl_a_source");
        if write_en = '1' then
          observe(tl_a_data = WRITE_DATA, "riscv_ahb2tl mismatch on tl_a_data");
        end if;
        tick(clk);
      end loop;
      tl_a_ready   <= '1';
      tick(clk);
      tl_a_ready   <= '0';
      observe(tl_a_valid = '0', "riscv_ahb2tl mismatch on tl_a_valid");
      observe(tl_d_ready = '1', "riscv_ahb2tl mismatch on tl_d_ready");
      tl_d_valid   <= '1';
      tl_d_data    <= READ_DATA;
      tl_d_opcode  <= choose(write_en, TL_ACCESS_ACK, TL_ACCESS_ACK_DATA);
      tl_d_size    <= size_code;
      tl_d_denied  <= failed;
      tl_d_corrupt <= (failed and not write_en);
      tick(clk);
      tl_d_valid   <= '0';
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
        observe(ahb4_hreadyout = '0', "riscv_ahb2tl mismatch on ahb4_hreadyout");
        observe(ahb4_hresp = '1', "riscv_ahb2tl mismatch on ahb4_hresp");
        tick(clk);
      end if;
      observe(ahb4_hreadyout = '1', "riscv_ahb2tl mismatch on ahb4_hreadyout");
      observe(ahb4_hresp = failed, "riscv_ahb2tl mismatch on ahb4_hresp");
      ahb4_hreadyin <= '1';
      if write_en = '0' and failed = '0' then
        observe(ahb4_hrdata = READ_DATA, "riscv_ahb2tl mismatch on ahb4_hrdata");
      end if;
      tick(clk);
      observe(ahb4_hreadyout = '1', "riscv_ahb2tl mismatch on ahb4_hreadyout");
      observe(ahb4_hresp = '0', "riscv_ahb2tl mismatch on ahb4_hresp");
      observe(tl_a_valid = '0', "riscv_ahb2tl mismatch on tl_a_valid");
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
    report "PASS riscv_ahb2tl_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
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
