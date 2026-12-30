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
--              pu_riscv_if unit testbench                                    --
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
  use work.pu_riscv_if_unit_procedures_pkg.all;

-- Drive and sample the if DUT directly at RV32 or RV64.
entity pu_riscv_if_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_if_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_if_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant ILEN           : integer                       := 64;
  constant PARCEL_SIZE    : integer                       := 64;
  constant EXCEPTION_SIZE : integer                       := 16;
  constant PC_INIT        : std_logic_vector(63 downto 0) := x"0000000080000000";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn                 : std_logic;
  signal clk                  : std_logic;
  signal id_stall             : std_logic;
  signal if_stall_nxt_pc      : std_logic;
  signal if_parcel            : std_logic_vector(PARCEL_SIZE - 1 downto 0);
  signal if_parcel_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal if_parcel_valid      : std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
  signal if_parcel_misaligned : std_logic;
  signal if_parcel_error      : std_logic;
  signal if_parcel_page_fault : std_logic;
  signal bp_bp_predict        : std_logic_vector(1 downto 0);
  signal bu_flush             : std_logic;
  signal st_flush             : std_logic;
  signal du_flush             : std_logic;
  signal bu_nxt_pc            : std_logic_vector(XLEN - 1 downto 0);
  signal st_nxt_pc            : std_logic_vector(XLEN - 1 downto 0);

  -- Sample only the component outputs.
  signal if_instr      : std_logic_vector(ILEN - 1 downto 0);
  signal if_bubble     : std_logic;
  signal if_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal if_bp_predict : std_logic_vector(1 downto 0);
  signal if_nxt_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal if_stall      : std_logic;
  signal if_flush      : std_logic;
  signal if_pc         : std_logic_vector(XLEN - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000002000",  -- if_nxt_pc
      2 => x"0000000000002000",  -- if_pc
      3 => x"0000000000000001",  -- if_flush
      4 => x"0000000000000001",  -- if_bubble
      5 => x"0000000000003000",  -- if_nxt_pc
      6 => x"0000000000003000",  -- if_nxt_pc
      7 => x"0000000000000000",  -- if_flush
      8 => x"0000000000003004",  -- if_nxt_pc
      9 => x"0000000000000001",  -- if_bubble
      10 => x"0000000000500093", -- if_instr
      11 => x"0000000000000000", -- if_bubble
      12 => x"0000000000003000", -- if_pc
      13 => x"0000000000000000", -- if_bp_predict
      14 => x"0000000000000000", -- if_exception
      15 => x"0000000000000001", -- if_stall
      16 => x"0000000000500093", -- if_instr
      17 => x"0000000000000001", -- if_bubble
      18 => x"0000000000000002", -- if_exception
      19 => x"0000000000003004", -- if_pc
      20 => x"0000000000000000", -- if_bubble
      21 => x"0000000000000013", -- if_instr
      22 => x"0000000000000000", -- if_flush
      23 => x"0000000000000002", -- if_exception
      24 => x"0000000000003004", -- if_pc
      25 => x"0000000000000000", -- if_exception
      26 => x"0000000000000001", -- if_bubble
      27 => x"0000000000000001", -- if_bubble
      28 => x"0000000000000002", -- if_exception
      29 => x"0000000000003FFE", -- if_pc
      30 => x"0000000000000000", -- if_bubble
      31 => x"0000000000200013", -- if_instr
      32 => x"0000000000000000"  -- if_exception
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_if_unit_dut
    generic map (
      RTL_VHDL       => RTL_VHDL,
      XLEN           => XLEN,
      ILEN           => ILEN,
      PARCEL_SIZE    => PARCEL_SIZE,
      EXCEPTION_SIZE => EXCEPTION_SIZE,
      PC_INIT        => PC_INIT
    )
    port map (
      rstn                 => rstn,
      clk                  => clk,
      id_stall             => id_stall,
      if_stall_nxt_pc      => if_stall_nxt_pc,
      if_parcel            => if_parcel,
      if_parcel_pc         => if_parcel_pc,
      if_parcel_valid      => if_parcel_valid,
      if_parcel_misaligned => if_parcel_misaligned,
      if_parcel_error      => if_parcel_error,
      if_parcel_page_fault => if_parcel_page_fault,
      bp_bp_predict        => bp_bp_predict,
      bu_flush             => bu_flush,
      st_flush             => st_flush,
      du_flush             => du_flush,
      bu_nxt_pc            => bu_nxt_pc,
      st_nxt_pc            => st_nxt_pc,
      if_instr             => if_instr,
      if_bubble            => if_bubble,
      if_exception         => if_exception,
      if_bp_predict        => if_bp_predict,
      if_nxt_pc            => if_nxt_pc,
      if_stall             => if_stall,
      if_flush             => if_flush,
      if_pc                => if_pc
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
    variable observed : expected_array_t(1 to 32);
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
      rstn                 <= '0';
      clk                  <= '0';
      id_stall             <= '0';
      if_stall_nxt_pc      <= '0';
      if_parcel            <= (others => '0');
      if_parcel_pc         <= (others => '0');
      if_parcel_valid      <= (others => '0');
      if_parcel_misaligned <= '0';
      if_parcel_page_fault <= '0';
      if_parcel_error      <= '0';
      bp_bp_predict        <= (others => '0');
      bu_flush             <= '0';
      st_flush             <= '0';
      du_flush             <= '0';
      bu_nxt_pc            <= (others => '0');
      st_nxt_pc            <= (others => '0');
      tick;
      tick;
      rstn                 <= '1';
      wait for 1 ns;

      -- A state redirect outranks a simultaneous branch and stalls.
      st_flush        <= '1';
      bu_flush        <= '1';
      st_nxt_pc       <= std_logic_vector(to_unsigned(16#2000#, XLEN));
      bu_nxt_pc       <= std_logic_vector(to_unsigned(16#3000#, XLEN));
      if_stall_nxt_pc <= '1';
      tick;
      monitor(if_nxt_pc, observed, count);
      monitor(if_pc, observed, count);
      monitor(if_flush, observed, count);
      monitor(if_bubble, observed, count);

      -- A branch redirect alone must reach the fetch address.
      st_flush <= '0';
      tick;
      monitor(if_nxt_pc, observed, count);
      bu_flush <= '0';
      tick;
      monitor(if_nxt_pc, observed, count);
      monitor(if_flush, observed, count);

      -- Feed both halves of ADDI x1,x0,5 and wait for predecode.
      if_stall_nxt_pc <= '0';
      if_parcel_pc    <= std_logic_vector(to_unsigned(16#3000#, XLEN));
      if_parcel       <= std_logic_vector(to_unsigned(16#500093#, PARCEL_SIZE));
      if_parcel_valid <= std_logic_vector(to_unsigned(3, PARCEL_SIZE / 16));
      tick;
      monitor(if_nxt_pc, observed, count);
      monitor(if_bubble, observed, count);
      if_parcel_valid <= (others => '0');
      tick;
      monitor(if_instr, observed, count);
      monitor(if_bubble, observed, count);
      monitor(if_pc, observed, count);
      monitor(if_bp_predict, observed, count);
      monitor(if_exception, observed, count);

      -- Decode backpressure holds a valid instruction across a missing parcel.
      id_stall <= '1';
      tick;
      monitor(if_stall, observed, count);
      monitor(if_instr, observed, count);
      id_stall <= '0';
      tick;
      monitor(if_bubble, observed, count);

      -- A fault on the first halfword suppresses the instruction and redirect.
      if_parcel_pc    <= std_logic_vector(to_unsigned(16#3004#, XLEN));
      if_parcel       <= std_logic_vector(to_unsigned(16#6F#, PARCEL_SIZE));
      if_parcel_valid <= std_logic_vector(to_unsigned(16#3#, PARCEL_SIZE / 16));
      if_parcel_error <= '1';
      tick;
      if_parcel_valid <= (others => '0');
      if_parcel_error <= '0';
      tick;
      monitor(if_exception, observed, count);
      monitor(if_pc, observed, count);
      monitor(if_bubble, observed, count);
      monitor(if_instr, observed, count);
      monitor(if_flush, observed, count);

      -- Hold the trap under backpressure. A redirect discards the queued error.
      id_stall  <= '1';
      tick;
      monitor(if_exception, observed, count);
      monitor(if_pc, observed, count);
      id_stall  <= '0';
      st_flush  <= '1';
      st_nxt_pc <= std_logic_vector(to_unsigned(16#3FFE#, XLEN));
      tick;
      monitor(if_exception, observed, count);
      monitor(if_bubble, observed, count);

      -- Only the upper halfword of a page-crossing instruction faults.
      st_flush        <= '0';
      if_parcel_pc    <= std_logic_vector(to_unsigned(16#3FFC#, XLEN));
      if_parcel       <= std_logic_vector(to_unsigned(16#930001#, PARCEL_SIZE));
      if_parcel_valid <= std_logic_vector(to_unsigned(16#3#, PARCEL_SIZE / 16));
      tick;
      if_parcel_pc    <= std_logic_vector(to_unsigned(16#4000#, XLEN));
      if_parcel       <= std_logic_vector(to_unsigned(16#50#, PARCEL_SIZE));
      if_parcel_error <= '1';
      tick;
      monitor(if_bubble, observed, count);
      if_parcel_error <= '0';
      if_parcel_valid <= (others => '0');
      tick;
      monitor(if_exception, observed, count);
      monitor(if_pc, observed, count);
      monitor(if_bubble, observed, count);
      monitor(if_instr, observed, count);

      -- The offset marker identifies the second halfword without changing EPC.
      st_flush  <= '1';
      st_nxt_pc <= std_logic_vector(to_unsigned(16#4100#, XLEN));
      tick;
      monitor(if_exception, observed, count);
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
    report "PROCEDURES if checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
