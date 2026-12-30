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
--              BB to APB bridge testbench                                    --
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
  use work.riscv_bb2apb_testbench_types_pkg.all;

-- Exercise both data widths against an independent single-beat responder.
entity riscv_bb2apb_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity riscv_bb2apb_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of riscv_bb2apb_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_bb2apb is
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
      -- APB4 selection and control.
      psel    : out   std_logic;
      penable : out   std_logic;
      pwrite  : out   std_logic;
      pprot   : out   std_logic_vector(3 - 1 downto 0);
      -- APB4 address, write data and byte strobes.
      paddr  : out   std_logic_vector(PLEN - 1 downto 0);
      pwdata : out   std_logic_vector(XLEN - 1 downto 0);
      pstrb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      -- APB4 read data and response.
      prdata  : in    std_logic_vector(XLEN - 1 downto 0);
      pready  : in    std_logic;
      pslverr : in    std_logic
    );
  end component riscv_bb2apb;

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
  signal psel      : std_logic;
  signal penable   : std_logic;
  signal pwrite    : std_logic;
  signal pprot     : std_logic_vector(2 downto 0);
  signal paddr     : std_logic_vector(XLEN - 1 downto 0);
  signal pwdata    : std_logic_vector(XLEN - 1 downto 0);
  signal pstrb     : std_logic_vector(LANES - 1 downto 0);
  signal prdata    : std_logic_vector(XLEN - 1 downto 0)  := (others => '0');
  signal pready    : std_logic                            := '0';
  signal pslverr   : std_logic                            := '0';

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the selected widths to the two sides of the bridge.
  u_dut : component riscv_bb2apb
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
      psel      => psel,
      penable   => penable,
      paddr     => paddr,
      pprot     => pprot,
      pwrite    => pwrite,
      pstrb     => pstrb,
      pwdata    => pwdata,
      prdata    => prdata,
      pready    => pready,
      pslverr   => pslverr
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
      scoreboard.compare("psel", sample(TAG, '1'), sample(TAG, psel));
      scoreboard.compare("penable", sample(TAG, '0'), sample(TAG, penable));
      scoreboard.compare("paddr", sample(TAG, TEST_ADDR), sample(TAG, paddr));
      scoreboard.compare("pwrite", sample(TAG, write_en), sample(TAG, pwrite));
      scoreboard.compare("pstrb", sample(TAG, choose(write_en, mask, (LANES - 1 downto 0 => '0'))), sample(TAG, pstrb));
      tick;
      for cycle in 1 to 2 loop
        scoreboard.compare("rsp_valid", sample(TAG, '0'), sample(TAG, rsp_valid));
        scoreboard.compare("psel", sample(TAG, '1'), sample(TAG, psel));
        scoreboard.compare("penable", sample(TAG, '1'), sample(TAG, penable));
        scoreboard.compare("paddr", sample(TAG, TEST_ADDR), sample(TAG, paddr));
        scoreboard.compare("pwrite", sample(TAG, write_en), sample(TAG, pwrite));
        scoreboard.compare("pstrb", sample(TAG, choose(write_en, mask, (LANES - 1 downto 0 => '0'))), sample(TAG, pstrb));
        if write_en = '1' then
          scoreboard.compare("pwdata", sample(TAG, WRITE_DATA), sample(TAG, pwdata));
        end if;
        tick;
      end loop;
      pready  <= '1';
      pslverr <= failed;
      prdata  <= READ_DATA;
      tick;
      pready  <= '0';
      pslverr <= '0';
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
      scoreboard.compare("psel", sample(TAG, '0'), sample(TAG, psel));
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
    report "PASS riscv_bb2apb_testbench XLEN=" & integer'image(XLEN) & " transactions=5" severity note;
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
