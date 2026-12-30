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
--              VHDL types / AXI4                                             --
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

-- Exercise the native AXI4 target without a processor or a program image.
entity pu_riscv_bfm_native_axi4 is
  generic (
    -- Width in bits of each address and data word.
    XLEN : positive := 32
  );
end entity pu_riscv_bfm_native_axi4;

-- Exercise the AXI4 target through reset, normal transfers and rejected addresses.
architecture test of pu_riscv_bfm_native_axi4 is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Byte addresses cover the first word, last word and first invalid word.
  constant LANES : positive := XLEN / 8;
  constant WORDS : positive := 16;

  -- Three-bit transfer size for four or eight bytes.
  constant WORD_SIZE : std_logic_vector(2 downto 0) := std_logic_vector(to_unsigned(1 + XLEN / 32, 3));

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
  signal hreset_n       : std_logic                               := '0';
  signal hclk           : std_logic                               := '0';
  signal axi4_aw_id     : std_logic_vector(10 - 1 downto 0)       := (others => '0');
  signal axi4_aw_addr   : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal axi4_aw_len    : std_logic_vector(7 downto 0)            := (others => '0');
  signal axi4_aw_size   : std_logic_vector(2 downto 0)            := (others => '0');
  signal axi4_aw_burst  : std_logic_vector(1 downto 0)            := (others => '0');
  signal axi4_aw_lock   : std_logic                               := '0';
  signal axi4_aw_cache  : std_logic_vector(3 downto 0)            := (others => '0');
  signal axi4_aw_prot   : std_logic_vector(2 downto 0)            := (others => '0');
  signal axi4_aw_qos    : std_logic_vector(3 downto 0)            := (others => '0');
  signal axi4_aw_region : std_logic_vector(3 downto 0)            := (others => '0');
  signal axi4_aw_user   : std_logic_vector(10 - 1 downto 0)       := (others => '0');
  signal axi4_aw_valid  : std_logic                               := '0';
  signal axi4_aw_ready  : std_logic;
  signal axi4_w_data    : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal axi4_w_strb    : std_logic_vector(XLEN / 8 - 1 downto 0) := (others => '0');
  signal axi4_w_last    : std_logic                               := '0';
  signal axi4_w_user    : std_logic_vector(10 - 1 downto 0)       := (others => '0');
  signal axi4_w_valid   : std_logic                               := '0';
  signal axi4_w_ready   : std_logic;
  signal axi4_b_id      : std_logic_vector(10 - 1 downto 0);
  signal axi4_b_resp    : std_logic_vector(1 downto 0);
  signal axi4_b_user    : std_logic_vector(10 - 1 downto 0);
  signal axi4_b_valid   : std_logic;
  signal axi4_b_ready   : std_logic                               := '0';
  signal axi4_ar_id     : std_logic_vector(10 - 1 downto 0)       := (others => '0');
  signal axi4_ar_addr   : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal axi4_ar_len    : std_logic_vector(7 downto 0)            := (others => '0');
  signal axi4_ar_size   : std_logic_vector(2 downto 0)            := (others => '0');
  signal axi4_ar_burst  : std_logic_vector(1 downto 0)            := (others => '0');
  signal axi4_ar_lock   : std_logic                               := '0';
  signal axi4_ar_cache  : std_logic_vector(3 downto 0)            := (others => '0');
  signal axi4_ar_prot   : std_logic_vector(2 downto 0)            := (others => '0');
  signal axi4_ar_qos    : std_logic_vector(3 downto 0)            := (others => '0');
  signal axi4_ar_region : std_logic_vector(3 downto 0)            := (others => '0');
  signal axi4_ar_user   : std_logic_vector(10 - 1 downto 0)       := (others => '0');
  signal axi4_ar_valid  : std_logic                               := '0';
  signal axi4_ar_ready  : std_logic;
  signal axi4_r_id      : std_logic_vector(10 - 1 downto 0);
  signal axi4_r_data    : std_logic_vector(XLEN - 1 downto 0);
  signal axi4_r_resp    : std_logic_vector(1 downto 0);
  signal axi4_r_last    : std_logic;
  signal axi4_r_user    : std_logic_vector(10 - 1 downto 0);
  signal axi4_r_valid   : std_logic;
  signal axi4_r_ready   : std_logic                               := '0';

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the responder from either the VHDL or the SystemVerilog RTL library.
  component peripheral_bfm_slave_axi4 is
    generic (
      -- Data width, address width and AXI sideband dimensions.
      XLEN           : positive := 64;
      PLEN           : positive := 64;
      MEMORY_DEPTH   : positive := 256;
      AXI_ID_WIDTH   : positive := 10;
      AXI_USER_WIDTH : positive := 10
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk     : in    std_logic;
      hreset_n : in    std_logic;
      -- AXI4 write address.
      axi4_aw_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_aw_addr   : in    std_logic_vector(PLEN - 1 downto 0);
      axi4_aw_len    : in    std_logic_vector(7 downto 0);
      axi4_aw_size   : in    std_logic_vector(2 downto 0);
      axi4_aw_burst  : in    std_logic_vector(1 downto 0);
      axi4_aw_lock   : in    std_logic;
      axi4_aw_cache  : in    std_logic_vector(3 downto 0);
      axi4_aw_prot   : in    std_logic_vector(2 downto 0);
      axi4_aw_qos    : in    std_logic_vector(3 downto 0);
      axi4_aw_region : in    std_logic_vector(3 downto 0);
      axi4_aw_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_aw_valid  : in    std_logic;
      axi4_aw_ready  : out   std_logic;
      -- AXI4 write data.
      axi4_w_data  : in    std_logic_vector(XLEN - 1 downto 0);
      axi4_w_strb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
      axi4_w_last  : in    std_logic;
      axi4_w_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_w_valid : in    std_logic;
      axi4_w_ready : out   std_logic;
      -- AXI4 write response.
      axi4_b_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_b_resp  : out   std_logic_vector(1 downto 0);
      axi4_b_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_b_valid : out   std_logic;
      axi4_b_ready : in    std_logic;
      -- AXI4 read address.
      axi4_ar_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_ar_addr   : in    std_logic_vector(PLEN - 1 downto 0);
      axi4_ar_len    : in    std_logic_vector(7 downto 0);
      axi4_ar_size   : in    std_logic_vector(2 downto 0);
      axi4_ar_burst  : in    std_logic_vector(1 downto 0);
      axi4_ar_lock   : in    std_logic;
      axi4_ar_cache  : in    std_logic_vector(3 downto 0);
      axi4_ar_prot   : in    std_logic_vector(2 downto 0);
      axi4_ar_qos    : in    std_logic_vector(3 downto 0);
      axi4_ar_region : in    std_logic_vector(3 downto 0);
      axi4_ar_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_ar_valid  : in    std_logic;
      axi4_ar_ready  : out   std_logic;
      -- AXI4 read data.
      axi4_r_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_r_data  : out   std_logic_vector(XLEN - 1 downto 0);
      axi4_r_resp  : out   std_logic_vector(1 downto 0);
      axi4_r_last  : out   std_logic;
      axi4_r_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_r_valid : out   std_logic;
      axi4_r_ready : in    std_logic
    );
  end component;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported BFM width" severity failure;
  hclk <= not hclk after 5 ns;

  -- Use the real target with a small memory so boundary checks are explicit.
  u_target : peripheral_bfm_slave_axi4
    generic map (
      XLEN         => XLEN,
      PLEN         => XLEN,
      MEMORY_DEPTH => WORDS
    )
    port map (
      hreset_n       => hreset_n,
      hclk           => hclk,
      axi4_aw_id     => axi4_aw_id,
      axi4_aw_addr   => axi4_aw_addr,
      axi4_aw_len    => axi4_aw_len,
      axi4_aw_size   => axi4_aw_size,
      axi4_aw_burst  => axi4_aw_burst,
      axi4_aw_lock   => axi4_aw_lock,
      axi4_aw_cache  => axi4_aw_cache,
      axi4_aw_prot   => axi4_aw_prot,
      axi4_aw_qos    => axi4_aw_qos,
      axi4_aw_region => axi4_aw_region,
      axi4_aw_user   => axi4_aw_user,
      axi4_aw_valid  => axi4_aw_valid,
      axi4_aw_ready  => axi4_aw_ready,
      axi4_ar_id     => axi4_ar_id,
      axi4_ar_addr   => axi4_ar_addr,
      axi4_ar_len    => axi4_ar_len,
      axi4_ar_size   => axi4_ar_size,
      axi4_ar_burst  => axi4_ar_burst,
      axi4_ar_lock   => axi4_ar_lock,
      axi4_ar_cache  => axi4_ar_cache,
      axi4_ar_prot   => axi4_ar_prot,
      axi4_ar_qos    => axi4_ar_qos,
      axi4_ar_region => axi4_ar_region,
      axi4_ar_user   => axi4_ar_user,
      axi4_ar_valid  => axi4_ar_valid,
      axi4_ar_ready  => axi4_ar_ready,
      axi4_w_data    => axi4_w_data,
      axi4_w_strb    => axi4_w_strb,
      axi4_w_last    => axi4_w_last,
      axi4_w_user    => axi4_w_user,
      axi4_w_valid   => axi4_w_valid,
      axi4_w_ready   => axi4_w_ready,
      axi4_r_id      => axi4_r_id,
      axi4_r_data    => axi4_r_data,
      axi4_r_resp    => axi4_r_resp,
      axi4_r_last    => axi4_r_last,
      axi4_r_user    => axi4_r_user,
      axi4_r_valid   => axi4_r_valid,
      axi4_r_ready   => axi4_r_ready,
      axi4_b_id      => axi4_b_id,
      axi4_b_resp    => axi4_b_resp,
      axi4_b_user    => axi4_b_user,
      axi4_b_valid   => axi4_b_valid,
      axi4_b_ready   => axi4_b_ready
    );

  -- A missing event cannot leave the simulator waiting indefinitely.
  p_timeout : process
  begin
    wait for 5 us;
    assert false report "Native AXI4 test timeout" severity failure;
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
      variable address : word_t;
      -- Distinguish a stale response from the current transaction.
      variable tag           : std_logic_vector(9 downto 0);
      variable status        : std_logic_vector(1 downto 0);
      variable lanes_enabled : std_logic_vector(LANES - 1 downto 0) := (others => '1');
      -- The data field is only compared on successful reads.
      variable captured : response_t := (ZERO_WORD, 'X');
    begin
      -- Compute transaction fields on each call, before driving the bus.
      address := std_logic_vector(to_unsigned(REQUEST.index_word * LANES, XLEN));
      tag     := std_logic_vector(to_unsigned(completed + 1, 10));
      status  := REQUEST.rejected & REQUEST.rejected;
      if REQUEST.action = WRITE_LANE then
        lanes_enabled    := (others => '0');
        lanes_enabled(1) := '1';
      end if;
      wait until falling_edge(hclk);
      -- Verify both channel orders without relying on simultaneous AW/W.
      if REQUEST.action /= READ_WORD then
        axi4_aw_addr  <= address;
        axi4_aw_id    <= tag;
        axi4_aw_size  <= WORD_SIZE;
        axi4_aw_burst <= "01";
        axi4_w_data   <= REQUEST.payload;
        axi4_w_strb   <= lanes_enabled;
        axi4_w_last   <= '1';
        for phase in 1 to 2 loop
          if (REQUEST.action = WRITE_LANE) = (phase = 1) then
            axi4_w_valid <= '1';
            wait until rising_edge(hclk);
            assert axi4_w_ready = '1' report "AXI W not accepted" severity failure;
            wait until falling_edge(hclk);
            axi4_w_valid <= '0';
            axi4_w_data  <= not REQUEST.payload;
          else
            axi4_aw_valid <= '1';
            wait until rising_edge(hclk);
            assert axi4_aw_ready = '1' report "AXI AW not accepted" severity failure;
            wait until falling_edge(hclk);
            axi4_aw_valid <= '0';
            axi4_aw_addr  <= (others => '1');
            axi4_aw_id    <= not tag;
          end if;
          assert axi4_b_valid = '0' report "Premature AXI B response" severity failure;
        end loop;
        wait until rising_edge(hclk);
        for stall in 1 to 3 loop
          wait until rising_edge(hclk);
          assert axi4_b_valid = '1' and axi4_b_id = tag and axi4_r_valid = '0'
            report "Missing or misrouted AXI B response" severity failure;
          captured.rejected := axi4_b_resp(1);
          assert axi4_b_resp = status report "Incorrect AXI BRESP" severity failure;
          wait until falling_edge(hclk);
          if stall = 2 then
            axi4_b_ready <= '1';
          end if;
        end loop;
        axi4_b_ready <= '0';
      else
        axi4_ar_addr  <= address;
        axi4_ar_id    <= tag;
        axi4_ar_size  <= WORD_SIZE;
        axi4_ar_burst <= "01";
        axi4_ar_valid <= '1';
        wait until rising_edge(hclk);
        assert axi4_ar_ready = '1' report "AXI AR not accepted" severity failure;
        wait until falling_edge(hclk);
        axi4_ar_valid <= '0';
        axi4_ar_addr  <= (others => '1');
        axi4_ar_id    <= not tag;
        for stall in 1 to 3 loop
          wait until rising_edge(hclk);
          assert axi4_r_valid = '1' and axi4_r_id = tag and axi4_r_last = '1' and axi4_b_valid = '0'
            report "Missing or misrouted AXI R response" severity failure;
          assert axi4_r_resp = status report "Incorrect AXI RRESP" severity failure;
          if stall > 1 then
            assert axi4_r_data = captured.data report "AXI RDATA changed while stalled" severity failure;
          end if;
          captured.data     := axi4_r_data;
          captured.rejected := axi4_r_resp(1);
          wait until falling_edge(hclk);
          if stall = 2 then
            axi4_r_ready <= '1';
          end if;
        end loop;
        axi4_r_ready <= '0';
      end if;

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
      assert axi4_r_valid = '0' and axi4_b_valid = '0' report "AXI4 did not return to idle" severity failure;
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

    -- Reset cancels an unpaired write address.
    wait until falling_edge(hclk);
    axi4_aw_addr  <= (others => '0');
    axi4_aw_valid <= '1';
    wait until rising_edge(hclk);
    assert axi4_aw_ready = '1' report "AXI address not accepted before reset" severity failure;
    wait until falling_edge(hclk);
    axi4_aw_valid <= '0';
    hreset_n      <= '0';
    wait until falling_edge(hclk);
    hreset_n      <= '1';
    wait until rising_edge(hclk);
    assert axi4_r_valid = '0' and axi4_b_valid = '0' report "Unexpected response after reset" severity failure;
    transfer((READ_WORD, 0, ZERO_WORD, '0'));
    transfer((READ_WORD, WORDS - 1, ZERO_WORD, '0'));

    -- Completion requires the full positive and negative scenario counts.
    assert completed = 12 and readbacks = 7 and errors_seen = 2
      report "Incomplete AXI4 scenarios" severity failure;
    report "BFM NATIVE PASSED AXI4 RV" & positive'image(XLEN) &
           " transfers=" & natural'image(completed) & " reads=" & natural'image(readbacks) &
           " rejected=" & natural'image(errors_seen);
    std.env.finish;
    wait;
  end process p_scenarios;

end architecture test;
