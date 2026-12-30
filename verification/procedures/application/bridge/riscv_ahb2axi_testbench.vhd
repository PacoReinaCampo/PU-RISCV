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
entity riscv_ahb2axi_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_ahb2axi_testbench;

-- Drive timed requests and check responses with local procedures.
architecture test of riscv_ahb2axi_testbench is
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
  constant AXI4_OKAY : std_logic_vector(1 downto 0) := "00";
  constant AXI4_DECERR : std_logic_vector(1 downto 0) := "11";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk : std_logic := '0';
  signal rst_l : std_logic := '0';
  signal scan_mode : std_logic := '0';
  signal bus_clk_en : std_logic := '1';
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
  signal ahb4_hsel : std_logic := '0';
  signal ahb4_haddr : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal ahb4_hwdata : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal ahb4_hrdata : std_logic_vector(XLEN - 1 downto 0);
  signal ahb4_hwrite : std_logic := '0';
  signal ahb4_hsize : std_logic_vector(2 downto 0) := (others => '0');
  signal ahb4_hburst : std_logic_vector(2 downto 0) := (others => '0');
  signal ahb4_hprot : std_logic_vector(3 downto 0) := (others => '0');
  signal ahb4_htrans : std_logic_vector(1 downto 0) := (others => '0');
  signal ahb4_hmastlock : std_logic := '0';
  signal ahb4_hreadyin : std_logic := '1';
  signal ahb4_hreadyout : std_logic;
  signal ahb4_hresp : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : entity work.riscv_ahb2axi
    generic map (
      AXI_ADDR_WIDTH => XLEN,
      AXI_DATA_WIDTH => XLEN,
      AHB_ADDR_WIDTH => XLEN,
      AHB_DATA_WIDTH => XLEN
    )
    port map (
      clk => clk,
      rst_l => rst_l,
      scan_mode => scan_mode,
      bus_clk_en => bus_clk_en,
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
      axi4_b_ready => axi4_b_ready,
      ahb4_hsel => ahb4_hsel,
      ahb4_haddr => ahb4_haddr,
      ahb4_hwdata => ahb4_hwdata,
      ahb4_hrdata => ahb4_hrdata,
      ahb4_hwrite => ahb4_hwrite,
      ahb4_hsize => ahb4_hsize,
      ahb4_hburst => ahb4_hburst,
      ahb4_hprot => ahb4_hprot,
      ahb4_htrans => ahb4_htrans,
      ahb4_hmastlock => ahb4_hmastlock,
      ahb4_hreadyin => ahb4_hreadyin,
      ahb4_hreadyout => ahb4_hreadyout,
      ahb4_hresp => ahb4_hresp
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
      ahb4_hsel <= '1';
      ahb4_haddr <= address;
      ahb4_hwrite <= write_en;
      ahb4_htrans <= std_logic_vector(to_unsigned(2, 2));
      ahb4_hsize <= size_code;
      ahb4_hprot <= std_logic_vector(to_unsigned(1, 4));
      assert ahb4_hreadyout = '1' report "riscv_ahb2axi mismatch on ahb4_hreadyout" severity failure;
      tick;
      ahb4_hsel <= '0';
      ahb4_htrans <= std_logic_vector(to_unsigned(0, 2));
      ahb4_hreadyin <= '0';
      if write_en = '1' then
        ahb4_hwdata <= WRITE_DATA;
        tick;
      end if;
      -- Check payload and control on consecutive cycles under backpressure.
      if write_en = '1' then
        for cycle in 1 to 2 loop
          assert ahb4_hreadyout = '0' report "riscv_ahb2axi mismatch on ahb4_hreadyout" severity failure;
          assert axi4_aw_valid = '1' report "riscv_ahb2axi mismatch on axi4_aw_valid" severity failure;
          assert axi4_aw_id = std_logic_vector(to_unsigned(0, 10)) report "riscv_ahb2axi mismatch on axi4_aw_id" severity failure;
          assert axi4_aw_len = std_logic_vector(to_unsigned(0, 8)) report "riscv_ahb2axi mismatch on axi4_aw_len" severity failure;
          assert axi4_aw_addr = address report "riscv_ahb2axi mismatch on axi4_aw_addr" severity failure;
          assert axi4_aw_size = size_code report "riscv_ahb2axi mismatch on axi4_aw_size" severity failure;
          assert axi4_w_valid = '1' report "riscv_ahb2axi mismatch on axi4_w_valid" severity failure;
          assert axi4_w_data = WRITE_DATA report "riscv_ahb2axi mismatch on axi4_w_data" severity failure;
          assert axi4_w_strb = mask report "riscv_ahb2axi mismatch on axi4_w_strb" severity failure;
          assert axi4_w_last = '1' report "riscv_ahb2axi mismatch on axi4_w_last" severity failure;
          assert axi4_b_ready = '0' report "riscv_ahb2axi mismatch on axi4_b_ready" severity failure;
          tick;
        end loop;
        axi4_aw_ready <= '1';
        tick;
        axi4_aw_ready <= '0';
        assert axi4_aw_valid = '0' report "riscv_ahb2axi mismatch on axi4_aw_valid" severity failure;
        assert axi4_w_valid = '1' report "riscv_ahb2axi mismatch on axi4_w_valid" severity failure;
        assert axi4_w_data = WRITE_DATA report "riscv_ahb2axi mismatch on axi4_w_data" severity failure;
        assert axi4_w_strb = mask report "riscv_ahb2axi mismatch on axi4_w_strb" severity failure;
        assert axi4_b_ready = '0' report "riscv_ahb2axi mismatch on axi4_b_ready" severity failure;
        axi4_w_ready <= '1';
        tick;
        axi4_w_ready <= '0';
        assert axi4_w_valid = '0' report "riscv_ahb2axi mismatch on axi4_w_valid" severity failure;
        assert axi4_b_ready = '1' report "riscv_ahb2axi mismatch on axi4_b_ready" severity failure;
        axi4_b_valid <= '1';
        axi4_b_resp <= choose(failed, AXI4_DECERR, AXI4_OKAY);
        tick;
        axi4_b_valid <= '0';
      else
        for cycle in 1 to 2 loop
          assert ahb4_hreadyout = '0' report "riscv_ahb2axi mismatch on ahb4_hreadyout" severity failure;
          assert axi4_ar_valid = '1' report "riscv_ahb2axi mismatch on axi4_ar_valid" severity failure;
          assert axi4_ar_addr = address report "riscv_ahb2axi mismatch on axi4_ar_addr" severity failure;
          assert axi4_ar_size = size_code report "riscv_ahb2axi mismatch on axi4_ar_size" severity failure;
          assert axi4_ar_id = std_logic_vector(to_unsigned(0, 10)) report "riscv_ahb2axi mismatch on axi4_ar_id" severity failure;
          assert axi4_ar_len = std_logic_vector(to_unsigned(0, 8)) report "riscv_ahb2axi mismatch on axi4_ar_len" severity failure;
          tick;
        end loop;
        axi4_ar_ready <= '1';
        tick;
        axi4_ar_ready <= '0';
        assert axi4_ar_valid = '0' report "riscv_ahb2axi mismatch on axi4_ar_valid" severity failure;
        assert axi4_r_ready = '1' report "riscv_ahb2axi mismatch on axi4_r_ready" severity failure;
        axi4_r_valid <= '1';
        axi4_r_data <= READ_DATA;
        axi4_r_last <= '1';
        axi4_r_resp <= choose(failed, AXI4_DECERR, AXI4_OKAY);
        tick;
        axi4_r_valid <= '0';
      end if;
      -- Check response identity, data and error propagation before consuming it.
      if failed = '1' then
        assert ahb4_hreadyout = '0' report "riscv_ahb2axi mismatch on ahb4_hreadyout" severity failure;
        assert ahb4_hresp = '1' report "riscv_ahb2axi mismatch on ahb4_hresp" severity failure;
        tick;
      end if;
      assert ahb4_hreadyout = '1' report "riscv_ahb2axi mismatch on ahb4_hreadyout" severity failure;
      assert ahb4_hresp = failed report "riscv_ahb2axi mismatch on ahb4_hresp" severity failure;
      ahb4_hreadyin <= '1';
      if write_en = '0' and failed = '0' then
        assert ahb4_hrdata = READ_DATA report "riscv_ahb2axi mismatch on ahb4_hrdata" severity failure;
      end if;
      tick;
      assert ahb4_hreadyout = '1' report "riscv_ahb2axi mismatch on ahb4_hreadyout" severity failure;
      assert ahb4_hresp = '0' report "riscv_ahb2axi mismatch on ahb4_hresp" severity failure;
      assert axi4_aw_valid = '0' report "riscv_ahb2axi mismatch on axi4_aw_valid" severity failure;
      assert axi4_w_valid = '0' report "riscv_ahb2axi mismatch on axi4_w_valid" severity failure;
      assert axi4_ar_valid = '0' report "riscv_ahb2axi mismatch on axi4_ar_valid" severity failure;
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
    report "PASS riscv_ahb2axi_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
    std.env.finish;
  end process p_stimulus;
end architecture test;
