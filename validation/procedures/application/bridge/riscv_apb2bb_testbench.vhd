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
--              APB to BB bridge testbench                                    --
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
entity riscv_apb2bb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_apb2bb_testbench;

-- Drive timed requests and check responses with local procedures.
architecture test of riscv_apb2bb_testbench is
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

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk : std_logic := '0';
  signal rst_l : std_logic := '0';
  signal psel : std_logic := '0';
  signal penable : std_logic := '0';
  signal paddr : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal pprot : std_logic_vector(2 downto 0) := (others => '0');
  signal pwrite : std_logic := '0';
  signal pstrb : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal pwdata : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal prdata : std_logic_vector(XLEN - 1 downto 0);
  signal pready : std_logic;
  signal pslverr : std_logic;
  signal req_valid : std_logic;
  signal rsp_ready : std_logic;
  signal req_addr : std_logic_vector(XLEN - 1 downto 0);
  signal rsp_valid : std_logic := '0';
  signal req_write : std_logic;
  signal req_strb : std_logic_vector(LANES - 1 downto 0);
  signal req_wdata : std_logic_vector(XLEN - 1 downto 0);
  signal rsp_rdata : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal req_ready : std_logic := '0';
  signal rsp_error : std_logic := '0';

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : entity work.riscv_apb2bb
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk => clk,
      rst_l => rst_l,
      psel => psel,
      penable => penable,
      paddr => paddr,
      pprot => pprot,
      pwrite => pwrite,
      pstrb => pstrb,
      pwdata => pwdata,
      prdata => prdata,
      pready => pready,
      pslverr => pslverr,
      req_valid => req_valid,
      rsp_ready => rsp_ready,
      req_addr => req_addr,
      rsp_valid => rsp_valid,
      req_write => req_write,
      req_strb => req_strb,
      req_wdata => req_wdata,
      rsp_rdata => rsp_rdata,
      req_ready => req_ready,
      rsp_error => rsp_error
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
      psel <= '1';
      paddr <= TEST_ADDR;
      pwrite <= write_en;
      pstrb <= choose(write_en, mask, (LANES - 1 downto 0 => '0'));
      pwdata <= WRITE_DATA;
      tick;
      penable <= '1';
      tick;
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to 2 loop
        assert pready = '0' report "riscv_apb2bb mismatch on pready" severity failure;
        assert req_valid = '1' report "riscv_apb2bb mismatch on req_valid" severity failure;
        assert req_addr = TEST_ADDR report "riscv_apb2bb mismatch on req_addr" severity failure;
        assert req_write = write_en report "riscv_apb2bb mismatch on req_write" severity failure;
        assert req_strb = choose(write_en, mask, (LANES - 1 downto 0 => '0')) report "riscv_apb2bb mismatch on req_strb" severity failure;
        if write_en = '1' then
          assert req_wdata = WRITE_DATA report "riscv_apb2bb mismatch on req_wdata" severity failure;
        end if;
        tick;
      end loop;
      req_ready <= '1';
      tick;
      req_ready <= '0';
      assert req_valid = '0' report "riscv_apb2bb mismatch on req_valid" severity failure;
      assert rsp_ready = '1' report "riscv_apb2bb mismatch on rsp_ready" severity failure;
      rsp_valid <= '1';
      rsp_error <= failed;
      rsp_rdata <= READ_DATA;
      tick;
      rsp_valid <= '0';
      -- Check response identity, data and error propagation before consuming it.
      assert pready = '1' report "riscv_apb2bb mismatch on pready" severity failure;
      assert pslverr = failed report "riscv_apb2bb mismatch on pslverr" severity failure;
      if write_en = '0' and failed = '0' then
        assert prdata = READ_DATA report "riscv_apb2bb mismatch on prdata" severity failure;
      end if;
      tick;
      psel <= '0';
      penable <= '0';
      assert pready = '0' report "riscv_apb2bb mismatch on pready" severity failure;
      assert req_valid = '0' report "riscv_apb2bb mismatch on req_valid" severity failure;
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
    report "PASS riscv_apb2bb_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
    std.env.finish;
  end process p_stimulus;
end architecture test;
