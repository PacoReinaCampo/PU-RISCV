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
  use work.riscv_wb2tl_testbench_types_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_wb2tl_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_wb2tl_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of riscv_wb2tl_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_wb2tl is
    generic (
      -- Address and data widths are in bits. Each byte has one strobe.
      PLEN            : positive := 64;
      XLEN            : positive := 64;
      TL_SOURCE_WIDTH : positive := 10
    );
    port (
      -- Shared rising clock and asynchronous active-low reset.
      clk   : in    std_logic;
      rst_l : in    std_logic;
      -- WishBone control and address.
      wb_cyc_i : in    std_logic;
      wb_stb_i : in    std_logic;
      wb_we_i  : in    std_logic;
      wb_adr_i : in    std_logic_vector(PLEN - 1 downto 0);
      wb_sel_i : in    std_logic_vector(XLEN / 8 - 1 downto 0);
      wb_cti_i : in    std_logic_vector(3 - 1 downto 0);
      wb_bte_i : in    std_logic_vector(2 - 1 downto 0);
      -- WishBone data.
      wb_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
      wb_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
      -- WishBone termination and flow control.
      wb_ack_o : out   std_logic;
      wb_err_o : out   std_logic;
      wb_rty_o : out   std_logic_vector(3 - 1 downto 0);
      -- TileLink request a.
      tl_a_valid   : out   std_logic;
      tl_a_ready   : in    std_logic;
      tl_a_opcode  : out   std_logic_vector(3 - 1 downto 0);
      tl_a_param   : out   std_logic_vector(3 - 1 downto 0);
      tl_a_size    : out   std_logic_vector(3 - 1 downto 0);
      tl_a_source  : out   std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
      tl_a_address : out   std_logic_vector(PLEN - 1 downto 0);
      tl_a_mask    : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      tl_a_data    : out   std_logic_vector(XLEN - 1 downto 0);
      tl_a_corrupt : out   std_logic;
      -- TileLink response d.
      tl_d_valid   : in    std_logic;
      tl_d_ready   : out   std_logic;
      tl_d_opcode  : in    std_logic_vector(3 - 1 downto 0);
      tl_d_param   : in    std_logic_vector(2 - 1 downto 0);
      tl_d_size    : in    std_logic_vector(3 - 1 downto 0);
      tl_d_source  : in    std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
      tl_d_sink    : in    std_logic;
      tl_d_denied  : in    std_logic;
      tl_d_data    : in    std_logic_vector(XLEN - 1 downto 0);
      tl_d_corrupt : in    std_logic
    );
  end component riscv_wb2tl;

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
  -- Variables
  ------------------------------------------------------------------------------
  -- Only protected methods can update the test's transaction counts.
  shared variable scoreboard : scoreboard_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Start in reset and drive only the request and response inputs of the bridge.
  signal clk          : std_logic                            := '0';
  signal rst_l        : std_logic                            := '0';
  signal wb_cyc_i     : std_logic                            := '0';
  signal wb_stb_i     : std_logic                            := '0';
  signal wb_we_i      : std_logic                            := '0';
  signal wb_adr_i     : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal wb_sel_i     : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal wb_cti_i     : std_logic_vector(2 downto 0)         := (others => '0');
  signal wb_bte_i     : std_logic_vector(1 downto 0)         := (others => '0');
  signal wb_dat_i     : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal wb_dat_o     : std_logic_vector(XLEN - 1 downto 0);
  signal wb_ack_o     : std_logic;
  signal wb_err_o     : std_logic;
  signal wb_rty_o     : std_logic_vector(2 downto 0);
  signal tl_a_valid   : std_logic;
  signal tl_a_ready   : std_logic                            := '0';
  signal tl_a_opcode  : std_logic_vector(2 downto 0);
  signal tl_a_param   : std_logic_vector(2 downto 0);
  signal tl_a_size    : std_logic_vector(2 downto 0);
  signal tl_a_source  : std_logic_vector(9 downto 0);
  signal tl_a_address : std_logic_vector(XLEN - 1 downto 0);
  signal tl_a_mask    : std_logic_vector(LANES - 1 downto 0);
  signal tl_a_data    : std_logic_vector(XLEN - 1 downto 0);
  signal tl_a_corrupt : std_logic;
  signal tl_d_valid   : std_logic                            := '0';
  signal tl_d_ready   : std_logic;
  signal tl_d_opcode  : std_logic_vector(2 downto 0)         := (others => '0');
  signal tl_d_param   : std_logic_vector(1 downto 0)         := (others => '0');
  signal tl_d_size    : std_logic_vector(2 downto 0)         := (others => '0');
  signal tl_d_source  : std_logic_vector(9 downto 0)         := (others => '0');
  signal tl_d_sink    : std_logic                            := '0';
  signal tl_d_denied  : std_logic                            := '0';
  signal tl_d_data    : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal tl_d_corrupt : std_logic                            := '0';

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_wb2tl
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk          => clk,
      rst_l        => rst_l,
      wb_adr_i     => wb_adr_i,
      wb_dat_i     => wb_dat_i,
      wb_sel_i     => wb_sel_i,
      wb_we_i      => wb_we_i,
      wb_cyc_i     => wb_cyc_i,
      wb_stb_i     => wb_stb_i,
      wb_cti_i     => wb_cti_i,
      wb_bte_i     => wb_bte_i,
      wb_dat_o     => wb_dat_o,
      wb_ack_o     => wb_ack_o,
      wb_err_o     => wb_err_o,
      wb_rty_o     => wb_rty_o,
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
      wb_adr_i <= TEST_ADDR;
      wb_cyc_i <= '1';
      wb_stb_i <= '1';
      wb_we_i  <= write_en;
      wb_sel_i <= mask;
      wb_dat_i <= WRITE_DATA;
      tick;
      -- Check payload and control on consecutive cycles under backpressure.
      for cycle in 1 to 2 loop
        scoreboard.compare("wb_ack_o", sample(TAG, '0'), sample(TAG, wb_ack_o));
        scoreboard.compare("wb_err_o", sample(TAG, '0'), sample(TAG, wb_err_o));
        scoreboard.compare("tl_a_valid", sample(TAG, '1'), sample(TAG, tl_a_valid));
        scoreboard.compare("tl_a_address", sample(TAG, address), sample(TAG, tl_a_address));
        scoreboard.compare("tl_a_size", sample(TAG, size_code), sample(TAG, tl_a_size));
        scoreboard.compare("tl_a_opcode", sample(TAG, choose(write_en, TL_PUT_FULL, TL_GET)), sample(TAG, tl_a_opcode));
        scoreboard.compare("tl_a_mask", sample(TAG, mask), sample(TAG, tl_a_mask));
        scoreboard.compare("tl_a_source", sample(TAG, std_logic_vector(to_unsigned(0, 10))), sample(TAG, tl_a_source));
        if write_en = '1' then
          scoreboard.compare("tl_a_data", sample(TAG, WRITE_DATA), sample(TAG, tl_a_data));
        end if;
        tick;
      end loop;
      tl_a_ready   <= '1';
      tick;
      tl_a_ready   <= '0';
      scoreboard.compare("tl_a_valid", sample(TAG, '0'), sample(TAG, tl_a_valid));
      scoreboard.compare("tl_d_ready", sample(TAG, '1'), sample(TAG, tl_d_ready));
      tl_d_valid   <= '1';
      tl_d_data    <= READ_DATA;
      tl_d_opcode  <= choose(write_en, TL_ACCESS_ACK, TL_ACCESS_ACK_DATA);
      tl_d_size    <= size_code;
      tl_d_denied  <= failed;
      tl_d_corrupt <= (failed and not write_en);
      tick;
      tl_d_valid   <= '0';
      -- Check response identity, data and error propagation before consuming it.
      scoreboard.compare("wb_ack_o", sample(TAG, not failed), sample(TAG, wb_ack_o));
      scoreboard.compare("wb_err_o", sample(TAG, failed), sample(TAG, wb_err_o));
      scoreboard.compare("wb_rty_o", sample(TAG, std_logic_vector(to_unsigned(0, 3))), sample(TAG, wb_rty_o));
      if write_en = '0' and failed = '0' then
        scoreboard.compare("wb_dat_o", sample(TAG, READ_DATA), sample(TAG, wb_dat_o));
      end if;
      tick;
      wb_cyc_i <= '0';
      wb_stb_i <= '0';
      scoreboard.compare("wb_ack_o", sample(TAG, '0'), sample(TAG, wb_ack_o));
      scoreboard.compare("wb_err_o", sample(TAG, '0'), sample(TAG, wb_err_o));
      scoreboard.compare("tl_a_valid", sample(TAG, '0'), sample(TAG, tl_a_valid));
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
    report "PASS riscv_wb2tl_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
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
