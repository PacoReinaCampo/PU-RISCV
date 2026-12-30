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
  signal psel : std_logic;
  signal penable : std_logic;
  signal paddr : std_logic_vector(XLEN - 1 downto 0);
  signal pprot : std_logic_vector(2 downto 0);
  signal pwrite : std_logic;
  signal pstrb : std_logic_vector(LANES - 1 downto 0);
  signal pwdata : std_logic_vector(XLEN - 1 downto 0);
  signal prdata : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal pready : std_logic := '0';
  signal pslverr : std_logic := '0';

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : entity work.riscv_wb2apb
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
      psel => psel,
      penable => penable,
      paddr => paddr,
      pprot => pprot,
      pwrite => pwrite,
      pstrb => pstrb,
      pwdata => pwdata,
      prdata => prdata,
      pready => pready,
      pslverr => pslverr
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
      wb_adr_i <= TEST_ADDR;
      wb_cyc_i <= '1';
      wb_stb_i <= '1';
      wb_we_i <= write_en;
      wb_sel_i <= mask;
      wb_dat_i <= WRITE_DATA;
      tick;
      -- Check payload and control on consecutive cycles under backpressure.
      assert psel = '1' report "riscv_wb2apb mismatch on psel" severity failure;
      assert penable = '0' report "riscv_wb2apb mismatch on penable" severity failure;
      assert paddr = TEST_ADDR report "riscv_wb2apb mismatch on paddr" severity failure;
      assert pwrite = write_en report "riscv_wb2apb mismatch on pwrite" severity failure;
      assert pstrb = choose(write_en, mask, (LANES - 1 downto 0 => '0')) report "riscv_wb2apb mismatch on pstrb" severity failure;
      tick;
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
        tick;
      end loop;
      pready <= '1';
      pslverr <= failed;
      prdata <= READ_DATA;
      tick;
      pready <= '0';
      pslverr <= '0';
      -- Check response identity, data and error propagation before consuming it.
      assert wb_ack_o = not failed report "riscv_wb2apb mismatch on wb_ack_o" severity failure;
      assert wb_err_o = failed report "riscv_wb2apb mismatch on wb_err_o" severity failure;
      assert wb_rty_o = std_logic_vector(to_unsigned(0, 3)) report "riscv_wb2apb mismatch on wb_rty_o" severity failure;
      if write_en = '0' and failed = '0' then
        assert wb_dat_o = READ_DATA report "riscv_wb2apb mismatch on wb_dat_o" severity failure;
      end if;
      tick;
      wb_cyc_i <= '0';
      wb_stb_i <= '0';
      assert wb_ack_o = '0' report "riscv_wb2apb mismatch on wb_ack_o" severity failure;
      assert wb_err_o = '0' report "riscv_wb2apb mismatch on wb_err_o" severity failure;
      assert psel = '0' report "riscv_wb2apb mismatch on psel" severity failure;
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
    report "PASS riscv_wb2apb_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
    std.env.finish;
  end process p_stimulus;
end architecture test;
