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
--              pu_riscv_ram_1rw_generic testbench                            --
--              VHDL types                                                    --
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
  use work.pu_riscv_ram_1rw_generic_types_pkg.all;

-- Replay a deterministic set of 1rw_generic requests and check each registered result.
entity pu_riscv_ram_1rw_generic_testbench is
  generic (
    -- Payload width for this run.
    XLEN : positive := 32;
    -- Select the source-language port polarity and collision policy.
    RTL_VERILOG : natural range 0 to 1 := 0
  );
end entity pu_riscv_ram_1rw_generic_testbench;

-- Drive the typed replay and compare registered responses.
architecture test of pu_riscv_ram_1rw_generic_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the same public interface to either language in the selected RTL library.
  component pu_riscv_ram_1rw_generic is
    generic (
      -- Set the number of bits in each memory address.
      ABITS : integer := 10;
      DBITS : integer := 32
    );
    port (
      -- Clock, reset and component signals used by the directed scenario.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;
      addr_i : in    std_logic_vector(ABITS - 1 downto 0);
      we_i   : in    std_logic;
      be_i   : in    std_logic_vector((DBITS + 7) / 8 - 1 downto 0);
      din_i  : in    std_logic_vector(DBITS - 1 downto 0);
      dout_o : out   std_logic_vector(DBITS - 1 downto 0)
    );
  end component pu_riscv_ram_1rw_generic;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Normalize logical writes and enabled lanes to this port's polarity.
  constant ACTIVE : std_logic := '0';

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Requests change at falling edges and outputs settle after rising edges.
  signal clk      : std_logic                           := '0';
  signal rst_n    : std_logic                           := '0';
  signal data_in  : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal data_out : std_logic_vector(XLEN - 1 downto 0);

  -- Index of the addressed word.
  signal addr : std_logic_vector(2 downto 0) := (others => '0');

  -- Write request in the physical port polarity.
  signal strobe : std_logic := not ACTIVE;

  -- Byte selection for the current request.
  signal lanes : std_logic_vector(XLEN / 8 - 1 downto 0) := (others => not ACTIVE);

  -- Convert the active-low stimulus at the DUT boundary only.
  signal dut_we : std_logic;
  signal dut_be : std_logic_vector(XLEN / 8 - 1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  dut_we            <= not strobe when RTL_VERILOG = 1 else strobe;
  dut_be            <= not lanes when RTL_VERILOG = 1 else lanes;
  drive_clock : clk <= not clk after 5 ns;
  -- Only the two architectural widths are supported.
  a_width : assert XLEN = 32 or XLEN = 64 report "Unsupported memory width" severity failure;

  -- Bound the test even if the driver or the monitor stops making progress.
  p_timeout : process is
  begin
    wait for 2 us;
    -- Time out an incomplete replay.
    a_watchdog : assert false report "Memory test timeout" severity failure;
    wait;
  end process p_timeout;

  -- Exercise both boundary addresses and simultaneous reads and writes.
  u_dut : pu_riscv_ram_1rw_generic
    generic map (
      ABITS => 3,
      DBITS => XLEN
    )
    port map (
      clk_i  => clk,
      rst_ni => rst_n,
      addr_i => addr,
      we_i   => dut_we,
      be_i   => dut_be,
      din_i  => data_in,
      dout_o => data_out
    );

  -- Only this process owns the predictor and its coverage counters.
  p_replay : process is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Verification state owned by this scenario.
    variable model : ram_state_t := ((others => (others => '0')), (others => '0'), (others => 0), 0);
    -- Request currently driven to the device.
    variable item : request_t;
    -- Next word after processing the byte enables.
    variable updated : word_t;
    -- Expected value with its transaction index.
    variable predicted : response_t;
    -- Sample and transaction index from the output.
    variable observed : response_t;
  begin
    wait until rising_edge(clk);
    rst_n <= '1';
    for step in RAM_REPLAY'range loop
      wait until falling_edge(clk);
      item    := RAM_REPLAY(step);
      addr    <= std_logic_vector(to_unsigned(item.address, addr'length));
      data_in <= item.data(XLEN - 1 downto 0);
      if item.operation = FETCH_WORD then
        strobe <= not ACTIVE;
      else
        strobe <= ACTIVE;
      end if;
      for lane in lanes'range loop
        if item.mask(lane) = '1' then
          lanes(lane) <= ACTIVE;
        else
          lanes(lane) <= not ACTIVE;
        end if;
      end loop;
      updated := merge_word(model.contents(item.address), item);
      -- A registered read precedes the write to the same word.
      predicted := (step, model.contents(item.address));
      wait until rising_edge(clk);
      wait for 1 ns;
      if model.initialized(item.address) = '1' then
        observed                            := (step, (others => '0'));
        observed.payload(XLEN - 1 downto 0) := data_out;
        compare_response(predicted, observed, XLEN);
        model.checked                       := model.checked + 1;
      else
        -- Never compare an uninitialized location.
        a_initialize : assert item.operation = STORE_WORD report "Uninitialized read" severity failure;
        model.initialized(item.address) := '1';
      end if;
      model.contents(item.address) := updated;
      model.hits(item.operation)   := model.hits(item.operation) + 1;
    end loop;
    for operation in operation_t loop
      -- Every required operation must have been exercised.
      a_coverage : assert model.hits(operation) > 0 report "Missing RAM operation" severity failure;
    end loop;
    -- Check completion after the final transaction.
    a_drain : assert model.checked = RAM_REPLAY'length - 2 report "Missing response" severity failure;
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_replay;

end architecture test;
