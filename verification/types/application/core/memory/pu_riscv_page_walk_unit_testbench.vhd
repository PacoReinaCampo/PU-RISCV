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
--              PU-RISCV CPU                                                  --
--              Sv32 and Sv39 page table walk checks                          --
--              Type-oriented verification                                    --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library ieee;
  use ieee.std_logic_1164.all;

-- Keep the replay contract local to this testbench and independent of DUT packages.
package pu_riscv_page_walk_unit_testbench_types_pkg is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Coverage counts are indexed by the expected scenario.

  type scenario_t is (TRANSLATED_OK, TRANSLATION_ERROR, MEMORY_ERROR);

  -- Store an independent count for each scenario.

  type coverage_t is array (scenario_t) of natural;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Require the exact replay count in each bin.
  constant TARGETS : coverage_t := (TRANSLATED_OK => 12, TRANSLATION_ERROR => 14, MEMORY_ERROR => 3);

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Retain the width of every sample so comparisons cannot mask truncation.

  subtype sample_bits_t is std_logic_vector(135 downto 0);

  -- Compare the scenario and width as well as the sampled bits.

  type transaction_t is record
    -- Retain the original bit count before zero extension.
    scenario : scenario_t;
    width    : positive range 1 to sample_bits_t'length;
    bits     : sample_bits_t;
  end record;

  -- The scoreboard owns all mutable coverage and outstanding transaction state.

  type scoreboard_t is protected
    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Check a field without advancing the transaction count.
    procedure compare (
      -- Identify the field and the two records to compare.
      constant FIELD_NAME : in string;
      constant EXPECTED   : in transaction_t;
      constant OBSERVED   : in transaction_t
    );
    -- Advance the coverage bin for a verified transaction.
    procedure complete (
      -- Close the active scenario after all field checks.
      constant TAG : in scenario_t
    );
    -- Verify the final counts and reject pending traffic.
    procedure finish;
  end protected scoreboard_t;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Record one vector sample.
  function sample (
    -- Keep the scenario with the payload until comparison.
    tag  : scenario_t;
    data : std_logic_vector
  ) return transaction_t;

end package pu_riscv_page_walk_unit_testbench_types_pkg;

package body pu_riscv_page_walk_unit_testbench_types_pkg is
  -- Serialize access to the private counters and active scenario.

  type scoreboard_t is protected body
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate field comparisons until the current scenario completes.
    variable hits    : coverage_t := (others => 0);
    variable active  : scenario_t := scenario_t'left;
    variable pending : natural    := 0;
    variable checked : natural    := 0;

    -- Sample all fields of one transaction before accepting its completion.
    procedure compare (
      -- Identify the field and the two records to compare.
      constant FIELD_NAME : in string;
      constant EXPECTED   : in transaction_t;
      constant OBSERVED   : in transaction_t
    ) is
    begin
      if pending = 0 then
        active := EXPECTED.scenario;
      end if;
      assert active = EXPECTED.scenario and EXPECTED = OBSERVED and not is_x(OBSERVED.bits)
        report scenario_t'image(active) & " mismatch on " & FIELD_NAME &
               " expected " & to_hstring(EXPECTED.bits) & " observed " & to_hstring(OBSERVED.bits)
        severity failure;
      pending := pending + 1;
    end procedure compare;

    -- Count successful responses once, after all checks including backpressure.
    procedure complete (
      -- Close the active scenario after all field checks.
      constant TAG : in scenario_t
    ) is
    begin
      assert pending > 0 and TAG = active and hits(TAG) < TARGETS(TAG)
        report "Unexpected transaction completion " & scenario_t'image(TAG) severity failure;
      hits(TAG) := hits(TAG) + 1;
      checked   := checked + pending;
      pending   := 0;
    end procedure complete;

    -- Require every bin to reach its exact target before reporting success.
    procedure finish is
    begin
      assert checked > 0 and pending = 0 report "Scoreboard did not drain" severity failure;
      for scenario in scenario_t loop
        assert hits(scenario) = TARGETS(scenario)
          report "Coverage mismatch for " & scenario_t'image(scenario) severity failure;
      end loop;
      report "TYPES bins=" & positive'image(hits'length) & " comparisons=" & natural'image(checked);
    end procedure finish;

  end protected body scoreboard_t;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Preserve every logic state during sampling, including unknowns.
  function sample (
    -- Keep the scenario with the payload until comparison.
    tag  : scenario_t;
    data : std_logic_vector
  ) return transaction_t is
    -- Preserve the data width in the padded sample.
    variable item : transaction_t;
  begin
    item.scenario                       := tag;
    item.width                          := data'length;
    item.bits                           := (others => '0');
    item.bits(data'length - 1 downto 0) := data;
    return item;
  end function sample;

end package body pu_riscv_page_walk_unit_testbench_types_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.pu_riscv_page_walk_unit_testbench_types_pkg.all;

-- Check PTE addresses, protection faults and successful translations for both virtual memory modes.
entity pu_riscv_page_walk_unit_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity pu_riscv_page_walk_unit_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of pu_riscv_page_walk_unit_testbench is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component pu_riscv_page_walk is
    generic (
      -- Select the word and physical address widths and the instruction or data path.
      XLEN        : positive := 64;
      PLEN        : positive := 64;
      INSTRUCTION : natural  := 0
    );
    port (
      -- Synchronous walk controls and active-low reset.
      clk_i   : in    std_logic;
      rst_ni  : in    std_logic;
      clear_i : in    std_logic;
      fence_i : in    std_logic;
      -- Capture the translation context and effective privilege with the request.
      context_i   : in    std_logic_vector(XLEN + 4 downto 0);
      privilege_i : in    std_logic_vector(1 downto 0);
      request_i   : in    std_logic;
      payload_i   : in    std_logic_vector(2 * XLEN + 4 downto 0);
      -- Return the saved transaction with its translation or fault classification.
      valid_o        : out   std_logic;
      payload_o      : out   std_logic_vector(2 * XLEN + 4 downto 0);
      address_o      : out   std_logic_vector(PLEN - 1 downto 0);
      fault_o        : out   std_logic;
      access_error_o : out   std_logic;
      -- Check the page table address before issuing a read on the bus.
      denied_i  : in    std_logic;
      read_o    : out   std_logic;
      pointer_o : out   std_logic_vector(PLEN - 1 downto 0);
      grant_i   : in    std_logic;
      done_i    : in    std_logic;
      error_i   : in    std_logic;
      entry_i   : in    std_logic_vector(XLEN - 1 downto 0)
    );
  end component pu_riscv_page_walk;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Keep address calculations separate from the payload and observed response types.
  -- The virtual address 0x41234567 selects different PTE offsets at each level.

  subtype word_t is std_logic_vector(XLEN - 1 downto 0);

  -- Test vectors use 32-bit physical addresses for both word widths.

  subtype address_t is std_logic_vector(31 downto 0);

  -- The walker replays the original request following translation.

  subtype payload_t is std_logic_vector(2 * XLEN + 4 downto 0);

  -- Order the outcome bits as valid, page fault and access fault.

  subtype status_t is std_logic_vector(2 downto 0);

  -- Keep a separate address for each request path.

  type words_t is array (0 to 1) of word_t;

  -- Keep each original payload available for comparison.

  type payloads_t is array (0 to 1) of payload_t;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Encode the mutually exclusive success, page-fault and access-error outcomes.
  constant TRANSLATED   : status_t := "100";
  constant PAGE_FAULT   : status_t := "010";
  constant ACCESS_ERROR : status_t := "001";

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------
  -- Only protected methods can update the test's transaction counts.
  shared variable scoreboard : scoreboard_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- The driver changes inputs between rising edges and releases active-low reset after initialization.
  signal clk          : std_logic                           := '0';
  signal rstn         : std_logic                           := '0';
  signal clear        : std_logic                           := '0';
  signal fence        : std_logic                           := '0';
  signal vm_context   : std_logic_vector(XLEN + 4 downto 0) := (others => '0');
  signal privilege    : std_logic_vector(1 downto 0)        := "00";
  signal request      : std_logic_vector(1 downto 0)        := "00";
  signal payload      : payload_t                           := (others => '0');
  signal denied       : std_logic                           := '0';
  signal grant        : std_logic                           := '0';
  signal done         : std_logic                           := '0';
  signal bus_error    : std_logic                           := '0';
  signal pte          : word_t                              := (others => '0');
  signal valid        : std_logic_vector(1 downto 0);
  signal fault        : std_logic_vector(1 downto 0);
  signal access_fault : std_logic_vector(1 downto 0);
  signal read_request : std_logic_vector(1 downto 0);
  signal pointer      : words_t;
  signal physical     : words_t;
  signal returned     : payloads_t;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Zero-extend a known address to the selected word size.
  function widen (
    -- Extend the 32-bit test address to the selected word width.
    value : address_t
  ) return word_t is
  begin
    return std_logic_vector(resize(unsigned(value), XLEN));
  end function widen;

begin
  -- Issue one request at a time to the independent instruction and data walkers.
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Exercise both instruction and data requests against the same controlled page table.
  gen_walker : for path in 0 to 1 generate
    -- Bind this request path to its own page table walker.
    u_dut : component pu_riscv_page_walk
      generic map (
        XLEN        => XLEN,
        PLEN        => XLEN,
        INSTRUCTION => path
      )
      port map (
        clk_i          => clk,
        rst_ni         => rstn,
        clear_i        => clear,
        fence_i        => fence,
        context_i      => vm_context,
        privilege_i    => privilege,
        request_i      => request(path),
        payload_i      => payload,
        valid_o        => valid(path),
        payload_o      => returned(path),
        address_o      => physical(path),
        fault_o        => fault(path),
        access_error_o => access_fault(path),
        denied_i       => denied,
        read_o         => read_request(path),
        pointer_o      => pointer(path),
        grant_i        => grant,
        done_i         => done,
        error_i        => bus_error,
        entry_i        => pte
      );

  end generate gen_walker;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Check the response of each independent vector before issuing the next.
  p_test : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Count completed checks, excluding reset and idle periods.
    variable samples          : natural := 0;
    variable fetch            : natural range 0 to 1;
    variable original         : payload_t;
    variable root_pte         : address_t;
    variable root_translation : address_t;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Advance the clock for a full cycle and allow registered responses to settle.
    procedure tick is
    begin
      wait for 4 ns;
      clk <= '1';
      wait for 5 ns;
      clk <= '0';
      wait for 1 ns;
    end procedure tick;

    -- Keep previous cached mappings out of each independent scenario.
    procedure start_walk (
      -- The caller supplies reference values independently of the DUT.
      constant INSTRUCTION_PATH : in natural;
      constant MODE             : in std_logic_vector(1 downto 0);
      constant CONTROLS         : in std_logic_vector(4 downto 0);
      constant STORE            : in std_logic
    ) is
    begin
      fence          <= '1';
      tick;
      fence          <= '0';
      fetch          := INSTRUCTION_PATH;
      privilege      <= MODE;
      vm_context     <= '1' & (XLEN - 2 downto 1 => '0') & '1' & CONTROLS;
      original       := widen(X"41234567") & "1010" & STORE & widen(X"12345678");
      payload        <= original;
      request(fetch) <= '1';
      wait for 1 ns;
    end procedure start_walk;

    -- Change the live payload after acceptance to check the replay register.
    -- Sample a new request before servicing page table reads.
    procedure accept_walk is
    begin
      assert valid = "00" and fault = "00" and access_fault = "00" report "Early translation" severity failure;
      tick;
      request <= "00";
      payload <= (others => '0');
      wait for 1 ns;
    end procedure accept_walk;

    -- Check the next PTE read request before returning data.
    procedure check_read (
      -- Compute the expected PTE address independently of the walker.
      constant EXPECTED : in address_t
    ) is
    begin
      assert read_request(fetch) = '1' and read_request(1 - fetch) = '0' and pointer(fetch) = widen(EXPECTED) and
             valid = "00" and fault = "00" and access_fault = "00"
        report "Walk " & natural'image(samples) & " PTE address " & to_hstring(pointer(fetch)) &
               " expected " & to_hstring(EXPECTED) severity failure;
    end procedure check_read;

    -- Insert stalls before grant and before data, with no premature completion.
    procedure respond (
      -- The caller supplies reference values independently of the DUT.
      constant EXPECTED : in address_t;
      constant ENTRY    : in address_t;
      constant FAILED   : in std_logic
    ) is
    begin
      check_read(EXPECTED);
      tick;
      check_read(EXPECTED);
      grant     <= '1';
      tick;
      grant     <= '0';
      tick;
      assert valid = "00" and fault = "00" and access_fault = "00" and read_request = "00"
        report "Response before data" severity failure;
      pte       <= widen(ENTRY);
      done      <= not FAILED;
      bus_error <= FAILED;
      tick;
      done      <= '0';
      bus_error <= '0';
      pte       <= (others => '0');
    end procedure respond;

    -- Distinguish translation failure from protection or bus errors on a PTE.
    procedure expect_result (
      -- The caller supplies reference values independently of the DUT.
      constant OUTCOME  : in status_t;
      constant EXPECTED : in address_t
    ) is
      -- Select the coverage bin from the stimulus.
      variable tag : scenario_t;
    begin
      case OUTCOME is
        when TRANSLATED => tag := TRANSLATED_OK;
        when PAGE_FAULT => tag := TRANSLATION_ERROR;
        when ACCESS_ERROR => tag := MEMORY_ERROR;
        when others =>
          assert false report "Illegal replay status" severity failure;
      end case;
      wait for 1 ns;
      scoreboard.compare("status and replayed payload",
                         sample(tag, OUTCOME & original),
                         sample(tag, valid(fetch) & fault(fetch) & access_fault(fetch) & returned(fetch)));
      assert (valid(fetch) & fault(fetch) & access_fault(fetch)) = OUTCOME and
             valid(1 - fetch) = '0' and fault(1 - fetch) = '0' and access_fault(1 - fetch) = '0' and
             read_request = "00" and returned(fetch) = original
        report "Walk " & natural'image(samples) & " status or payload mismatch" severity failure;
      if OUTCOME = TRANSLATED then
        scoreboard.compare("physical address", sample(tag, widen(EXPECTED)), sample(tag, physical(fetch)));
        assert physical(fetch) = widen(EXPECTED)
          report "Walk " & natural'image(samples) & " address " & to_hstring(physical(fetch)) &
                 " expected " & to_hstring(EXPECTED) severity failure;
      end if;
      request <= "00";
      tick;
      assert valid = "00" and fault = "00" and access_fault = "00" and read_request = "00"
        report "Duplicate response" severity failure;
      scoreboard.complete(tag);
      samples := samples + 1;
    end procedure expect_result;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    assert XLEN = 32 or XLEN = 64 report "Invalid XLEN" severity failure;
    if XLEN = 32 then
      root_pte         := X"00001410";
      root_translation := X"80234567";
    else
      root_pte         := X"00001008";
      root_translation := X"81234567";
    end if;
    tick;
    rstn <= '1';
    assert valid = "00" and fault = "00" and access_fault = "00" and read_request = "00"
      report "Walker reset" severity failure;

    -- Traverse all levels to a 4 KiB leaf.
    start_walk(0, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"00000801", '0');
    if XLEN = 32 then
      respond(X"000028D0", X"08D15843", '0');
    else
      respond(X"00002048", X"00000C01", '0');
      respond(X"000031A0", X"08D15843", '0');
    end if;
    expect_result(TRANSLATED, X"23456567");

    -- Check an intermediate Sv39 superpage or the matching Sv32 root leaf.
    start_walk(0, "01", "00000", '0');
    accept_walk;
    if XLEN = 64 then
      respond(root_pte, X"00000801", '0');
      respond(X"00002048", X"20000043", '0');
      expect_result(TRANSLATED, X"80034567");
    else
      respond(root_pte, X"20000043", '0');
      expect_result(TRANSLATED, root_translation);
    end if;

    -- Aligned superpage.
    start_walk(0, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"20000043", '0');
    expect_result(TRANSLATED, root_translation);

    -- Misaligned superpage.
    start_walk(0, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"20000443", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- Accessed bit clear.
    start_walk(0, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"20000003", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- Write with dirty bit clear.
    start_walk(0, "01", "00000", '1');
    accept_walk;
    respond(root_pte, X"20000047", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- Write with A and D set.
    start_walk(0, "01", "00000", '1');
    accept_walk;
    respond(root_pte, X"200000C7", '0');
    expect_result(TRANSLATED, root_translation);

    -- Read of execute-only page without MXR.
    start_walk(0, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"20000049", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- Read of execute-only page with MXR.
    start_walk(0, "01", "00001", '0');
    accept_walk;
    respond(root_pte, X"20000049", '0');
    expect_result(TRANSLATED, root_translation);

    -- Supervisor reading user memory with SUM clear.
    start_walk(0, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"20000053", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- Supervisor reading user memory with SUM set.
    start_walk(0, "01", "00010", '0');
    accept_walk;
    respond(root_pte, X"20000053", '0');
    expect_result(TRANSLATED, root_translation);

    -- Supervisor cannot execute user memory even with SUM.
    start_walk(1, "01", "00010", '0');
    accept_walk;
    respond(root_pte, X"20000059", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- User cannot read supervisor memory.
    start_walk(0, "00", "00000", '0');
    accept_walk;
    respond(root_pte, X"20000043", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- User instruction fetch.
    start_walk(1, "00", "00000", '0');
    accept_walk;
    respond(root_pte, X"20000059", '0');
    expect_result(TRANSLATED, root_translation);

    -- Read permission alone does not permit instruction fetch.
    start_walk(1, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"20000043", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- MPRV with MPP=S translates M-mode loads.
    start_walk(0, "11", "10100", '0');
    accept_walk;
    respond(root_pte, X"20000043", '0');
    expect_result(TRANSLATED, root_translation);

    -- MPRV with MPP=U enforces U permission.
    start_walk(0, "11", "10000", '0');
    accept_walk;
    respond(root_pte, X"20000043", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- MPRV never affects instruction fetch.
    start_walk(1, "11", "10000", '0');
    expect_result(TRANSLATED, X"41234567");

    -- M-mode ignores translation without MPRV.
    start_walk(0, "11", "00000", '0');
    expect_result(TRANSLATED, X"41234567");

    -- Reserved write-only PTE.
    start_walk(0, "01", "00000", '1');
    accept_walk;
    respond(root_pte, X"200000C5", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- Invalid PTE.
    start_walk(0, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"20000000", '0');
    expect_result(PAGE_FAULT, X"00000000");

    -- PMP or PMA denied the root PTE read.
    start_walk(0, "01", "00000", '0');
    accept_walk;
    check_read(root_pte);
    denied <= '1';
    tick;
    denied <= '0';
    expect_result(ACCESS_ERROR, X"00000000");

    -- Instruction PTE read denied by protection checks.
    start_walk(1, "01", "00000", '0');
    accept_walk;
    check_read(root_pte);
    denied <= '1';
    tick;
    denied <= '0';
    expect_result(ACCESS_ERROR, X"00000000");

    -- Bus fault after PTE grant.
    start_walk(0, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"00000000", '1');
    expect_result(ACCESS_ERROR, X"00000000");

    -- A replacement request must wait until the cancelled read drains. The
    -- discarded response alternates between a bus error and a successful PTE.
    for path in 0 to 1 loop
      start_walk(path, "01", "00000", '0');
      accept_walk;
      check_read(root_pte);
      grant         <= '1';
      tick;
      grant         <= '0';
      clear         <= '1';
      tick;
      clear         <= '0';
      original      := widen(X"41234A18") & "0101" & '0' & widen(X"76543210");
      payload       <= original;
      request(path) <= '1';
      tick;
      request       <= "00";
      payload       <= (others => '0');
      for delay_cycle in 1 to 3 loop
        assert valid = "00" and fault = "00" and access_fault = "00" and read_request = "00"
          report "Replacement read escaped before cancelled response" severity failure;
        tick;
      end loop;
      if path = 0 then
        bus_error <= '1';
      else
        pte  <= widen(X"20000049");
        done <= '1';
      end if;
      tick;
      bus_error <= '0';
      done      <= '0';
      pte       <= (others => '0');
      check_read(root_pte);
      respond(root_pte, X"00000000", '0');
      expect_result(PAGE_FAULT, X"00000000");
    end loop;
    -- Traverse every level of an executable mapping. On a hit the page offset
    -- must belong to the new fetch, not the payload retained by the walker.
    start_walk(1, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"00000801", '0');
    if XLEN = 32 then
      respond(X"000028D0", X"08D15849", '0');
    else
      respond(X"00002048", X"00000C01", '0');
      respond(X"000031A0", X"08D15849", '0');
    end if;
    expect_result(TRANSLATED, X"23456567");
    original   := widen(X"41234FFC") & "0010" & '0' & widen(X"76543210");
    payload    <= original;
    request(1) <= '1';
    expect_result(TRANSLATED, X"23456FFC");

    -- Flush the cached permission, then reject a replacement non-executable leaf.
    start_walk(1, "01", "00000", '0');
    accept_walk;
    respond(root_pte, X"20000043", '0');
    expect_result(PAGE_FAULT, X"00000000");

    assert samples = 29 report "Incomplete page_walk sequence" severity failure;
    scoreboard.finish;
    report "TYPES page_walk XLEN=" & positive'image(XLEN) & " checks=" & natural'image(samples);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_test;

  -- Abort if a handshake or a result never arrives.
  p_timeout : process
  begin
    wait for 100 us;
    assert false report "page_walk timeout" severity failure;
  end process p_timeout;

end architecture test;
