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
--              VHDL types / Wishbone                                         --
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

-- Exercise the native WB target without a processor or a program image.
entity pu_riscv_bfm_native_wb is
  generic (
    -- Width in bits of each address and data word.
    XLEN : positive := 32
  );
end entity pu_riscv_bfm_native_wb;

-- Exercise the WB target through reset, normal transfers and rejected addresses.
architecture test of pu_riscv_bfm_native_wb is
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
  signal wb_cyc_i : std_logic                               := '0';
  signal wb_stb_i : std_logic                               := '0';
  signal wb_we_i  : std_logic                               := '0';
  signal wb_adr_i : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal wb_sel_i : std_logic_vector(XLEN / 8 - 1 downto 0) := (others => '0');
  signal wb_cti_i : std_logic_vector(2 downto 0)            := (others => '0');
  signal wb_bte_i : std_logic_vector(1 downto 0)            := (others => '0');
  signal wb_dat_i : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal wb_dat_o : std_logic_vector(XLEN - 1 downto 0);
  signal wb_ack_o : std_logic;
  signal wb_err_o : std_logic;
  signal wb_rty_o : std_logic_vector(2 downto 0);

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the responder from either the VHDL or the SystemVerilog RTL library.
  component peripheral_bfm_slave_wb is
    generic (
      -- Storage geometry and interface configuration.
      XLEN         : positive := 64;
      PLEN         : positive := 64;
      MEMORY_DEPTH : positive := 256
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk     : in    std_logic;
      hreset_n : in    std_logic;
      -- WishBone control and address.
      wb_cyc_i : in    std_logic;
      wb_stb_i : in    std_logic;
      wb_we_i  : in    std_logic;
      wb_adr_i : in    std_logic_vector(PLEN - 1 downto 0);
      wb_sel_i : in    std_logic_vector(XLEN / 8 - 1 downto 0);
      wb_cti_i : in    std_logic_vector(2 downto 0);
      wb_bte_i : in    std_logic_vector(1 downto 0);
      -- WishBone data.
      wb_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
      wb_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
      -- WishBone termination and flow control.
      wb_ack_o : out   std_logic;
      wb_err_o : out   std_logic;
      wb_rty_o : out   std_logic_vector(2 downto 0)
    );
  end component;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported BFM width" severity failure;
  hclk <= not hclk after 5 ns;

  -- Use the real target with a small memory so boundary checks are explicit.
  u_target : peripheral_bfm_slave_wb
    generic map (
      XLEN         => XLEN,
      PLEN         => XLEN,
      MEMORY_DEPTH => WORDS
    )
    port map (
      hclk     => hclk,
      hreset_n => hreset_n,
      wb_adr_i => wb_adr_i,
      wb_dat_i => wb_dat_i,
      wb_sel_i => wb_sel_i,
      wb_we_i  => wb_we_i,
      wb_cyc_i => wb_cyc_i,
      wb_stb_i => wb_stb_i,
      wb_cti_i => wb_cti_i,
      wb_bte_i => wb_bte_i,
      wb_dat_o => wb_dat_o,
      wb_ack_o => wb_ack_o,
      wb_err_o => wb_err_o,
      wb_rty_o => wb_rty_o
    );

  -- A missing event cannot leave the simulator waiting indefinitely.
  p_timeout : process
  begin
    wait for 5 us;
    assert false report "Native WB test timeout" severity failure;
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
      -- Keep CYC and STB asserted through the active termination edge.
      wb_cyc_i          <= '1';
      wb_stb_i          <= '1';
      wb_adr_i          <= address;
      wb_dat_i          <= REQUEST.payload;
      wb_sel_i          <= lanes_enabled;
      wb_we_i           <= writing;
      wait until rising_edge(hclk);
      assert wb_ack_o = '0' and wb_err_o = '0' and wb_rty_o = "000"
        report "Early Wishbone termination" severity failure;
      wait until rising_edge(hclk);
      assert wb_ack_o = not REQUEST.rejected and wb_err_o = REQUEST.rejected and wb_rty_o = "000"
        report "Incorrect Wishbone termination" severity failure;
      captured.data     := wb_dat_o;
      captured.rejected := wb_err_o;
      wait until falling_edge(hclk);
      wb_cyc_i          <= '0';
      wb_stb_i          <= '0';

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
      assert wb_ack_o = '0' and wb_err_o = '0' and wb_rty_o = "000" report "WB did not return to idle" severity failure;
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

    -- Withdraw the cycle before its termination edge. Address zero must
    -- retain the old word after the aborted write.
    wait until falling_edge(hclk);
    wb_cyc_i <= '1';
    wb_stb_i <= '1';
    wb_we_i  <= '1';
    wb_adr_i <= (others => '0');
    wb_dat_i <= SECOND_WORD;
    wb_sel_i <= (others => '1');
    wait until rising_edge(hclk);
    wait until falling_edge(hclk);
    wb_cyc_i <= '0';
    wb_stb_i <= '0';
    wait until rising_edge(hclk);
    assert wb_ack_o = '0' and wb_err_o = '0' report "Aborted Wishbone cycle terminated" severity failure;
    transfer((READ_WORD, 0, MERGED_WORD, '0'));
    wait until falling_edge(hclk);
    hreset_n <= '0';
    wait until falling_edge(hclk);
    hreset_n <= '1';
    wait until rising_edge(hclk);
    assert wb_ack_o = '0' and wb_err_o = '0' and wb_rty_o = "000"
      report "Unexpected response after reset" severity failure;
    transfer((READ_WORD, 0, ZERO_WORD, '0'));
    transfer((READ_WORD, WORDS - 1, ZERO_WORD, '0'));

    -- Completion requires the full positive and negative scenario counts.
    assert completed = 13 and readbacks = 8 and errors_seen = 2
      report "Incomplete WB scenarios" severity failure;
    report "BFM NATIVE PASSED WB RV" & positive'image(XLEN) &
           " transfers=" & natural'image(completed) & " reads=" & natural'image(readbacks) &
           " rejected=" & natural'image(errors_seen);
    std.env.finish;
    wait;
  end process p_scenarios;

end architecture test;
