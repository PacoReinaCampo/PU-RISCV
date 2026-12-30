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
--              pu_riscv_du unit testbench                                    --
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
  use work.pu_riscv_du_unit_procedures_pkg.all;

-- Drive and sample the du DUT directly at RV32 or RV64.
entity pu_riscv_du_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_du_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_du_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant PLEN            : integer := XLEN;
  constant ILEN            : integer := 64;
  constant EXCEPTION_SIZE  : integer := 16;
  constant DU_ADDR_SIZE    : integer := 12;
  constant MAX_BREAKPOINTS : integer := 8;
  constant BREAKPOINTS     : integer := 8;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn          : std_logic;
  signal clk           : std_logic;
  signal dbg_stall     : std_logic;
  signal dbg_strb      : std_logic;
  signal dbg_we        : std_logic;
  signal dbg_addr      : std_logic_vector(PLEN - 1 downto 0);
  signal dbg_dati      : std_logic_vector(XLEN - 1 downto 0);
  signal du_dati_rf    : std_logic_vector(XLEN - 1 downto 0);
  signal du_dati_frf   : std_logic_vector(XLEN - 1 downto 0);
  signal st_csr_rval   : std_logic_vector(XLEN - 1 downto 0);
  signal if_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal id_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal ex_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal bu_nxt_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal bu_flush      : std_logic;
  signal st_flush      : std_logic;
  signal if_instr      : std_logic_vector(ILEN - 1 downto 0);
  signal mem_instr     : std_logic_vector(ILEN - 1 downto 0);
  signal if_bubble     : std_logic;
  signal mem_bubble    : std_logic;
  signal mem_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal mem_memadr    : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_ack      : std_logic;
  signal ex_stall      : std_logic;
  signal du_exceptions : std_logic_vector(31 downto 0);

  -- Sample only the component outputs.
  signal dbg_dato     : std_logic_vector(XLEN - 1 downto 0);
  signal dbg_ack      : std_logic;
  signal dbg_bp       : std_logic;
  signal du_stall     : std_logic;
  signal du_stall_dly : std_logic;
  signal du_flush     : std_logic;
  signal du_we_rf     : std_logic;
  signal du_we_frf    : std_logic;
  signal du_we_csr    : std_logic;
  signal du_we_pc     : std_logic;
  signal du_addr      : std_logic_vector(DU_ADDR_SIZE - 1 downto 0);
  signal du_dato      : std_logic_vector(XLEN - 1 downto 0);
  signal du_ie        : std_logic_vector(31 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- du_stall_dly
      2 => x"0000000000000001",  -- du_we_csr
      3 => x"0000000000000000",  -- du_we_rf
      4 => x"0000000000000340",  -- du_addr
      5 => x"0000000013579BDF",  -- du_dato
      6 => x"0000000000000000",  -- dbg_ack
      7 => x"0000000000000000",  -- dbg_bp
      8 => x"0000000000000000",  -- dbg_dato
      9 => x"0000000000000000",  -- du_ie
      10 => x"0000000000000001", -- du_stall
      11 => x"0000000000000000", -- du_we_frf
      12 => x"0000000000000000", -- du_we_pc
      13 => x"0000000000000000", -- du_we_csr
      14 => x"0000000000000000", -- dbg_ack
      15 => x"0000000000000001", -- dbg_ack
      16 => x"0000000000000000", -- dbg_ack
      17 => x"0000000000000001", -- du_flush
      18 => x"0000000000000000", -- du_flush
      19 => x"0000000000000000"  -- du_stall
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_du_unit_dut
    generic map (
      RTL_VHDL        => RTL_VHDL,
      XLEN            => XLEN,
      PLEN            => PLEN,
      ILEN            => ILEN,
      EXCEPTION_SIZE  => EXCEPTION_SIZE,
      DU_ADDR_SIZE    => DU_ADDR_SIZE,
      MAX_BREAKPOINTS => MAX_BREAKPOINTS,
      BREAKPOINTS     => BREAKPOINTS
    )
    port map (
      rstn          => rstn,
      clk           => clk,
      dbg_stall     => dbg_stall,
      dbg_strb      => dbg_strb,
      dbg_we        => dbg_we,
      dbg_addr      => dbg_addr,
      dbg_dati      => dbg_dati,
      du_dati_rf    => du_dati_rf,
      du_dati_frf   => du_dati_frf,
      st_csr_rval   => st_csr_rval,
      if_pc         => if_pc,
      id_pc         => id_pc,
      ex_pc         => ex_pc,
      bu_nxt_pc     => bu_nxt_pc,
      bu_flush      => bu_flush,
      st_flush      => st_flush,
      if_instr      => if_instr,
      mem_instr     => mem_instr,
      if_bubble     => if_bubble,
      mem_bubble    => mem_bubble,
      mem_exception => mem_exception,
      mem_memadr    => mem_memadr,
      dmem_ack      => dmem_ack,
      ex_stall      => ex_stall,
      du_exceptions => du_exceptions,
      dbg_dato      => dbg_dato,
      dbg_ack       => dbg_ack,
      dbg_bp        => dbg_bp,
      du_stall      => du_stall,
      du_stall_dly  => du_stall_dly,
      du_flush      => du_flush,
      du_we_rf      => du_we_rf,
      du_we_frf     => du_we_frf,
      du_we_csr     => du_we_csr,
      du_we_pc      => du_we_pc,
      du_addr       => du_addr,
      du_dato       => du_dato,
      du_ie         => du_ie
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
      rstn          <= '0';
      clk           <= '0';
      dbg_stall     <= '0';
      dbg_strb      <= '0';
      dbg_we        <= '0';
      dbg_addr      <= (others => '0');
      dbg_dati      <= (others => '0');
      du_dati_rf    <= (others => '0');
      du_dati_frf   <= (others => '0');
      st_csr_rval   <= (others => '0');
      if_pc         <= (others => '0');
      id_pc         <= (others => '0');
      ex_pc         <= (others => '0');
      bu_nxt_pc     <= (others => '0');
      bu_flush      <= '0';
      st_flush      <= '0';
      if_instr      <= (others => '0');
      mem_instr     <= (others => '0');
      if_bubble     <= '0';
      mem_bubble    <= '0';
      mem_exception <= (others => '0');
      mem_memadr    <= (others => '0');
      dmem_ack      <= '0';
      ex_stall      <= '0';
      du_exceptions <= (others => '0');
      tick;
      tick;
      rstn          <= '1';
      wait for 1 ns;

      -- A stalled debug write selects only the CSR bank.
      dbg_stall <= '1';
      dbg_we    <= '1';
      dbg_strb  <= '1';
      dbg_addr  <= std_logic_vector(to_unsigned(16#2340#, PLEN));
      dbg_dati  <= std_logic_vector(to_unsigned(16#13579BDF#, XLEN));
      tick;
      monitor(du_stall_dly, observed, count);
      monitor(du_we_csr, observed, count);
      monitor(du_we_rf, observed, count);
      monitor(du_addr, observed, count);
      monitor(du_dato, observed, count);
      monitor(dbg_ack, observed, count);
      monitor(dbg_bp, observed, count);
      monitor(dbg_dato, observed, count);
      monitor(du_ie, observed, count);
      monitor(du_stall, observed, count);
      monitor(du_we_frf, observed, count);
      monitor(du_we_pc, observed, count);

      -- A sustained request produces only one write and a third-cycle acknowledgement.
      tick;
      monitor(du_we_csr, observed, count);
      monitor(dbg_ack, observed, count);
      tick;
      monitor(dbg_ack, observed, count);
      dbg_strb <= '0';
      dbg_we   <= '0';
      tick;
      monitor(dbg_ack, observed, count);

      -- Releasing a stalled processor with an exception pending requests a flush.
      du_exceptions <= std_logic_vector(to_unsigned(4, 32));
      dbg_stall     <= '0';
      wait for 1 ns;
      monitor(du_flush, observed, count);
      tick;
      monitor(du_flush, observed, count);
      monitor(du_stall, observed, count);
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
    report "PROCEDURES du checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
