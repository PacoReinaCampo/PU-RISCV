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
    MAX_CYCLES       : positive := 1000000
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
  signal debug_done           : std_logic                           := '0';
  signal rstn                 : std_logic                           := '0';
  signal clk                  : std_logic                           := '0';
  signal if_stall_nxt_pc      : std_logic                           := '1';
  signal if_nxt_pc            : std_logic_vector(XLEN - 1 downto 0);
  signal if_stall             : std_logic;
  signal if_flush             : std_logic;
  signal if_parcel            : std_logic_vector(32 - 1 downto 0)   := (others => '0');
  signal if_parcel_pc         : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal if_parcel_valid      : std_logic_vector(2 - 1 downto 0)    := (others => '0');
  signal if_parcel_misaligned : std_logic                           := '0';
  signal if_parcel_page_fault : std_logic                           := '0';
  signal dmem_adr             : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_d               : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_q               : std_logic_vector(XLEN - 1 downto 0) := (others => '0');
  signal dmem_we              : std_logic;
  signal dmem_size            : std_logic_vector(3 - 1 downto 0);
  signal dmem_req             : std_logic;
  signal dmem_ack             : std_logic                           := '0';
  signal dmem_err             : std_logic                           := '0';
  signal dmem_misaligned      : std_logic                           := '0';
  signal dmem_page_fault      : std_logic                           := '0';

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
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
      WRAPPER          => WRAPPER
    )
    port map (
      rstn                 => rstn,
      clk                  => clk,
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

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Local memory, progress counters and pending bus operations.
    variable ram       : memory_t;
    variable seen      : observation_t := (0, 0, false, (others => '0'));
    variable sample    : word_t;
    variable dat_state : transaction_t;
    variable queue     : queue_t;
    -- Record independent transaction goals and the expected software result.
    variable events          : CoverageIDType;
    variable expected_status : ScoreboardIDType;

    -- Compare committed words to independently addressed program bytes.
    variable retired : natural := 0;
    -- The writeback registers hold their values when the previous edge stalled.
    variable stalled_at_capture : std_logic := '0';
    -- An exception can leave one younger word ahead of the trap target.
    variable redirect_window : natural range 0 to 2 := 0;
    variable target_pc       : unsigned(XLEN - 1 downto 0);
    variable sequential_pc   : unsigned(XLEN - 1 downto 0);
    variable step_bytes      : natural range 2 to 4;
    variable check_next      : boolean              := false;
    -- Only x0 has an architectural value before a predicted write.
    variable registers : registers_t                   := (others => (others => '0'));
    variable known     : std_logic_vector(31 downto 0) := (0 => '1', others => '0');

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
      variable code : out std_logic_vector(31 downto 0)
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
        code       := upper & half;
        step_bytes := 4;
      else
        code       := expected_c(half);
        assert code /= x"FFFFFFFF" report "Reserved compressed instruction" severity failure;
        step_bytes := 2;
      end if;
    end procedure read_instruction;

    -- Compare each retired operation with the program stored in memory.
    procedure check_writeback (
      -- One unfiltered writeback observation from the passive probe.
      constant ITEM : in retirement_t
    ) is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- Decode operands and predict register writes at the active width.
      variable instruction : std_logic_vector(31 downto 0);
      variable held        : std_logic;
      variable pc          : unsigned(XLEN - 1 downto 0);
      variable expected    : unsigned(XLEN - 1 downto 0);
      variable predict     : boolean := false;
      variable writes      : boolean;
      variable rd          : natural;
      variable rs1         : natural;
      variable rs2         : natural;
    begin
      -- The current stall belongs to the next instruction in the memory stage.
      held               := stalled_at_capture;
      stalled_at_capture := ITEM.stall;
      -- Trap entry can redirect the next fetch while the pipeline drains.
      if ITEM.redirect = '1' then
        redirect_window := 2;
        target_pc       := unsigned(ITEM.target(XLEN - 1 downto 0));
      end if;
      if ITEM.exception = '1' then
        check_next := false;
        return;
      end if;
      if ITEM.bubble = '1' or held = '1' then
        return;
      end if;
      assert ITEM.exception = '0' and ITEM.bubble = '0' and held = '0'
        report "Unknown writeback qualification" severity failure;
      pc := unsigned(ITEM.pc(XLEN - 1 downto 0));
      assert not is_x(ITEM.pc) and pc(0) = '0'
        report "Invalid retirement address" severity failure;
      if redirect_window > 0 then
        redirect_window := redirect_window - 1;
        if pc = target_pc then
          check_next      := false;
          redirect_window := 0;
        end if;
      end if;
      if retired = 0 then
        assert pc = RESET_PC report "Missing reset instruction" severity failure;
      elsif check_next and pc /= sequential_pc then
        -- Branch, fence and system instructions can be consumed before writeback.
        read_instruction(sequential_pc, instruction);
        assert instruction(6 downto 2) = "11000" or instruction(6 downto 0) = "1110011" or
               instruction(6 downto 0) = "0001111"
          report "Missing or reordered retirement at " & to_hstring(pc) severity failure;
      end if;
      read_instruction(pc, instruction);
      assert not is_x(ITEM.instruction) and ITEM.instruction = instruction
        report "Retired instruction mismatch at " & to_hstring(pc) & " expected " &
               to_hstring(instruction) & " got " & to_hstring(ITEM.instruction) severity failure;
      sequential_pc := pc + step_bytes;
      check_next    := false;
      rd            := to_integer(unsigned(instruction(11 downto 7)));
      rs1           := to_integer(unsigned(instruction(19 downto 15)));
      rs2           := to_integer(unsigned(instruction(24 downto 20)));
      writes        := rd /= 0;
      case instruction(6 downto 0) is
        when "0110111" | "0010111" =>
          expected := unsigned(resize(signed(instruction(31 downto 12)), XLEN)) sll 12;
          if instruction(5) = '0' then
            expected := expected + pc;
          end if;
          predict    := true;
          check_next := true;
        when "0010011" =>
          if instruction(14 downto 12) = "000" and known(rs1) = '1' then
            expected := registers(rs1) + unsigned(resize(signed(instruction(31 downto 20)), XLEN));
            predict  := true;
          end if;
          check_next := true;
        when "0110011" =>
          if instruction(14 downto 12) = "000" and known(rs1) = '1' and known(rs2) = '1' then
            if instruction(31 downto 25) = "0000000" then
              expected := registers(rs1) + registers(rs2);
              predict  := true;
            elsif instruction(31 downto 25) = "0100000" then
              expected := registers(rs1) - registers(rs2);
              predict  := true;
            end if;
          end if;
          check_next := true;
        when "1101111" | "1100111" | "1101101" | "1100101" =>
          expected := sequential_pc;
          predict  := true;
        -- F/D/Zfh memory and fused operations never write integer registers.
        when "0000111" | "0100111" | "1000011" | "1000111" | "1001011" | "1001111" =>
          writes := false;
        when "1010011" =>
          -- Only comparisons, conversions to integers, FMV.X and FCLASS write x[rd].
          writes := rd /= 0 and instruction(26 downto 25) /= "11" and (
                                                                       (instruction(31 downto 27) = "10100" and instruction(14 downto 12) <= "010") or
                                                                       (instruction(31 downto 27) = "11000" and (rs2 < 2 or (XLEN = 64 and rs2 < 4)) and
                                                                         (instruction(14 downto 12) <= "100" or instruction(14 downto 12) = "111")) or
                                                                       (instruction(31 downto 27) = "11100" and rs2 = 0 and
                                                                         (instruction(14 downto 12) = "001" or
                                                                           (instruction(14 downto 12) = "000" and (XLEN = 64 or instruction(26 downto 25) /= "01")))));
        when "0100011" | "1100011" | "1100001" | "0001111" =>
          writes := false;
        when others =>
          null;
      end case;
      assert (writes and ITEM.write_enable = '1') or (not writes and ITEM.write_enable = '0')
        report "Unexpected register write enable at " & to_hstring(pc) severity failure;
      if writes then
        assert unsigned(ITEM.destination) = rd and not is_x(ITEM.result)
          report "Invalid destination or write data at " & to_hstring(pc) severity failure;
        known(rd) := '0';
        if predict then
          assert unsigned(ITEM.result(XLEN - 1 downto 0)) = expected
            report "Incorrect register value at " & to_hstring(pc) severity failure;
          registers(rd) := expected;
          known(rd)     := '1';
        end if;
      end if;
      retired := retired + 1;
    end procedure check_writeback;

    -- Only a fetch at the architectural reset vector can start a program.
    procedure load (
      -- Address and transfer parameters supplied by the requester.
      constant ADDRESS     : in word_t;
      constant INSTRUCTION : in boolean;
      -- Return the word read at the requested address.
      variable value : out word_t
    ) is
    begin
      read_word(ram, ADDRESS, value);
      if INSTRUCTION then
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
    events          := NewID("Program interface activity");
    AddBins(events, "Instruction fetch", GenBin(0));
    AddBins(events, "Host completion", GenBin(1));
    expected_status := NewID("Program exit value");
    Push(expected_status, 1);
    while not seen.done loop
      -- The instruction return is prepared on the opposite edge from capture.
      wait until falling_edge(clk);
      if_parcel_valid <= "00";
      if_stall_nxt_pc <= '1';
      if rstn = '1' and if_stall = '0' and if_flush = '0' then
        load(if_nxt_pc, true, sample);
        if_parcel_pc <= if_nxt_pc;
        if XLEN = 64 and if_nxt_pc(2) = '1' then
          sample := std_logic_vector(shift_right(unsigned(sample), 32));
        end if;
        if_parcel       <= sample(31 downto 0);
        if_parcel_valid <= "11";
        if_stall_nxt_pc <= '0';
      end if;
      wait until rising_edge(clk);
      dmem_ack        <= '0';
      dmem_misaligned <= '0';
      if rstn = '1' then
        check_writeback(retirement);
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
    assert retired > 0 report "No observed writeback" severity failure;
    report "Checked retirements " & natural'image(retired);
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
    -- The bus acknowledges tohost before the last instruction reaches writeback.
    for drain in 1 to 5 loop
      wait until rising_edge(clk);
    end loop;
    std.env.finish;
    wait;
  end process p_memory;

end architecture test;
