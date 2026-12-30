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
--              APB to WB bridge testbench                                    --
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
entity riscv_apb2wb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_apb2wb_testbench;

-- Drive timed requests and check responses with local procedures.
architecture test of riscv_apb2wb_testbench is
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
  signal wb_adr_o : std_logic_vector(XLEN - 1 downto 0);
  signal wb_dat_o : std_logic_vector(XLEN - 1 downto 0);
  signal wb_sel_o : std_logic_vector(LANES - 1 downto 0);
  signal wb_we_o : std_logic;
  signal wb_cyc_o : std_logic;
  signal wb_stb_o : std_logic;
  signal wb_cti_o : std_logic_vector(2 downto 0);
  signal wb_bte_o : std_logic_vector(1 downto 0);
  signal wb_dat_i : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal wb_ack_i : std_logic := '0';
  signal wb_err_i : std_logic := '0';
  signal wb_rty_i : std_logic_vector(2 downto 0) := (others => '0');

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : entity work.riscv_apb2wb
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
      wb_adr_o => wb_adr_o,
      wb_dat_o => wb_dat_o,
      wb_sel_o => wb_sel_o,
      wb_we_o => wb_we_o,
      wb_cyc_o => wb_cyc_o,
      wb_stb_o => wb_stb_o,
      wb_cti_o => wb_cti_o,
      wb_bte_o => wb_bte_o,
      wb_dat_i => wb_dat_i,
      wb_ack_i => wb_ack_i,
      wb_err_i => wb_err_i,
      wb_rty_i => wb_rty_i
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
        assert pready = '0' report "riscv_apb2wb mismatch on pready" severity failure;
        assert wb_cyc_o = '1' report "riscv_apb2wb mismatch on wb_cyc_o" severity failure;
        assert wb_stb_o = '1' report "riscv_apb2wb mismatch on wb_stb_o" severity failure;
        assert wb_adr_o = TEST_ADDR report "riscv_apb2wb mismatch on wb_adr_o" severity failure;
        assert wb_we_o = write_en report "riscv_apb2wb mismatch on wb_we_o" severity failure;
        assert wb_sel_o = mask report "riscv_apb2wb mismatch on wb_sel_o" severity failure;
        assert wb_cti_o = std_logic_vector(to_unsigned(0, 3)) report "riscv_apb2wb mismatch on wb_cti_o" severity failure;
        if write_en = '1' then
          assert wb_dat_o = WRITE_DATA report "riscv_apb2wb mismatch on wb_dat_o" severity failure;
        end if;
        tick;
      end loop;
      wb_ack_i <= not failed;
      wb_err_i <= failed;
      wb_dat_i <= READ_DATA;
      tick;
      wb_ack_i <= '0';
      wb_err_i <= '0';
      -- Check response identity, data and error propagation before consuming it.
      assert pready = '1' report "riscv_apb2wb mismatch on pready" severity failure;
      assert pslverr = failed report "riscv_apb2wb mismatch on pslverr" severity failure;
      if write_en = '0' and failed = '0' then
        assert prdata = READ_DATA report "riscv_apb2wb mismatch on prdata" severity failure;
      end if;
      tick;
      psel <= '0';
      penable <= '0';
      assert pready = '0' report "riscv_apb2wb mismatch on pready" severity failure;
      assert wb_cyc_o = '0' report "riscv_apb2wb mismatch on wb_cyc_o" severity failure;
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
    report "PASS riscv_apb2wb_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
    std.env.finish;
  end process p_stimulus;
end architecture test;
