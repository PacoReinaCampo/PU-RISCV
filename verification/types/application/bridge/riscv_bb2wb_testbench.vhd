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
--              BB to WB bridge testbench                                     --
--              Type-oriented verification                                    --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.riscv_bb2wb_testbench_types_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_bb2wb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_bb2wb_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of riscv_bb2wb_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_bb2wb is
    generic (
      -- Address and data widths are in bits. Each byte has one strobe.
      PLEN : positive := 64;
      XLEN : positive := 64
    );
    port (
      -- Shared rising clock and asynchronous active-low reset.
      clk   : in    std_logic;
      rst_l : in    std_logic;
      -- BackBone request.
      req_valid : in    std_logic;
      req_ready : out   std_logic;
      req_write : in    std_logic;
      req_addr  : in    std_logic_vector(PLEN - 1 downto 0);
      req_wdata : in    std_logic_vector(XLEN - 1 downto 0);
      req_strb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
      -- BackBone response.
      rsp_valid : out   std_logic;
      rsp_ready : in    std_logic;
      rsp_rdata : out   std_logic_vector(XLEN - 1 downto 0);
      rsp_error : out   std_logic;
      -- WishBone control and address.
      wb_cyc_o : out   std_logic;
      wb_stb_o : out   std_logic;
      wb_we_o  : out   std_logic;
      wb_adr_o : out   std_logic_vector(PLEN - 1 downto 0);
      wb_sel_o : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      wb_cti_o : out   std_logic_vector(3 - 1 downto 0);
      wb_bte_o : out   std_logic_vector(2 - 1 downto 0);
      -- WishBone data.
      wb_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
      wb_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
      -- WishBone termination and flow control.
      wb_ack_i : in    std_logic;
      wb_err_i : in    std_logic;
      wb_rty_i : in    std_logic_vector(3 - 1 downto 0)
    );
  end component riscv_bb2wb;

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
  -- Variables
  ------------------------------------------------------------------------------
  -- Only protected methods can update the test's transaction counts.
  shared variable scoreboard : scoreboard_t;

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
  signal wb_cyc_o  : std_logic;
  signal wb_stb_o  : std_logic;
  signal wb_we_o   : std_logic;
  signal wb_adr_o  : std_logic_vector(XLEN - 1 downto 0);
  signal wb_sel_o  : std_logic_vector(LANES - 1 downto 0);
  signal wb_cti_o  : std_logic_vector(2 downto 0);
  signal wb_bte_o  : std_logic_vector(1 downto 0);
  signal wb_dat_i  : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal wb_dat_o  : std_logic_vector(XLEN - 1 downto 0);
  signal wb_ack_i  : std_logic                            := '0';
  signal wb_err_i  : std_logic                            := '0';
  signal wb_rty_i  : std_logic_vector(2 downto 0)         := (others => '0');

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_bb2wb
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
      wb_adr_o  => wb_adr_o,
      wb_dat_o  => wb_dat_o,
      wb_sel_o  => wb_sel_o,
      wb_we_o   => wb_we_o,
      wb_cyc_o  => wb_cyc_o,
      wb_stb_o  => wb_stb_o,
      wb_cti_o  => wb_cti_o,
      wb_bte_o  => wb_bte_o,
      wb_dat_i  => wb_dat_i,
      wb_ack_i  => wb_ack_i,
      wb_err_i  => wb_err_i,
      wb_rty_i  => wb_rty_i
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
    function choose (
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
    procedure transfer (
      -- Identify the transfer and select the directed response.
      constant TAG      : in scenario_t;
      constant WRITE_EN : in std_logic;
      constant FAILED   : in std_logic;
      constant PARTIAL  : in std_logic
    ) is
      -- Derive enabled bytes independently of the outgoing bus mask.
      variable mask : std_logic_vector(LANES - 1 downto 0);
    begin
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
      scoreboard.compare("req_ready", sample(TAG, '1'), sample(TAG, req_ready));
      tick;
      req_valid <= '0';
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to 2 loop
        scoreboard.compare("rsp_valid", sample(TAG, '0'), sample(TAG, rsp_valid));
        scoreboard.compare("wb_cyc_o", sample(TAG, '1'), sample(TAG, wb_cyc_o));
        scoreboard.compare("wb_stb_o", sample(TAG, '1'), sample(TAG, wb_stb_o));
        scoreboard.compare("wb_adr_o", sample(TAG, TEST_ADDR), sample(TAG, wb_adr_o));
        scoreboard.compare("wb_we_o", sample(TAG, write_en), sample(TAG, wb_we_o));
        scoreboard.compare("wb_sel_o", sample(TAG, mask), sample(TAG, wb_sel_o));
        scoreboard.compare("wb_cti_o", sample(TAG, std_logic_vector(to_unsigned(0, 3))), sample(TAG, wb_cti_o));
        if write_en = '1' then
          scoreboard.compare("wb_dat_o", sample(TAG, WRITE_DATA), sample(TAG, wb_dat_o));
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
      for cycle in 1 to 2 loop
        scoreboard.compare("rsp_valid", sample(TAG, '1'), sample(TAG, rsp_valid));
        scoreboard.compare("rsp_error", sample(TAG, failed), sample(TAG, rsp_error));
        if write_en = '0' and failed = '0' then
          scoreboard.compare("rsp_rdata", sample(TAG, READ_DATA), sample(TAG, rsp_rdata));
        end if;
        tick;
      end loop;
      rsp_ready <= '1';
      tick;
      rsp_ready <= '0';
      scoreboard.compare("rsp_valid", sample(TAG, '0'), sample(TAG, rsp_valid));
      scoreboard.compare("wb_cyc_o", sample(TAG, '0'), sample(TAG, wb_cyc_o));
      scoreboard.complete(TAG);
    end procedure transfer;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    assert XLEN = 32 or XLEN = 64 report "Invalid XLEN" severity failure;
    tick;
    tick;
    rst_l <= '1';
    tick;
    -- Full read and write, top byte write, failed read and failed write.
    for item in scenario_t loop
      transfer(item, REPLAY(item).write_en, REPLAY(item).failed, REPLAY(item).partial);
    end loop;
    scoreboard.finish;
    tick;
    report "PASS riscv_bb2wb_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
    std.env.finish;
  end process p_stimulus;

  -- Bound the test independently of handshake progress.
  p_timeout : process
  begin
    wait for 20 us;
    assert false report "Testbench timeout" severity failure;
    wait;
  end process p_timeout;

end architecture test;
