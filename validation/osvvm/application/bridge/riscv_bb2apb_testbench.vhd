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
--              BB to APB bridge testbench                                    --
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
  use work.riscv_bb2apb_osvvm_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_bb2apb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_bb2apb_testbench;

-- Drive transactions and sample functional coverage only on verified completions.
architecture test of riscv_bb2apb_testbench is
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

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk       : std_logic                            := '0';
  signal rst_l     : std_logic                            := '0';
  signal req_valid : std_logic                            := '0';
  signal req_ready : std_logic;
  signal req_write : std_logic                            := '0';
  signal req_addr  : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal req_wdata : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal req_strb  : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal rsp_valid : std_logic;
  signal rsp_ready : std_logic                            := '0';
  signal rsp_rdata : std_logic_vector(XLEN - 1 downto 0);
  signal rsp_error : std_logic;
  signal psel      : std_logic;
  signal penable   : std_logic;
  signal pwrite    : std_logic;
  signal pprot     : std_logic_vector(2 downto 0);
  signal paddr     : std_logic_vector(XLEN - 1 downto 0);
  signal pwdata    : std_logic_vector(XLEN - 1 downto 0);
  signal pstrb     : std_logic_vector(LANES - 1 downto 0);
  signal prdata    : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal pready    : std_logic                            := '0';
  signal pslverr   : std_logic                            := '0';

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_bb2apb
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk       => clk,
      rst_l     => rst_l,
      req_valid => req_valid,
      rsp_ready => rsp_ready,
      req_addr  => req_addr,
      rsp_valid => rsp_valid,
      req_write => req_write,
      req_strb  => req_strb,
      req_wdata => req_wdata,
      rsp_rdata => rsp_rdata,
      req_ready => req_ready,
      rsp_error => rsp_error,
      psel      => psel,
      penable   => penable,
      paddr     => paddr,
      pprot     => pprot,
      pwrite    => pwrite,
      pstrb     => pstrb,
      pwdata    => pwdata,
      prdata    => prdata,
      pready    => pready,
      pslverr   => pslverr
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
      variable mask : std_logic_vector(LANES - 1 downto 0);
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
      mask := ALL_LANES;
      if partial = '1' then
        mask := LAST_LANE;
      end if;
      -- Issue the upstream request with a nonzero tag where supported.
      req_addr  <= TEST_ADDR;
      req_valid <= '1';
      req_write <= write_en;
      req_strb  <= choose(write_en, mask, (LANES - 1 downto 0 => '0'));
      req_wdata <= WRITE_DATA;
      observe(req_ready = '1', "riscv_bb2apb mismatch on req_ready");
      tick(clk);
      req_valid <= '0';
      -- Check payload and control on consecutive cycles under backpressure.
      observe(psel = '1', "riscv_bb2apb mismatch on psel");
      observe(penable = '0', "riscv_bb2apb mismatch on penable");
      observe(paddr = TEST_ADDR, "riscv_bb2apb mismatch on paddr");
      observe(pwrite = write_en, "riscv_bb2apb mismatch on pwrite");
      observe(pstrb = choose(write_en, mask, (LANES - 1 downto 0 => '0')), "riscv_bb2apb mismatch on pstrb");
      tick(clk);
      for cycle in 1 to stall_cycles loop
        observe(rsp_valid = '0', "riscv_bb2apb mismatch on rsp_valid");
        observe(psel = '1', "riscv_bb2apb mismatch on psel");
        observe(penable = '1', "riscv_bb2apb mismatch on penable");
        observe(paddr = TEST_ADDR, "riscv_bb2apb mismatch on paddr");
        observe(pwrite = write_en, "riscv_bb2apb mismatch on pwrite");
        observe(pstrb = choose(write_en, mask, (LANES - 1 downto 0 => '0')), "riscv_bb2apb mismatch on pstrb");
        if write_en = '1' then
          observe(pwdata = WRITE_DATA, "riscv_bb2apb mismatch on pwdata");
        end if;
        tick(clk);
      end loop;
      pready  <= '1';
      pslverr <= failed;
      prdata  <= READ_DATA;
      tick(clk);
      pready  <= '0';
      pslverr <= '0';
      -- Check response identity, data and error propagation before consuming it.
      status := rsp_error;
      AffirmIf(not is_x(status), "Unknown response status");
      Check(responses, boolean'pos(status = '1'));
      if write_en = '0' and failed = '0' then
        AffirmIf(not is_x(rsp_rdata), "Unknown response payload");
        if not is_x(rsp_rdata) then
          for lane in 0 to XLEN / 16 - 1 loop
            Check(responses, to_integer(unsigned(rsp_rdata(16 * lane + 15 downto 16 * lane))));
          end loop;
        end if;
      end if;
      for cycle in 1 to stall_cycles loop
        observe(rsp_valid = '1', "riscv_bb2apb mismatch on rsp_valid");
        observe(rsp_error = failed, "riscv_bb2apb mismatch on rsp_error");
        if write_en = '0' and failed = '0' then
          observe(rsp_rdata = READ_DATA, "riscv_bb2apb mismatch on rsp_rdata");
        end if;
        tick(clk);
      end loop;
      rsp_ready <= '1';
      tick(clk);
      rsp_ready <= '0';
      observe(rsp_valid = '0', "riscv_bb2apb mismatch on rsp_valid");
      observe(psel = '0', "riscv_bb2apb mismatch on psel");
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
    report "PASS riscv_bb2apb_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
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
