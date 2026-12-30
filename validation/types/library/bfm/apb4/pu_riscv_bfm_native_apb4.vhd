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
--              VHDL types / APB4                                             --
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

-- Exercise the native APB4 target without a processor or a program image.
entity pu_riscv_bfm_native_apb4 is
  generic (
    -- Width in bits of each address and data word.
    XLEN : positive := 32
  );
end entity pu_riscv_bfm_native_apb4;

-- Exercise the APB4 target through reset, normal transfers and rejected addresses.
architecture test of pu_riscv_bfm_native_apb4 is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Byte addresses cover the first word, last word and first invalid word.
  constant LANES : positive := XLEN / 8;
  constant WORDS : positive := 16;

  -- Independent expected data, including the result of replacing byte one.
  constant FIRST_PATTERN  : std_logic_vector(63 downto 0) := x"0123456789ABCDEF";
  constant SECOND_PATTERN : std_logic_vector(63 downto 0) := x"FEDCBA9876543210";
  constant MERGED_PATTERN : std_logic_vector(63 downto 0) := x"0123456789AB32EF";

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Match the active data width for reads, full writes and lane updates.

  subtype word_t is std_logic_vector(XLEN - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Truncate the oracle to the configured transfer width.
  constant FIRST_WORD  : word_t := FIRST_PATTERN(XLEN - 1 downto 0);
  constant SECOND_WORD : word_t := SECOND_PATTERN(XLEN - 1 downto 0);
  constant MERGED_WORD : word_t := MERGED_PATTERN(XLEN - 1 downto 0);
  constant ZERO_WORD   : word_t := (others => '0');

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Select a read, a full-width write or a single byte update.

  type operation_t is (READ_WORD, WRITE_WORD, WRITE_LANE);

  -- Bind the expected response to the command that owns the bus handshake.

  type transaction_t is record
    -- Select the transfer and its byte enables.
    action : operation_t;
    -- Use the first address beyond the memory to exercise rejection.
    index_word : natural range 0 to WORDS;
    -- Supply write data or the independently predicted read value.
    payload : word_t;
    -- Expect a bus error when this field is asserted.
    rejected : std_logic;
  end record transaction_t;

  -- Sample the status and the data together at the response edge.

  type response_t is record
    -- Compare the bus data only on successful reads.
    data : word_t;
    -- Retain the error sampled at the response edge.
    rejected : std_logic;
  end record response_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Keep every input defined from time zero.
  signal hclk     : std_logic                               := '0';
  signal hreset_n : std_logic                               := '0';
  signal psel     : std_logic                               := '0';
  signal penable  : std_logic                               := '0';
  signal pwrite   : std_logic                               := '0';
  signal pprot    : std_logic_vector(2 downto 0)            := (others => '0');
  signal paddr    : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal pwdata   : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal pstrb    : std_logic_vector(XLEN / 8 - 1 downto 0) := (others => '0');
  signal prdata   : std_logic_vector(XLEN - 1 downto 0);
  signal pready   : std_logic;
  signal pslverr  : std_logic;

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the responder from either the VHDL or the SystemVerilog RTL library.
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

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported BFM width" severity failure;
  hclk <= not hclk after 5 ns;

  -- Use the real target with a small memory so boundary checks are explicit.
  u_target : peripheral_bfm_slave_apb4
    generic map (
      XLEN         => XLEN,
      PLEN         => XLEN,
      MEMORY_DEPTH => WORDS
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

  -- A missing event cannot leave the simulator waiting indefinitely.
  p_timeout : process
  begin
    wait for 5 us;
    assert false report "Native APB4 test timeout" severity failure;
    wait;
  end process p_timeout;

  -- Change inputs on falling edges and inspect handshakes on rising edges.
  p_scenarios : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Count successful checks separately from rejected addresses.
    variable completed   : natural := 0;
    variable readbacks   : natural := 0;
    variable errors_seen : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- The supplied word is write data or the independently predicted read value.
    procedure transfer (
      -- A complete request with its independent readback oracle.
      constant REQUEST : in transaction_t
    ) is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- Retain the request throughout the handshake.
      variable address       : word_t;
      variable writing       : std_logic                            := '0';
      variable lanes_enabled : std_logic_vector(LANES - 1 downto 0) := (others => '1');
      -- The data field is only compared on successful reads.
      variable captured : response_t := (ZERO_WORD, 'X');
    begin
      -- Compute transaction fields on each call, before driving the bus.
      address := std_logic_vector(to_unsigned(REQUEST.index_word * LANES, XLEN));
      if REQUEST.action /= READ_WORD then
        writing := '1';
      end if;
      if REQUEST.action = WRITE_LANE then
        lanes_enabled    := (others => '0');
        lanes_enabled(1) := '1';
      end if;
      wait until falling_edge(hclk);
      -- A selected SETUP cycle precedes each ACCESS. Read strobes are zero.
      psel    <= '1';
      penable <= '0';
      paddr   <= address;
      pwrite  <= writing;
      pwdata  <= REQUEST.payload;
      if REQUEST.action = READ_WORD then
        pstrb <= (others => '0');
      else
        pstrb <= lanes_enabled;
      end if;
      wait until rising_edge(hclk);
      assert pready = '0' and pslverr = '0' report "Unexpected APB setup response" severity failure;
      wait until falling_edge(hclk);
      penable           <= '1';
      wait until rising_edge(hclk);
      assert pready = '1' and pslverr = REQUEST.rejected report "Incorrect APB access response" severity failure;
      captured.data     := prdata;
      captured.rejected := pslverr;
      wait until falling_edge(hclk);
      psel              <= '0';
      penable           <= '0';

      -- Count only a response whose status matches its transaction.
      assert captured.rejected = REQUEST.rejected
        report "Unexpected rejection at word " & natural'image(REQUEST.index_word) severity failure;
      if captured.rejected = '1' then
        errors_seen := errors_seen + 1;
      elsif REQUEST.action = READ_WORD then
        assert captured.data = REQUEST.payload
          report "Read mismatch at word " & natural'image(REQUEST.index_word)
          severity failure;
        readbacks := readbacks + 1;
      end if;
      completed := completed + 1;
      wait until rising_edge(hclk);
      assert pready = '0' and pslverr = '0' report "APB4 did not return to idle" severity failure;
    end procedure transfer;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    wait until falling_edge(hclk);
    wait until falling_edge(hclk);
    hreset_n <= '1';

    -- Full-width writes to the two endpoints must remain independent.
    transfer((READ_WORD, 0, ZERO_WORD, '0'));
    transfer((WRITE_WORD, 0, FIRST_WORD, '0'));
    transfer((WRITE_WORD, WORDS - 1, SECOND_WORD, '0'));
    transfer((READ_WORD, 0, FIRST_WORD, '0'));
    transfer((READ_WORD, WORDS - 1, SECOND_WORD, '0'));

    -- An isolated lane update and an invalid write must preserve other bytes.
    transfer((WRITE_LANE, 0, SECOND_WORD, '0'));
    transfer((READ_WORD, 0, MERGED_WORD, '0'));
    transfer((WRITE_WORD, WORDS, SECOND_WORD, '1'));
    transfer((READ_WORD, WORDS, ZERO_WORD, '1'));
    transfer((READ_WORD, 0, MERGED_WORD, '0'));

    -- Abandon a SETUP during reset. No write can complete without ACCESS.
    wait until falling_edge(hclk);
    psel     <= '1';
    pwrite   <= '1';
    paddr    <= (others => '0');
    pstrb    <= (others => '1');
    pwdata   <= SECOND_WORD;
    wait until rising_edge(hclk);
    wait until falling_edge(hclk);
    psel     <= '0';
    hreset_n <= '0';
    wait until falling_edge(hclk);
    hreset_n <= '1';
    wait until rising_edge(hclk);
    assert pready = '0' and pslverr = '0' report "Unexpected response after reset" severity failure;
    transfer((READ_WORD, 0, ZERO_WORD, '0'));
    transfer((READ_WORD, WORDS - 1, ZERO_WORD, '0'));

    -- Completion requires the full positive and negative scenario counts.
    assert completed = 12 and readbacks = 7 and errors_seen = 2
      report "Incomplete APB4 scenarios" severity failure;
    report "BFM NATIVE PASSED APB4 RV" & positive'image(XLEN) &
           " transfers=" & natural'image(completed) & " reads=" & natural'image(readbacks) &
           " rejected=" & natural'image(errors_seen);
    std.env.finish;
    wait;
  end process p_scenarios;

end architecture test;
