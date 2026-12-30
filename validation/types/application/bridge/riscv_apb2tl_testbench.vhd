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
--              APB to TL bridge testbench                                    --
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
  use work.riscv_apb2tl_testbench_types_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_apb2tl_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_apb2tl_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of riscv_apb2tl_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_apb2tl is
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
  end component riscv_apb2tl;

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
  constant TL_GET             : std_logic_vector(2 downto 0)         := "100";
  constant TL_PUT_FULL        : std_logic_vector(2 downto 0)         := "000";
  constant TL_ACCESS_ACK      : std_logic_vector(2 downto 0)         := "000";
  constant TL_ACCESS_ACK_DATA : std_logic_vector(2 downto 0)         := "001";
  constant TL_PUT_PARTIAL     : std_logic_vector(2 downto 0)         := "001";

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
  signal psel         : std_logic                            := '0';
  signal penable      : std_logic                            := '0';
  signal pwrite       : std_logic                            := '0';
  signal pprot        : std_logic_vector(2 downto 0)         := (others => '0');
  signal paddr        : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal pwdata       : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal pstrb        : std_logic_vector(LANES - 1 downto 0) := (others => '0');
  signal prdata       : std_logic_vector(XLEN - 1 downto 0);
  signal pready       : std_logic;
  signal pslverr      : std_logic;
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
  u_dut : component riscv_apb2tl
    generic map (
      PLEN => XLEN,
      XLEN => XLEN
    )
    port map (
      clk          => clk,
      rst_l        => rst_l,
      psel         => psel,
      penable      => penable,
      paddr        => paddr,
      pprot        => pprot,
      pwrite       => pwrite,
      pstrb        => pstrb,
      pwdata       => pwdata,
      prdata       => prdata,
      pready       => pready,
      pslverr      => pslverr,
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
        scoreboard.compare("tl_a_valid", sample(TAG, '1'), sample(TAG, tl_a_valid));
        scoreboard.compare("tl_a_address", sample(TAG, TEST_ADDR), sample(TAG, tl_a_address));
        scoreboard.compare("tl_a_size", sample(TAG, FULL_SIZE), sample(TAG, tl_a_size));
        scoreboard.compare("tl_a_opcode", sample(TAG, choose(write_en, choose(partial, TL_PUT_PARTIAL, TL_PUT_FULL), TL_GET)), sample(TAG, tl_a_opcode));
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
      tl_d_size    <= FULL_SIZE;
      tl_d_denied  <= failed;
      tl_d_corrupt <= (failed and not write_en);
      tick;
      tl_d_valid   <= '0';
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
    report "PASS riscv_apb2tl_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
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
