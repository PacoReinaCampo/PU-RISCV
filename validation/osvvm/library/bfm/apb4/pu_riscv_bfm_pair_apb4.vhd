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
--              Bus functional model package                                  --
--              OSVVM / APB4                                                  --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2017-2018 by the author(s)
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
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

library osvvm;
  use osvvm.AlertLogPkg.all;
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;

-- Exercise the complete APB4 path from local command to memory and back.
entity pu_riscv_bfm_pair_apb4 is
  generic (
    -- Width in bits for addresses and data.
    XLEN : positive := 32
  );
end entity pu_riscv_bfm_pair_apb4;

-- Use a fixed replay sequence and an independent response monitor.
architecture test of pu_riscv_bfm_pair_apb4 is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- The address width follows the selected data width for this replay.
  constant PLEN         : positive := XLEN;
  constant MEMORY_DEPTH : positive := 16;
  constant LANES        : positive := XLEN / 8;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Size words and byte masks from the active data width.

  subtype word_t is std_logic_vector(XLEN - 1 downto 0);

  -- Each mask bit selects one byte of the data word.

  subtype mask_t is std_logic_vector(LANES - 1 downto 0);

  -- Retain the complete 64-bit pattern before selecting the active width.

  subtype pattern_t is std_logic_vector(63 downto 0);

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Use the low XLEN bits for both RV32 and RV64.
  constant FIRST_PATTERN : pattern_t := x"0123456789ABCDEF";
  constant LAST_PATTERN  : pattern_t := x"FEDCBA9876543210";
  constant BAD_PATTERN   : pattern_t := x"FFAADD0033445566";
  constant NEW_PATTERN   : pattern_t := x"CAFEF00D76543210";
  constant EMPTY_PATTERN : pattern_t := (others => '0');
  constant ALL_LANES     : mask_t    := (others => '1');
  constant BYTE_ONE      : mask_t    := std_logic_vector(to_unsigned(2, LANES));

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Resolve the master against the selected RTL library.
  component peripheral_bfm_master_apb4 is
    generic (
      -- Widths in bits.
      XLEN : positive := 64;
      PLEN : positive := 64
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk     : in    std_logic;
      hreset_n : in    std_logic;
      -- Hold the request or response until both valid and ready are asserted.
      cmd_valid    : in    std_logic;
      cmd_ready    : out   std_logic;
      cmd_addr     : in    std_logic_vector(PLEN - 1 downto 0);
      cmd_write    : in    std_logic;
      cmd_wdata    : in    std_logic_vector(XLEN - 1 downto 0);
      cmd_strb     : in    std_logic_vector(XLEN / 8 - 1 downto 0);
      result_valid : out   std_logic;
      result_ready : in    std_logic;
      result_rdata : out   std_logic_vector(XLEN - 1 downto 0);
      result_error : out   std_logic;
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
  end component;

  -- Resolve the slave against the selected RTL library.
  component peripheral_bfm_slave_apb4 is
    generic (
      -- Widths in bits and depth in words.
      XLEN         : positive := 64;
      PLEN         : positive := 64;
      MEMORY_DEPTH : positive := 256
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk     : in    std_logic;
      hreset_n : in    std_logic;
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
      pslverr : out   std_logic
    );
  end component;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives the local command and reset inputs.
  signal hclk         : std_logic                               := '0';
  signal hreset_n     : std_logic                               := '0';
  signal cmd_valid    : std_logic                               := '0';
  signal cmd_ready    : std_logic;
  signal cmd_addr     : std_logic_vector(PLEN - 1 downto 0)     := (others => '0');
  signal cmd_write    : std_logic                               := '0';
  signal cmd_wdata    : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal cmd_strb     : std_logic_vector(XLEN / 8 - 1 downto 0) := (others => '0');
  signal result_valid : std_logic;
  signal result_ready : std_logic                               := '0';
  signal result_rdata : std_logic_vector(XLEN - 1 downto 0);
  signal result_error : std_logic;
  signal psel         : std_logic;
  signal penable      : std_logic;
  signal pwrite       : std_logic;
  signal pprot        : std_logic_vector(3 - 1 downto 0);
  signal paddr        : std_logic_vector(PLEN - 1 downto 0);
  signal pwdata       : std_logic_vector(XLEN - 1 downto 0);
  signal pstrb        : std_logic_vector(XLEN / 8 - 1 downto 0);
  signal prdata       : std_logic_vector(XLEN - 1 downto 0);
  signal pready       : std_logic;
  signal pslverr      : std_logic;
  signal finished     : boolean                                 := false;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Read values are fixed independently of bus encoding and target storage.
  pure function expected_data (
    -- Retired command number.
    constant STEP : natural
  ) return word_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Select a 64-bit pattern before restricting it to XLEN.
    variable pattern : pattern_t;
  begin
    case STEP is
      when 2 => pattern := x"0123456789ABCDEF";
      when 4 | 8 => pattern := x"0123456789AB32EF";
      when 5 | 9 => pattern := x"FEDCBA9876543210";
      when 11 => pattern := x"CAFEF00D76543210";
      when others => pattern := (others => '0');
    end case;
    return pattern(word_t'range);
  end function expected_data;

  -- Both the read and write one word past the end must fail.
  pure function expected_error (
    -- Retired command number.
    constant STEP : natural
  ) return std_logic is
  begin
    if STEP = 6 or STEP = 7 then
      return '1';
    end if;
    return '0';
  end function expected_error;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  hclk <= not hclk after 5 ns;

  -- Bound command acceptance, result latency and end-of-test drain.
  p_watchdog : process
  begin
    wait for 100 us;
    assert false report "BFM pair timeout" severity failure;
    wait;
  end process p_watchdog;

  -- Convert local command handshakes into bus transactions.
  u_master : peripheral_bfm_master_apb4
    generic map (
      XLEN => XLEN,
      PLEN => PLEN
    )
    port map (
      hclk         => hclk,
      hreset_n     => hreset_n,
      cmd_valid    => cmd_valid,
      cmd_ready    => cmd_ready,
      cmd_addr     => cmd_addr,
      cmd_write    => cmd_write,
      cmd_wdata    => cmd_wdata,
      cmd_strb     => cmd_strb,
      result_valid => result_valid,
      result_ready => result_ready,
      result_rdata => result_rdata,
      result_error => result_error,
      psel         => psel,
      penable      => penable,
      paddr        => paddr,
      pprot        => pprot,
      pwrite       => pwrite,
      pstrb        => pstrb,
      pwdata       => pwdata,
      prdata       => prdata,
      pready       => pready,
      pslverr      => pslverr
    );

  -- Return status and data through the selected bus protocol.
  u_slave : peripheral_bfm_slave_apb4
    generic map (
      XLEN         => XLEN,
      PLEN         => PLEN,
      MEMORY_DEPTH => MEMORY_DEPTH
    )
    port map (
      hclk     => hclk,
      hreset_n => hreset_n,
      psel     => psel,
      penable  => penable,
      paddr    => paddr,
      pprot    => pprot,
      pwrite   => pwrite,
      pstrb    => pstrb,
      pwdata   => pwdata,
      prdata   => prdata,
      pready   => pready,
      pslverr  => pslverr
    );

  -- All local inputs change on falling edges, away from the sample edge.
  p_stimulus : process
    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Hold reset for three samples, then release it between clock edges.
    procedure reset_bus is
    begin
      wait until falling_edge(hclk);
      hreset_n <= '0';
      for cycle in 1 to 3 loop
        wait until rising_edge(hclk);
      end loop;
      assert result_valid = '0' and cmd_ready = '0' report "Active during reset" severity failure;
      wait until falling_edge(hclk);
      hreset_n <= '1';
    end procedure reset_bus;

    -- Change the command after acceptance to detect late payload capture.
    procedure transfer (
      -- Command direction, word position and write payload.
      constant WR         : in std_logic;
      constant WORD_INDEX : in natural;
      constant DATA       : in pattern_t;
      constant MASK       : in mask_t
    ) is
    begin
      wait until falling_edge(hclk);
      cmd_valid <= '1';
      cmd_write <= WR;
      cmd_addr  <= std_logic_vector(to_unsigned(WORD_INDEX * LANES, PLEN));
      cmd_wdata <= DATA(word_t'range);
      cmd_strb  <= MASK;
      wait until rising_edge(hclk) and cmd_ready = '1';
      wait until falling_edge(hclk);
      cmd_valid <= '0';
      cmd_write <= not WR;
      cmd_addr  <= (others => '1');
      cmd_wdata <= not DATA(word_t'range);
      cmd_strb  <= (others => '0');

      -- Leave the first sample and the next two samples unacknowledged.
      wait until rising_edge(hclk) and result_valid = '1';
      wait until rising_edge(hclk);
      wait until rising_edge(hclk);
      wait until falling_edge(hclk);
      result_ready <= '1';
      wait until rising_edge(hclk);
      wait until falling_edge(hclk);
      result_ready <= '0';
      wait until rising_edge(hclk);
      assert result_valid = '0' report "Response repeated after acceptance" severity failure;
    end procedure transfer;

    -- Verify full and partial writes across both ends of the memory.
    procedure exercise_endpoints is
    begin
      transfer('1', 0, FIRST_PATTERN, ALL_LANES);
      transfer('1', 15, LAST_PATTERN, ALL_LANES);
      transfer('0', 0, EMPTY_PATTERN, ALL_LANES);
      transfer('1', 0, LAST_PATTERN, BYTE_ONE);
      transfer('0', 0, EMPTY_PATTERN, ALL_LANES);
      transfer('0', 15, EMPTY_PATTERN, ALL_LANES);
    end procedure exercise_endpoints;

    -- Rejected commands must leave both valid endpoints unchanged.
    procedure exercise_errors is
    begin
      transfer('1', 16, BAD_PATTERN, ALL_LANES);
      transfer('0', 16, BAD_PATTERN, ALL_LANES);
      transfer('0', 0, EMPTY_PATTERN, ALL_LANES);
      transfer('0', 15, EMPTY_PATTERN, ALL_LANES);
    end procedure exercise_errors;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    reset_bus;
    exercise_endpoints;
    exercise_errors;
    reset_bus;
    transfer('1', 0, NEW_PATTERN, ALL_LANES);
    transfer('0', 0, EMPTY_PATTERN, ALL_LANES);
    finished <= true;
    wait;
  end process p_stimulus;

  -- Own all accounting here and sample only the externally visible handshakes.
  p_monitor : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Track handshakes, checked results and response stalls.
    variable accepted    : natural := 0;
    variable checked     : natural := 0;
    variable errors_seen : natural := 0;
    variable stalled     : natural := 0;
    variable holding     : boolean := false;
    variable held_data   : word_t;
    variable held_error  : std_logic;
    variable scoreboard  : ScoreboardIDType;
    variable points      : CoverageIDType;
    variable reference   : word_t;
  begin
    -- Each response contributes XLEN/16 unsigned lanes and a status check.
    scoreboard := NewID("Expected data lanes");
    points     := NewID("Directed response coverage");
    for step in 0 to 11 loop
      AddBins(points, "Response " & natural'image(step), GenBin(step));
      reference := expected_data(step);
      for lane in 0 to XLEN / 16 - 1 loop
        Push(scoreboard, to_integer(unsigned(reference(16 * lane + 15 downto 16 * lane))));
      end loop;
    end loop;
    loop
      wait until rising_edge(hclk);
      exit when finished;
      if hreset_n = '1' then
        assert not is_x(cmd_ready) and not is_x(result_valid)
          report "Unknown handshake signal" severity failure;
        if cmd_valid = '1' and cmd_ready = '1' then
          accepted := accepted + 1;
        end if;
        if holding then
          assert result_valid = '1' and result_rdata = held_data and result_error = held_error
            report "Stalled response changed before retirement" severity failure;
        end if;
        if result_valid = '1' then
          assert accepted = checked + 1 and checked < 12 report "Unexpected result" severity failure;
          assert not is_x(result_rdata) and not is_x(result_error)
            report "Unknown response payload" severity failure;
          if result_ready = '1' then
            for lane in 0 to XLEN / 16 - 1 loop
              Check(scoreboard, to_integer(unsigned(result_rdata(16 * lane + 15 downto 16 * lane))));
            end loop;
            AffirmIf(result_error = expected_error(checked), "Status at step " & natural'image(checked));
            ICover(points, checked);
            checked := checked + 1;
            if result_error = '1' then
              errors_seen := errors_seen + 1;
            end if;
            holding := false;
          else
            held_data  := result_rdata;
            held_error := result_error;
            holding    := true;
            stalled    := stalled + 1;
          end if;
        end if;
      end if;
    end loop;
    assert accepted = 12 and checked = accepted and errors_seen = 2 and stalled = 36 and not holding
      report "Incomplete BFM coverage" severity failure;
    AffirmIf(Empty(scoreboard) and GetCheckCount(scoreboard) = checked * (XLEN / 16), "Scoreboard drain");
    AffirmIf(IsCovered(points), "Every directed response was observed");
    ReportAlerts;
    assert GetAlertCount = 0 and GetAffirmCount >= checked
      report "OSVVM pair verification failed" severity failure;
    report "BFM PAIR PASSED checked=" & natural'image(checked) &
           " errors_seen=" & natural'image(errors_seen) & " stalled=" & natural'image(stalled);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_monitor;

end architecture test;
