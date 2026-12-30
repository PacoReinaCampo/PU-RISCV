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
--              WB to APB bridge testbench                                    --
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
  use work.riscv_wb2apb_procedures_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_wb2apb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_wb2apb_testbench;

-- Drive timed requests and check responses with local procedures.
architecture test of riscv_wb2apb_testbench is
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
  signal clk      : std_logic                            := '0';
  signal rst_l    : std_logic                            := '0';
  signal wb_cyc_i : std_logic                            := '0';
  signal wb_stb_i : std_logic                            := '0';
  signal wb_we_i  : std_logic                            := '0';
  signal wb_adr_i : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal wb_sel_i : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal wb_cti_i : std_logic_vector(2 downto 0)         := (others => '0');
  signal wb_bte_i : std_logic_vector(1 downto 0)         := (others => '0');
  signal wb_dat_i : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal wb_dat_o : std_logic_vector(XLEN - 1 downto 0);
  signal wb_ack_o : std_logic;
  signal wb_err_o : std_logic;
  signal wb_rty_o : std_logic_vector(2 downto 0);
  signal psel     : std_logic;
  signal penable  : std_logic;
  signal pwrite   : std_logic;
  signal pprot    : std_logic_vector(2 downto 0);
  signal paddr    : std_logic_vector(XLEN - 1 downto 0);
  signal pwdata   : std_logic_vector(XLEN - 1 downto 0);
  signal pstrb    : std_logic_vector(LANES - 1 downto 0);
  signal prdata   : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal pready   : std_logic                            := '0';
  signal pslverr  : std_logic                            := '0';

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_wb2apb
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk      => clk,
      rst_l    => rst_l,
      wb_adr_i => wb_adr_i,
      wb_dat_i => wb_dat_i,
      wb_sel_i => wb_sel_i,
      wb_we_i  => wb_we_i,
      wb_cyc_i => wb_cyc_i,
      wb_stb_i => wb_stb_i,
      wb_cti_i => wb_cti_i,
      wb_bte_i => wb_bte_i,
      wb_dat_o => wb_dat_o,
      wb_ack_o => wb_ack_o,
      wb_err_o => wb_err_o,
      wb_rty_o => wb_rty_o,
      psel     => psel,
      penable  => penable,
      paddr    => paddr,
      pprot    => pprot,
      pwrite   => pwrite,
      pstrb    => pstrb,
      pwdata   => pwdata,
      prdata   => prdata,
      pready   => pready,
      pslverr  => pslverr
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
      variable mask : std_logic_vector(LANES - 1 downto 0);
    begin
      mask := ALL_LANES;
      if partial = '1' then
        mask := LAST_LANE;
      end if;
      -- Issue the upstream request with a nonzero tag where supported.
      wb_adr_i <= TEST_ADDR;
      wb_cyc_i <= '1';
      wb_stb_i <= '1';
      wb_we_i  <= write_en;
      wb_sel_i <= mask;
      wb_dat_i <= WRITE_DATA;
      tick(clk);
      -- Check payload and control on consecutive cycles under backpressure.
      assert psel = '1' report "riscv_wb2apb mismatch on psel" severity failure;
      assert penable = '0' report "riscv_wb2apb mismatch on penable" severity failure;
      assert paddr = TEST_ADDR report "riscv_wb2apb mismatch on paddr" severity failure;
      assert pwrite = write_en report "riscv_wb2apb mismatch on pwrite" severity failure;
      assert pstrb = choose(write_en, mask, (LANES - 1 downto 0 => '0')) report "riscv_wb2apb mismatch on pstrb" severity failure;
      tick(clk);
      for cycle in 1 to 2 loop
        assert wb_ack_o = '0' report "riscv_wb2apb mismatch on wb_ack_o" severity failure;
        assert wb_err_o = '0' report "riscv_wb2apb mismatch on wb_err_o" severity failure;
        assert psel = '1' report "riscv_wb2apb mismatch on psel" severity failure;
        assert penable = '1' report "riscv_wb2apb mismatch on penable" severity failure;
        assert paddr = TEST_ADDR report "riscv_wb2apb mismatch on paddr" severity failure;
        assert pwrite = write_en report "riscv_wb2apb mismatch on pwrite" severity failure;
        assert pstrb = choose(write_en, mask, (LANES - 1 downto 0 => '0')) report "riscv_wb2apb mismatch on pstrb" severity failure;
        if write_en = '1' then
          assert pwdata = WRITE_DATA report "riscv_wb2apb mismatch on pwdata" severity failure;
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
      assert wb_ack_o = not failed report "riscv_wb2apb mismatch on wb_ack_o" severity failure;
      assert wb_err_o = failed report "riscv_wb2apb mismatch on wb_err_o" severity failure;
      assert wb_rty_o = std_logic_vector(to_unsigned(0, 3)) report "riscv_wb2apb mismatch on wb_rty_o" severity failure;
      if write_en = '0' and failed = '0' then
        assert wb_dat_o = READ_DATA report "riscv_wb2apb mismatch on wb_dat_o" severity failure;
      end if;
      tick(clk);
      wb_cyc_i <= '0';
      wb_stb_i <= '0';
      assert wb_ack_o = '0' report "riscv_wb2apb mismatch on wb_ack_o" severity failure;
      assert wb_err_o = '0' report "riscv_wb2apb mismatch on wb_err_o" severity failure;
      assert psel = '0' report "riscv_wb2apb mismatch on psel" severity failure;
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
    report "PASS riscv_wb2apb_testbench XLEN=" & integer'image(XLEN) & " transactions=" & integer'image(checked_count) severity note;
    std.env.finish;
    -- Keep this one-shot process suspended if the simulator resumes after finish.
    wait;
  end process p_stimulus;

end architecture test;
