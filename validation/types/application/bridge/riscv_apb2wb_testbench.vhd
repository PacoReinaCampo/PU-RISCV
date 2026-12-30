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
  use work.riscv_apb2wb_testbench_types_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_apb2wb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_apb2wb_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of riscv_apb2wb_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_apb2wb is
    generic (
      -- Address and data widths are in bits. Each byte has one strobe.
      PLEN : positive := 64;
      XLEN : positive := 64
    );
    port (
      -- Shared rising clock and asynchronous active-low reset.
      clk   : in    std_logic;
      rst_l : in    std_logic;
      -- APB4 selection and control.
      psel    : in    std_logic;
      penable : in    std_logic;
      pwrite  : in    std_logic;
      pprot   : in    std_logic_vector(3 - 1 downto 0);
      -- APB4 address, write data and byte strobes.
      paddr  : in    std_logic_vector(PLEN - 1 downto 0);
      pwdata : in    std_logic_vector(XLEN - 1 downto 0);
      pstrb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
      -- APB4 read data and response.
      prdata  : out   std_logic_vector(XLEN - 1 downto 0);
      pready  : out   std_logic;
      pslverr : out   std_logic;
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
  end component riscv_apb2wb;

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
  signal clk      : std_logic                            := '0';
  signal rst_l    : std_logic                            := '0';
  signal psel     : std_logic                            := '0';
  signal penable  : std_logic                            := '0';
  signal pwrite   : std_logic                            := '0';
  signal pprot    : std_logic_vector(2 downto 0)         := (others => '0');
  signal paddr    : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal pwdata   : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal pstrb    : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal prdata   : std_logic_vector(XLEN - 1 downto 0);
  signal pready   : std_logic;
  signal pslverr  : std_logic;
  signal wb_cyc_o : std_logic;
  signal wb_stb_o : std_logic;
  signal wb_we_o  : std_logic;
  signal wb_adr_o : std_logic_vector(XLEN - 1 downto 0);
  signal wb_sel_o : std_logic_vector(LANES - 1 downto 0);
  signal wb_cti_o : std_logic_vector(2 downto 0);
  signal wb_bte_o : std_logic_vector(1 downto 0);
  signal wb_dat_i : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal wb_dat_o : std_logic_vector(XLEN - 1 downto 0);
  signal wb_ack_i : std_logic                            := '0';
  signal wb_err_i : std_logic                            := '0';
  signal wb_rty_i : std_logic_vector(2 downto 0)         := (others => '0');

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_apb2wb
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk      => clk,
      rst_l    => rst_l,
      psel     => psel,
      penable  => penable,
      paddr    => paddr,
      pprot    => pprot,
      pwrite   => pwrite,
      pstrb    => pstrb,
      pwdata   => pwdata,
      prdata   => prdata,
      pready   => pready,
      pslverr  => pslverr,
      wb_adr_o => wb_adr_o,
      wb_dat_o => wb_dat_o,
      wb_sel_o => wb_sel_o,
      wb_we_o  => wb_we_o,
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
      psel    <= '1';
      paddr   <= TEST_ADDR;
      pwrite  <= write_en;
      pstrb   <= choose(write_en, mask, (LANES - 1 downto 0 => '0'));
      pwdata  <= WRITE_DATA;
      tick;
      penable <= '1';
      tick;
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to 2 loop
        scoreboard.compare("pready", sample(TAG, '0'), sample(TAG, pready));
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
      scoreboard.compare("pready", sample(TAG, '1'), sample(TAG, pready));
      scoreboard.compare("pslverr", sample(TAG, failed), sample(TAG, pslverr));
      if write_en = '0' and failed = '0' then
        scoreboard.compare("prdata", sample(TAG, READ_DATA), sample(TAG, prdata));
      end if;
      tick;
      psel    <= '0';
      penable <= '0';
      scoreboard.compare("pready", sample(TAG, '0'), sample(TAG, pready));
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
    report "PASS riscv_apb2wb_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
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
