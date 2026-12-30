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
--              AHB to APB bridge support                                     --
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
package riscv_ahb2apb_testbench_types_pkg is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Coverage counts are indexed by the expected scenario.

  type scenario_t is (READ_OK, WRITE_OK, WRITE_BYTE, READ_ERROR, WRITE_ERROR);

  -- Store an independent count for each scenario.

  type coverage_t is array (scenario_t) of natural;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Require the exact replay count in each bin.
  constant TARGETS : coverage_t := (READ_OK => 1, WRITE_OK => 1, WRITE_BYTE => 1, READ_ERROR => 1, WRITE_ERROR => 1);

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Supply the direction, injected response and top-byte selection from the replay.

  type request_t is record
    -- Select transfer direction, fault injection and lane coverage.
    write_en : std_logic;
    failed   : std_logic;
    partial  : std_logic;
  end record;

  -- Index each request by its expected coverage bin.

  type replay_t is array (scenario_t) of request_t;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Exercise full, partial and failing transfers.
  constant REPLAY : replay_t := (READ_OK => ('0', '0', '0'), WRITE_OK => ('1', '0', '0'), WRITE_BYTE => ('1', '0', '1'), READ_ERROR => ('0', '1', '0'), WRITE_ERROR => ('1', '1', '0'));

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Retain the width of every sample so comparisons cannot mask truncation.

  subtype sample_bits_t is std_logic_vector(63 downto 0);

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
  -- Record one scalar sample.
  function sample (
    -- Keep the scenario with the payload until comparison.
    tag  : scenario_t;
    data : std_logic
  ) return transaction_t;

end package riscv_ahb2apb_testbench_types_pkg;

package body riscv_ahb2apb_testbench_types_pkg is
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
      --------------------------------------------------------------------------
      -- Body
      --------------------------------------------------------------------------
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

  -- Convert a scalar observation to a single-bit vector.
  function sample (
    -- Keep the scenario with the payload until comparison.
    tag  : scenario_t;
    data : std_logic
  ) return transaction_t is
  begin
    return sample(tag, std_logic_vector'(0 => data));
  end function sample;

end package body riscv_ahb2apb_testbench_types_pkg;
