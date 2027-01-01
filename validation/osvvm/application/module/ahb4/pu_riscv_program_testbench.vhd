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
--              OSVVM / AHB4                                                  --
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

-- Execute a program through the public AHB4 ports and verify the host store.
entity pu_riscv_program_testbench is
  generic (
    -- Processor configuration and local memory response timing.
    XLEN             : positive             := 32;
    MULT_LATENCY     : natural              := 1;
    HAS_FPU          : natural range 0 to 1 := 1;
    HAS_MMU          : natural range 0 to 1 := 1;
    ICACHE_SIZE      : natural              := 4;
    DCACHE_SIZE      : natural              := 4;
    WRITEBUFFER_SIZE : natural              := 0;
    WRAPPER          : boolean              := false;
    MEM_LATENCY      : natural              := 1;
    HEX_FILE         : string               := "test.hex";
    TOHOST_OFFSET    : natural              := 4096;
    MAX_CYCLES       : positive             := 1000000;
    -- Cycle through zero to MEM_LATENCY waits independently on each port.
    MEM_JITTER : natural range 0 to 1 := 0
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

  -- Sampled address phase and response history for one AHB4 port.

  type wait_monitor_t is record
    -- Record active data phases separately from the next pipelined address.
    active  : boolean;
    writing : boolean;
    control : std_logic_vector(XLEN + 14 downto 0);
    payload : word_t;
    -- The passive monitor counts bus edges independently of the driver.
    low_cycles  : natural;
    next_wait   : natural;
    completions : natural;
    total_waits : natural;
    zero_waits  : natural;
    max_waits   : natural;
    reads       : natural;
    sequences   : natural;
    ram_read    : boolean;
  end record wait_monitor_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Public processor connections.
  signal debug_done    : std_logic                               := '0';
  signal hresetn       : std_logic                               := '0';
  signal hclk          : std_logic                               := '0';
  signal pma_cfg_i     : std_logic_vector(4 * 14 - 1 downto 0)   := (others => '0');
  signal pma_adr_i     : std_logic_vector(4 * XLEN - 1 downto 0) := (others => '0');
  signal ins_hsel      : std_logic;
  signal ins_haddr     : std_logic_vector(XLEN - 1 downto 0);
  signal ins_hwdata    : std_logic_vector(XLEN - 1 downto 0);
  signal ins_hrdata    : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal ins_hwrite    : std_logic;
  signal ins_hsize     : std_logic_vector(3 - 1 downto 0);
  signal ins_hburst    : std_logic_vector(3 - 1 downto 0);
  signal ins_hprot     : std_logic_vector(4 - 1 downto 0);
  signal ins_htrans    : std_logic_vector(2 - 1 downto 0);
  signal ins_hmastlock : std_logic;
  signal ins_hready    : std_logic                               := '1';
  signal ins_hresp     : std_logic                               := '0';
  signal dat_hsel      : std_logic;
  signal dat_haddr     : std_logic_vector(XLEN - 1 downto 0);
  signal dat_hwdata    : std_logic_vector(XLEN - 1 downto 0);
  signal dat_hrdata    : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal dat_hwrite    : std_logic;
  signal dat_hsize     : std_logic_vector(3 - 1 downto 0);
  signal dat_hburst    : std_logic_vector(3 - 1 downto 0);
  signal dat_hprot     : std_logic_vector(4 - 1 downto 0);
  signal dat_htrans    : std_logic_vector(2 - 1 downto 0);
  signal dat_hmastlock : std_logic;
  signal dat_hready    : std_logic                               := '1';
  signal dat_hresp     : std_logic                               := '0';
  signal dbg_stall     : std_logic                               := '0';
  signal dbg_strb      : std_logic                               := '0';
  signal dbg_we        : std_logic                               := '0';
  signal dbg_addr      : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');
  signal dbg_dati      : std_logic_vector(XLEN - 1 downto 0)     := (others => '0');

  -- Check acknowledged read data independently of the write request.
  signal dbg_dato : word_t;
  signal dbg_ack  : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported word width" severity failure;
  assert TOHOST_OFFSET mod 4 = 0 and TOHOST_OFFSET < MEMORY_BYTES
    report "Invalid host address" severity failure;

  -- Hold reset for five complete clock periods.
  hclk    <= not hclk after 5 ns;
  hresetn <= '1' after 50 ns;

  -- Route processor requests to the local program memory and monitor.
  u_processor : entity work.pu_riscv_program_dut
    generic map (
      XLEN             => XLEN,
      MULT_LATENCY     => MULT_LATENCY,
      HAS_FPU          => HAS_FPU,
      HAS_MMU          => HAS_MMU,
      ICACHE_SIZE      => ICACHE_SIZE,
      DCACHE_SIZE      => DCACHE_SIZE,
      WRITEBUFFER_SIZE => WRITEBUFFER_SIZE,
      WRAPPER          => WRAPPER
    )
    port map (
      hresetn       => hresetn,
      hclk          => hclk,
      pma_cfg_i     => pma_cfg_i,
      pma_adr_i     => pma_adr_i,
      ins_hsel      => ins_hsel,
      ins_haddr     => ins_haddr,
      ins_hwdata    => ins_hwdata,
      ins_hrdata    => ins_hrdata,
      ins_hwrite    => ins_hwrite,
      ins_hsize     => ins_hsize,
      ins_hburst    => ins_hburst,
      ins_hprot     => ins_hprot,
      ins_htrans    => ins_htrans,
      ins_hmastlock => ins_hmastlock,
      ins_hready    => ins_hready,
      ins_hresp     => ins_hresp,
      dat_hsel      => dat_hsel,
      dat_haddr     => dat_haddr,
      dat_hwdata    => dat_hwdata,
      dat_hrdata    => dat_hrdata,
      dat_hwrite    => dat_hwrite,
      dat_hsize     => dat_hsize,
      dat_hburst    => dat_hburst,
      dat_hprot     => dat_hprot,
      dat_htrans    => dat_htrans,
      dat_hmastlock => dat_hmastlock,
      dat_hready    => dat_hready,
      dat_hresp     => dat_hresp,
      dbg_stall     => dbg_stall,
      dbg_strb      => dbg_strb,
      dbg_we        => dbg_we,
      dbg_addr      => dbg_addr,
      dbg_dati      => dbg_dati,
      dbg_dato      => dbg_dato,
      dbg_ack       => dbg_ack
    );

  -- Configure four PMA regions matching the ROM, host, UART and RAM windows.
  -- Software polls the host mailbox before writing its completion status.
  pma_cfg_i <= "01111100000001" & "10010000000010" & "10110000000011" & "01111110000001";
  pma_adr_i <= std_logic_vector(shift_right(resize(RESET_PC, XLEN) + MEMORY_BYTES, 2)) &
               std_logic_vector(shift_right(TOHOST + 128, 2)) &
               std_logic_vector(shift_right(TOHOST, 2) or to_unsigned(7, XLEN)) &
               std_logic_vector(shift_right(TOHOST, 2));

  -- A wrapper run exercises the debug bus before releasing the processor.
  p_debug : process
    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Wait for the acknowledged request and insert a gap between accesses.
    procedure debug_access (
      -- Address and transfer parameters supplied by the requester.
      constant ADDRESS : in natural;
      constant DATA    : in natural;
      constant WRITING : in std_logic
    ) is
    begin
      wait until falling_edge(hclk);
      dbg_addr <= std_logic_vector(to_unsigned(ADDRESS, XLEN));
      dbg_dati <= std_logic_vector(to_unsigned(DATA, XLEN));
      dbg_strb <= '1';
      dbg_we   <= WRITING;
      for cycle in 1 to 256 loop
        wait until rising_edge(hclk);
        assert not is_x(dbg_ack) report "Unknown debug acknowledge" severity failure;
        exit when dbg_ack = '1';
        assert cycle < 256 report "Debug acknowledge timeout" severity failure;
      end loop;
      if WRITING = '0' then
        assert dbg_dato = std_logic_vector(to_unsigned(DATA, XLEN))
          report "Debug control readback mismatch " & to_hstring(dbg_dato) severity failure;
      end if;
      dbg_strb <= '0';
      dbg_we   <= '0';
      wait until rising_edge(hclk);
    end procedure debug_access;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    if WRAPPER then
      wait until hresetn = '1';
      wait until rising_edge(hclk);
      dbg_stall  <= '1';
      debug_access(0, 1, '1');
      debug_access(0, 1, '0');
      debug_access(0, 0, '1');
      debug_access(0, 0, '0');
      debug_access(1, 0, '1');
      dbg_stall  <= '0';
      debug_done <= '1';
      report "Module debug acknowledgements 5";
    end if;
    wait;
  end process p_debug;

  -- Bound all waits, including an unacknowledged debug request.
  p_watchdog : process
  begin
    for cycle in 1 to MAX_CYCLES loop
      wait until rising_edge(hclk);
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
    variable ins_state : transaction_t;
    -- The RAM driver advances its own beat number only on acceptance.
    variable ins_issued : natural := 0;
    variable dat_issued : natural := 0;
    -- Independent, passive observations of each transfer including burst beats.
    variable ins_monitor : wait_monitor_t := (false, false, (others => '0'), (others => '0'), 0, 0, 0, 0, 0, 0, 0, 0, false);
    variable dat_monitor : wait_monitor_t := (false, false, (others => '0'), (others => '0'), 0, 0, 0, 0, 0, 0, 0, 0, false);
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

    -- Keep fixed latency unchanged unless the variable profile is selected.
    procedure schedule_wait (
      -- This index is local to the selected memory port.
      variable issued       : inout natural;
      variable delay_cycles : out natural
    ) is
    begin
      if MEM_JITTER = 1 then
        delay_cycles := issued mod (MEM_LATENCY + 1);
      else
        delay_cycles := MEM_LATENCY;
      end if;
      issued := issued + 1;
    end procedure schedule_wait;

    -- Count sampled HREADY lows, then verify the completed transfer independently.
    procedure observe_wait (
      -- The data phase belongs to the previously accepted address.
      variable history : inout wait_monitor_t;
      -- Sample HREADY at the same edge as the address and data phases.
      constant READY : in std_logic;
      -- Check the next address phase and retain all control fields during a wait.
      constant SELECTED : in std_logic;
      constant TRANSFER : in std_logic_vector(1 downto 0);
      constant WRITING  : in std_logic;
      constant ADDRESS  : in word_t;
      constant FIELDS   : in std_logic_vector;
      -- Check data stability only for a previously accepted write.
      constant WRITE_DATA : in word_t
    ) is
      -- Hold the complete following address phase until HREADY rises.
      variable control : std_logic_vector(XLEN + 14 downto 0);
    begin
      control := SELECTED & TRANSFER & WRITING & ADDRESS & FIELDS;
      assert not is_x(READY & SELECTED & TRANSFER) report "Unknown AHB4 handshake" severity failure;
      if history.low_cycles > 0 then
        assert history.control = control report "AHB4 address changed during a wait" severity failure;
        assert not history.writing or history.payload = WRITE_DATA
          report "AHB4 write data changed during a wait" severity failure;
      end if;
      if READY = '0' then
        assert history.active report "AHB4 wait without an active data phase" severity failure;
        history.control    := control;
        history.payload    := WRITE_DATA;
        history.low_cycles := history.low_cycles + 1;
        assert history.low_cycles <= history.next_wait report "Wrong AHB4 wait count" severity failure;
        return;
      end if;
      if history.active then
        assert history.low_cycles = history.next_wait report "Wrong AHB4 wait count" severity failure;
        history.completions := history.completions + 1;
        history.total_waits := history.total_waits + history.low_cycles;
        if history.low_cycles = 0 then
          history.zero_waits := history.zero_waits + 1;
          ICover(events, 3);
        end if;
        if history.low_cycles = MEM_LATENCY then
          history.max_waits := history.max_waits + 1;
          ICover(events, 4);
          history.next_wait := 0;
        else
          history.next_wait := history.next_wait + 1;
        end if;
        history.low_cycles := 0;
      end if;
      history.active  := TRANSFER(1) = '1';
      history.writing := WRITING = '1';
      if history.active then
        assert SELECTED = '1' and not is_x(control) report "Invalid active AHB4 control" severity failure;
        if WRITING = '0' then
          history.reads := history.reads + 1;
          -- Host and UART accesses intentionally bypass the data cache.
          if unsigned(ADDRESS) >= RESET_PC and unsigned(ADDRESS) < resize(RESET_PC, XLEN) + MEMORY_BYTES and
             (unsigned(ADDRESS) < TOHOST or unsigned(ADDRESS) >= TOHOST + 128) then
            history.ram_read := true;
          end if;
        end if;
        if TRANSFER = "11" then
          history.sequences := history.sequences + 1;
        end if;
      end if;
    end procedure observe_wait;

    -- The terminal host write must complete. Speculative fetches may remain in flight.
    procedure check_profile is
    begin
      assert dat_monitor.completions = dat_issued and not dat_monitor.active and
             ins_monitor.completions + boolean'pos(ins_monitor.active) = ins_issued
        report "AHB4 outstanding transfer mismatch at tohost" severity failure;
      assert ins_monitor.zero_waits > 0 and dat_monitor.zero_waits > 0 and
             (ins_monitor.completions <= MEM_LATENCY or ins_monitor.max_waits > 0) and
             (dat_monitor.completions <= MEM_LATENCY or dat_monitor.max_waits > 0)
        report "AHB4 latency endpoints not exercised" severity failure;
      assert (ICACHE_SIZE > 0) = (ins_monitor.sequences > 0)
        report "Unexpected instruction cache refill activity" severity failure;
      assert DCACHE_SIZE = 0 or not dat_monitor.ram_read or dat_monitor.sequences > 0
        report "Missing data cache refill for a cold RAM read" severity failure;
      assert DCACHE_SIZE > 0 or dat_monitor.sequences = 0
        report "Data refill with cache disabled" severity failure;
      report "P2 AHB4 I=" & natural'image(ICACHE_SIZE) & " D=" & natural'image(DCACHE_SIZE) &
             " max=" & natural'image(MEM_LATENCY) & " i_done=" & natural'image(ins_monitor.completions) &
             " i_wait=" & natural'image(ins_monitor.total_waits) & " i_seq=" & natural'image(ins_monitor.sequences) &
             " d_done=" & natural'image(dat_monitor.completions) & " d_wait=" & natural'image(dat_monitor.total_waits) &
             " d_seq=" & natural'image(dat_monitor.sequences) & " d_reads=" & natural'image(dat_monitor.reads);
    end procedure check_profile;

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
    events := NewID("Program interface activity");
    AddBins(events, "Instruction fetch", GenBin(0));
    AddBins(events, "Host completion", GenBin(1));
    if MEM_JITTER = 1 then
      AddBins(events, "Zero wait response", GenBin(3));
      AddBins(events, "Maximum wait response", GenBin(4));
    end if;
    expected_status := NewID("Program exit value");
    Push(expected_status, 1);
    while not seen.done loop
      wait until rising_edge(hclk);
      if hresetn = '1' then
        check_writeback(retirement);
        if MEM_JITTER = 1 then
          observe_wait(ins_monitor, ins_hready, ins_hsel, ins_htrans, ins_hwrite,
                       ins_haddr, ins_hsize & ins_hburst & ins_hprot & ins_hmastlock, ins_hwdata);
          observe_wait(dat_monitor, dat_hready, dat_hsel, dat_htrans, dat_hwrite,
                       dat_haddr, dat_hsize & dat_hburst & dat_hprot & dat_hmastlock, dat_hwdata);
        end if;
        -- Apply instruction and data handshakes in a deterministic order.
        if ins_hready = '1' then
          if ins_state.pending and ins_state.writing then
            store(ins_state.address, ins_hwdata, ins_state.mask);
          end if;
          ins_state.pending := ins_htrans(1) = '1';
          if ins_state.pending then
            ins_state.address := ins_haddr;
            ins_state.writing := ins_hwrite = '1';
            if ins_state.writing then
              ins_state.mask := byte_mask(ins_haddr, ins_hsize);
            else
              load(ins_haddr, true, sample);
              ins_hrdata <= sample;
            end if;
            schedule_wait(ins_issued, ins_state.delay);
            if ins_state.delay > 0 then
              ins_hready <= '0';
            end if;
          end if;
        elsif ins_state.delay > 0 then
          ins_state.delay := ins_state.delay - 1;
          if ins_state.delay = 0 then
            ins_hready <= '1';
          end if;
        end if;

        if dat_hready = '1' then
          if dat_state.pending and dat_state.writing then
            store(dat_state.address, dat_hwdata, dat_state.mask);
          end if;
          dat_state.pending := dat_htrans(1) = '1';
          if dat_state.pending then
            dat_state.address := dat_haddr;
            dat_state.writing := dat_hwrite = '1';
            if dat_state.writing then
              dat_state.mask := byte_mask(dat_haddr, dat_hsize);
            else
              load(dat_haddr, false, sample);
              dat_hrdata <= sample;
            end if;
            schedule_wait(dat_issued, dat_state.delay);
            if dat_state.delay > 0 then
              dat_hready <= '0';
            end if;
          end if;
        elsif dat_state.delay > 0 then
          dat_state.delay := dat_state.delay - 1;
          if dat_state.delay = 0 then
            dat_hready <= '1';
          end if;
        end if;
      end if;
    end loop;
    if MEM_JITTER = 1 then
      check_profile;
    end if;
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
      wait until rising_edge(hclk);
    end loop;
    std.env.finish;
    wait;
  end process p_memory;

end architecture test;
