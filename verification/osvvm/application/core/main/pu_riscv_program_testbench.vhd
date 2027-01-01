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
--              Program execution testbench                                   --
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
  use work.pu_riscv_program_pkg.all;

-- Execute a program through the public CORE ports and verify the host store.
entity pu_riscv_program_testbench is
  generic (
    -- Processor configuration and local memory response timing.
    XLEN             : positive := 32;
    MULT_LATENCY     : natural  := 1;
    ICACHE_SIZE      : natural  := 4;
    DCACHE_SIZE      : natural  := 4;
    WRITEBUFFER_SIZE : natural  := 0;
    WRAPPER          : boolean  := false;
    MEM_LATENCY      : natural  := 1;
    HEX_FILE         : string   := "test.hex";
    TOHOST_OFFSET    : natural  := 4096;
    MAX_CYCLES       : positive := 1000000;
    -- Cycle numbers start at one after reset. Zero disables each injection.
    FETCH_BITS  : positive := 32;
    P12_NMI_AT  : natural  := 0;
    P12_HALT_AT : natural  := 0;
    P12_IF_PAGE : natural  := 0;
    -- Check the directed wrap, recovery and memory side-effect sequence.
    P1_CHECK : natural range 0 to 1 := 0
  );
end entity pu_riscv_program_testbench;

-- Keep the instruction and data interfaces coherent through one RAM owner.
architecture test of pu_riscv_program_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Translate the linked host offset to its absolute address.
  constant TOHOST : unsigned(XLEN - 1 downto 0) := resize(RESET_PC, XLEN) + TOHOST_OFFSET;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Transfers and observations retain the complete architectural data width.

  subtype word_t is std_logic_vector(XLEN - 1 downto 0);

  -- Use one write enable bit for each byte of a word.

  subtype mask_t is std_logic_vector(XLEN / 8 - 1 downto 0);

  -- Buffer outstanding requests across independent bus phases.

  type transaction_t is record
    -- Request state, payload and delay counters held until completion.
    pending     : boolean;
    writing     : boolean;
    got_address : boolean;
    got_data    : boolean;
    address     : word_t;
    data        : word_t;
    mask        : mask_t;
    size        : std_logic_vector(2 downto 0);
    delay       : natural;
    write_delay : natural;
  end record transaction_t;

  -- Track program progress and the value reported to the host.

  type observation_t is record
    -- Count accepted accesses and retain the terminal software result.
    fetches : natural;
    stores  : natural;
    done    : boolean;
    status  : std_logic_vector(31 downto 0);
  end record observation_t;

  -- Delay pending transactions by the configured number of cycles.

  type queue_t is array (0 to MEM_LATENCY) of transaction_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Public processor connections.
  signal ext_nmi              : std_logic                                      := '0';
  signal dbg_stall            : std_logic                                      := '0';
  signal dbg_strb             : std_logic                                      := '0';
  signal dbg_ack              : std_logic;
  signal debug_done           : std_logic                                      := '0';
  signal rstn                 : std_logic                                      := '0';
  signal clk                  : std_logic                                      := '0';
  signal if_stall_nxt_pc      : std_logic                                      := '1';
  signal if_nxt_pc            : std_logic_vector(XLEN - 1 downto 0);
  signal if_stall             : std_logic;
  signal if_flush             : std_logic;
  signal if_parcel            : std_logic_vector(FETCH_BITS - 1 downto 0)      := (others => '0');
  signal if_parcel_pc         : std_logic_vector(XLEN - 1 downto 0)            := (others => '0');
  signal if_parcel_valid      : std_logic_vector(FETCH_BITS / 16 - 1 downto 0) := (others => '0');
  signal if_parcel_misaligned : std_logic                                      := '0';
  signal if_parcel_page_fault : std_logic                                      := '0';
  signal dmem_adr             : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_d               : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_q               : std_logic_vector(XLEN - 1 downto 0)            := (others => '0');
  signal dmem_we              : std_logic;
  signal dmem_size            : std_logic_vector(3 - 1 downto 0);
  signal dmem_req             : std_logic;
  signal dmem_ack             : std_logic                                      := '0';
  signal dmem_err             : std_logic                                      := '0';
  signal dmem_misaligned      : std_logic                                      := '0';
  signal dmem_page_fault      : std_logic                                      := '0';

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert FETCH_BITS = 32 or FETCH_BITS = 64 report "Unsupported fetch width" severity failure;
  assert P12_IF_PAGE mod 4096 = 0 and P12_IF_PAGE < MEMORY_BYTES
    report "Instruction page fault must target a mapped page boundary" severity failure;
  assert XLEN = 32 or XLEN = 64 report "Unsupported word width" severity failure;
  assert TOHOST_OFFSET mod 4 = 0 and TOHOST_OFFSET < MEMORY_BYTES
    report "Invalid host address" severity failure;

  -- Hold reset for five complete clock periods.
  clk  <= not clk after 5 ns;
  rstn <= '1' after 50 ns;

  -- Route processor requests to the local program memory and monitor.
  u_processor : entity work.pu_riscv_program_dut
    generic map (
      XLEN             => XLEN,
      MULT_LATENCY     => MULT_LATENCY,
      ICACHE_SIZE      => ICACHE_SIZE,
      DCACHE_SIZE      => DCACHE_SIZE,
      WRITEBUFFER_SIZE => WRITEBUFFER_SIZE,
      FETCH_BITS       => FETCH_BITS,
      WRAPPER          => WRAPPER
    )
    port map (
      rstn                 => rstn,
      clk                  => clk,
      ext_nmi              => ext_nmi,
      dbg_stall            => dbg_stall,
      dbg_strb             => dbg_strb,
      dbg_ack              => dbg_ack,
      if_stall_nxt_pc      => if_stall_nxt_pc,
      if_nxt_pc            => if_nxt_pc,
      if_stall             => if_stall,
      if_flush             => if_flush,
      if_parcel            => if_parcel,
      if_parcel_pc         => if_parcel_pc,
      if_parcel_valid      => if_parcel_valid,
      if_parcel_misaligned => if_parcel_misaligned,
      if_parcel_page_fault => if_parcel_page_fault,
      dmem_adr             => dmem_adr,
      dmem_d               => dmem_d,
      dmem_q               => dmem_q,
      dmem_we              => dmem_we,
      dmem_size            => dmem_size,
      dmem_req             => dmem_req,
      dmem_ack             => dmem_ack,
      dmem_err             => dmem_err,
      dmem_misaligned      => dmem_misaligned,
      dmem_page_fault      => dmem_page_fault
    );

  assert not WRAPPER report "A bare core has no module wrapper" severity failure;

  -- Bound all waits, including an unacknowledged debug request.
  p_watchdog : process
  begin
    for cycle in 1 to MAX_CYCLES loop
      wait until rising_edge(clk);
    end loop;
    assert false report "Program timeout before tohost" severity failure;
    wait;
  end process p_watchdog;

  -- Capture accepted requests and complete only a legal host write.
  p_memory : process
    ----------------------------------------------------------------------------
    -- Types
    ----------------------------------------------------------------------------
    -- Keep one word per architectural register at the active XLEN.

    type registers_t is array (0 to 31) of unsigned(XLEN - 1 downto 0);

    -- Enumerate the only legal transfers for the selected precision replay.

    type access_kind_t is (DATA_STORE, DATA_LOAD, RESULT_STORE, HOST_STORE, DRAINED);

    -- Compare only the active 32-bit lane, even on an RV64 data port.

    type access_expectation_t is record
      -- Address relative to reset, direction and expected store value.
      displacement : natural;
      writing      : std_logic;
      payload      : natural;
    end record access_expectation_t;

    -- Distinguish an exact successor from a branch with unknown input data.

    type successor_t is (UNPREDICTED, FALL_THROUGH, DIRECT_JUMP, INDIRECT_JUMP, TAKEN_BRANCH, UNTAKEN_BRANCH, EITHER_PATH);

    -- Count only observed combinations of instructions at the commit boundary.

    type pipeline_bin_t is (FLOW_CHECK, JUMP_CHECK, TAKEN_CHECK, UNTAKEN_CHECK, RECOVERY_CHECK, REDIRECT_CHECK, RVC_CHECK,
      SPLIT_CHECK, PAGE_SPLIT_CHECK, FAULT_SPLIT_CHECK, NMI_CHECK, HALT_CHECK, WIDE_CHECK,
      RAW_CHECK, WAR_CHECK, WAW_CHECK, MUL_CHECK, DIVIDE_CHECK, ZERO_DIVISOR_CHECK,
      DIV_USE_CHECK, DIV_INDEPENDENT_CHECK, STORE_CHECK, PARTIAL_STORE_CHECK, LOAD_CHECK, FENCED_LOAD_CHECK,
      BARRIER_CHECK, TRAP_CHECK, RETURN_CHECK, SINGLE_CHECK, PAIR_CHECK, PAIR_SHORT_CHECK,
      PAIR_WORD_CHECK, PAIR_WAR_CHECK, PAIR_RESULTS_CHECK, CLZ_CHECK, CTZ_CHECK, CPOP_CHECK,
      SHIFT_CHECK, BIT_WORD_CHECK, BIT_ZERO_CHECK, BIT_OPAQUE_CHECK, BIT_OLDER_CHECK, BIT_YOUNGER_CHECK,
      FP_IMPORT_CHECK, FP_STORE_CHECK, FP_LOAD_CHECK, FP_SIGN_CHECK, FP_EXPORT_CHECK, FP_CLASS_CHECK, FP_PRESERVED_CHECK);

    -- Track the number of accepted observations in each coverage bin.

    type pipeline_hits_t is array (pipeline_bin_t) of natural;

    -- Zero denotes either an absent operand or the immutable zero register.

    type operands_t is record
      -- Retain the source and destination indices for the next dependency check.
      source_a    : natural range 0 to 31;
      source_b    : natural range 0 to 31;
      destination : natural range 0 to 31;
    end record operands_t;

    -- Keep byte validity separate from values so unknown stores cannot seed a load.

    type shadow_line_t is record
      -- A tag disambiguates addresses which map to the same scoreboard slot.
      tag     : unsigned(XLEN - 1 downto 3);
      data    : unsigned(63 downto 0);
      defined : std_logic_vector(7 downto 0);
    end record shadow_line_t;

    -- This bounded model stores only confirmed, naturally aligned RAM writes.

    type shadow_memory_t is array (0 to 15) of shadow_line_t;

    -- Each entry holds the full NaN-boxed value, including writable register f0.

    type floating_entry_t is record
      -- A trap cannot replace the last known producer of any floating register.
      valid     : boolean;
      preserved : boolean;
      bits      : unsigned(63 downto 0);
    end record floating_entry_t;

    -- Keep all floating registers separate from architectural integer registers.

    type floating_file_t is array (0 to 31) of floating_entry_t;

    -- Keep publication history separate from the independent ISA predictor.

    type producer_lane_t is (SCALAR_LANE, OLDER_LANE, YOUNGER_LANE);

    -- A valid entry represents the last observed architectural write to one GPR.

    type publication_t is record
      -- Track the last committed value and the lane that wrote it.
      valid : boolean;
      lane  : producer_lane_t;
      data  : unsigned(XLEN - 1 downto 0);
    end record publication_t;

    -- Index zero always contains a valid constant zero.

    type publication_file_t is array (0 to 31) of publication_t;

    -- Reserved and unrelated Zbb encodings must never be treated as shifts.

    type bit_operation_t is (OTHER_OP, COUNT_LEADING, COUNT_TRAILING, COUNT_ONES,
      SHIFT_LOGICAL_LEFT, SHIFT_LOGICAL_RIGHT, SHIFT_SIGNED_RIGHT);

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Local memory, progress counters and pending bus operations.
    variable ram    : memory_t;
    variable seen   : observation_t := (0, 0, false, (others => '0'));
    variable sample : word_t;
    -- The fetch beat and the data port have independent widths.
    variable instruction_beat : std_logic_vector(FETCH_BITS - 1 downto 0);
    variable cycle_id         : natural := 0;
    variable halt_acked       : boolean := false;
    variable resume_pending   : boolean := false;
    variable nmi_pending      : boolean := false;
    variable fault_delivered  : boolean := false;
    variable dat_state        : transaction_t;
    variable queue            : queue_t;
    -- Record independent transaction goals and the expected software result.
    variable events          : CoverageIDType;
    variable pipeline_events : CoverageIDType;
    variable expected_status : ScoreboardIDType;

    -- Compare committed words to independently addressed program bytes.
    variable retired : natural := 0;
    -- Sample transfers at issue to detect even a discarded or duplicated store.
    variable next_access : access_kind_t := DATA_STORE;
    -- Eight destinations each receive ten consecutive rounds of compressed ADDI.
    variable increments  : natural := 0;
    variable trap_values : natural := 0;
    -- A bus acknowledgement alone cannot complete an architectural check.
    variable host_committed : boolean := false;
    -- State evolves on confirmed operations, independently of pipeline latency.
    variable hits         : pipeline_hits_t := (others => 0);
    variable previous     : operands_t      := (0, 0, 0);
    variable successor    : successor_t     := UNPREDICTED;
    variable predicted_pc : unsigned(XLEN - 1 downto 0);
    variable trap_pending : boolean         := false;
    -- Remember only the most recent state redirection.
    variable redirect_seen : boolean := false;
    variable target_pc     : unsigned(XLEN - 1 downto 0);
    variable sequential_pc : unsigned(XLEN - 1 downto 0);
    variable step_bytes    : natural range 2 to 4;
    -- Only x0 has an architectural value before a predicted write.
    variable registers : registers_t                   := (others => (others => '0'));
    variable known     : std_logic_vector(31 downto 0) := (0 => '1', others => '0');

    -- Before the first modeled load or move every FPR is unknown.
    variable floating : floating_file_t := (others => (false, false, (others => '0')));

    -- An opaque producer may feed a checked operation without becoming a predicted value.
    variable published : publication_file_t := (0 => (true, SCALAR_LANE, (others => '0')), others => (false, SCALAR_LANE, (others => '0')));

    -- Keep the committed data model independent of the simulated bus memory.
    variable shadow          : shadow_memory_t               := (others => ((others => '0'), (others => '0'), (others => '0')));
    variable fenced          : boolean                       := false;
    variable last_division   : natural range 0 to 31         := 0;
    variable division_source : std_logic_vector(31 downto 0) := (others => '0');

    ----------------------------------------------------------------------------
    -- Functions
    ----------------------------------------------------------------------------
    -- Predict register writes directly from the instruction encoding. Results
    -- outside this model never seed an expected operand for later operations.
    -- Recreate the expected pipeline word from the compressed program bytes.
    -- Control-transfer suffix 01 represents a two-byte return address increment.
    function expected_c (
      -- Raw instruction halfword before decompression.
      h : std_logic_vector(15 downto 0)
    ) return std_logic_vector is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- Assemble the expected pipeline word from register fields and immediate fragments.
      variable want        : std_logic_vector(31 downto 0);
      variable src         : std_logic_vector(4 downto 0);
      variable dst         : std_logic_vector(4 downto 0);
      variable cr          : std_logic_vector(4 downto 0);
      variable imm_ci      : std_logic_vector(11 downto 0);
      variable jump_disp   : std_logic_vector(20 downto 0);
      variable branch_disp : std_logic_vector(12 downto 0);
      variable word_off    : std_logic_vector(11 downto 0);
      variable wide_off    : std_logic_vector(11 downto 0);
      variable stack_word  : std_logic_vector(11 downto 0);
      variable stack_wide  : std_logic_vector(11 downto 0);
    begin
      want        := "11111111111111111111111111111111";
      src         := "01" & h(9 downto 7);
      dst         := "01" & h(4 downto 2);
      cr          := h(11 downto 7);
      imm_ci      := (5 downto 0 => h(12)) & h(12) & h(6 downto 2);
      jump_disp   := (9 downto 0 => h(12)) & h(8) & h(10 downto 9) & h(6) & h(7) & h(2) & h(11) & h(5 downto 3) & '0';
      branch_disp := (4 downto 0 => h(12)) & h(6 downto 5) & h(2) & h(11 downto 10) & h(4 downto 3) & '0';
      word_off    := "00000" & h(5) & h(12 downto 10) & h(6) & "00";
      wide_off    := "0000" & h(6 downto 5) & h(12 downto 10) & "000";
      stack_word  := "0000" & h(8 downto 7) & h(12 downto 9) & "00";
      stack_wide  := "000" & h(9 downto 7) & h(12 downto 10) & "000";
      -- Compressed FP transfers use f0 as a legal stack destination.
      -- The single-precision forms share their encodings with RV64 LD/SD.
      if h(1 downto 0) = "00" then
        if h(15 downto 13) = "001" then
          want := wide_off & src & "011" & dst & "0000111";
        elsif h(15 downto 13) = "101" then
          want := wide_off(11 downto 5) & dst & src & "011" & wide_off(4 downto 0) & "0100111";
        elsif XLEN = 32 and h(15 downto 13) = "011" then
          want := word_off & src & "010" & dst & "0000111";
        elsif XLEN = 32 and h(15 downto 13) = "111" then
          want := word_off(11 downto 5) & dst & src & "010" & word_off(4 downto 0) & "0100111";
        end if;
      elsif h(1 downto 0) = "10" then
        if h(15 downto 13) = "001" then
          want := "000" & h(4 downto 2) & h(12) & h(6 downto 5) & "00000010011" & cr & "0000111";
        elsif h(15 downto 13) = "101" then
          want := stack_wide(11 downto 5) & h(6 downto 2) & "00010" & "011" & stack_wide(4 downto 0) & "0100111";
        elsif XLEN = 32 and h(15 downto 13) = "011" then
          want := "0000" & h(3 downto 2) & h(12) & h(6 downto 4) & "0000010010" & cr & "0000111";
        elsif XLEN = 32 and h(15 downto 13) = "111" then
          want := stack_word(11 downto 5) & h(6 downto 2) & "00010" & "010" & stack_word(4 downto 0) & "0100111";
        end if;
      end if;
      -- ADDI4SPN
      if h(15 downto 13) = "000" and h(1 downto 0) = "00" and h(12 downto 5) /= "00000000" then
        want := "00" & h(10 downto 7) & h(12 downto 11) & h(5) & h(6) & "0000010000" & dst & "0010011";
      end if;
      -- ADDI / NOP
      if h(15 downto 13) = "000" and h(1 downto 0) = "01" then
        want := imm_ci & cr & "000" & cr & "0010011";
      end if;
      -- SLLI
      if h(15 downto 13) = "000" and h(1 downto 0) = "10" and XLEN = 32 and h(12) = '0' then
        want := "000000" & imm_ci(5 downto 0) & cr & "001" & cr & "0010011";
      end if;
      -- SLLI
      if h(15 downto 13) = "000" and h(1 downto 0) = "10" and XLEN = 64 then
        want := "000000" & imm_ci(5 downto 0) & cr & "001" & cr & "0010011";
      end if;
      -- JAL
      if h(15 downto 13) = "001" and h(1 downto 0) = "01" and XLEN = 32 then
        want := jump_disp(20) & jump_disp(10 downto 1) & jump_disp(11) & jump_disp(19 downto 12) & "00001" & "1101101";
      end if;
      -- J
      if h(15 downto 13) = "101" and h(1 downto 0) = "01" then
        want := jump_disp(20) & jump_disp(10 downto 1) & jump_disp(11) & jump_disp(19 downto 12) & "00000" & "1101101";
      end if;
      -- ADDIW
      if h(15 downto 13) = "001" and h(1 downto 0) = "01" and XLEN = 64 and cr /= "00000" then
        want := imm_ci & cr & "000" & cr & "0011011";
      end if;
      -- LW
      if h(15 downto 13) = "010" and h(1 downto 0) = "00" then
        want := word_off & src & "010" & dst & "0000011";
      end if;
      -- LI
      if h(15 downto 13) = "010" and h(1 downto 0) = "01" then
        want := imm_ci & "00000000" & cr & "0010011";
      end if;
      -- LWSP
      if h(15 downto 13) = "010" and h(1 downto 0) = "10" and cr /= "00000" then
        want := "0000" & h(3 downto 2) & h(12) & h(6 downto 4) & "0000010010" & cr & "0000011";
      end if;
      -- LD
      if h(15 downto 13) = "011" and h(1 downto 0) = "00" and XLEN = 64 then
        want := wide_off & src & "011" & dst & "0000011";
      end if;
      -- ADDI16SP
      if h(15 downto 13) = "011" and h(1 downto 0) = "01" and cr = "00010" and imm_ci /= "000000000000" then
        want := (2 downto 0 => h(12)) & h(4 downto 3) & h(5) & h(2) & h(6) & "000000010000000100010011";
      end if;
      -- LUI
      if h(15 downto 13) = "011" and h(1 downto 0) = "01" and cr /= "00010" and imm_ci /= "000000000000" then
        want := (7 downto 0 => h(12)) & imm_ci & cr & "0110111";
      end if;
      -- LDSP
      if h(15 downto 13) = "011" and h(1 downto 0) = "10" and XLEN = 64 and cr /= "00000" then
        want := "000" & h(4 downto 2) & h(12) & h(6 downto 5) & "00000010011" & cr & "0000011";
      end if;
      -- SRLI or SRAI
      if h(15 downto 13) = "100" and h(1 downto 0) = "01" and h(11) = '0' and XLEN = 32 and h(12) = '0' then
        want := '0' & h(10) & "0000" & imm_ci(5 downto 0) & src & "101" & src & "0010011";
      end if;
      -- SRLI or SRAI
      if h(15 downto 13) = "100" and h(1 downto 0) = "01" and h(11) = '0' and XLEN = 64 then
        want := '0' & h(10) & "0000" & imm_ci(5 downto 0) & src & "101" & src & "0010011";
      end if;
      -- ANDI
      if h(15 downto 13) = "100" and h(1 downto 0) = "01" and h(11 downto 10) = "10" then
        want := imm_ci & src & "111" & src & "0010011";
      end if;
      -- SUB
      if h(15 downto 13) = "100" and h(1 downto 0) = "01" and h(11 downto 10) = "11" and h(12) = '0' and h(6 downto 5) = "00" then
        want := "0100000" & dst & src & "000" & src & "011" & h(12) & "011";
      end if;
      -- XOR
      if h(15 downto 13) = "100" and h(1 downto 0) = "01" and h(11 downto 10) = "11" and h(12) = '0' and h(6 downto 5) = "01" then
        want := "0000000" & dst & src & "100" & src & "011" & h(12) & "011";
      end if;
      -- OR
      if h(15 downto 13) = "100" and h(1 downto 0) = "01" and h(11 downto 10) = "11" and h(12) = '0' and h(6 downto 5) = "10" then
        want := "0000000" & dst & src & "110" & src & "011" & h(12) & "011";
      end if;
      -- AND
      if h(15 downto 13) = "100" and h(1 downto 0) = "01" and h(11 downto 10) = "11" and h(12) = '0' and h(6 downto 5) = "11" then
        want := "0000000" & dst & src & "111" & src & "011" & h(12) & "011";
      end if;
      -- SUBW
      if h(15 downto 13) = "100" and h(1 downto 0) = "01" and h(11 downto 10) = "11" and h(12) = '1' and h(6 downto 5) = "00" and XLEN = 64 then
        want := "0100000" & dst & src & "000" & src & "011" & h(12) & "011";
      end if;
      -- ADDW
      if h(15 downto 13) = "100" and h(1 downto 0) = "01" and h(11 downto 10) = "11" and h(12) = '1' and h(6 downto 5) = "01" and XLEN = 64 then
        want := "0000000" & dst & src & "000" & src & "011" & h(12) & "011";
      end if;
      -- JR
      if h(15 downto 13) = "100" and h(1 downto 0) = "10" and h(12) = '0' and h(6 downto 2) = "00000" and cr /= "00000" then
        want := "000000000000" & cr & "000000001100101";
      end if;
      -- JALR
      if h(15 downto 13) = "100" and h(1 downto 0) = "10" and h(12) = '1' and h(6 downto 2) = "00000" and cr /= "00000" then
        want := "000000000000" & cr & "000000011100101";
      end if;
      -- MV
      if h(15 downto 13) = "100" and h(1 downto 0) = "10" and h(12) = '0' and h(6 downto 2) /= "00000" then
        want := "0000000" & h(6 downto 2) & "00000000" & cr & "0110011";
      end if;
      -- ADD
      if h(15 downto 13) = "100" and h(1 downto 0) = "10" and h(12) = '1' and h(6 downto 2) /= "00000" then
        want := "0000000" & h(6 downto 2) & cr & "000" & cr & "0110011";
      end if;
      -- EBREAK
      if h(15 downto 13) = "100" and h(1 downto 0) = "10" and h(12 downto 2) = "10000000000" then
        want := "00000000000100000000000001110011";
      end if;
      -- SW
      if h(15 downto 13) = "110" and h(1 downto 0) = "00" then
        want := word_off(11 downto 5) & dst & src & "010" & word_off(4 downto 0) & "0100011";
      end if;
      -- SD
      if h(15 downto 13) = "111" and h(1 downto 0) = "00" and XLEN = 64 then
        want := wide_off(11 downto 5) & dst & src & "011" & wide_off(4 downto 0) & "0100011";
      end if;
      -- SWSP
      if h(15 downto 13) = "110" and h(1 downto 0) = "10" then
        want := stack_word(11 downto 5) & h(6 downto 2) & "00010" & "010" & stack_word(4 downto 0) & "0100011";
      end if;
      -- SDSP
      if h(15 downto 13) = "111" and h(1 downto 0) = "10" and XLEN = 64 then
        want := stack_wide(11 downto 5) & h(6 downto 2) & "00010" & "011" & stack_wide(4 downto 0) & "0100011";
      end if;
      -- BEQZ / BNEZ
      if h(15 downto 13) = "110" and h(1 downto 0) = "01" then
        want := branch_disp(12) & branch_disp(10 downto 5) & "00000" & src & "00" & h(13) & branch_disp(4 downto 1) & branch_disp(11) & "1100001";
      end if;
      -- BEQZ / BNEZ
      if h(15 downto 13) = "111" and h(1 downto 0) = "01" then
        want := branch_disp(12) & branch_disp(10 downto 5) & "00000" & src & "00" & h(13) & branch_disp(4 downto 1) & branch_disp(11) & "1100001";
      end if;
      return want;
    end function expected_c;

    -- Divide unsigned magnitudes with one extra bit for the signed minimum.
    function divide_value (
      -- Width is selected by the caller before applying signed interpretation.
      numerator   : unsigned;
      denominator : unsigned;
      signed_op   : boolean;
      remainder_op : boolean
    ) return unsigned is
      -- The remainder has the dividend sign, even when the divisor is negative.
      variable dividend_negative : boolean;
      variable divisor_negative  : boolean;
      variable dividend          : unsigned(numerator'length downto 0);
      variable divisor           : unsigned(numerator'length downto 0);
      variable magnitude         : unsigned(numerator'length downto 0);
    begin
      if denominator = 0 then
        if remainder_op then
          return numerator;
        end if;
        return unsigned'(numerator'range => '1');
      end if;
      dividend_negative := signed_op and numerator(numerator'high) = '1';
      divisor_negative  := signed_op and denominator(denominator'high) = '1';
      dividend          := resize(numerator, dividend'length);
      divisor           := resize(denominator, divisor'length);
      if dividend_negative then
        dividend := unsigned(-resize(signed(numerator), dividend'length));
      end if;
      if divisor_negative then
        divisor := unsigned(-resize(signed(denominator), divisor'length));
      end if;
      if remainder_op then
        magnitude := dividend rem divisor;
        if dividend_negative then
          magnitude := unsigned(-signed(magnitude));
        end if;
      else
        magnitude := dividend / divisor;
        if dividend_negative /= divisor_negative then
          magnitude := unsigned(-signed(magnitude));
        end if;
      end if;
      -- Truncate modulo the selected width for the signed minimum divided by -1.
      return resize(magnitude, numerator'length);
    end function divide_value;

    -- Model all four multiply signedness combinations before choosing either half.
    function multiply_value (
      -- Function bits distinguish low, signed high, mixed high and unsigned high.
      operation : std_logic_vector(1 downto 0);
      left_data : unsigned;
      right_data : unsigned
    ) return unsigned is
      -- An extra sign bit keeps unsigned operands positive.
      variable factor_a : signed(XLEN downto 0);
      variable factor_b : signed(XLEN downto 0);
      variable product  : signed(2 * XLEN + 1 downto 0);
    begin
      factor_a := signed(resize(left_data, XLEN + 1));
      factor_b := signed(resize(right_data, XLEN + 1));
      if operation = "01" or operation = "10" then
        factor_a := resize(signed(left_data), XLEN + 1);
      end if;
      if operation = "01" then
        factor_b := resize(signed(right_data), XLEN + 1);
      end if;
      product := factor_a * factor_b;
      if operation = "00" then
        return unsigned(product(XLEN - 1 downto 0));
      end if;
      return unsigned(product(2 * XLEN - 1 downto XLEN));
    end function multiply_value;

    -- Decode only base shifts and the six unary count encodings from program bytes.
    function bit_operation (
      -- The argument has already been expanded by the reference decoder.
      code : std_logic_vector(31 downto 0)
    ) return bit_operation_t is
      -- Bit three selects the RV64 word form.
      constant WORD_OPERATION : boolean := code(3) = '1';

    -- Bit 25 is part of the immediate shift amount only for XLEN-wide RV64.
    begin
      if (code(6 downto 0) /= "0010011" and code(6 downto 0) /= "0011011" and
          code(6 downto 0) /= "0110011" and code(6 downto 0) /= "0111011") or
         (WORD_OPERATION and XLEN /= 64) then
        return OTHER_OP;
      end if;
      if code(5) = '0' and code(14 downto 12) = "001" then
        case code(31 downto 20) is
          when x"600" => return COUNT_LEADING;
          when x"601" => return COUNT_TRAILING;
          when x"602" => return COUNT_ONES;
          when others => null;
        end case;
      end if;
      if code(31) /= '0' or code(29 downto 26) /= "0000" or
         (code(25) = '1' and (code(5) = '1' or WORD_OPERATION or XLEN = 32)) then
        return OTHER_OP;
      end if;
      if code(14 downto 12) = "001" and code(30) = '0' then
        return SHIFT_LOGICAL_LEFT;
      elsif code(14 downto 12) = "101" then
        if code(30) = '1' then
          return SHIFT_SIGNED_RIGHT;
        end if;
        return SHIFT_LOGICAL_RIGHT;
      end if;
      return OTHER_OP;
    end function bit_operation;

    -- A serial scan is independent of the tree and grouping chosen for the ALU.
    function bit_count (
      -- The slice contains exactly the architectural input width, starting at bit zero.
      operation : bit_operation_t;
      operand   : unsigned
    ) return unsigned is
      -- An all-zero operand has as many leading or trailing zeroes as its width.
      variable total : natural range 0 to XLEN := 0;
    begin
      for offset in 0 to operand'length - 1 loop
        case operation is
          when COUNT_LEADING =>
            exit when operand(operand'high - offset) = '1';
            total := total + 1;
          when COUNT_TRAILING =>
            exit when operand(offset) = '1';
            total := total + 1;
          when COUNT_ONES =>
            if operand(offset) = '1' then
              total := total + 1;
            end if;
          when others =>
            assert false report "Expected a unary count operation" severity failure;
        end case;
      end loop;
      return to_unsigned(total, XLEN);
    end function bit_count;

    -- Decode the operations allowed to retire as a pair independently of the DUT.
    function simple_integer (
      -- Shifts, multiply, divide, word and system operations must retire alone.
      code : std_logic_vector(31 downto 0)
    ) return boolean is
    begin
      if code(11 downto 7) = "00000" or code(14 downto 12) = "001" or code(14 downto 12) = "101" then
        return false;
      end if;
      return code(6 downto 0) = "0010011" or
             (code(6 downto 0) = "0110011" and (code(31 downto 25) = "0000000" or
              (code(31 downto 25) = "0100000" and code(14 downto 12) = "000")));
    end function simple_integer;

    -- The high immediate bits of an I-type instruction are not an rs2 operand.
    function reads_register (
      -- Compare the destination with the encoded integer source registers.
      code        : std_logic_vector(31 downto 0);
      destination : std_logic_vector(4 downto 0)
    ) return boolean is
    begin
      return code(19 downto 15) = destination or
             (code(6 downto 0) = "0110011" and code(24 downto 20) = destination);
    end function reads_register;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Resolve the committed virtual PC independently through the RAM page
    -- tables. This checker never consumes the DUT's translated address or TLB.
    procedure map_fetch (
      -- Virtual fetch address before page-table translation.
      constant ADDRESS : in unsigned;
      -- Physical byte address for the independent memory check.
      variable physical : out std_logic_vector(XLEN - 1 downto 0)
    ) is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- Page table base, current PTE and level-dependent VPN geometry.
      variable root      : unsigned(63 downto 0);
      variable pointer   : unsigned(63 downto 0);
      variable pte       : std_logic_vector(XLEN - 1 downto 0);
      variable entry     : unsigned(63 downto 0);
      variable vpn_bits  : positive := 10;
      variable top_level : natural  := 1;
      variable shift     : natural;
      variable index     : natural;
    begin
      physical := std_logic_vector(ADDRESS);
      assert not is_x(retirement.privilege & retirement.satp)
        report "Unknown privilege or SATP at retirement" severity failure;
      if retirement.privilege = "11" or retirement.satp(XLEN - 1) = '0' then
        return;
      end if;
      if XLEN = 64 then
        assert retirement.satp(63 downto 60) = "1000" report "Expected Sv39" severity failure;
        vpn_bits  := 9;
        top_level := 2;
        root      := shift_left(resize(unsigned(retirement.satp(43 downto 0)), 64), 12);
      else
        root := shift_left(resize(unsigned(retirement.satp(21 downto 0)), 64), 12);
      end if;
      for level in top_level downto 0 loop
        shift   := 12 + level * vpn_bits;
        index   := to_integer(ADDRESS(shift + vpn_bits - 1 downto shift));
        pointer := root + index * (XLEN / 8);
        assert resize(resize(pointer, XLEN), 64) = pointer report "Page table outside physical width" severity failure;
        read_word(ram, std_logic_vector(pointer(XLEN - 1 downto 0)), pte);
        entry   := resize(unsigned(pte), 64);
        assert not is_x(pte) and pte(0) = '1' and pte(2 downto 1) /= "10" and entry(63 downto 54) = 0
          report "Invalid instruction PTE for " & to_hstring(ADDRESS) severity failure;
        root    := shift_left(shift_right(entry, 10), 12);
        if pte(1) = '1' or pte(3) = '1' then
          assert pte(3) = '1' and pte(6) = '1' and ((retirement.privilege = "00") = (pte(4) = '1'))
            report "Instruction retired without execute permission" severity failure;
          assert root(shift - 1 downto 0) = 0 and resize(resize(root, XLEN), 64) = root
            report "Misaligned or unreachable instruction page" severity failure;
          root(shift - 1 downto 0) := ADDRESS(shift - 1 downto 0);
          physical                 := std_logic_vector(root(XLEN - 1 downto 0));
          return;
        end if;
      end loop;
      assert false report "Missing instruction page" severity failure;
    end procedure map_fetch;

    -- The bus RAM read procedure aligns its result to the requested width.
    -- Read two bytes at a time to support instructions straddling a word.
    procedure read_instruction (
      -- Architectural PC of the instruction being checked.
      constant CODE_PC : in unsigned;
      -- Decoded instruction as seen by the execution pipeline.
      variable code : out std_logic_vector(31 downto 0);
      -- Preserve the fetched encoding before compressed instruction expansion.
      variable raw_code : out std_logic_vector(31 downto 0)
    ) is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- Keep both halves separate across a page boundary.
      variable half     : std_logic_vector(15 downto 0);
      variable upper    : std_logic_vector(15 downto 0);
      variable physical : std_logic_vector(XLEN - 1 downto 0);
    begin
      map_fetch(CODE_PC, physical);
      read_word(ram, physical, half);
      assert not is_x(half) report "Unknown instruction bytes" severity failure;
      if half(1 downto 0) = "11" then
        map_fetch(CODE_PC + 2, physical);
        read_word(ram, physical, upper);
        raw_code   := upper & half;
        code       := upper & half;
        step_bytes := 4;
      else
        raw_code   := x"0000" & half;
        code       := expected_c(half);
        assert code /= x"FFFFFFFF" report "Reserved compressed instruction" severity failure;
        step_bytes := 2;
      end if;
    end procedure read_instruction;

    -- Sample only after the observed event has passed its corresponding check.
    procedure cover_pipeline (
      -- Architectural event to record.
      constant KIND : in pipeline_bin_t
    ) is
    begin
      hits(KIND) := hits(KIND) + 1;
      ICover(pipeline_events, pipeline_bin_t'pos(KIND));
    end procedure cover_pipeline;

    -- Calculate the next PC from the instruction bytes and prior producers.
    procedure predict_flow (
      -- The sequential address already accounts for compressed instructions.
      constant CODE       : in std_logic_vector(31 downto 0);
      constant ADDRESS    : in unsigned;
      constant NEXT_PC    : in unsigned;
      constant LEFT_DATA  : in unsigned;
      constant RIGHT_DATA : in unsigned;
      constant LEFT_KNOWN : in boolean;
      constant BOTH_KNOWN : in boolean;
      -- A branch with incomplete source data permits only two successors.
      variable path   : out successor_t;
      variable target : out unsigned
    ) is
      -- Reassemble signed immediates independently of the RTL decoder.
      variable jump_offset   : signed(20 downto 0);
      variable branch_offset : signed(12 downto 0);
      variable taken         : boolean;
    begin
      path   := FALL_THROUGH;
      target := NEXT_PC;
      case CODE(6 downto 0) is
        when "1101111" | "1101101" =>
          jump_offset := signed(std_logic_vector'(CODE(31) & CODE(19 downto 12) & CODE(20) & CODE(30 downto 21) & '0'));
          target      := ADDRESS + unsigned(resize(jump_offset, XLEN));
          path        := DIRECT_JUMP;
        when "1100111" | "1100101" =>
          if LEFT_KNOWN then
            target    := LEFT_DATA + unsigned(resize(signed(CODE(31 downto 20)), XLEN));
            target(0) := '0';
            path      := INDIRECT_JUMP;
          else
            path := UNPREDICTED;
          end if;
        when "1100011" | "1100001" =>
          branch_offset := signed(std_logic_vector'(CODE(31) & CODE(7) & CODE(30 downto 25) & CODE(11 downto 8) & '0'));
          target        := ADDRESS + unsigned(resize(branch_offset, XLEN));
          if BOTH_KNOWN then
            case CODE(14 downto 12) is
              when "000" => taken := LEFT_DATA = RIGHT_DATA;
              when "001" => taken := LEFT_DATA /= RIGHT_DATA;
              when "100" => taken := signed(LEFT_DATA) < signed(RIGHT_DATA);
              when "101" => taken := signed(LEFT_DATA) >= signed(RIGHT_DATA);
              when "110" => taken := LEFT_DATA < RIGHT_DATA;
              when "111" => taken := LEFT_DATA >= RIGHT_DATA;
              when others =>
                assert false report "Reserved branch retired" severity failure;
            end case;
            if taken then
              path := TAKEN_BRANCH;
            else
              target := NEXT_PC;
              path   := UNTAKEN_BRANCH;
            end if;
          else
            path := EITHER_PATH;
          end if;
        when "1110011" =>
          -- Privilege returns transfer control through the saved exception PC.
          if CODE = x"30200073" or CODE = x"10200073" or CODE = x"00200073" then
            path := UNPREDICTED;
          end if;
        when others =>
          null;
      end case;
    end procedure predict_flow;

    -- A write with an unknown alias or a translation change drops stale predictions.
    procedure invalidate_shadow is
    begin
      for slot in shadow'range loop
        shadow(slot).defined := (others => '0');
      end loop;
      fenced := false;
    end procedure invalidate_shadow;

    -- Check little-endian load data against prior stores in architectural order.
    procedure predict_memory (
      -- Operands come from the independent register model before any writeback.
      constant CODE       : in std_logic_vector(31 downto 0);
      constant BASE_DATA  : in unsigned;
      constant STORE_DATA : in unsigned;
      constant BASE_KNOWN : in boolean;
      constant DATA_KNOWN : in boolean;
      constant SATP       : in std_logic_vector;
      -- Only loads with every requested byte known produce a prediction.
      variable value     : out unsigned;
      variable available : out boolean
    ) is
      -- Each entry holds eight bytes regardless of the integer register width.
      variable storing   : boolean;
      variable offset    : signed(11 downto 0);
      variable address   : unsigned(XLEN - 1 downto 0);
      variable slot      : natural range 0 to 15;
      variable lane      : natural range 0 to 7;
      variable width     : natural range 1 to 8;
      variable assembled : unsigned(63 downto 0);
    begin
      available := false;
      storing   := CODE(5) = '1';
      if not BASE_KNOWN or SATP /= std_logic_vector'(SATP'range => '0') then
        if storing then
          invalidate_shadow;
        end if;
        return;
      end if;
      if storing then
        offset := signed(std_logic_vector'(CODE(31 downto 25) & CODE(11 downto 7)));
      else
        offset := signed(CODE(31 downto 20));
      end if;
      address := BASE_DATA + unsigned(resize(offset, XLEN));
      width   := 2 ** to_integer(unsigned(CODE(13 downto 12)));
      lane    := to_integer(address(2 downto 0));
      slot    := to_integer(address(6 downto 3));
      -- Ignore device accesses and addresses outside the configured program RAM.
      if address < RESET_PC or address >= resize(RESET_PC, XLEN) + MEMORY_BYTES or
         (address >= TOHOST and address < TOHOST + 128) or
         (CODE(2) = '0' and width > XLEN / 8) or lane mod width /= 0 then
        if storing then
          invalidate_shadow;
        end if;
        return;
      end if;
      if storing then
        fenced := false;
        if shadow(slot).tag /= address(XLEN - 1 downto 3) then
          shadow(slot).defined := (others => '0');
          shadow(slot).tag     := address(XLEN - 1 downto 3);
        end if;
        for pos in 0 to width - 1 loop
          if DATA_KNOWN then
            shadow(slot).data(8 * (lane + pos) + 7 downto 8 * (lane + pos)) := STORE_DATA(8 * pos + 7 downto 8 * pos);
            shadow(slot).defined(lane + pos)                                := '1';
          else
            shadow(slot).defined(lane + pos) := '0';
          end if;
        end loop;
        if DATA_KNOWN and CODE(2) = '1' then
          cover_pipeline(FP_STORE_CHECK);
        elsif DATA_KNOWN then
          cover_pipeline(STORE_CHECK);
          if width < XLEN / 8 then
            cover_pipeline(PARTIAL_STORE_CHECK);
          end if;
        end if;
      elsif shadow(slot).tag = address(XLEN - 1 downto 3) then
        -- FP loads fill the upper bits with ones even on an RV32 core.
        assembled := (others => '1');
        for pos in 0 to width - 1 loop
          if shadow(slot).defined(lane + pos) /= '1' then
            return;
          end if;
          assembled(8 * pos + 7 downto 8 * pos) := shadow(slot).data(8 * (lane + pos) + 7 downto 8 * (lane + pos));
        end loop;
        if CODE(2) = '1' then
          -- XSim elaborates both integer and FP calls with their own result widths.
          value := resize(assembled, value'length);
          cover_pipeline(FP_LOAD_CHECK);
        elsif CODE(14) = '1' then
          value := resize(assembled(8 * width - 1 downto 0), value'length);
        else
          value := unsigned(resize(signed(assembled(8 * width - 1 downto 0)), value'length));
        end if;
        available := true;
      end if;
    end procedure predict_memory;

    -- Arithmetic and classification consume narrow operands as canonical quiet
    -- NaNs if any upper bit is clear. Raw transfers must bypass this conversion.
    pure function unbox (
      -- Width and fraction length describe binary16, binary32 or binary64.
      data     : unsigned(63 downto 0);
      width    : positive;
      fraction : positive
    ) return unsigned is
      -- Keep the returned value boxed for the next operation.
      variable bits : unsigned(63 downto 0) := (others => '1');
    begin
      if width < 64 and (and data(63 downto width)) /= '1' then
        bits(width - 1)             := '0';
        bits(fraction - 2 downto 0) := (others => '0');
        return bits;
      end if;
      return data;
    end function unbox;

    -- Select the architectural FCLASS bit from sign, exponent and fraction.
    pure function classify (
      -- data has already passed the NaN-boxing check.
      data     : unsigned(63 downto 0);
      width    : positive;
      fraction : positive
    ) return unsigned is
      -- Test zero and all-ones fields without converting an entire FP value.
      constant NEGATIVE : boolean                             := data(width - 1) = '1';
      constant EXACT    : boolean                             := data(fraction - 1 downto 0) = 0;
      constant EXPONENT : unsigned(width - 2 downto fraction) := data(width - 2 downto fraction);

      -- FCLASS emits exactly one bit even for signaling NaNs.
      variable mask : unsigned(XLEN - 1 downto 0) := (others => '0');
    begin
      if (and EXPONENT) = '1' then
        if not EXACT then
          mask(9) := data(fraction - 1);
          mask(8) := not data(fraction - 1);
        elsif NEGATIVE then
          mask(0) := '1';
        else
          mask(7) := '1';
        end if;
      elsif EXPONENT = 0 then
        if EXACT and NEGATIVE then
          mask(3) := '1';
        elsif EXACT then
          mask(4) := '1';
        elsif NEGATIVE then
          mask(2) := '1';
        else
          mask(5) := '1';
        end if;
      elsif NEGATIVE then
        mask(1) := '1';
      else
        mask(6) := '1';
      end if;
      return mask;
    end function classify;

    -- Predict FP transfers from older producers in commit order. Unsupported
    -- arithmetic discards its destination instead of guessing its result.
    procedure predict_floating (
      -- Both operands are sampled before any potentially aliasing write.
      constant CODE      : in std_logic_vector(31 downto 0);
      constant GPR       : in unsigned;
      constant GPR_KNOWN : in boolean;
      constant SOURCE_A  : in floating_entry_t;
      constant SOURCE_B  : in floating_entry_t;
      -- An operation returning an integer must leave all FPRs unchanged.
      variable destination : inout floating_entry_t;
      variable value       : out unsigned;
      variable available   : out boolean
    ) is
      -- Sizes include the sign bit. The fraction excludes the implicit bit.
      variable width    : positive;
      variable fraction : positive;
      variable bits     : unsigned(63 downto 0) := (others => '1');
      variable operand  : unsigned(63 downto 0);
    begin
      available := false;
      case CODE(26 downto 25) is
        when "00" => width := 32; fraction := 23;
        when "01" => width := 64; fraction := 52;
        when "10" => width := 16; fraction := 10;
        when others =>
          assert false report "Unsupported floating transfer precision" severity failure;
          return;
      end case;
      case CODE(31 downto 27) is
        when "10100" | "11000" =>
          -- Comparisons and conversions to integers create no FP producer.
          null;
        when "11100" =>
          if SOURCE_A.valid then
            if CODE(14 downto 12) = "001" then
              value := classify(unbox(SOURCE_A.bits, width, fraction), width, fraction);
            else
              value := unsigned(resize(signed(SOURCE_A.bits(width - 1 downto 0)), XLEN));
            end if;
            available := true;
          end if;
        when "11110" =>
          if GPR_KNOWN and width <= XLEN then
            bits(width - 1 downto 0) := GPR(width - 1 downto 0);
            destination              := (true, false, bits);
            cover_pipeline(FP_IMPORT_CHECK);
          else
            destination.valid := false;
          end if;
        when "00100" =>
          if SOURCE_A.valid and SOURCE_B.valid then
            bits    := unbox(SOURCE_A.bits, width, fraction);
            operand := unbox(SOURCE_B.bits, width, fraction);
            case CODE(14 downto 12) is
              when "000" => bits(width - 1) := operand(width - 1);
              when "001" => bits(width - 1) := not operand(width - 1);
              when "010" => bits(width - 1) := operand(width - 1) xor bits(width - 1);
              when others =>
                assert false report "Reserved sign injection mode" severity failure;
            end case;
            destination := (true, false, bits);
            cover_pipeline(FP_SIGN_CHECK);
          else
            destination.valid := false;
          end if;
        when others =>
          destination.valid := false;
      end case;
    end procedure predict_floating;

    -- Model base integer producers, including sign extension after word operations.
    procedure predict_integer (
      -- Snapshot both sources before updating an overlapping destination.
      constant CODE       : in std_logic_vector(31 downto 0);
      constant LEFT_DATA  : in unsigned;
      constant RIGHT_DATA : in unsigned;
      -- Unsupported operations invalidate their destination in the predictor.
      variable value     : out unsigned;
      variable available : out boolean
    ) is
      -- Immediate shifts carry an encoding prefix in addition to the count.
      variable immediate_op : boolean;
      variable word_op      : boolean;
      variable operand      : unsigned(XLEN - 1 downto 0);
      variable result       : unsigned(XLEN - 1 downto 0);
      variable amount       : natural range 0 to 63;
    begin
      available    := false;
      immediate_op := CODE(5) = '0';
      word_op      := CODE(3) = '1';
      operand      := RIGHT_DATA;
      if immediate_op then
        operand := unsigned(resize(signed(CODE(31 downto 20)), XLEN));
      end if;
      if word_op and XLEN /= 64 then
        return;
      end if;
      if bit_operation(CODE) = COUNT_LEADING or bit_operation(CODE) = COUNT_TRAILING or
         bit_operation(CODE) = COUNT_ONES then
        if word_op then
          value := bit_count(bit_operation(CODE), LEFT_DATA(31 downto 0));
        else
          value := bit_count(bit_operation(CODE), LEFT_DATA);
        end if;
        available := true;
        return;
      end if;
      if not immediate_op and CODE(31 downto 25) = "0000001" then
        if CODE(14) = '1' then
          if word_op then
            result := unsigned(resize(signed(divide_value(LEFT_DATA(31 downto 0), RIGHT_DATA(31 downto 0),
                                                          CODE(12) = '0', CODE(13) = '1')), XLEN));
          else
            result := divide_value(LEFT_DATA, RIGHT_DATA, CODE(12) = '0', CODE(13) = '1');
          end if;
        elsif not word_op or CODE(13 downto 12) = "00" then
          result := multiply_value(CODE(13 downto 12), LEFT_DATA, RIGHT_DATA);
          if word_op then
            result := unsigned(resize(signed(result(31 downto 0)), XLEN));
          end if;
        else
          return;
        end if;
        value     := result;
        available := true;
        return;
      end if;
      if not immediate_op and CODE(31 downto 25) /= "0000000" then
        if CODE(31 downto 25) /= "0100000" or (CODE(14 downto 12) /= "000" and CODE(14 downto 12) /= "101") then
          return;
        end if;
      end if;
      if word_op and CODE(14 downto 12) /= "000" and CODE(14 downto 12) /= "001" and CODE(14 downto 12) /= "101" then
        return;
      end if;
      case CODE(14 downto 12) is
        when "000" =>
          if not immediate_op and CODE(30) = '1' then
            result := LEFT_DATA - operand;
          else
            result := LEFT_DATA + operand;
          end if;
        when "010" => result := to_unsigned(boolean'pos(signed(LEFT_DATA) < signed(operand)), XLEN);
        when "011" => result := to_unsigned(boolean'pos(LEFT_DATA < operand), XLEN);
        when "100" => result := LEFT_DATA xor operand;
        when "110" => result := LEFT_DATA or operand;
        when "111" => result := LEFT_DATA and operand;
        when "001" | "101" =>
          -- Exclude bit-manipulation and other non-base shift encodings.
          if immediate_op and (CODE(31) /= '0' or CODE(29 downto 26) /= "0000" or
                               (CODE(14) = '0' and CODE(30) = '1') or
                               ((word_op or XLEN = 32) and CODE(25) = '1')) then
            return;
          end if;
          if word_op or XLEN = 32 then
            amount := to_integer(operand(4 downto 0));
          else
            amount := to_integer(operand(5 downto 0));
          end if;
          if CODE(14) = '0' then
            result := shift_left(LEFT_DATA, amount);
          elsif CODE(30) = '1' then
            if word_op then
              result := unsigned(resize(shift_right(signed(LEFT_DATA(31 downto 0)), amount), XLEN));
            else
              result := unsigned(shift_right(signed(LEFT_DATA), amount));
            end if;
          elsif word_op then
            result := resize(shift_right(LEFT_DATA(31 downto 0), amount), XLEN);
          else
            result := shift_right(LEFT_DATA, amount);
          end if;
        when others =>
          return;
      end case;
      if word_op then
        result := unsigned(resize(signed(result(31 downto 0)), XLEN));
      end if;
      value     := result;
      available := true;
    end procedure predict_integer;

    -- Verify a consumer against previously published operands before replacing its destination.
    procedure check_forwarding (
      -- Read prior state only, including when a source is also the destination.
      constant CODE      : in std_logic_vector(31 downto 0);
      constant SOURCE_A  : in publication_t;
      constant SOURCE_B  : in publication_t;
      constant OBSERVED  : in unsigned;
      constant PREDICTED : in boolean
    ) is
      -- Distinguish immediate fields from a second register dependency.
      constant OPERATION : bit_operation_t := bit_operation(CODE);
      constant USES_B    : boolean         := CODE(5) = '1';

      -- Compute each shifted bit directly, including the arithmetic fill.
      variable width    : natural range 32 to 64      := XLEN;
      variable amount   : natural range 0 to 63;
      variable origin   : integer range -63 to 126;
      variable expected : unsigned(XLEN - 1 downto 0) := (others => '0');
    begin
      if OPERATION = OTHER_OP or not SOURCE_A.valid or (USES_B and not SOURCE_B.valid) then
        return;
      end if;
      if CODE(3) = '1' then
        width := 32;
      end if;
      if OPERATION = COUNT_LEADING or OPERATION = COUNT_TRAILING or OPERATION = COUNT_ONES then
        expected := bit_count(OPERATION, SOURCE_A.data(width - 1 downto 0));
      else
        if USES_B then
          amount := to_integer(SOURCE_B.data(5 downto 0)) mod width;
        else
          amount := to_integer(unsigned(CODE(25 downto 20))) mod width;
        end if;
        for pos in 0 to width - 1 loop
          if OPERATION = SHIFT_LOGICAL_LEFT then
            origin := pos - amount;
          else
            origin := pos + amount;
          end if;
          if origin >= 0 and origin < width then
            expected(pos) := SOURCE_A.data(origin);
          elsif OPERATION = SHIFT_SIGNED_RIGHT then
            expected(pos) := SOURCE_A.data(width - 1);
          end if;
        end loop;
        -- RV64 word shifts always sign-extend the low word, even for logical shifts.
        for pos in width to XLEN - 1 loop
          expected(pos) := expected(width - 1);
        end loop;
      end if;
      assert OBSERVED = expected
        report "Incorrect forwarded " & bit_operation_t'image(OPERATION) & " result" severity failure;
      case OPERATION is
        when COUNT_LEADING => cover_pipeline(CLZ_CHECK);
        when COUNT_TRAILING => cover_pipeline(CTZ_CHECK);
        when COUNT_ONES => cover_pipeline(CPOP_CHECK);
        when others => cover_pipeline(SHIFT_CHECK);
      end case;
      if CODE(3) = '1' then
        cover_pipeline(BIT_WORD_CHECK);
      end if;
      if SOURCE_A.data(width - 1 downto 0) = 0 then
        cover_pipeline(BIT_ZERO_CHECK);
      end if;
      if not PREDICTED then
        cover_pipeline(BIT_OPAQUE_CHECK);
      end if;
      if SOURCE_A.lane = OLDER_LANE or (USES_B and SOURCE_B.lane = OLDER_LANE) then
        cover_pipeline(BIT_OLDER_CHECK);
      end if;
      if SOURCE_A.lane = YOUNGER_LANE or (USES_B and SOURCE_B.lane = YOUNGER_LANE) then
        cover_pipeline(BIT_YOUNGER_CHECK);
      end if;
    end procedure check_forwarding;

    -- Match the accepted tohost write with its architectural store. The bus
    -- supplies the physical address and byte enables. A known bare address
    -- and its scalar payload can also be checked against older producers.
    procedure observe_host_store (
      -- Instruction bytes were checked against the program before this call.
      constant CODE : in std_logic_vector(31 downto 0);
      constant BASE : in publication_t;
      constant DATA : in publication_t;
      constant SATP : in std_logic_vector;
      -- Commit is terminal only after confirming the corresponding write.
      variable observed_store : out boolean
    ) is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- A scalar store uses a signed S-type offset. An AMO has no offset.
      variable address : unsigned(XLEN - 1 downto 0);
      variable offset  : signed(11 downto 0);
    begin
      --------------------------------------------------------------------------
      -- Body
      --------------------------------------------------------------------------
      observed_store := false;
      case CODE(6 downto 0) is
        when "0100011" | "0100111" =>
          offset := signed(std_logic_vector'(CODE(31 downto 25) & CODE(11 downto 7)));
          if CODE(6 downto 0) = "0100011" and DATA.valid then
            assert std_logic_vector(DATA.data(31 downto 0)) = seen.status
              report "Retired host store data mismatch" severity failure;
          end if;
        when "0101111" =>
          assert CODE(31 downto 27) /= "00010" report "Load reservation cannot write tohost" severity failure;
          offset := (others => '0');
        when others =>
          return;
      end case;
      assert CODE(14 downto 12) = "010" or CODE(14 downto 12) = "011"
        report "Invalid retired host store size" severity failure;
      if BASE.valid and SATP = std_logic_vector'(SATP'range => '0') then
        address := BASE.data + unsigned(resize(offset, XLEN));
        assert address = TOHOST report "Retired host store address mismatch" severity failure;
      end if;
      observed_store := true;
    end procedure observe_host_store;

    -- Observe actual requests separately from acknowledged RAM writes.
    procedure check_access is
      -- State advances only when the corresponding physical transfer is seen.
      variable expected : access_expectation_t;
      variable lane     : natural;
    begin
      assert not is_x(dmem_req) report "Unknown P1 memory request" severity failure;
      if dmem_req = '0' then
        return;
      end if;
      case next_access is
        when DATA_STORE => expected := (16#800#, '1', 80);
        when DATA_LOAD => expected := (16#800#, '0', 0);
        when RESULT_STORE => expected := (16#804#, '1', 81);
        when HOST_STORE => expected := (TOHOST_OFFSET, '1', 1);
        when others =>
          assert false report "Unexpected P1 transfer" severity failure;
          return;
      end case;
      assert not is_x(dmem_adr) and dmem_size = "010" and dmem_we = expected.writing and
             unsigned(dmem_adr) = resize(RESET_PC, XLEN) + expected.displacement
        report "Incorrect or speculative P1 transfer at " & to_hstring(dmem_adr) severity failure;
      lane := (expected.displacement mod (XLEN / 8)) * 8;
      if expected.writing = '1' then
        assert dmem_d(lane + 31 downto lane) = std_logic_vector(to_unsigned(expected.payload, 32))
          report "Unexpected P1 store payload at " & to_hstring(dmem_adr) severity failure;
      end if;
      report "P1 bus cycle=" & natural'image(cycle_id) & " address=" & to_hstring(dmem_adr) &
             " write=" & std_logic'image(dmem_we) & " lane=" & to_hstring(dmem_d(lane + 31 downto lane));
      next_access := access_kind_t'succ(next_access);
    end procedure check_access;

    -- Track all 80 compressed producers through more than two full tag wraps.
    procedure check_precision (
      -- Keep the first and second retirements separate, in publication order.
      constant ITEM : in retirement_t
    ) is
      -- Compare each destination and value to the loop index, independently of RAT state.
      variable offset_pc : unsigned(XLEN - 1 downto 0);
      variable value     : unsigned(XLEN - 1 downto 0);
    begin
      offset_pc := unsigned(ITEM.pc(XLEN - 1 downto 0)) - resize(RESET_PC, XLEN);
      value     := unsigned(ITEM.result(XLEN - 1 downto 0));
      report "P1 commit cycle=" & natural'image(cycle_id) & " pc=" & to_hstring(ITEM.pc) &
             " raw=" & to_hstring(ITEM.raw_instruction) & " trap=" & std_logic'image(ITEM.exception) &
             " we=" & std_logic'image(ITEM.write_enable) & " rd=" & to_hstring(ITEM.destination) &
             " value=" & to_hstring(value);
      if ITEM.exception = '1' then
        assert offset_pc = 16#14C# and ITEM.raw_instruction = x"C0001073" and ITEM.write_enable = '0'
          report "Unexpected P1 trap PC, instruction or register side effect" severity failure;
      elsif offset_pc >= 16#50# and offset_pc < 16#F0# then
        assert offset_pc = 16#50# + 2 * increments and ITEM.write_enable = '1' and
               unsigned(ITEM.destination) = 8 + increments mod 8 and value = 1 + increments / 8
          report "P1 producer lost, repeated or stale after tag wrap" severity failure;
        increments := increments + 1;
      elsif offset_pc = 16#120# then
        assert value = resize(RESET_PC, XLEN) + 16#124# report "Incorrect P1 jump link" severity failure;
      elsif offset_pc = 16#320# then
        assert ITEM.raw_instruction = x"34302673" and value = resize(unsigned'(x"C0001073"), XLEN)
          report "Twelve-stage illegal instruction lost mtval bits" severity failure;
        trap_values := trap_values + 1;
      end if;
    end procedure check_precision;

    -- Compare each retired operation with the program stored in memory.
    procedure check_commit (
      -- One scalar event from the passive commit probe.
      constant ITEM : in retirement_t;
      constant LANE : in producer_lane_t
    ) is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- Decode operands and predict register writes at the active width.
      variable instruction : std_logic_vector(31 downto 0);
      variable raw_code    : std_logic_vector(31 downto 0);
      variable pc          : unsigned(XLEN - 1 downto 0);
      variable expected    : unsigned(XLEN - 1 downto 0);
      variable predict     : boolean    := false;
      variable writes      : boolean;
      variable rd          : natural;
      variable rs1         : natural;
      variable rs2         : natural;
      variable operands    : operands_t := (0, 0, 0);
      -- The divisor may also be the destination, so sample before updating it.
      variable divisor_zero : boolean := false;
      -- Memory transfers span the full FP width independently of XLEN.
      variable fp_data  : unsigned(63 downto 0);
      variable fp_valid : boolean;
    begin
      -- The sequence belongs to the pre-edge state, even during traps and idle cycles.
      assert not is_x(ITEM.valid & ITEM.exception & ITEM.write_enable & ITEM.order_id)
        report "Unknown commit qualifier or sequence" severity failure;
      assert unsigned(ITEM.order_id) = to_unsigned(retired, ITEM.order_id'length)
        report "Missing, duplicate or reordered commit" severity failure;
      assert not (ITEM.valid = '1' and ITEM.exception = '1')
        report "Trapping operation retired" severity failure;
      assert ITEM.valid = '1' or ITEM.write_enable = '0'
        report "Integer write outside a valid commit" severity failure;
      -- Keep the state target through idle cycles, including interrupt entry.
      assert not is_x(ITEM.redirect) report "Unknown redirect request" severity failure;
      if ITEM.redirect = '1' then
        assert not is_x(ITEM.target) and ITEM.target(0) = '0'
          report "Invalid recovery target" severity failure;
        redirect_seen := true;
        target_pc     := unsigned(ITEM.target(XLEN - 1 downto 0));
      end if;
      if ITEM.valid = '0' and ITEM.exception = '0' then
        return;
      end if;
      pc := unsigned(ITEM.pc(XLEN - 1 downto 0));
      assert not is_x(ITEM.pc) and pc(0) = '0'
        report "Invalid retirement address" severity failure;
      if P1_CHECK = 1 then
        check_precision(ITEM);
      end if;
      if trap_pending then
        -- A second fault at the recovery address is also an architectural event.
        assert redirect_seen and pc = target_pc
          report "Wrong recovery PC after trap or return at " & to_hstring(pc) severity failure;
        cover_pipeline(RECOVERY_CHECK);
        trap_pending := false;
      elsif redirect_seen and retired > 0 then
        -- An asynchronous redirect has no synchronous faulting instruction.
        assert pc = target_pc report "Wrong state redirect PC at " & to_hstring(pc) severity failure;
        cover_pipeline(REDIRECT_CHECK);
        if nmi_pending then
          cover_pipeline(NMI_CHECK);
          nmi_pending := false;
        end if;
      end if;
      if redirect_seen then
        successor     := UNPREDICTED;
        redirect_seen := false;
      end if;
      if retired = 0 and ITEM.valid = '1' then
        assert pc = RESET_PC report "Missing reset instruction" severity failure;
      elsif successor /= UNPREDICTED then
        assert pc = predicted_pc or (successor = EITHER_PATH and pc = sequential_pc)
          report "Wrong successor PC at " & to_hstring(pc) & " expected " & to_hstring(predicted_pc) severity failure;
        cover_pipeline(FLOW_CHECK);
        case successor is
          when DIRECT_JUMP | INDIRECT_JUMP => cover_pipeline(JUMP_CHECK);
          when TAKEN_BRANCH => cover_pipeline(TAKEN_CHECK);
          when UNTAKEN_BRANCH => cover_pipeline(UNTAKEN_CHECK);
          when others => null;
        end case;
      end if;
      if ITEM.exception = '1' then
        -- A trapping operation creates no producer and consumes no ordinal.
        assert not seen.done report "Trap before host store retirement" severity failure;
        cover_pipeline(TRAP_CHECK);
        if P12_IF_PAGE /= 0 and fault_delivered then
          assert pc + 2 = resize(RESET_PC, XLEN) + P12_IF_PAGE
            report "Split fetch trap did not preserve the first halfword PC" severity failure;
          cover_pipeline(FAULT_SPLIT_CHECK);
          fault_delivered := false;
        end if;
        for index in floating'range loop
          floating(index).preserved := floating(index).valid;
        end loop;
        last_division := 0;
        trap_pending  := true;
        successor     := UNPREDICTED;
        previous      := (0, 0, 0);
        return;
      end if;
      read_instruction(pc, instruction, raw_code);
      assert not is_x(ITEM.raw_instruction) and ITEM.raw_instruction = raw_code
        report "Raw instruction mismatch at " & to_hstring(pc) severity failure;
      assert not is_x(ITEM.instruction) and ITEM.instruction = instruction
        report "Retired instruction mismatch at " & to_hstring(pc) & " expected " &
               to_hstring(instruction) & " got " & to_hstring(ITEM.instruction) severity failure;
      if resume_pending then
        cover_pipeline(HALT_CHECK);
        resume_pending := false;
      end if;
      if FETCH_BITS = 64 and pc(2) = '1' then
        cover_pipeline(WIDE_CHECK);
      end if;
      sequential_pc := pc + step_bytes;
      rd            := to_integer(unsigned(instruction(11 downto 7)));
      rs1           := to_integer(unsigned(instruction(19 downto 15)));
      rs2           := to_integer(unsigned(instruction(24 downto 20)));
      if seen.done then
        observe_host_store(instruction, published(rs1), published(rs2), ITEM.satp, host_committed);
      end if;
      predict_flow(instruction, pc, sequential_pc, registers(rs1), registers(rs2), known(rs1) = '1',
                   (known(rs1) = '1' and known(rs2) = '1') or rs1 = rs2, successor, predicted_pc);
      writes := rd /= 0;
      case instruction(6 downto 0) is
        when "0110111" | "0010111" =>
          expected := unsigned(resize(signed(instruction(31 downto 12)), XLEN)) sll 12;
          if instruction(5) = '0' then
            expected := expected + pc;
          end if;
          predict := true;
        when "0010011" | "0110011" | "0011011" | "0111011" =>
          if known(rs1) = '1' and (instruction(5) = '0' or known(rs2) = '1') then
            divisor_zero := registers(rs2) = 0 or (instruction(3) = '1' and registers(rs2)(31 downto 0) = 0);
            predict_integer(instruction, registers(rs1), registers(rs2), expected, predict);
            if predict and writes then
              operands.source_a := rs1;
              if instruction(5) = '1' then
                operands.source_b := rs2;
              end if;
            end if;
          end if;
        when "1101111" | "1100111" | "1101101" | "1100101" =>
          expected := sequential_pc;
          predict  := true;
        when "0000011" | "0100011" =>
          writes := instruction(5) = '0' and rd /= 0;
          predict_memory(instruction, registers(rs1), registers(rs2), known(rs1) = '1', known(rs2) = '1',
                         ITEM.satp, expected, predict);
          if predict and writes then
            operands.source_a := rs1;
          end if;
        when "0001111" =>
          writes := false;
          if instruction(14 downto 12) = "000" or instruction(14 downto 12) = "001" then
            fenced := true;
            cover_pipeline(BARRIER_CHECK);
          else
            -- Cache block operations may modify bytes outside the scalar store model.
            invalidate_shadow;
          end if;
        when "0000111" | "0100111" =>
          -- A trapping transfer has already returned without touching either model.
          writes := false;
          predict_memory(instruction, registers(rs1), floating(rs2).bits, known(rs1) = '1',
                         floating(rs2).valid, ITEM.satp, fp_data, fp_valid);
          if instruction(5) = '0' then
            floating(rd) := (fp_valid, false, fp_data);
          end if;
        when "0101111" =>
          -- Atomic memory operations can invalidate earlier bytes.
          invalidate_shadow;
        when "1110011" =>
          if instruction(31 downto 20) = x"180" or instruction(31 downto 25) = "0001001" then
            invalidate_shadow;
          end if;
          if instruction = x"30200073" or instruction = x"10200073" or instruction = x"00200073" then
            trap_pending := true;
            cover_pipeline(RETURN_CHECK);
          end if;
        -- Fused results supersede the last predicted value, including f0.
        when "1000011" | "1000111" | "1001011" | "1001111" =>
          writes             := false;
          floating(rd).valid := false;
        when "1010011" =>
          predict_floating(instruction, registers(rs1), known(rs1) = '1', floating(rs1), floating(rs2),
                           floating(rd), expected, predict);
          -- Only comparisons, conversions to integers, FMV.X and FCLASS write x[rd].
          writes := rd /= 0 and instruction(26 downto 25) /= "11" and (
                                                                       (instruction(31 downto 27) = "10100" and instruction(14 downto 12) <= "010") or
                                                                       (instruction(31 downto 27) = "11000" and (rs2 < 2 or (XLEN = 64 and rs2 < 4)) and
                                                                         (instruction(14 downto 12) <= "100" or instruction(14 downto 12) = "111")) or
                                                                       (instruction(31 downto 27) = "11100" and rs2 = 0 and
                                                                         (instruction(14 downto 12) = "001" or
                                                                           (instruction(14 downto 12) = "000" and (XLEN = 64 or instruction(26 downto 25) /= "01")))));
        when "1100011" | "1100001" =>
          writes := false;
        when others =>
          null;
      end case;
      assert (writes and ITEM.write_enable = '1') or (not writes and ITEM.write_enable = '0')
        report "Unexpected register write enable at " & to_hstring(pc) severity failure;
      if writes then
        assert not is_x(ITEM.destination & ITEM.result) and unsigned(ITEM.destination) = rd
          report "Invalid destination or write data at " & to_hstring(pc) severity failure;
        check_forwarding(instruction, published(rs1), published(rs2), unsigned(ITEM.result(XLEN - 1 downto 0)), predict);
        published(rd) := (true, LANE, unsigned(ITEM.result(XLEN - 1 downto 0)));
        known(rd)     := '0';
        if predict then
          assert unsigned(ITEM.result(XLEN - 1 downto 0)) = expected
            report "Incorrect register value at " & to_hstring(pc) severity failure;
          if instruction(6 downto 0) = "1010011" then
            if instruction(14 downto 12) = "001" then
              cover_pipeline(FP_CLASS_CHECK);
            else
              cover_pipeline(FP_EXPORT_CHECK);
            end if;
            if floating(rs1).preserved then
              cover_pipeline(FP_PRESERVED_CHECK);
            end if;
          end if;
          registers(rd) := expected;
          known(rd)     := '1';
        end if;
      end if;
      -- Count coverage only after a checked architectural event.
      if retired = 0 then
        ICover(events, 2);
      end if;
      -- Sample producer hazards only after the destination and value checks.
      if predict and writes then
        if division_source(operands.source_a) = '1' or division_source(operands.source_b) = '1' then
          cover_pipeline(DIV_USE_CHECK);
        elsif last_division /= 0 and last_division /= rd and
              (instruction(6 downto 0) = "0010011" or
               (instruction(6 downto 0) = "0110011" and instruction(31 downto 25) = "0000000")) then
          cover_pipeline(DIV_INDEPENDENT_CHECK);
        end if;
        if instruction(6 downto 0) = "0000011" then
          cover_pipeline(LOAD_CHECK);
          if fenced then
            cover_pipeline(FENCED_LOAD_CHECK);
          end if;
        end if;
      end if;
      last_division := 0;
      if writes then
        division_source(rd) := '0';
        if predict and instruction(31 downto 25) = "0000001" and
           (instruction(6 downto 0) = "0110011" or instruction(6 downto 0) = "0111011") then
          if instruction(14) = '1' then
            cover_pipeline(DIVIDE_CHECK);
            if divisor_zero then
              cover_pipeline(ZERO_DIVISOR_CHECK);
            end if;
            division_source(rd) := '1';
            last_division       := rd;
          else
            cover_pipeline(MUL_CHECK);
          end if;
        end if;
      end if;
      -- Record adjacent hazards only when the model verified both operations.
      if predict and writes then
        operands.destination := rd;
        if previous.destination /= 0 and
           (previous.destination = operands.source_a or previous.destination = operands.source_b) then
          cover_pipeline(RAW_CHECK);
        end if;
        if previous.source_a = rd or previous.source_b = rd then
          cover_pipeline(WAR_CHECK);
        end if;
        if previous.destination = rd then
          cover_pipeline(WAW_CHECK);
        end if;
      end if;
      previous := operands;
      if step_bytes = 2 then
        cover_pipeline(RVC_CHECK);
      elsif pc(1) = '1' then
        cover_pipeline(SPLIT_CHECK);
        if pc(11 downto 0) = x"FFE" then
          cover_pipeline(PAGE_SPLIT_CHECK);
        end if;
      end if;
      -- Count only accepted, fully checked instructions.
      retired := retired + 1;
    end procedure check_commit;

    -- Consume a complete clock sample, including both sides of the drain interval.
    procedure check_window (
      -- The scalar checker updates architectural state in retirement order.
      constant OLDER   : in retirement_t;
      constant YOUNGER : in retirement_t
    ) is
      -- Remember the independently decoded length across the two scalar checks.
      variable first_length : natural range 2 to 4;
    begin
      assert not is_x(YOUNGER.valid) and not is_x(YOUNGER.write_enable) and YOUNGER.valid = YOUNGER.write_enable
        report "Invalid second commit qualifier or write enable" severity failure;
      if seen.done then
        assert YOUNGER.valid = '0' and dmem_req = '0'
          report "Unexpected operation after the accepted host store" severity failure;
      end if;
      if YOUNGER.valid = '1' then
        assert OLDER.valid = '1' and OLDER.exception = '0' and OLDER.write_enable = '1'
          report "Second commit without an older integer write" severity failure;
        assert not is_x(OLDER.instruction & YOUNGER.instruction) and
               simple_integer(OLDER.instruction) and simple_integer(YOUNGER.instruction)
          report "Illegal paired operation" severity failure;
        assert OLDER.instruction(11 downto 7) /= YOUNGER.instruction(11 downto 7)
          report "Paired writes to the same register" severity failure;
        assert not reads_register(YOUNGER.instruction, OLDER.instruction(11 downto 7))
          report "Paired operation reads the older destination" severity failure;
      end if;
      if YOUNGER.valid = '1' then
        check_commit(OLDER, OLDER_LANE);
      else
        check_commit(OLDER, SCALAR_LANE);
      end if;
      if YOUNGER.valid = '1' then
        first_length := step_bytes;
        check_commit(YOUNGER, YOUNGER_LANE);
        assert first_length = step_bytes report "Mixed lengths in paired commit" severity failure;
        cover_pipeline(PAIR_CHECK);
        if first_length = 2 then
          cover_pipeline(PAIR_SHORT_CHECK);
        else
          cover_pipeline(PAIR_WORD_CHECK);
        end if;
        if reads_register(OLDER.instruction, YOUNGER.destination) then
          cover_pipeline(PAIR_WAR_CHECK);
        end if;
        if known(to_integer(unsigned(OLDER.destination))) = '1' and
           known(to_integer(unsigned(YOUNGER.destination))) = '1' then
          cover_pipeline(PAIR_RESULTS_CHECK);
        end if;
      elsif OLDER.valid = '1' then
        cover_pipeline(SINGLE_CHECK);
      end if;
    end procedure check_window;

    -- Hold a non-destructive x0 debug write until the DUT has drained older work.
    procedure drive_events is
    begin
      cycle_id := cycle_id + 1;
      ext_nmi  <= '0';
      if cycle_id = P12_NMI_AT then
        ext_nmi     <= '1';
        nmi_pending := true;
      end if;
      if cycle_id = P12_HALT_AT then
        dbg_stall <= '1';
      elsif dbg_stall = '1' then
        if not halt_acked then
          dbg_strb <= '1';
        elsif dbg_strb = '1' then
          dbg_strb <= '0';
        else
          dbg_stall      <= '0';
          resume_pending := true;
        end if;
      end if;
    end procedure drive_events;

    -- Only a fetch at the architectural reset vector can start a program.
    procedure load (
      -- Address and transfer parameters supplied by the requester.
      constant ADDRESS     : in word_t;
      constant INSTRUCTION : in boolean;
      -- Return the word read at the requested address.
      variable value : out std_logic_vector
    ) is
    begin
      read_word(ram, ADDRESS, value);
      if INSTRUCTION then
        assert not is_x(ADDRESS) and ADDRESS(1 downto 0) = "00" and (FETCH_BITS = 32 or ADDRESS(2) = '0')
          report "Unaligned instruction fetch" severity failure;
        if seen.fetches = 0 then
          assert unsigned(ADDRESS) = RESET_PC report "Unexpected reset vector" severity failure;
        end if;
        seen.fetches := seen.fetches + 1;
        if seen.fetches = 1 then
          ICover(events, 0);
        end if;
      end if;
    end procedure load;

    -- Apply enabled lanes and reject a partial or duplicate host write.
    procedure store (
      -- Address and transfer parameters supplied by the requester.
      constant ADDRESS : in word_t;
      constant DATA    : in word_t;
      constant MASK    : in mask_t
    ) is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- Locate the host status field within the write data.
      variable lane : natural;
    begin
      write_word(ram, ADDRESS, DATA, MASK);
      seen.stores := seen.stores + 1;
      if unsigned(ADDRESS) = TOHOST then
        lane        := TOHOST_OFFSET mod MASK'length;
        assert not seen.done and MASK(lane + 3 downto lane) = "1111"
          report "Invalid tohost byte enables" severity failure;
        seen.status := DATA(8 * lane + 31 downto 8 * lane);
        seen.done   := true;
      end if;
    end procedure store;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    load_image(ram, HEX_FILE);
    -- Individual software images exercise different pipeline coverage bins.
    pipeline_events := NewID("Architectural pipeline coverage");
    for kind in pipeline_bin_t loop
      AddBins(pipeline_events, pipeline_bin_t'image(kind), GenBin(pipeline_bin_t'pos(kind)));
    end loop;
    events          := NewID("Program interface activity");
    AddBins(events, "Instruction fetch", GenBin(0));
    AddBins(events, "Host completion", GenBin(1));
    AddBins(events, "Checked commit", GenBin(2));
    expected_status := NewID("Program exit value");
    Push(expected_status, 1);
    while not seen.done loop
      -- The instruction return is prepared on the opposite edge from capture.
      wait until falling_edge(clk);
      if_parcel_valid      <= (others => '0');
      if_stall_nxt_pc      <= '1';
      if_parcel_page_fault <= '0';
      if rstn = '1' then
        drive_events;
      end if;
      if rstn = '1' and if_stall = '0' and if_flush = '0' then
        load(if_nxt_pc, true, instruction_beat);
        if_parcel_pc    <= if_nxt_pc;
        if_parcel       <= instruction_beat;
        if_parcel_valid <= (others => '1');
        if P12_IF_PAGE /= 0 and unsigned(if_nxt_pc) = resize(RESET_PC, XLEN) + P12_IF_PAGE then
          if_parcel_page_fault <= '1';
          fault_delivered      := true;
        end if;
        if_stall_nxt_pc <= '0';
      end if;
      wait until rising_edge(clk);
      dmem_ack        <= '0';
      dmem_misaligned <= '0';
      if rstn = '1' then
        if dbg_stall = '1' and dbg_strb = '1' and dbg_ack = '1' then
          assert not halt_acked report "Duplicate debug acknowledgement" severity failure;
          halt_acked := true;
        end if;
        if P1_CHECK = 1 then
          check_access;
        end if;
        check_window(retirement, second_retirement);
        if queue(MEM_LATENCY).pending then
          dat_state := queue(MEM_LATENCY);
          if to_integer(unsigned(dat_state.address(2 downto 0))) mod (2 ** to_integer(unsigned(dat_state.size))) /= 0 then
            dmem_misaligned <= '1';
          else
            dmem_ack <= '1';
            if dat_state.writing then
              store(dat_state.address, dat_state.data, byte_mask(dat_state.address, dat_state.size));
            else
              load(dat_state.address, false, sample);
              dmem_q <= sample;
            end if;
          end if;
        end if;
        for i in MEM_LATENCY downto 1 loop
          queue(i) := queue(i - 1);
        end loop;
        queue(0).pending := dmem_req = '1';
        queue(0).writing := dmem_we = '1';
        queue(0).address := dmem_adr;
        queue(0).data    := dmem_d;
        queue(0).size    := dmem_size;
      end if;
    end loop;
    -- Stop instruction delivery and observe the stream up to the accepted
    -- host store. The program watchdog bounds a missing retirement.
    if_parcel_valid <= (others => '0');
    if_stall_nxt_pc <= '1';
    while not host_committed loop
      wait until rising_edge(clk);
      dmem_ack <= '0';
      if P1_CHECK = 1 then
        cycle_id := cycle_id + 1;
      end if;
      check_window(retirement, second_retirement);
    end loop;
    -- Allow passive trace writers to finish this edge without another clock.
    wait for 0 ns;
    if P1_CHECK = 1 then
      assert increments = 80 and hits(PAIR_SHORT_CHECK) > 0 and hits(RAW_CHECK) >= 6
        report "Missing paired writes or dependent chain in P1" severity failure;
      assert hits(TAKEN_CHECK) = 1 and hits(JUMP_CHECK) = 1 and hits(TRAP_CHECK) = 1 and
             hits(RETURN_CHECK) = 1 and trap_values = 1
        report "Incomplete P1 recovery sequence" severity failure;
      assert next_access = DRAINED and seen.stores = 3 report "Incomplete P1 memory sequence" severity failure;
      report "P1 checked 80 producers, recovery, mtval and stores";
    end if;
    assert retired > 0 report "No observed commit" severity failure;
    assert P12_NMI_AT = 0 or hits(NMI_CHECK) = 1 report "Missing NMI handler retirement" severity failure;
    assert P12_HALT_AT = 0 or hits(HALT_CHECK) = 1 report "Missing debug acknowledge or resume" severity failure;
    assert P12_IF_PAGE = 0 or hits(FAULT_SPLIT_CHECK) = 1 report "Missing split page trap" severity failure;
    report "Checked retirements " & natural'image(retired);
    for kind in pipeline_bin_t loop
      report "Pipeline coverage " & pipeline_bin_t'image(kind) & " " & natural'image(hits(kind));
    end loop;
    AffirmIf(retired > 0, "Program retired at least one instruction");
    AffirmIf(seen.fetches > 0, "Program fetched at least one instruction");
    AffirmIf(seen.stores > 0, "Program wrote completion status");
    AffirmIf(not WRAPPER or debug_done = '1', "Wrapper acknowledged debug access");
    if seen.status = x"00000001" then
      Check(expected_status, 1);
    else
      Check(expected_status, 0);
    end if;
    ICover(events, 1);
    AffirmIf(Empty(expected_status) and GetCheckCount(expected_status) = 1, "Completion scoreboard drained");
    AffirmIf(IsCovered(events), "Program interface coverage");
    ReportAlerts;
    assert GetAlertCount = 0 and GetAffirmCount > 0 report "OSVVM program failure" severity failure;
    assert seen.status = x"00000001" and seen.fetches > 0 and seen.stores > 0
      report "Program failed with tohost " & to_hstring(seen.status) severity failure;
    assert not WRAPPER or debug_done = '1' report "Debug sequence incomplete" severity failure;
    report "Program fetches " & natural'image(seen.fetches) & " stores " & natural'image(seen.stores) &
           " tohost " & to_hstring(seen.status);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_memory;

end architecture test;
