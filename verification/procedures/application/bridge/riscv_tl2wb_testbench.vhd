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
--              TL to WB bridge testbench                                     --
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
  use work.riscv_tl2wb_procedures_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_tl2wb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_tl2wb_testbench;

-- Drive timed requests and check responses with local procedures.
architecture test of riscv_tl2wb_testbench is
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
  signal clk          : std_logic                            := '0';
  signal rst_l        : std_logic                            := '0';
  signal tl_a_valid   : std_logic                            := '0';
  signal tl_a_ready   : std_logic;
  signal tl_a_opcode  : std_logic_vector(2 downto 0)         := (others => '0');
  signal tl_a_param   : std_logic_vector(2 downto 0)         := (others => '0');
  signal tl_a_size    : std_logic_vector(2 downto 0)         := (others => '0');
  signal tl_a_source  : std_logic_vector(9 downto 0)         := (others => '0');
  signal tl_a_address : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal tl_a_mask    : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal tl_a_data    : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal tl_a_corrupt : std_logic                            := '0';
  signal tl_d_valid   : std_logic;
  signal tl_d_ready   : std_logic                            := '0';
  signal tl_d_opcode  : std_logic_vector(2 downto 0);
  signal tl_d_param   : std_logic_vector(1 downto 0);
  signal tl_d_size    : std_logic_vector(2 downto 0);
  signal tl_d_source  : std_logic_vector(9 downto 0);
  signal tl_d_sink    : std_logic;
  signal tl_d_denied  : std_logic;
  signal tl_d_data    : std_logic_vector(XLEN - 1 downto 0);
  signal tl_d_corrupt : std_logic;
  signal wb_cyc_o     : std_logic;
  signal wb_stb_o     : std_logic;
  signal wb_we_o      : std_logic;
  signal wb_adr_o     : std_logic_vector(XLEN - 1 downto 0);
  signal wb_sel_o     : std_logic_vector(LANES - 1 downto 0);
  signal wb_cti_o     : std_logic_vector(2 downto 0);
  signal wb_bte_o     : std_logic_vector(1 downto 0);
  signal wb_dat_i     : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal wb_dat_o     : std_logic_vector(XLEN - 1 downto 0);
  signal wb_ack_i     : std_logic                            := '0';
  signal wb_err_i     : std_logic                            := '0';
  signal wb_rty_i     : std_logic_vector(2 downto 0)         := (others => '0');

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_tl2wb
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk          => clk,
      rst_l        => rst_l,
      tl_a_valid   => tl_a_valid,
      tl_a_ready   => tl_a_ready,
      tl_a_opcode  => tl_a_opcode,
      tl_a_param   => tl_a_param,
      tl_a_size    => tl_a_size,
      tl_a_source  => tl_a_source,
      tl_a_address => tl_a_address,
      tl_a_mask    => tl_a_mask,
      tl_a_data    => tl_a_data,
      tl_a_corrupt => tl_a_corrupt,
      tl_d_valid   => tl_d_valid,
      tl_d_ready   => tl_d_ready,
      tl_d_opcode  => tl_d_opcode,
      tl_d_param   => tl_d_param,
      tl_d_size    => tl_d_size,
      tl_d_source  => tl_d_source,
      tl_d_sink    => tl_d_sink,
      tl_d_denied  => tl_d_denied,
      tl_d_data    => tl_d_data,
      tl_d_corrupt => tl_d_corrupt,
      wb_adr_o     => wb_adr_o,
      wb_dat_o     => wb_dat_o,
      wb_sel_o     => wb_sel_o,
      wb_we_o      => wb_we_o,
      wb_cyc_o     => wb_cyc_o,
      wb_stb_o     => wb_stb_o,
      wb_cti_o     => wb_cti_o,
      wb_bte_o     => wb_bte_o,
      wb_dat_i     => wb_dat_i,
      wb_ack_i     => wb_ack_i,
      wb_err_i     => wb_err_i,
      wb_rty_i     => wb_rty_i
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
      tl_a_valid   <= '1';
      tl_a_address <= address;
      tl_a_source  <= std_logic_vector(to_unsigned(11, 10));
      tl_a_size    <= size_code;
      tl_a_opcode  <= choose(write_en, TL_PUT_FULL, TL_GET);
      tl_a_mask    <= mask;
      tl_a_data    <= WRITE_DATA;
      assert tl_a_ready = '1' report "riscv_tl2wb mismatch on tl_a_ready" severity failure;
      tick(clk);
      tl_a_valid   <= '0';
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to 2 loop
        assert tl_d_valid = '0' report "riscv_tl2wb mismatch on tl_d_valid" severity failure;
        assert wb_cyc_o = '1' report "riscv_tl2wb mismatch on wb_cyc_o" severity failure;
        assert wb_stb_o = '1' report "riscv_tl2wb mismatch on wb_stb_o" severity failure;
        assert wb_adr_o = TEST_ADDR report "riscv_tl2wb mismatch on wb_adr_o" severity failure;
        assert wb_we_o = write_en report "riscv_tl2wb mismatch on wb_we_o" severity failure;
        assert wb_sel_o = mask report "riscv_tl2wb mismatch on wb_sel_o" severity failure;
        assert wb_cti_o = std_logic_vector(to_unsigned(0, 3)) report "riscv_tl2wb mismatch on wb_cti_o" severity failure;
        if write_en = '1' then
          assert wb_dat_o = WRITE_DATA report "riscv_tl2wb mismatch on wb_dat_o" severity failure;
        end if;
        tick(clk);
      end loop;
      wb_ack_i <= not failed;
      wb_err_i <= failed;
      wb_dat_i <= READ_DATA;
      tick(clk);
      wb_ack_i <= '0';
      wb_err_i <= '0';
      -- Check response identity, data and error propagation before consuming it.
      for cycle in 1 to 2 loop
        assert tl_d_valid = '1' report "riscv_tl2wb mismatch on tl_d_valid" severity failure;
        assert tl_d_opcode = choose(write_en, TL_ACCESS_ACK, TL_ACCESS_ACK_DATA) report "riscv_tl2wb mismatch on tl_d_opcode" severity failure;
        assert tl_d_source = std_logic_vector(to_unsigned(11, 10)) report "riscv_tl2wb mismatch on tl_d_source" severity failure;
        assert tl_d_size = size_code report "riscv_tl2wb mismatch on tl_d_size" severity failure;
        assert tl_d_denied = failed report "riscv_tl2wb mismatch on tl_d_denied" severity failure;
        assert tl_d_corrupt = (failed and not write_en) report "riscv_tl2wb mismatch on tl_d_corrupt" severity failure;
        if write_en = '0' and failed = '0' then
          assert tl_d_data = READ_DATA report "riscv_tl2wb mismatch on tl_d_data" severity failure;
        end if;
        tick(clk);
      end loop;
      tl_d_ready <= '1';
      tick(clk);
      tl_d_ready <= '0';
      assert tl_d_valid = '0' report "riscv_tl2wb mismatch on tl_d_valid" severity failure;
      assert wb_cyc_o = '0' report "riscv_tl2wb mismatch on wb_cyc_o" severity failure;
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
    report "PASS riscv_tl2wb_testbench XLEN=" & integer'image(XLEN) & " transactions=" & integer'image(checked_count) severity note;
    std.env.finish;
    -- Keep this one-shot process suspended if the simulator resumes after finish.
    wait;
  end process p_stimulus;

end architecture test;
