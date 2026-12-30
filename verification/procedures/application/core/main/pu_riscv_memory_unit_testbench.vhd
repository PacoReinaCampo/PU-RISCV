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
--              pu_riscv_memory unit testbench                                --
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
  use work.pu_riscv_memory_unit_procedures_pkg.all;

-- Drive and sample the memory DUT directly at RV32 or RV64.
entity pu_riscv_memory_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_memory_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_memory_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant ILEN           : integer                       := 64;
  constant EXCEPTION_SIZE : integer                       := 16;
  constant PC_INIT        : std_logic_vector(63 downto 0) := x"0000000080000000";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn         : std_logic;
  signal clk          : std_logic;
  signal wb_stall     : std_logic;
  signal ex_pc        : std_logic_vector(XLEN - 1 downto 0);
  signal ex_bubble    : std_logic;
  signal ex_instr     : std_logic_vector(ILEN - 1 downto 0);
  signal ex_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal wb_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal ex_r         : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_adr     : std_logic_vector(XLEN - 1 downto 0);

  -- Sample only the component outputs.
  signal mem_pc        : std_logic_vector(XLEN - 1 downto 0);
  signal mem_bubble    : std_logic;
  signal mem_instr     : std_logic_vector(ILEN - 1 downto 0);
  signal mem_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal mem_r         : std_logic_vector(XLEN - 1 downto 0);
  signal mem_memadr    : std_logic_vector(XLEN - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- mem_bubble
      2 => x"0000000000000000",  -- mem_bubble
      3 => x"0000000080000024",  -- mem_pc
      4 => x"0000000000100093",  -- mem_instr
      5 => x"0000000000000001",  -- mem_r
      6 => x"0000000000002040",  -- mem_memadr
      7 => x"0000000080000024",  -- mem_pc
      8 => x"0000000000000001",  -- mem_r
      9 => x"0000000000000000",  -- mem_exception
      10 => x"0000000080000028", -- mem_pc
      11 => x"0000000000000002", -- mem_r
      12 => x"0000000000002048", -- mem_memadr
      13 => x"0000000000000004", -- mem_exception
      14 => x"0000000000000000"  -- mem_exception
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_memory_unit_dut
    generic map (
      RTL_VHDL       => RTL_VHDL,
      XLEN           => XLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE,
      PC_INIT        => PC_INIT
    )
    port map (
      rstn          => rstn,
      clk           => clk,
      wb_stall      => wb_stall,
      ex_pc         => ex_pc,
      ex_bubble     => ex_bubble,
      ex_instr      => ex_instr,
      ex_exception  => ex_exception,
      wb_exception  => wb_exception,
      ex_r          => ex_r,
      dmem_adr      => dmem_adr,
      mem_pc        => mem_pc,
      mem_bubble    => mem_bubble,
      mem_instr     => mem_instr,
      mem_exception => mem_exception,
      mem_r         => mem_r,
      mem_memadr    => mem_memadr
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
    variable observed : expected_array_t(1 to 14);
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
      wb_stall     <= '0';
      ex_pc        <= (others => '0');
      ex_bubble    <= '0';
      ex_instr     <= (others => '0');
      ex_exception <= (others => '0');
      wb_exception <= (others => '0');
      ex_r         <= (others => '0');
      dmem_adr     <= (others => '0');
      tick;
      tick;
      rstn         <= '1';
      wait for 1 ns;

      -- Latch one complete execution result and its associated memory address.
      monitor(mem_bubble, observed, count);
      ex_pc    <= std_logic_vector(resize(unsigned'(x"0000000080000024"), XLEN));
      ex_instr <= std_logic_vector(to_unsigned(16#100093#, ILEN));
      ex_r     <= std_logic_vector(to_unsigned(1, XLEN));
      dmem_adr <= std_logic_vector(to_unsigned(16#2040#, XLEN));
      tick;
      monitor(mem_bubble, observed, count);
      monitor(mem_pc, observed, count);
      monitor(mem_instr, observed, count);
      monitor(mem_r, observed, count);
      monitor(mem_memadr, observed, count);

      -- Stall writeback while changing the incoming packet.
      wb_stall     <= '1';
      ex_pc        <= std_logic_vector(resize(unsigned'(x"0000000080000028"), XLEN));
      ex_instr     <= std_logic_vector(to_unsigned(16#200093#, ILEN));
      ex_r         <= std_logic_vector(to_unsigned(2, XLEN));
      dmem_adr     <= std_logic_vector(to_unsigned(16#2048#, XLEN));
      ex_exception <= std_logic_vector(to_unsigned(4, EXCEPTION_SIZE));
      tick;
      monitor(mem_pc, observed, count);
      monitor(mem_r, observed, count);
      monitor(mem_exception, observed, count);

      -- Releasing the stall accepts the new packet and pulses its exception once.
      wb_stall <= '0';
      tick;
      monitor(mem_pc, observed, count);
      monitor(mem_r, observed, count);
      monitor(mem_memadr, observed, count);
      monitor(mem_exception, observed, count);
      tick;
      monitor(mem_exception, observed, count);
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
    report "PROCEDURES memory checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
