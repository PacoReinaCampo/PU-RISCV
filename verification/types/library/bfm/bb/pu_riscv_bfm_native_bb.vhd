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
--              VHDL types / BackBone                                         --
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

-- Exercise the native BB target without a processor or a program image.
entity pu_riscv_bfm_native_bb is
  generic (
    -- Width in bits of each address and data word.
    XLEN : positive := 32
  );
end entity pu_riscv_bfm_native_bb;

-- Exercise the BB target through reset, normal transfers and rejected addresses.
architecture test of pu_riscv_bfm_native_bb is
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
  signal hclk      : std_logic                               := '0';
  signal hreset_n  : std_logic                               := '0';
  signal req_valid : std_logic                               := '0';
  signal req_ready : std_logic;
  signal req_write : std_logic                               := '0';
  signal req_addr  : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal req_wdata : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal req_strb  : std_logic_vector(XLEN / 8 - 1 downto 0) := (others => '0');
  signal rsp_valid : std_logic;
  signal rsp_ready : std_logic                               := '0';
  signal rsp_rdata : std_logic_vector(XLEN - 1 downto 0);
  signal rsp_error : std_logic;

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the responder from either the VHDL or the SystemVerilog RTL library.
  component peripheral_bfm_slave_bb is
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
      rsp_error : out   std_logic
    );
  end component;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported BFM width" severity failure;
  hclk <= not hclk after 5 ns;

  -- Use the real target with a small memory so boundary checks are explicit.
  u_target : peripheral_bfm_slave_bb
    generic map (
      XLEN         => XLEN,
      PLEN         => XLEN,
      MEMORY_DEPTH => WORDS
    )
    port map (
      hclk      => hclk,
      hreset_n  => hreset_n,
      req_valid => req_valid,
      rsp_ready => rsp_ready,
      req_addr  => req_addr,
      rsp_valid => rsp_valid,
      req_write => req_write,
      req_strb  => req_strb,
      req_wdata => req_wdata,
      rsp_rdata => rsp_rdata,
      req_ready => req_ready,
      rsp_error => rsp_error
    );

  -- A missing event cannot leave the simulator waiting indefinitely.
  p_timeout : process
  begin
    wait for 5 us;
    assert false report "Native BB test timeout" severity failure;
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
      -- The single-outstanding endpoint holds the response through two stalls.
      req_valid <= '1';
      req_addr  <= address;
      req_write <= writing;
      req_wdata <= REQUEST.payload;
      req_strb  <= lanes_enabled;
      wait until rising_edge(hclk);
      assert req_ready = '1' and rsp_valid = '0' report "BackBone request not accepted" severity failure;
      wait until falling_edge(hclk);
      req_valid <= '0';
      req_addr  <= (others => '1');
      req_wdata <= not REQUEST.payload;
      for stall in 1 to 3 loop
        wait until rising_edge(hclk);
        assert rsp_valid = '1' and req_ready = '0' and rsp_error = REQUEST.rejected
          report "BackBone lost a pending response" severity failure;
        if stall > 1 then
          assert rsp_rdata = captured.data report "BackBone data changed while stalled" severity failure;
        end if;
        captured.data     := rsp_rdata;
        captured.rejected := rsp_error;
        wait until falling_edge(hclk);
        if stall = 2 then
          rsp_ready <= '1';
        end if;
      end loop;
      rsp_ready <= '0';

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
      assert rsp_valid = '0' and req_ready = '1' report "BB did not return to idle" severity failure;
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

    -- Interrupt an accepted request while the sink is still stalled.
    wait until falling_edge(hclk);
    req_valid <= '1';
    req_write <= '0';
    req_addr  <= (others => '0');
    wait until rising_edge(hclk);
    wait until falling_edge(hclk);
    assert rsp_valid = '1' report "Missing BackBone response before reset" severity failure;
    req_valid <= '0';
    hreset_n  <= '0';
    wait until falling_edge(hclk);
    hreset_n  <= '1';
    wait until rising_edge(hclk);
    assert rsp_valid = '0' and req_ready = '1' report "Unexpected response after reset" severity failure;
    transfer((READ_WORD, 0, ZERO_WORD, '0'));
    transfer((READ_WORD, WORDS - 1, ZERO_WORD, '0'));

    -- Completion requires the full positive and negative scenario counts.
    assert completed = 12 and readbacks = 7 and errors_seen = 2
      report "Incomplete BB scenarios" severity failure;
    report "BFM NATIVE PASSED BB RV" & positive'image(XLEN) &
           " transfers=" & natural'image(completed) & " reads=" & natural'image(readbacks) &
           " rejected=" & natural'image(errors_seen);
    std.env.finish;
    wait;
  end process p_scenarios;

end architecture test;
