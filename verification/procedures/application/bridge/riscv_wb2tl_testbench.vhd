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
--              WB to TL bridge testbench                                     --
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

-- Exercise both data widths against an independent single-beat responder.
entity riscv_wb2tl_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_wb2tl_testbench;

-- Drive timed requests and check responses with local procedures.
architecture test of riscv_wb2tl_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Keep the reference payload, address and upper byte lane independent of the responder.
  constant LANES : positive := XLEN / 8;
  constant TEST_ADDR : std_logic_vector(XLEN - 1 downto 0) := std_logic_vector(resize(unsigned'(x"81A51030"), XLEN));
  constant WRITE_DATA : std_logic_vector(XLEN - 1 downto 0) := std_logic_vector(resize(unsigned'(x"893D27FC140B56A9"), XLEN));
  constant READ_DATA : std_logic_vector(XLEN - 1 downto 0) := std_logic_vector(resize(unsigned'(x"E0C5A23D1B96874F"), XLEN));
  constant ALL_LANES : std_logic_vector(LANES - 1 downto 0) := (others => '1');
  constant LAST_LANE : std_logic_vector(LANES - 1 downto 0) := std_logic_vector(shift_left(to_unsigned(1, LANES), LANES - 1));
  constant FULL_SIZE : std_logic_vector(2 downto 0) := std_logic_vector(to_unsigned(2 + XLEN / 64, 3));
  constant LAST_ADDR : std_logic_vector(XLEN - 1 downto 0) := std_logic_vector(unsigned(TEST_ADDR) + (LANES - 1));
  constant TL_GET : std_logic_vector(2 downto 0) := "100";
  constant TL_PUT_FULL : std_logic_vector(2 downto 0) := "000";
  constant TL_ACCESS_ACK : std_logic_vector(2 downto 0) := "000";
  constant TL_ACCESS_ACK_DATA : std_logic_vector(2 downto 0) := "001";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk : std_logic := '0';
  signal rst_l : std_logic := '0';
  signal wb_adr_i : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal wb_dat_i : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal wb_sel_i : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal wb_we_i : std_logic := '0';
  signal wb_cyc_i : std_logic := '0';
  signal wb_stb_i : std_logic := '0';
  signal wb_cti_i : std_logic_vector(2 downto 0) := (others => '0');
  signal wb_bte_i : std_logic_vector(1 downto 0) := (others => '0');
  signal wb_dat_o : std_logic_vector(XLEN - 1 downto 0);
  signal wb_ack_o : std_logic;
  signal wb_err_o : std_logic;
  signal wb_rty_o : std_logic_vector(2 downto 0);
  signal tl_a_valid : std_logic;
  signal tl_a_ready : std_logic := '0';
  signal tl_a_opcode : std_logic_vector(2 downto 0);
  signal tl_a_param : std_logic_vector(2 downto 0);
  signal tl_a_size : std_logic_vector(2 downto 0);
  signal tl_a_source : std_logic_vector(9 downto 0);
  signal tl_a_address : std_logic_vector(XLEN - 1 downto 0);
  signal tl_a_mask : std_logic_vector(LANES - 1 downto 0);
  signal tl_a_data : std_logic_vector(XLEN - 1 downto 0);
  signal tl_a_corrupt : std_logic;
  signal tl_d_valid : std_logic := '0';
  signal tl_d_ready : std_logic;
  signal tl_d_opcode : std_logic_vector(2 downto 0) := (others => '0');
  signal tl_d_param : std_logic_vector(1 downto 0) := (others => '0');
  signal tl_d_size : std_logic_vector(2 downto 0) := (others => '0');
  signal tl_d_source : std_logic_vector(9 downto 0) := (others => '0');
  signal tl_d_sink : std_logic := '0';
  signal tl_d_denied : std_logic := '0';
  signal tl_d_data : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal tl_d_corrupt : std_logic := '0';

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : entity work.riscv_wb2tl
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk => clk,
      rst_l => rst_l,
      wb_adr_i => wb_adr_i,
      wb_dat_i => wb_dat_i,
      wb_sel_i => wb_sel_i,
      wb_we_i => wb_we_i,
      wb_cyc_i => wb_cyc_i,
      wb_stb_i => wb_stb_i,
      wb_cti_i => wb_cti_i,
      wb_bte_i => wb_bte_i,
      wb_dat_o => wb_dat_o,
      wb_ack_o => wb_ack_o,
      wb_err_o => wb_err_o,
      wb_rty_o => wb_rty_o,
      tl_a_valid => tl_a_valid,
      tl_a_ready => tl_a_ready,
      tl_a_opcode => tl_a_opcode,
      tl_a_param => tl_a_param,
      tl_a_size => tl_a_size,
      tl_a_source => tl_a_source,
      tl_a_address => tl_a_address,
      tl_a_mask => tl_a_mask,
      tl_a_data => tl_a_data,
      tl_a_corrupt => tl_a_corrupt,
      tl_d_valid => tl_d_valid,
      tl_d_ready => tl_d_ready,
      tl_d_opcode => tl_d_opcode,
      tl_d_param => tl_d_param,
      tl_d_size => tl_d_size,
      tl_d_source => tl_d_source,
      tl_d_sink => tl_d_sink,
      tl_d_denied => tl_d_denied,
      tl_d_data => tl_d_data,
      tl_d_corrupt => tl_d_corrupt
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
    function choose(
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
    procedure transfer(
      -- Select the transfer direction, injected error and single-lane mode.
      write_en : std_logic;
      failed : std_logic;
      partial : std_logic
    ) is
      -- Derive enabled bytes independently of the outgoing bus mask.
      variable mask : std_logic_vector(LANES - 1 downto 0);
      variable address : std_logic_vector(XLEN - 1 downto 0);
      variable size_code : std_logic_vector(2 downto 0);
    begin
      mask := ALL_LANES;
      address := TEST_ADDR;
      size_code := FULL_SIZE;
      if partial = '1' then
        mask := LAST_LANE;
        address := LAST_ADDR;
        size_code := std_logic_vector(to_unsigned(0, 3));
      end if;
      -- Issue the upstream request with a nonzero tag where supported.
      wb_adr_i <= TEST_ADDR;
      wb_cyc_i <= '1';
      wb_stb_i <= '1';
      wb_we_i <= write_en;
      wb_sel_i <= mask;
      wb_dat_i <= WRITE_DATA;
      tick;
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to 2 loop
        assert wb_ack_o = '0' report "riscv_wb2tl mismatch on wb_ack_o" severity failure;
        assert wb_err_o = '0' report "riscv_wb2tl mismatch on wb_err_o" severity failure;
        assert tl_a_valid = '1' report "riscv_wb2tl mismatch on tl_a_valid" severity failure;
        assert tl_a_address = address report "riscv_wb2tl mismatch on tl_a_address" severity failure;
        assert tl_a_size = size_code report "riscv_wb2tl mismatch on tl_a_size" severity failure;
        assert tl_a_opcode = choose(write_en, TL_PUT_FULL, TL_GET) report "riscv_wb2tl mismatch on tl_a_opcode" severity failure;
        assert tl_a_mask = mask report "riscv_wb2tl mismatch on tl_a_mask" severity failure;
        assert tl_a_source = std_logic_vector(to_unsigned(0, 10)) report "riscv_wb2tl mismatch on tl_a_source" severity failure;
        if write_en = '1' then
          assert tl_a_data = WRITE_DATA report "riscv_wb2tl mismatch on tl_a_data" severity failure;
        end if;
        tick;
      end loop;
      tl_a_ready <= '1';
      tick;
      tl_a_ready <= '0';
      assert tl_a_valid = '0' report "riscv_wb2tl mismatch on tl_a_valid" severity failure;
      assert tl_d_ready = '1' report "riscv_wb2tl mismatch on tl_d_ready" severity failure;
      tl_d_valid <= '1';
      tl_d_data <= READ_DATA;
      tl_d_opcode <= choose(write_en, TL_ACCESS_ACK, TL_ACCESS_ACK_DATA);
      tl_d_size <= size_code;
      tl_d_denied <= failed;
      tl_d_corrupt <= (failed and not write_en);
      tick;
      tl_d_valid <= '0';
      -- Check response identity, data and error propagation before consuming it.
      assert wb_ack_o = not failed report "riscv_wb2tl mismatch on wb_ack_o" severity failure;
      assert wb_err_o = failed report "riscv_wb2tl mismatch on wb_err_o" severity failure;
      assert wb_rty_o = std_logic_vector(to_unsigned(0, 3)) report "riscv_wb2tl mismatch on wb_rty_o" severity failure;
      if write_en = '0' and failed = '0' then
        assert wb_dat_o = READ_DATA report "riscv_wb2tl mismatch on wb_dat_o" severity failure;
      end if;
      tick;
      wb_cyc_i <= '0';
      wb_stb_i <= '0';
      assert wb_ack_o = '0' report "riscv_wb2tl mismatch on wb_ack_o" severity failure;
      assert wb_err_o = '0' report "riscv_wb2tl mismatch on wb_err_o" severity failure;
      assert tl_a_valid = '0' report "riscv_wb2tl mismatch on tl_a_valid" severity failure;
    end procedure transfer;

  begin
    tick;
    tick;
    rst_l <= '1';
    tick;
    -- Full read and write, top byte write, failed read and failed write.
    transfer('0', '0', '0');
    transfer('1', '0', '0');
    transfer('1', '0', '1');
    transfer('0', '1', '0');
    transfer('1', '1', '0');
    tick;
    report "PASS riscv_wb2tl_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
    std.env.finish;
  end process p_stimulus;
end architecture test;
