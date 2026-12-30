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
--              pu_riscv_state unit testbench                                 --
--              VHDL types                                                    --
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
  use work.pu_riscv_state_unit_types_pkg.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Drive and sample the state DUT directly at RV32 or RV64.
entity pu_riscv_state_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_state_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_state_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant FLEN                  : integer                       := 64;
  constant ILEN                  : integer                       := 64;
  constant EXCEPTION_SIZE        : integer                       := 16;
  constant PC_INIT               : std_logic_vector(63 downto 0) := x"0000000000000200";
  constant IS_RV32E              : std_logic                     := '0';
  constant HAS_RVN               : std_logic                     := '1';
  constant HAS_RVC               : std_logic                     := '1';
  constant HAS_FPU               : std_logic                     := '1';
  constant HAS_MMU               : std_logic                     := '1';
  constant HAS_RVM               : std_logic                     := '1';
  constant HAS_RVA               : std_logic                     := '1';
  constant HAS_RVB               : std_logic                     := '1';
  constant HAS_RVT               : std_logic                     := '1';
  constant HAS_RVP               : std_logic                     := '1';
  constant HAS_EXT               : std_logic                     := '1';
  constant HAS_USER              : std_logic                     := '1';
  constant HAS_SUPER             : std_logic                     := '1';
  constant HAS_HYPER             : std_logic                     := '1';
  constant MNMIVEC_DEFAULT       : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 4);
  constant MTVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 64);
  constant HTVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 128);
  constant STVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 192);
  constant UTVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 256);
  constant JEDEC_BANK            : integer                       := 9;
  constant JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0)  := x"8A";
  constant PMP_CNT               : integer                       := 16;
  constant HARTID                : integer                       := 0;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn         : std_logic;
  signal clk          : std_logic;
  signal id_pc        : std_logic_vector(XLEN - 1 downto 0);
  signal id_bubble    : std_logic;
  signal id_instr     : std_logic_vector(ILEN - 1 downto 0);
  signal id_stall     : std_logic;
  signal bu_flush     : std_logic;
  signal bu_nxt_pc    : std_logic_vector(XLEN - 1 downto 0);
  signal wb_pc        : std_logic_vector(XLEN - 1 downto 0);
  signal wb_bubble    : std_logic;
  signal wb_instr     : std_logic_vector(ILEN - 1 downto 0);
  signal wb_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal wb_badaddr   : std_logic_vector(XLEN - 1 downto 0);
  signal ext_int      : std_logic_vector(3 downto 0);
  signal ext_tint     : std_logic;
  signal ext_sint     : std_logic;
  signal ext_nmi      : std_logic;
  signal ex_csr_reg   : std_logic_vector(11 downto 0);
  signal ex_csr_we    : std_logic;
  signal ex_csr_wval  : std_logic_vector(XLEN - 1 downto 0);
  signal du_stall     : std_logic;
  signal du_flush     : std_logic;
  signal du_we_csr    : std_logic;
  signal du_dato      : std_logic_vector(XLEN - 1 downto 0);
  signal du_addr      : std_logic_vector(11 downto 0);
  signal du_ie        : std_logic_vector(31 downto 0);

  -- Sample only the component outputs.
  signal st_flush      : std_logic;
  signal st_nxt_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal st_interrupt  : std_logic;
  signal st_prv        : std_logic_vector(1 downto 0);
  signal st_xlen       : std_logic_vector(1 downto 0);
  signal st_tvm        : std_logic;
  signal st_tw         : std_logic;
  signal st_tsr        : std_logic;
  signal st_mcounteren : std_logic_vector(XLEN - 1 downto 0);
  signal st_scounteren : std_logic_vector(XLEN - 1 downto 0);
  signal st_pmpcfg     : std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
  signal st_pmpaddr    : std_logic_matrix_t(PMP_CNT - 1 downto 0)(XLEN - 1 downto 0);
  signal st_csr_rval   : std_logic_vector(XLEN - 1 downto 0);
  signal du_exceptions : std_logic_vector(31 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000003",  -- st_prv
      2 => x"0000000000000000",  -- st_csr_rval
      3 => x"0000000000000000",  -- st_pmpcfg(0)
      4 => x"0000000000000000",  -- st_pmpaddr(0)
      5 => x"0000000000000000",  -- du_exceptions
      6 => x"0000000000000001",  -- st_flush
      7 => x"0000000000000000",  -- st_interrupt
      8 => x"0000000000000000",  -- st_mcounteren
      9 => x"0000000000000200",  -- st_nxt_pc
      10 => x"0000000000000000", -- st_scounteren
      11 => x"0000000000000000", -- st_tsr
      12 => x"0000000000000000", -- st_tvm
      13 => x"0000000000000000", -- st_tw
      14 => x"0000000000000001", -- st_xlen
      15 => x"0000000076543210", -- st_csr_rval
      16 => x"0000000076543210", -- st_csr_rval
      17 => x"0000000012345678", -- st_csr_rval
      18 => x"0000000000000000", -- st_csr_rval
      19 => x"0000000012345678"  -- st_csr_rval
    );
  end function expected_rv32;

  -- The wider configuration changes at least one architectural result.
  function expected_rv64 return expected_array_t is
  begin
    return (
      1 => x"0000000000000003",  -- st_prv
      2 => x"0000000000000000",  -- st_csr_rval
      3 => x"0000000000000000",  -- st_pmpcfg(0)
      4 => x"0000000000000000",  -- st_pmpaddr(0)
      5 => x"0000000000000000",  -- du_exceptions
      6 => x"0000000000000001",  -- st_flush
      7 => x"0000000000000000",  -- st_interrupt
      8 => x"0000000000000000",  -- st_mcounteren
      9 => x"0000000000000200",  -- st_nxt_pc
      10 => x"0000000000000000", -- st_scounteren
      11 => x"0000000000000000", -- st_tsr
      12 => x"0000000000000000", -- st_tvm
      13 => x"0000000000000000", -- st_tw
      14 => x"0000000000000002", -- st_xlen
      15 => x"0000000076543210", -- st_csr_rval
      16 => x"0000000076543210", -- st_csr_rval
      17 => x"0000000012345678", -- st_csr_rval
      18 => x"0000000000000000", -- st_csr_rval
      19 => x"0000000012345678"  -- st_csr_rval
    );
  end function expected_rv64;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_state_unit_dut
    generic map (
      RTL_VHDL              => RTL_VHDL,
      XLEN                  => XLEN,
      FLEN                  => FLEN,
      ILEN                  => ILEN,
      EXCEPTION_SIZE        => EXCEPTION_SIZE,
      PC_INIT               => PC_INIT,
      IS_RV32E              => IS_RV32E,
      HAS_RVN               => HAS_RVN,
      HAS_RVC               => HAS_RVC,
      HAS_FPU               => HAS_FPU,
      HAS_MMU               => HAS_MMU,
      HAS_RVM               => HAS_RVM,
      HAS_RVA               => HAS_RVA,
      HAS_RVB               => HAS_RVB,
      HAS_RVT               => HAS_RVT,
      HAS_RVP               => HAS_RVP,
      HAS_EXT               => HAS_EXT,
      HAS_USER              => HAS_USER,
      HAS_SUPER             => HAS_SUPER,
      HAS_HYPER             => HAS_HYPER,
      MNMIVEC_DEFAULT       => MNMIVEC_DEFAULT,
      MTVEC_DEFAULT         => MTVEC_DEFAULT,
      HTVEC_DEFAULT         => HTVEC_DEFAULT,
      STVEC_DEFAULT         => STVEC_DEFAULT,
      UTVEC_DEFAULT         => UTVEC_DEFAULT,
      JEDEC_BANK            => JEDEC_BANK,
      JEDEC_MANUFACTURER_ID => JEDEC_MANUFACTURER_ID,
      PMP_CNT               => PMP_CNT,
      HARTID                => HARTID
    )
    port map (
      rstn          => rstn,
      clk           => clk,
      id_pc         => id_pc,
      id_bubble     => id_bubble,
      id_instr      => id_instr,
      id_stall      => id_stall,
      bu_flush      => bu_flush,
      bu_nxt_pc     => bu_nxt_pc,
      wb_pc         => wb_pc,
      wb_bubble     => wb_bubble,
      wb_instr      => wb_instr,
      wb_exception  => wb_exception,
      wb_badaddr    => wb_badaddr,
      ext_int       => ext_int,
      ext_tint      => ext_tint,
      ext_sint      => ext_sint,
      ext_nmi       => ext_nmi,
      ex_csr_reg    => ex_csr_reg,
      ex_csr_we     => ex_csr_we,
      ex_csr_wval   => ex_csr_wval,
      du_stall      => du_stall,
      du_flush      => du_flush,
      du_we_csr     => du_we_csr,
      du_dato       => du_dato,
      du_addr       => du_addr,
      du_ie         => du_ie,
      st_flush      => st_flush,
      st_nxt_pc     => st_nxt_pc,
      st_interrupt  => st_interrupt,
      st_prv        => st_prv,
      st_xlen       => st_xlen,
      st_tvm        => st_tvm,
      st_tw         => st_tw,
      st_tsr        => st_tsr,
      st_mcounteren => st_mcounteren,
      st_scounteren => st_scounteren,
      st_pmpcfg     => st_pmpcfg,
      st_pmpaddr    => st_pmpaddr,
      st_csr_rval   => st_csr_rval,
      du_exceptions => du_exceptions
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
    variable observed : expected_array_t(1 to 19);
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

    -- Apply directed transactions and capture responses after settling.
    procedure exercise is
    begin
      rstn         <= '0';
      clk          <= '0';
      id_pc        <= (others => '0');
      id_bubble    <= '0';
      id_instr     <= (others => '0');
      id_stall     <= '0';
      bu_flush     <= '0';
      bu_nxt_pc    <= (others => '0');
      wb_pc        <= (others => '0');
      wb_bubble    <= '0';
      wb_instr     <= (others => '0');
      wb_exception <= (others => '0');
      wb_badaddr   <= (others => '0');
      ext_int      <= (others => '0');
      ext_tint     <= '0';
      ext_sint     <= '0';
      ext_nmi      <= '0';
      ex_csr_reg   <= (others => '0');
      ex_csr_we    <= '0';
      ex_csr_wval  <= (others => '0');
      du_stall     <= '0';
      du_flush     <= '0';
      du_we_csr    <= '0';
      du_dato      <= (others => '0');
      du_addr      <= (others => '0');
      du_ie        <= (others => '0');
      tick;
      tick;
      rstn         <= '1';
      wait for 1 ns;

      -- Machine mode begins with a clear MSCRATCH register.
      id_bubble  <= '1';
      wb_bubble  <= '1';
      ex_csr_reg <= std_logic_vector(to_unsigned(16#340#, 12));
      wait for 1 ns;
      monitor(st_prv, observed, count);
      monitor(st_csr_rval, observed, count);
      -- Every PMP entry must be disabled and clear after reset.
      for region in 0 to PMP_CNT - 1 loop
        assert st_pmpcfg(region) = x"00" and unsigned(st_pmpaddr(region)) = 0
          report "Invalid reset state of PMP entry " & integer'image(region) severity failure;
      end loop;
      monitor(st_pmpcfg(0), observed, count);
      monitor(st_pmpaddr(0), observed, count);
      monitor(du_exceptions, observed, count);
      monitor(st_flush, observed, count);
      monitor(st_interrupt, observed, count);
      monitor(st_mcounteren, observed, count);
      monitor(st_nxt_pc, observed, count);
      monitor(st_scounteren, observed, count);
      monitor(st_tsr, observed, count);
      monitor(st_tvm, observed, count);
      monitor(st_tw, observed, count);
      monitor(st_xlen, observed, count);

      -- Check a machine write and retention while the write gate is low.
      ex_csr_we   <= '1';
      ex_csr_wval <= std_logic_vector(to_unsigned(16#76543210#, XLEN));
      tick;
      monitor(st_csr_rval, observed, count);
      ex_csr_we   <= '0';
      ex_csr_wval <= (others => '0');
      tick;
      monitor(st_csr_rval, observed, count);

      -- The halted debug port can update MSCRATCH independently of the execution address.
      du_stall   <= '1';
      du_addr    <= std_logic_vector(to_unsigned(16#340#, 12));
      du_dato    <= std_logic_vector(to_unsigned(16#12345678#, XLEN));
      du_we_csr  <= '1';
      ex_csr_reg <= std_logic_vector(to_unsigned(16#F14#, 12));
      tick;
      monitor(st_csr_rval, observed, count);
      du_stall   <= '0';
      du_we_csr  <= '0';
      wait for 1 ns;
      monitor(st_csr_rval, observed, count);
      ex_csr_reg <= std_logic_vector(to_unsigned(16#340#, 12));
      wait for 1 ns;
      monitor(st_csr_rval, observed, count);
    end procedure exercise;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    exercise;
    if XLEN = 32 then
      check_sequence(expected_rv32, observed, count);
    else
      check_sequence(expected_rv64, observed, count);
    end if;
    report "TYPES state checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
