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
--              pu_riscv_writeback unit testbench                             --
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
  use work.pu_riscv_writeback_unit_procedures_pkg.all;

-- Drive and sample the writeback DUT directly at RV32 or RV64.
entity pu_riscv_writeback_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_writeback_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_writeback_unit_testbench is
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
  signal rst_ni            : std_logic;
  signal clk_i             : std_logic;
  signal mem_pc_i          : std_logic_vector(XLEN - 1 downto 0);
  signal mem_instr_i       : std_logic_vector(ILEN - 1 downto 0);
  signal mem_bubble_i      : std_logic;
  signal mem_exception_i   : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal mem_r_i           : std_logic_vector(XLEN - 1 downto 0);
  signal mem_memadr_i      : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_ack_i        : std_logic;
  signal dmem_err_i        : std_logic;
  signal dmem_q_i          : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_misaligned_i : std_logic;
  signal dmem_page_fault_i : std_logic;

  -- Sample only the component outputs.
  signal wb_stall_o     : std_logic;
  signal wb_pc_o        : std_logic_vector(XLEN - 1 downto 0);
  signal wb_instr_o     : std_logic_vector(ILEN - 1 downto 0);
  signal wb_bubble_o    : std_logic;
  signal wb_exception_o : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal wb_badaddr_o   : std_logic_vector(XLEN - 1 downto 0);
  signal wb_dst_o       : std_logic_vector(4 downto 0);
  signal wb_r_o         : std_logic_vector(XLEN - 1 downto 0);
  signal wb_we_o        : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- wb_stall_o
      2 => x"0000000000000000",  -- wb_we_o
      3 => x"0000000000000000",  -- wb_stall_o
      4 => x"0000000000000005",  -- wb_dst_o
      5 => x"0000000000000001",  -- wb_we_o
      6 => x"00000000FFFFFF80",  -- wb_r_o
      7 => x"0000000000000000",  -- wb_bubble_o
      8 => x"0000000000000283",  -- wb_instr_o
      9 => x"0000000080000040",  -- wb_pc_o
      10 => x"0000000000000080", -- wb_r_o
      11 => x"0000000000000000", -- wb_stall_o
      12 => x"0000000000000000", -- wb_we_o
      13 => x"0000000000000010", -- wb_exception_o
      14 => x"0000000000002001"  -- wb_badaddr_o
    );
  end function expected_rv32;

  -- Ordered reference responses for RV64, independent of the sampled pins.
  function expected_rv64 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- wb_stall_o
      2 => x"0000000000000000",  -- wb_we_o
      3 => x"0000000000000000",  -- wb_stall_o
      4 => x"0000000000000005",  -- wb_dst_o
      5 => x"0000000000000001",  -- wb_we_o
      6 => x"FFFFFFFFFFFFFF80",  -- wb_r_o
      7 => x"0000000000000000",  -- wb_bubble_o
      8 => x"0000000000000283",  -- wb_instr_o
      9 => x"0000000080000040",  -- wb_pc_o
      10 => x"0000000000000080", -- wb_r_o
      11 => x"0000000000000000", -- wb_stall_o
      12 => x"0000000000000000", -- wb_we_o
      13 => x"0000000000000010", -- wb_exception_o
      14 => x"0000000000002001"  -- wb_badaddr_o
    );
  end function expected_rv64;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_writeback_unit_dut
    generic map (
      RTL_VHDL       => RTL_VHDL,
      XLEN           => XLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE,
      PC_INIT        => PC_INIT
    )
    port map (
      rst_ni            => rst_ni,
      clk_i             => clk_i,
      mem_pc_i          => mem_pc_i,
      mem_instr_i       => mem_instr_i,
      mem_bubble_i      => mem_bubble_i,
      mem_exception_i   => mem_exception_i,
      mem_r_i           => mem_r_i,
      mem_memadr_i      => mem_memadr_i,
      dmem_ack_i        => dmem_ack_i,
      dmem_err_i        => dmem_err_i,
      dmem_q_i          => dmem_q_i,
      dmem_misaligned_i => dmem_misaligned_i,
      dmem_page_fault_i => dmem_page_fault_i,
      wb_stall_o        => wb_stall_o,
      wb_pc_o           => wb_pc_o,
      wb_instr_o        => wb_instr_o,
      wb_bubble_o       => wb_bubble_o,
      wb_exception_o    => wb_exception_o,
      wb_badaddr_o      => wb_badaddr_o,
      wb_dst_o          => wb_dst_o,
      wb_r_o            => wb_r_o,
      wb_we_o           => wb_we_o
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
      clk_i <= '1';
      wait for 5 ns;
      clk_i <= '0';
      wait for 1 ns;
    end procedure tick;

    -- Apply directed transactions and capture responses after settling.
    procedure exercise is
    begin
      rst_ni            <= '0';
      clk_i             <= '0';
      mem_pc_i          <= (others => '0');
      mem_instr_i       <= (others => '0');
      mem_bubble_i      <= '0';
      mem_exception_i   <= (others => '0');
      mem_r_i           <= (others => '0');
      mem_memadr_i      <= (others => '0');
      dmem_ack_i        <= '0';
      dmem_err_i        <= '0';
      dmem_q_i          <= (others => '0');
      dmem_misaligned_i <= '0';
      dmem_page_fault_i <= '0';
      tick;
      tick;
      rst_ni            <= '1';
      wait for 1 ns;

      -- A byte load into x5 waits for memory and sign-extends byte lane one.
      mem_instr_i  <= std_logic_vector(to_unsigned(16#283#, ILEN));
      mem_pc_i     <= std_logic_vector(resize(unsigned'(x"0000000080000040"), XLEN));
      mem_memadr_i <= std_logic_vector(to_unsigned(16#2001#, XLEN));
      dmem_q_i     <= std_logic_vector(to_unsigned(16#12AB8055#, XLEN));
      tick;
      monitor(wb_stall_o, observed, count);
      monitor(wb_we_o, observed, count);
      dmem_ack_i   <= '1';
      tick;
      monitor(wb_stall_o, observed, count);
      monitor(wb_dst_o, observed, count);
      monitor(wb_we_o, observed, count);
      monitor(wb_r_o, observed, count);
      monitor(wb_bubble_o, observed, count);
      monitor(wb_instr_o, observed, count);
      monitor(wb_pc_o, observed, count);

      -- LBU extracts the same lane and clears all upper bits.
      mem_instr_i <= std_logic_vector(to_unsigned(16#4283#, ILEN));
      tick;
      monitor(wb_r_o, observed, count);

      -- A misaligned load terminates the wait without writing a destination.
      mem_instr_i       <= std_logic_vector(to_unsigned(16#2283#, ILEN));
      dmem_ack_i        <= '0';
      dmem_misaligned_i <= '1';
      tick;
      monitor(wb_stall_o, observed, count);
      monitor(wb_we_o, observed, count);
      monitor(wb_exception_o, observed, count);
      monitor(wb_badaddr_o, observed, count);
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
    report "PROCEDURES writeback checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
