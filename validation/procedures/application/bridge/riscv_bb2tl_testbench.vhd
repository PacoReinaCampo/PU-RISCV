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
--              BB to TL bridge testbench                                     --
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
entity riscv_bb2tl_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_bb2tl_testbench;

-- Drive timed requests and check responses with local procedures.
architecture test of riscv_bb2tl_testbench is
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
  constant TL_GET : std_logic_vector(2 downto 0) := "100";
  constant TL_PUT_FULL : std_logic_vector(2 downto 0) := "000";
  constant TL_ACCESS_ACK : std_logic_vector(2 downto 0) := "000";
  constant TL_ACCESS_ACK_DATA : std_logic_vector(2 downto 0) := "001";
  constant TL_PUT_PARTIAL : std_logic_vector(2 downto 0) := "001";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk : std_logic := '0';
  signal rst_l : std_logic := '0';
  signal req_valid : std_logic := '0';
  signal rsp_ready : std_logic := '0';
  signal req_addr : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal rsp_valid : std_logic;
  signal req_write : std_logic := '0';
  signal req_strb : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal req_wdata : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal rsp_rdata : std_logic_vector(XLEN - 1 downto 0);
  signal req_ready : std_logic;
  signal rsp_error : std_logic;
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
  u_dut : entity work.riscv_bb2tl
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk => clk,
      rst_l => rst_l,
      req_valid => req_valid,
      rsp_ready => rsp_ready,
      req_addr => req_addr,
      rsp_valid => rsp_valid,
      req_write => req_write,
      req_strb => req_strb,
      req_wdata => req_wdata,
      rsp_rdata => rsp_rdata,
      req_ready => req_ready,
      rsp_error => rsp_error,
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
    begin
      mask := ALL_LANES;
      if partial = '1' then
        mask := LAST_LANE;
      end if;
      -- Issue the upstream request with a nonzero tag where supported.
      req_addr <= TEST_ADDR;
      req_valid <= '1';
      req_write <= write_en;
      req_strb <= choose(write_en, mask, (LANES - 1 downto 0 => '0'));
      req_wdata <= WRITE_DATA;
      assert req_ready = '1' report "riscv_bb2tl mismatch on req_ready" severity failure;
      tick;
      req_valid <= '0';
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to 2 loop
        assert rsp_valid = '0' report "riscv_bb2tl mismatch on rsp_valid" severity failure;
        assert tl_a_valid = '1' report "riscv_bb2tl mismatch on tl_a_valid" severity failure;
        assert tl_a_address = TEST_ADDR report "riscv_bb2tl mismatch on tl_a_address" severity failure;
        assert tl_a_size = FULL_SIZE report "riscv_bb2tl mismatch on tl_a_size" severity failure;
        assert tl_a_opcode = choose(write_en, choose(partial, TL_PUT_PARTIAL, TL_PUT_FULL), TL_GET) report "riscv_bb2tl mismatch on tl_a_opcode" severity failure;
        assert tl_a_mask = mask report "riscv_bb2tl mismatch on tl_a_mask" severity failure;
        assert tl_a_source = std_logic_vector(to_unsigned(0, 10)) report "riscv_bb2tl mismatch on tl_a_source" severity failure;
        if write_en = '1' then
          assert tl_a_data = WRITE_DATA report "riscv_bb2tl mismatch on tl_a_data" severity failure;
        end if;
        tick;
      end loop;
      tl_a_ready <= '1';
      tick;
      tl_a_ready <= '0';
      assert tl_a_valid = '0' report "riscv_bb2tl mismatch on tl_a_valid" severity failure;
      assert tl_d_ready = '1' report "riscv_bb2tl mismatch on tl_d_ready" severity failure;
      tl_d_valid <= '1';
      tl_d_data <= READ_DATA;
      tl_d_opcode <= choose(write_en, TL_ACCESS_ACK, TL_ACCESS_ACK_DATA);
      tl_d_size <= FULL_SIZE;
      tl_d_denied <= failed;
      tl_d_corrupt <= (failed and not write_en);
      tick;
      tl_d_valid <= '0';
      -- Check response identity, data and error propagation before consuming it.
      for cycle in 1 to 2 loop
        assert rsp_valid = '1' report "riscv_bb2tl mismatch on rsp_valid" severity failure;
        assert rsp_error = failed report "riscv_bb2tl mismatch on rsp_error" severity failure;
        if write_en = '0' and failed = '0' then
          assert rsp_rdata = READ_DATA report "riscv_bb2tl mismatch on rsp_rdata" severity failure;
        end if;
        tick;
      end loop;
      rsp_ready <= '1';
      tick;
      rsp_ready <= '0';
      assert rsp_valid = '0' report "riscv_bb2tl mismatch on rsp_valid" severity failure;
      assert tl_a_valid = '0' report "riscv_bb2tl mismatch on tl_a_valid" severity failure;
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
    report "PASS riscv_bb2tl_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
    std.env.finish;
  end process p_stimulus;
end architecture test;
