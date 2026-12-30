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
--              pu_riscv_core unit testbench                                  --
--              VHDL procedures                                               --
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
  use work.pu_riscv_core_unit_procedures_pkg.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Drive and sample the core DUT directly at RV32 or RV64.
entity pu_riscv_core_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_core_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_core_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant PLEN                  : integer                       := XLEN;
  constant ILEN                  : integer                       := 64;
  constant EXCEPTION_SIZE        : integer                       := 16;
  constant PC_INIT               : std_logic_vector(63 downto 0) := x"0000000000000200";
  constant HAS_USER              : std_logic                     := '1';
  constant HAS_SUPER             : std_logic                     := '1';
  constant HAS_HYPER             : std_logic                     := '1';
  constant HAS_BPU               : std_logic                     := '1';
  constant HAS_FPU               : std_logic                     := '1';
  constant HAS_MMU               : std_logic                     := '1';
  constant HAS_RVA               : std_logic                     := '1';
  constant HAS_RVM               : std_logic                     := '1';
  constant HAS_RVC               : std_logic                     := '1';
  constant IS_RV32E              : std_logic                     := '1';
  constant MULT_LATENCY          : integer                       := 1;
  constant BREAKPOINTS           : integer                       := 8;
  constant PMA_CNT               : integer                       := 4;
  constant PMP_CNT               : integer                       := 16;
  constant BP_GLOBAL_BITS        : integer                       := 2;
  constant BP_LOCAL_BITS         : integer                       := 10;
  constant BP_LOCAL_BITS_LSB     : integer                       := 2;
  constant DU_ADDR_SIZE          : integer                       := 12;
  constant MAX_BREAKPOINTS       : integer                       := 8;
  constant TECHNOLOGY            : string                        := "GENERIC";
  constant MNMIVEC_DEFAULT       : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 4);
  constant MTVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 64);
  constant HTVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 128);
  constant STVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 192);
  constant UTVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 256);
  constant JEDEC_BANK            : integer                       := 10;
  constant JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0)  := x"6E";
  constant HARTID                : integer                       := 0;
  constant PARCEL_SIZE           : integer                       := 64;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn                 : std_logic;
  signal clk                  : std_logic;
  signal if_stall_nxt_pc      : std_logic;
  signal if_parcel            : std_logic_vector(PARCEL_SIZE - 1 downto 0);
  signal if_parcel_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal if_parcel_valid      : std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
  signal if_parcel_misaligned : std_logic;
  signal if_parcel_page_fault : std_logic;
  signal dmem_q               : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_ack             : std_logic;
  signal dmem_err             : std_logic;
  signal dmem_misaligned      : std_logic;
  signal dmem_page_fault      : std_logic;
  signal ext_nmi              : std_logic;
  signal ext_tint             : std_logic;
  signal ext_sint             : std_logic;
  signal ext_int              : std_logic_vector(3 downto 0);
  signal dbg_stall            : std_logic;
  signal dbg_strb             : std_logic;
  signal dbg_we               : std_logic;
  signal dbg_addr             : std_logic_vector(PLEN - 1 downto 0);
  signal dbg_dati             : std_logic_vector(XLEN - 1 downto 0);

  -- Sample only the component outputs.
  signal if_nxt_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal if_stall      : std_logic;
  signal if_flush      : std_logic;
  signal dmem_adr      : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_d        : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_we       : std_logic;
  signal dmem_size     : std_logic_vector(2 downto 0);
  signal dmem_req      : std_logic;
  signal st_prv        : std_logic_vector(1 downto 0);
  signal st_pmpcfg     : std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
  signal st_pmpaddr    : std_logic_matrix_t(PMP_CNT - 1 downto 0)(XLEN - 1 downto 0);
  signal bu_cacheflush : std_logic;
  signal dbg_dato      : std_logic_vector(XLEN - 1 downto 0);
  signal dbg_ack       : std_logic;
  signal dbg_bp        : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000003",  -- st_prv
      2 => x"0000000000000001",  -- if_flush
      3 => x"0000000000000000",  -- st_pmpcfg(0)
      4 => x"0000000000000000",  -- st_pmpaddr(0)
      5 => x"0000000000000000",  -- bu_cacheflush
      6 => x"0000000000000000",  -- dbg_ack
      7 => x"0000000000000000",  -- dbg_bp
      8 => x"0000000000000000",  -- dbg_dato
      9 => x"0000000000000000",  -- if_stall
      10 => x"0000000000000200", -- if_nxt_pc
      11 => x"0000000000000000", -- if_flush
      12 => x"0000000000000200", -- if_nxt_pc
      13 => x"0000000000000204", -- if_nxt_pc
      14 => x"0000000000000208", -- if_nxt_pc
      15 => x"0000000000000000", -- dmem_req
      16 => x"0000000000000001", -- if_flush
      17 => x"0000000000000200", -- if_nxt_pc
      18 => x"0000000000000001", -- dmem_req
      19 => x"0000000000000100", -- dmem_adr
      20 => x"0000000000000002", -- dmem_size
      21 => x"0000000000000001", -- dmem_we
      22 => x"0000000000000000"  -- dmem_d
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_core_unit_dut
    generic map (
      RTL_VHDL              => RTL_VHDL,
      XLEN                  => XLEN,
      PLEN                  => PLEN,
      ILEN                  => ILEN,
      EXCEPTION_SIZE        => EXCEPTION_SIZE,
      PC_INIT               => PC_INIT,
      HAS_USER              => HAS_USER,
      HAS_SUPER             => HAS_SUPER,
      HAS_HYPER             => HAS_HYPER,
      HAS_BPU               => HAS_BPU,
      HAS_FPU               => HAS_FPU,
      HAS_MMU               => HAS_MMU,
      HAS_RVA               => HAS_RVA,
      HAS_RVM               => HAS_RVM,
      HAS_RVC               => HAS_RVC,
      IS_RV32E              => IS_RV32E,
      MULT_LATENCY          => MULT_LATENCY,
      BREAKPOINTS           => BREAKPOINTS,
      PMA_CNT               => PMA_CNT,
      PMP_CNT               => PMP_CNT,
      BP_GLOBAL_BITS        => BP_GLOBAL_BITS,
      BP_LOCAL_BITS         => BP_LOCAL_BITS,
      BP_LOCAL_BITS_LSB     => BP_LOCAL_BITS_LSB,
      DU_ADDR_SIZE          => DU_ADDR_SIZE,
      MAX_BREAKPOINTS       => MAX_BREAKPOINTS,
      TECHNOLOGY            => TECHNOLOGY,
      MNMIVEC_DEFAULT       => MNMIVEC_DEFAULT,
      MTVEC_DEFAULT         => MTVEC_DEFAULT,
      HTVEC_DEFAULT         => HTVEC_DEFAULT,
      STVEC_DEFAULT         => STVEC_DEFAULT,
      UTVEC_DEFAULT         => UTVEC_DEFAULT,
      JEDEC_BANK            => JEDEC_BANK,
      JEDEC_MANUFACTURER_ID => JEDEC_MANUFACTURER_ID,
      HARTID                => HARTID,
      PARCEL_SIZE           => PARCEL_SIZE
    )
    port map (
      rstn                 => rstn,
      clk                  => clk,
      if_stall_nxt_pc      => if_stall_nxt_pc,
      if_parcel            => if_parcel,
      if_parcel_pc         => if_parcel_pc,
      if_parcel_valid      => if_parcel_valid,
      if_parcel_misaligned => if_parcel_misaligned,
      if_parcel_page_fault => if_parcel_page_fault,
      dmem_q               => dmem_q,
      dmem_ack             => dmem_ack,
      dmem_err             => dmem_err,
      dmem_misaligned      => dmem_misaligned,
      dmem_page_fault      => dmem_page_fault,
      ext_nmi              => ext_nmi,
      ext_tint             => ext_tint,
      ext_sint             => ext_sint,
      ext_int              => ext_int,
      dbg_stall            => dbg_stall,
      dbg_strb             => dbg_strb,
      dbg_we               => dbg_we,
      dbg_addr             => dbg_addr,
      dbg_dati             => dbg_dati,
      if_nxt_pc            => if_nxt_pc,
      if_stall             => if_stall,
      if_flush             => if_flush,
      dmem_adr             => dmem_adr,
      dmem_d               => dmem_d,
      dmem_we              => dmem_we,
      dmem_size            => dmem_size,
      dmem_req             => dmem_req,
      st_prv               => st_prv,
      st_pmpcfg            => st_pmpcfg,
      st_pmpaddr           => st_pmpaddr,
      bu_cacheflush        => bu_cacheflush,
      dbg_dato             => dbg_dato,
      dbg_ack              => dbg_ack,
      dbg_bp               => dbg_bp
    );

  -- A missing completion cannot leave the simulator running indefinitely.
  p_timeout : process
  begin
    wait for 100 us;
    assert false report "Component verification timeout" severity failure;
    wait;
  end process p_timeout;

  -- Own the stimulus, completed samples and expected sequence selection.
  p_verify : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The monitor must supply exactly one value for every oracle entry.
    variable observed : expected_array_t(1 to 22);
    variable count    : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Drive edges explicitly. Sample one nanosecond after the falling edge.
    procedure tick is
    begin
      wait for 4 ns;
      clk <= '1';
      wait for 5 ns;
      clk <= '0';
      wait for 1 ns;
    end procedure tick;

    -- Test the two register banks through the real request and acknowledge pins.
    procedure debug_register (
      -- Select the bank and data for a readback check or write request.
      constant ADDRESS : natural;
      constant WRITING : std_logic;
      constant DATA    : natural
    ) is
    begin
      dbg_addr <= std_logic_vector(to_unsigned(ADDRESS, PLEN));
      dbg_dati <= std_logic_vector(to_unsigned(DATA, XLEN));
      dbg_we   <= WRITING;
      dbg_strb <= '1';
      for cycle in 1 to 8 loop
        tick;
        exit when dbg_ack = '1';
      end loop;
      assert dbg_ack = '1' report "Debug timeout" severity failure;
      if WRITING = '0' then
        assert dbg_dato = std_logic_vector(to_unsigned(DATA, XLEN))
          report "Debug readback mismatch at " & integer'image(ADDRESS) & " data " & to_hstring(dbg_dato) severity failure;
      end if;
      dbg_strb <= '0';
      dbg_we   <= '0';
      tick;
      assert dbg_ack = '0' report "Debug acknowledgement did not release" severity failure;
    end procedure debug_register;

    -- Apply directed transactions and capture responses after settling.
    procedure exercise is
    begin
      rstn                 <= '0';
      clk                  <= '0';
      if_stall_nxt_pc      <= '0';
      if_parcel            <= (others => '0');
      if_parcel_pc         <= (others => '0');
      if_parcel_valid      <= (others => '0');
      if_parcel_misaligned <= '0';
      if_parcel_page_fault <= '0';
      dmem_q               <= (others => '0');
      dmem_ack             <= '0';
      dmem_err             <= '0';
      dmem_misaligned      <= '0';
      dmem_page_fault      <= '0';
      ext_nmi              <= '0';
      ext_tint             <= '0';
      ext_sint             <= '0';
      ext_int              <= (others => '0');
      dbg_stall            <= '0';
      dbg_strb             <= '0';
      dbg_we               <= '0';
      dbg_addr             <= (others => '0');
      dbg_dati             <= (others => '0');
      tick;
      tick;
      rstn                 <= '1';
      wait for 1 ns;

      -- The first state redirect loads PC_INIT even when fetch is stalled.
      monitor(st_prv, observed, count);
      monitor(if_flush, observed, count);
      -- Every PMP entry must be disabled and clear after reset.
      for region in 0 to PMP_CNT - 1 loop
        assert st_pmpcfg(region) = x"00" and unsigned(st_pmpaddr(region)) = 0
          report "Invalid reset state of PMP entry " & integer'image(region) severity failure;
      end loop;
      monitor(st_pmpcfg(0), observed, count);
      monitor(st_pmpaddr(0), observed, count);
      monitor(bu_cacheflush, observed, count);
      monitor(dbg_ack, observed, count);
      monitor(dbg_bp, observed, count);
      monitor(dbg_dato, observed, count);
      monitor(if_stall, observed, count);
      if_stall_nxt_pc <= '1';
      tick;
      monitor(if_nxt_pc, observed, count);
      monitor(if_flush, observed, count);
      tick;
      monitor(if_nxt_pc, observed, count);

      -- Accepting instruction fetches advances the address by one instruction word.
      if_stall_nxt_pc <= '0';
      tick;
      monitor(if_nxt_pc, observed, count);
      tick;
      monitor(if_nxt_pc, observed, count);
      monitor(dmem_req, observed, count);

      -- Reset must restart the fetch stream after forward progress.
      rstn <= '0';
      tick;
      monitor(if_flush, observed, count);
      rstn <= '1';
      tick;
      monitor(if_nxt_pc, observed, count);

      -- Issue SW x0,256(x0) to exercise the data address and write lanes.
      if_parcel       <= std_logic_vector(resize(unsigned'(x"0000001310002023"), PARCEL_SIZE));
      if_parcel_pc    <= std_logic_vector(resize(unsigned(PC_INIT), XLEN));
      if_parcel_valid <= std_logic_vector(to_unsigned(3, PARCEL_SIZE / 16));
      tick;
      if_parcel_valid <= (others => '0');
      for cycle in 1 to 8 loop
        exit when dmem_req = '1';
        tick;
      end loop;
      monitor(dmem_req, observed, count);
      monitor(dmem_adr, observed, count);
      monitor(dmem_size, observed, count);
      monitor(dmem_we, observed, count);
      monitor(dmem_d, observed, count);
      -- Fill both register banks before testing that their addresses do not alias.
      rstn      <= '0';
      tick;
      rstn      <= '1';
      dbg_stall <= '1';
      tick;
      for index in 0 to 31 loop
        debug_register(4096 + index, '1', 128 + index);
        debug_register(4352 + index, '1', 384 + index);
      end loop;
      debug_register(4096, '0', 0);
      debug_register(4352, '0', 384);
      for index in 1 to 31 loop
        debug_register(4096 + index, '0', 128 + index);
        debug_register(4352 + index, '0', 384 + index);
      end loop;
      report "DEBUG GPR/FPR readback passed for all 32 indices";
    end procedure exercise;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    exercise;
    if XLEN = 32 then
      check_sequence(expected_rv32, observed, count);
    else
      check_sequence(expected_rv32, observed, count);
    end if;
    report "PROCEDURES core checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
