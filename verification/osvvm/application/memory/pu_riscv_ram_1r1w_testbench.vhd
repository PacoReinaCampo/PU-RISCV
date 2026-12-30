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
--              pu_riscv_ram_1r1w testbench                                   --
--              OSVVM                                                         --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2020-2021 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

library osvvm;
  use osvvm.AlertLogPkg.all;
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;
  use osvvm.RandomPkg.all;
  use work.pu_riscv_ram_1r1w_osvvm_pkg.all;

-- Exercise the selected memory with reproducible word and mask patterns.
entity pu_riscv_ram_1r1w_testbench is
  generic (
    -- Payload width in bits.
    XLEN : positive := 32;
    -- Select the source-language port polarity and collision policy.
    RTL_VERILOG : natural range 0 to 1 := 0
  );
end entity pu_riscv_ram_1r1w_testbench;

-- Drive the typed replay and compare registered responses.
architecture test of pu_riscv_ram_1r1w_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the same public interface to either language in the selected RTL library.
  component pu_riscv_ram_1r1w is
    generic (
      -- Set the number of bits in each memory address.
      ABITS      : integer := 10;
      DBITS      : integer := 32;
      TECHNOLOGY : string  := "GENERIC"
    );
    port (
      -- Clock, reset and component signals used by the directed scenario.
      rst_ni  : in    std_logic;
      clk_i   : in    std_logic;
      waddr_i : in    std_logic_vector(ABITS - 1 downto 0);
      din_i   : in    std_logic_vector(DBITS - 1 downto 0);
      we_i    : in    std_logic;
      be_i    : in    std_logic_vector((DBITS + 7) / 8 - 1 downto 0);
      raddr_i : in    std_logic_vector(ABITS - 1 downto 0);
      re_i    : in    std_logic;
      dout_o  : out   std_logic_vector(DBITS - 1 downto 0)
    );
  end component pu_riscv_ram_1r1w;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Observe settled values one nanosecond after each rising edge.
  signal clk : std_logic := '0';

  -- Active-low device reset.
  signal rst_n : std_logic := '0';

  -- Request data, driven on the falling edge.
  signal din : std_logic_vector(XLEN - 1 downto 0) := (others => '0');

  -- Registered data response.
  signal dout : std_logic_vector(XLEN - 1 downto 0);

  -- Word address for the shared or write port.
  signal addr : std_logic_vector(2 downto 0) := (others => '0');

  -- Word address for the independent read port.
  signal raddr : std_logic_vector(2 downto 0) := (others => '0');

  -- Inactive write controls at startup.
  signal we : std_logic := '0';

  -- One write mask bit per byte lane.
  signal be : std_logic_vector(XLEN / 8 - 1 downto 0) := (others => '0');

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  drive_clock : clk <= not clk after 5 ns;
  -- Instantiate only the selected memory with the active data width.
  u_dut : pu_riscv_ram_1r1w
    generic map (
      ABITS => 3,
      DBITS => XLEN
    )
    port map (
      rst_ni  => rst_n,
      clk_i   => clk,
      waddr_i => addr,
      raddr_i => raddr,
      re_i    => '1',
      din_i   => din,
      we_i    => we,
      be_i    => be,
      dout_o  => dout
    );

  -- Sweep each byte with a masked collision, then read back the stored word.
  p_scenario : process is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Record each predicted response independently from the DUT pins.
    variable model : monitor_t;
    -- The seed fixes replay for both supported widths.
    variable random_data : RandomPType;
    -- Mirror the two addressed words.
    variable low_word  : std_logic_vector(XLEN - 1 downto 0);
    variable high_word : std_logic_vector(XLEN - 1 downto 0);
    -- Replacement data for a masked write.
    variable update_word : std_logic_vector(XLEN - 1 downto 0);
    -- Active-high lane selection before port polarity conversion.
    variable lanes : std_logic_vector(XLEN / 8 - 1 downto 0);

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Address, mask and data are stable across the entire active edge.
    procedure request (
      -- Index of the addressed word.
      constant ADDRESS : in natural;
      -- Physical write strobe applied with the mask.
      constant WRITE_WORD : in std_logic;
      -- Byte enables in the polarity required by the device.
      constant MASK : in std_logic_vector(XLEN / 8 - 1 downto 0);
      -- Data offered at the write port.
      constant PAYLOAD : in std_logic_vector(XLEN - 1 downto 0)
    ) is
    begin
      wait until falling_edge(clk);
      addr  <= std_logic_vector(to_unsigned(ADDRESS, 3));
      raddr <= std_logic_vector(to_unsigned(ADDRESS, 3));
      we    <= WRITE_WORD;
      be    <= MASK;
      din   <= PAYLOAD;
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure request;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    -- Only the two architectural widths have expected values.
    a_width : assert XLEN = 32 or XLEN = 64 report "Unsupported memory width" severity failure;
    initialize(model, READ_LOW, PERSISTENCE);
    random_data.InitSeed(24119);
    low_word  := random_data.RandSlv(XLEN);
    high_word := not low_word;
    wait until rising_edge(clk);
    rst_n     <= '1';
    request(0, '1', (others => '1'), low_word);
    request(7, '1', (others => '1'), high_word);
    predict(model, low_word);
    request(0, '0', (others => '1'), high_word);
    observe(model, READ_LOW, dout);
    predict(model, high_word);
    request(7, '0', (others => '1'), low_word);
    observe(model, READ_HIGH, dout);
    for lane in lanes'range loop
      lanes       := (others => '0');
      lanes(lane) := '1';
      update_word := not low_word;
      -- Only selected lanes are forwarded or committed.
      low_word(8 * lane + 7 downto 8 * lane) := update_word(8 * lane + 7 downto 8 * lane);
      predict(model, low_word);
      request(0, '1', lanes, update_word);
      observe(model, COLLISION, dout);
      predict(model, low_word);
      request(0, '0', (others => '1'), update_word);
      observe(model, MASKED_WRITE, dout);
    end loop;
    predict(model, high_word);
    request(7, '0', (others => '1'), not high_word);
    observe(model, PERSISTENCE, dout);
    complete(model, 3 + 2 * lanes'length, XLEN);
    wait;
  end process p_scenario;

  -- Bound the test even if a clock or transaction is lost.
  p_timeout : process is
  begin
    wait for 5 us;
    -- Bound the scenario if progress stops.
    a_timeout : assert false report "OSVVM memory timeout" severity failure;
    wait;
  end process p_timeout;

end architecture test;
