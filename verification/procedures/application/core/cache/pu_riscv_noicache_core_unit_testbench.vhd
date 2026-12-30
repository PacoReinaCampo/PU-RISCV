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
--              pu_riscv_noicache_core unit testbench                         --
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
  use work.pu_riscv_noicache_core_unit_procedures_pkg.all;

-- Drive and sample the noicache_core DUT directly at RV32 or RV64.
entity pu_riscv_noicache_core_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_noicache_core_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_noicache_core_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant PLEN        : integer := XLEN;
  constant PARCEL_SIZE : integer := 64;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn          : std_logic;
  signal clk           : std_logic;
  signal if_stall      : std_logic;
  signal if_flush      : std_logic;
  signal if_nxt_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal bu_cacheflush : std_logic;
  signal dcflush_rdy   : std_logic;
  signal st_prv        : std_logic_vector(1 downto 0);
  signal biu_stb_ack   : std_logic;
  signal biu_adro      : std_logic_vector(PLEN - 1 downto 0);
  signal biu_do        : std_logic_vector(XLEN - 1 downto 0);
  signal biu_ack       : std_logic;
  signal biu_err       : std_logic;

  -- Sample only the component outputs.
  signal if_stall_nxt_pc      : std_logic;
  signal if_parcel_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal if_parcel            : std_logic_vector(PARCEL_SIZE - 1 downto 0);
  signal if_parcel_valid      : std_logic;
  signal if_parcel_misaligned : std_logic;
  signal biu_stb              : std_logic;
  signal biu_adri             : std_logic_vector(PLEN - 1 downto 0);
  signal biu_size             : std_logic_vector(2 downto 0);
  signal biu_type             : std_logic_vector(2 downto 0);
  signal biu_lock             : std_logic;
  signal biu_we               : std_logic;
  signal biu_di               : std_logic_vector(XLEN - 1 downto 0);
  signal biu_is_cacheable     : std_logic;
  signal biu_is_instruction   : std_logic;
  signal biu_prv              : std_logic_vector(1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000000",  -- biu_stb
      2 => x"0000000000000001",  -- if_stall_nxt_pc
      3 => x"0000000000000001",  -- biu_stb
      4 => x"0000000000000100",  -- biu_adri
      5 => x"0000000000000002",  -- biu_size
      6 => x"0000000000000000",  -- biu_we
      7 => x"0000000000000003",  -- biu_prv
      8 => x"0000000000000001",  -- biu_is_cacheable
      9 => x"0000000000000000",  -- biu_di
      10 => x"0000000000000001", -- biu_is_instruction
      11 => x"0000000000000000", -- biu_lock
      12 => x"0000000000000000", -- biu_type
      13 => x"0000000000000001", -- if_parcel_valid
      14 => x"0000000000000100", -- if_parcel_pc
      15 => x"0000000000F00093", -- if_parcel(31 downto 0)
      16 => x"0000000000000000", -- if_parcel_misaligned
      17 => x"0000000000000000", -- if_parcel_valid
      18 => x"0000000000000000"  -- biu_stb
    );
  end function expected_rv32;

  -- Ordered reference responses for RV64, independent of the sampled pins.
  function expected_rv64 return expected_array_t is
  begin
    return (
      1 => x"0000000000000000",  -- biu_stb
      2 => x"0000000000000001",  -- if_stall_nxt_pc
      3 => x"0000000000000001",  -- biu_stb
      4 => x"0000000000000100",  -- biu_adri
      5 => x"0000000000000003",  -- biu_size
      6 => x"0000000000000000",  -- biu_we
      7 => x"0000000000000003",  -- biu_prv
      8 => x"0000000000000001",  -- biu_is_cacheable
      9 => x"0000000000000000",  -- biu_di
      10 => x"0000000000000001", -- biu_is_instruction
      11 => x"0000000000000000", -- biu_lock
      12 => x"0000000000000000", -- biu_type
      13 => x"0000000000000001", -- if_parcel_valid
      14 => x"0000000000000100", -- if_parcel_pc
      15 => x"0000000000F00093", -- if_parcel(31 downto 0)
      16 => x"0000000000000000", -- if_parcel_misaligned
      17 => x"0000000000000000", -- if_parcel_valid
      18 => x"0000000000000000"  -- biu_stb
    );
  end function expected_rv64;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_noicache_core_unit_dut
    generic map (
      RTL_VHDL    => RTL_VHDL,
      XLEN        => XLEN,
      PLEN        => PLEN,
      PARCEL_SIZE => PARCEL_SIZE
    )
    port map (
      rstn                 => rstn,
      clk                  => clk,
      if_stall             => if_stall,
      if_flush             => if_flush,
      if_nxt_pc            => if_nxt_pc,
      bu_cacheflush        => bu_cacheflush,
      dcflush_rdy          => dcflush_rdy,
      st_prv               => st_prv,
      biu_stb_ack          => biu_stb_ack,
      biu_adro             => biu_adro,
      biu_do               => biu_do,
      biu_ack              => biu_ack,
      biu_err              => biu_err,
      if_stall_nxt_pc      => if_stall_nxt_pc,
      if_parcel_pc         => if_parcel_pc,
      if_parcel            => if_parcel,
      if_parcel_valid      => if_parcel_valid,
      if_parcel_misaligned => if_parcel_misaligned,
      biu_stb              => biu_stb,
      biu_adri             => biu_adri,
      biu_size             => biu_size,
      biu_type             => biu_type,
      biu_lock             => biu_lock,
      biu_we               => biu_we,
      biu_di               => biu_di,
      biu_is_cacheable     => biu_is_cacheable,
      biu_is_instruction   => biu_is_instruction,
      biu_prv              => biu_prv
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
    variable observed : expected_array_t(1 to 18);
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
      if_stall      <= '0';
      if_flush      <= '0';
      if_nxt_pc     <= (others => '0');
      bu_cacheflush <= '0';
      dcflush_rdy   <= '0';
      st_prv        <= (others => '0');
      biu_stb_ack   <= '0';
      biu_adro      <= (others => '0');
      biu_do        <= (others => '0');
      biu_ack       <= '0';
      biu_err       <= '0';
      tick;
      tick;
      rstn          <= '1';
      wait for 1 ns;

      -- Instruction requests stay blocked until the data-side flush completes.
      if_nxt_pc   <= std_logic_vector(to_unsigned(16#100#, XLEN));
      st_prv      <= std_logic_vector(to_unsigned(3, 2));
      wait for 1 ns;
      monitor(biu_stb, observed, count);
      monitor(if_stall_nxt_pc, observed, count);
      dcflush_rdy <= '1';
      biu_stb_ack <= '1';
      wait for 1 ns;
      monitor(biu_stb, observed, count);
      monitor(biu_adri, observed, count);
      monitor(biu_size, observed, count);
      monitor(biu_we, observed, count);
      monitor(biu_prv, observed, count);
      monitor(biu_is_cacheable, observed, count);
      monitor(biu_di, observed, count);
      monitor(biu_is_instruction, observed, count);
      monitor(biu_lock, observed, count);
      monitor(biu_type, observed, count);
      tick;

      -- Prime both outstanding address slots, then accept the oldest response.
      if_nxt_pc   <= std_logic_vector(to_unsigned(16#104#, XLEN));
      tick;
      biu_stb_ack <= '0';
      biu_ack     <= '1';
      biu_do      <= std_logic_vector(to_unsigned(16#F00093#, XLEN));
      biu_adro    <= std_logic_vector(to_unsigned(16#100#, PLEN));
      tick;
      biu_ack     <= '0';
      wait for 1 ns;
      monitor(if_parcel_valid, observed, count);
      monitor(if_parcel_pc, observed, count);
      monitor(if_parcel(31 downto 0), observed, count);
      monitor(if_parcel_misaligned, observed, count);
      if_flush    <= '1';
      wait for 1 ns;
      monitor(if_parcel_valid, observed, count);
      monitor(biu_stb, observed, count);
      tick;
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
    report "PROCEDURES noicache_core checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
