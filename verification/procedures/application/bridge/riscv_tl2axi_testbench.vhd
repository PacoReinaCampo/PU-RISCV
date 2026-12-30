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
--              TL to AXI bridge testbench                                    --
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
entity riscv_tl2axi_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_tl2axi_testbench;

-- Drive timed requests and check responses with local procedures.
architecture test of riscv_tl2axi_testbench is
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
  constant AXI4_OKAY : std_logic_vector(1 downto 0) := "00";
  constant AXI4_DECERR : std_logic_vector(1 downto 0) := "11";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk : std_logic := '0';
  signal rst_l : std_logic := '0';
  signal tl_a_valid : std_logic := '0';
  signal tl_a_ready : std_logic;
  signal tl_a_opcode : std_logic_vector(2 downto 0) := (others => '0');
  signal tl_a_param : std_logic_vector(2 downto 0) := (others => '0');
  signal tl_a_size : std_logic_vector(2 downto 0) := (others => '0');
  signal tl_a_source : std_logic_vector(9 downto 0) := (others => '0');
  signal tl_a_address : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal tl_a_mask : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal tl_a_data : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal tl_a_corrupt : std_logic := '0';
  signal tl_d_valid : std_logic;
  signal tl_d_ready : std_logic := '0';
  signal tl_d_opcode : std_logic_vector(2 downto 0);
  signal tl_d_param : std_logic_vector(1 downto 0);
  signal tl_d_size : std_logic_vector(2 downto 0);
  signal tl_d_source : std_logic_vector(9 downto 0);
  signal tl_d_sink : std_logic;
  signal tl_d_denied : std_logic;
  signal tl_d_data : std_logic_vector(XLEN - 1 downto 0);
  signal tl_d_corrupt : std_logic;
  signal axi4_aw_id : std_logic_vector(9 downto 0);
  signal axi4_aw_addr : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_aw_len : std_logic_vector(7 downto 0);
  signal axi4_aw_size : std_logic_vector(2 downto 0);
  signal axi4_aw_burst : std_logic_vector(1 downto 0);
  signal axi4_aw_lock : std_logic;
  signal axi4_aw_cache : std_logic_vector(3 downto 0);
  signal axi4_aw_prot : std_logic_vector(2 downto 0);
  signal axi4_aw_qos : std_logic_vector(3 downto 0);
  signal axi4_aw_region : std_logic_vector(3 downto 0);
  signal axi4_aw_user : std_logic_vector(9 downto 0);
  signal axi4_aw_valid : std_logic;
  signal axi4_aw_ready : std_logic := '0';
  signal axi4_ar_id : std_logic_vector(9 downto 0);
  signal axi4_ar_addr : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_ar_len : std_logic_vector(7 downto 0);
  signal axi4_ar_size : std_logic_vector(2 downto 0);
  signal axi4_ar_burst : std_logic_vector(1 downto 0);
  signal axi4_ar_lock : std_logic;
  signal axi4_ar_cache : std_logic_vector(3 downto 0);
  signal axi4_ar_prot : std_logic_vector(2 downto 0);
  signal axi4_ar_qos : std_logic_vector(3 downto 0);
  signal axi4_ar_region : std_logic_vector(3 downto 0);
  signal axi4_ar_user : std_logic_vector(9 downto 0);
  signal axi4_ar_valid : std_logic;
  signal axi4_ar_ready : std_logic := '0';
  signal axi4_w_data : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_w_strb : std_logic_vector(LANES - 1 downto 0);
  signal axi4_w_last : std_logic;
  signal axi4_w_user : std_logic_vector(9 downto 0);
  signal axi4_w_valid : std_logic;
  signal axi4_w_ready : std_logic := '0';
  signal axi4_r_id : std_logic_vector(9 downto 0) := (others => '0');
  signal axi4_r_data : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal axi4_r_resp : std_logic_vector(1 downto 0) := (others => '0');
  signal axi4_r_last : std_logic := '0';
  signal axi4_r_user : std_logic_vector(9 downto 0) := (others => '0');
  signal axi4_r_valid : std_logic := '0';
  signal axi4_r_ready : std_logic;
  signal axi4_b_id : std_logic_vector(9 downto 0) := (others => '0');
  signal axi4_b_resp : std_logic_vector(1 downto 0) := (others => '0');
  signal axi4_b_user : std_logic_vector(9 downto 0) := (others => '0');
  signal axi4_b_valid : std_logic := '0';
  signal axi4_b_ready : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : entity work.riscv_tl2axi
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk => clk,
      rst_l => rst_l,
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
      tl_d_corrupt => tl_d_corrupt,
      axi4_aw_id => axi4_aw_id,
      axi4_aw_addr => axi4_aw_addr,
      axi4_aw_len => axi4_aw_len,
      axi4_aw_size => axi4_aw_size,
      axi4_aw_burst => axi4_aw_burst,
      axi4_aw_lock => axi4_aw_lock,
      axi4_aw_cache => axi4_aw_cache,
      axi4_aw_prot => axi4_aw_prot,
      axi4_aw_qos => axi4_aw_qos,
      axi4_aw_region => axi4_aw_region,
      axi4_aw_user => axi4_aw_user,
      axi4_aw_valid => axi4_aw_valid,
      axi4_aw_ready => axi4_aw_ready,
      axi4_ar_id => axi4_ar_id,
      axi4_ar_addr => axi4_ar_addr,
      axi4_ar_len => axi4_ar_len,
      axi4_ar_size => axi4_ar_size,
      axi4_ar_burst => axi4_ar_burst,
      axi4_ar_lock => axi4_ar_lock,
      axi4_ar_cache => axi4_ar_cache,
      axi4_ar_prot => axi4_ar_prot,
      axi4_ar_qos => axi4_ar_qos,
      axi4_ar_region => axi4_ar_region,
      axi4_ar_user => axi4_ar_user,
      axi4_ar_valid => axi4_ar_valid,
      axi4_ar_ready => axi4_ar_ready,
      axi4_w_data => axi4_w_data,
      axi4_w_strb => axi4_w_strb,
      axi4_w_last => axi4_w_last,
      axi4_w_user => axi4_w_user,
      axi4_w_valid => axi4_w_valid,
      axi4_w_ready => axi4_w_ready,
      axi4_r_id => axi4_r_id,
      axi4_r_data => axi4_r_data,
      axi4_r_resp => axi4_r_resp,
      axi4_r_last => axi4_r_last,
      axi4_r_user => axi4_r_user,
      axi4_r_valid => axi4_r_valid,
      axi4_r_ready => axi4_r_ready,
      axi4_b_id => axi4_b_id,
      axi4_b_resp => axi4_b_resp,
      axi4_b_user => axi4_b_user,
      axi4_b_valid => axi4_b_valid,
      axi4_b_ready => axi4_b_ready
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
      tl_a_valid <= '1';
      tl_a_address <= address;
      tl_a_source <= std_logic_vector(to_unsigned(11, 10));
      tl_a_size <= size_code;
      tl_a_opcode <= choose(write_en, TL_PUT_FULL, TL_GET);
      tl_a_mask <= mask;
      tl_a_data <= WRITE_DATA;
      assert tl_a_ready = '1' report "riscv_tl2axi mismatch on tl_a_ready" severity failure;
      tick;
      tl_a_valid <= '0';
      -- Check payload and control on consecutive cycles under backpressure.
      if write_en = '1' then
        for cycle in 1 to 2 loop
          assert tl_d_valid = '0' report "riscv_tl2axi mismatch on tl_d_valid" severity failure;
          assert axi4_aw_valid = '1' report "riscv_tl2axi mismatch on axi4_aw_valid" severity failure;
          assert axi4_aw_id = std_logic_vector(to_unsigned(0, 10)) report "riscv_tl2axi mismatch on axi4_aw_id" severity failure;
          assert axi4_aw_len = std_logic_vector(to_unsigned(0, 8)) report "riscv_tl2axi mismatch on axi4_aw_len" severity failure;
          assert axi4_aw_addr = address report "riscv_tl2axi mismatch on axi4_aw_addr" severity failure;
          assert axi4_aw_size = size_code report "riscv_tl2axi mismatch on axi4_aw_size" severity failure;
          assert axi4_w_valid = '1' report "riscv_tl2axi mismatch on axi4_w_valid" severity failure;
          assert axi4_w_data = WRITE_DATA report "riscv_tl2axi mismatch on axi4_w_data" severity failure;
          assert axi4_w_strb = mask report "riscv_tl2axi mismatch on axi4_w_strb" severity failure;
          assert axi4_w_last = '1' report "riscv_tl2axi mismatch on axi4_w_last" severity failure;
          assert axi4_b_ready = '0' report "riscv_tl2axi mismatch on axi4_b_ready" severity failure;
          tick;
        end loop;
        axi4_aw_ready <= '1';
        tick;
        axi4_aw_ready <= '0';
        assert axi4_aw_valid = '0' report "riscv_tl2axi mismatch on axi4_aw_valid" severity failure;
        assert axi4_w_valid = '1' report "riscv_tl2axi mismatch on axi4_w_valid" severity failure;
        assert axi4_w_data = WRITE_DATA report "riscv_tl2axi mismatch on axi4_w_data" severity failure;
        assert axi4_w_strb = mask report "riscv_tl2axi mismatch on axi4_w_strb" severity failure;
        assert axi4_b_ready = '0' report "riscv_tl2axi mismatch on axi4_b_ready" severity failure;
        axi4_w_ready <= '1';
        tick;
        axi4_w_ready <= '0';
        assert axi4_w_valid = '0' report "riscv_tl2axi mismatch on axi4_w_valid" severity failure;
        assert axi4_b_ready = '1' report "riscv_tl2axi mismatch on axi4_b_ready" severity failure;
        axi4_b_valid <= '1';
        axi4_b_resp <= choose(failed, AXI4_DECERR, AXI4_OKAY);
        tick;
        axi4_b_valid <= '0';
      else
        for cycle in 1 to 2 loop
          assert tl_d_valid = '0' report "riscv_tl2axi mismatch on tl_d_valid" severity failure;
          assert axi4_ar_valid = '1' report "riscv_tl2axi mismatch on axi4_ar_valid" severity failure;
          assert axi4_ar_addr = address report "riscv_tl2axi mismatch on axi4_ar_addr" severity failure;
          assert axi4_ar_size = size_code report "riscv_tl2axi mismatch on axi4_ar_size" severity failure;
          assert axi4_ar_id = std_logic_vector(to_unsigned(0, 10)) report "riscv_tl2axi mismatch on axi4_ar_id" severity failure;
          assert axi4_ar_len = std_logic_vector(to_unsigned(0, 8)) report "riscv_tl2axi mismatch on axi4_ar_len" severity failure;
          tick;
        end loop;
        axi4_ar_ready <= '1';
        tick;
        axi4_ar_ready <= '0';
        assert axi4_ar_valid = '0' report "riscv_tl2axi mismatch on axi4_ar_valid" severity failure;
        assert axi4_r_ready = '1' report "riscv_tl2axi mismatch on axi4_r_ready" severity failure;
        axi4_r_valid <= '1';
        axi4_r_data <= READ_DATA;
        axi4_r_last <= '1';
        axi4_r_resp <= choose(failed, AXI4_DECERR, AXI4_OKAY);
        tick;
        axi4_r_valid <= '0';
      end if;
      -- Check response identity, data and error propagation before consuming it.
      for cycle in 1 to 2 loop
        assert tl_d_valid = '1' report "riscv_tl2axi mismatch on tl_d_valid" severity failure;
        assert tl_d_opcode = choose(write_en, TL_ACCESS_ACK, TL_ACCESS_ACK_DATA) report "riscv_tl2axi mismatch on tl_d_opcode" severity failure;
        assert tl_d_source = std_logic_vector(to_unsigned(11, 10)) report "riscv_tl2axi mismatch on tl_d_source" severity failure;
        assert tl_d_size = size_code report "riscv_tl2axi mismatch on tl_d_size" severity failure;
        assert tl_d_denied = failed report "riscv_tl2axi mismatch on tl_d_denied" severity failure;
        assert tl_d_corrupt = (failed and not write_en) report "riscv_tl2axi mismatch on tl_d_corrupt" severity failure;
        if write_en = '0' and failed = '0' then
          assert tl_d_data = READ_DATA report "riscv_tl2axi mismatch on tl_d_data" severity failure;
        end if;
        tick;
      end loop;
      tl_d_ready <= '1';
      tick;
      tl_d_ready <= '0';
      assert tl_d_valid = '0' report "riscv_tl2axi mismatch on tl_d_valid" severity failure;
      assert axi4_aw_valid = '0' report "riscv_tl2axi mismatch on axi4_aw_valid" severity failure;
      assert axi4_w_valid = '0' report "riscv_tl2axi mismatch on axi4_w_valid" severity failure;
      assert axi4_ar_valid = '0' report "riscv_tl2axi mismatch on axi4_ar_valid" severity failure;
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
    report "PASS riscv_tl2axi_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
    std.env.finish;
  end process p_stimulus;
end architecture test;
