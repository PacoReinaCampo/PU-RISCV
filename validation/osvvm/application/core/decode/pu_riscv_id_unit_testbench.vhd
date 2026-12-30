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
--              pu_riscv_id unit testbench                                    --
--              OSVVM                                                         --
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
  use work.pu_riscv_id_unit_osvvm_pkg.all;

-- Drive and sample the id DUT directly at RV32 or RV64.
entity pu_riscv_id_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_id_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_id_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant ILEN           : integer := 64;
  constant EXCEPTION_SIZE : integer := 16;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn          : std_logic;
  signal clk           : std_logic;
  signal ex_stall      : std_logic;
  signal du_stall      : std_logic;
  signal bu_flush      : std_logic;
  signal st_flush      : std_logic;
  signal du_flush      : std_logic;
  signal bu_nxt_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal st_nxt_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal if_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal if_bp_predict : std_logic_vector(1 downto 0);
  signal if_instr      : std_logic_vector(ILEN - 1 downto 0);
  signal if_bubble     : std_logic;
  signal ex_instr      : std_logic_vector(ILEN - 1 downto 0);
  signal ex_bubble     : std_logic;
  signal mem_instr     : std_logic_vector(ILEN - 1 downto 0);
  signal mem_bubble    : std_logic;
  signal wb_instr      : std_logic_vector(ILEN - 1 downto 0);
  signal wb_bubble     : std_logic;
  signal if_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal ex_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal mem_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal wb_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal st_prv        : std_logic_vector(1 downto 0);
  signal st_xlen       : std_logic_vector(1 downto 0);
  signal st_tvm        : std_logic;
  signal st_tw         : std_logic;
  signal st_tsr        : std_logic;
  signal st_mcounteren : std_logic_vector(XLEN - 1 downto 0);
  signal st_scounteren : std_logic_vector(XLEN - 1 downto 0);
  signal mem_r         : std_logic_vector(XLEN - 1 downto 0);
  signal wb_r          : std_logic_vector(XLEN - 1 downto 0);

  -- Sample only the component outputs.
  signal id_stall       : std_logic;
  signal id_pc          : std_logic_vector(XLEN - 1 downto 0);
  signal id_bp_predict  : std_logic_vector(1 downto 0);
  signal id_instr       : std_logic_vector(ILEN - 1 downto 0);
  signal id_bubble      : std_logic;
  signal id_exception   : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal id_src1        : std_logic_vector(4 downto 0);
  signal id_src2        : std_logic_vector(4 downto 0);
  signal id_op_a        : std_logic_vector(XLEN - 1 downto 0);
  signal id_op_b        : std_logic_vector(XLEN - 1 downto 0);
  signal id_userf_op_a  : std_logic;
  signal id_userf_op_b  : std_logic;
  signal id_bypex_op_a  : std_logic;
  signal id_bypex_op_b  : std_logic;
  signal id_bypmem_op_a : std_logic;
  signal id_bypmem_op_b : std_logic;
  signal id_bypwb_op_a  : std_logic;
  signal id_bypwb_op_b  : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- id_src1
      2 => x"0000000000002000",  -- id_pc
      3 => x"00000000FFC08193",  -- id_instr
      4 => x"0000000000000002",  -- id_bp_predict
      5 => x"00000000FFFFFFFC",  -- id_op_b
      6 => x"0000000000000001",  -- id_userf_op_a
      7 => x"0000000000000000",  -- id_userf_op_b
      8 => x"0000000000000000",  -- id_bubble
      9 => x"0000000000000000",  -- id_bypex_op_a
      10 => x"0000000000000000", -- id_bypex_op_b
      11 => x"0000000000000000", -- id_bypmem_op_a
      12 => x"0000000000000000", -- id_bypmem_op_b
      13 => x"0000000000000000", -- id_bypwb_op_a
      14 => x"0000000000000000", -- id_bypwb_op_b
      15 => x"0000000000000000", -- id_exception
      16 => x"0000000000000000", -- id_op_a
      17 => x"0000000000000005", -- id_src1
      18 => x"0000000000000002", -- id_src2
      19 => x"0000000000000001", -- id_stall
      20 => x"0000000000000000", -- id_stall
      21 => x"0000000000000000", -- id_stall
      22 => x"0000000000000001", -- id_bubble
      23 => x"0000000000003050"  -- id_pc
    );
  end function expected_rv32;

  -- Ordered reference responses for RV64, independent of the sampled pins.
  function expected_rv64 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- id_src1
      2 => x"0000000000002000",  -- id_pc
      3 => x"00000000FFC08193",  -- id_instr
      4 => x"0000000000000002",  -- id_bp_predict
      5 => x"FFFFFFFFFFFFFFFC",  -- id_op_b
      6 => x"0000000000000001",  -- id_userf_op_a
      7 => x"0000000000000000",  -- id_userf_op_b
      8 => x"0000000000000000",  -- id_bubble
      9 => x"0000000000000000",  -- id_bypex_op_a
      10 => x"0000000000000000", -- id_bypex_op_b
      11 => x"0000000000000000", -- id_bypmem_op_a
      12 => x"0000000000000000", -- id_bypmem_op_b
      13 => x"0000000000000000", -- id_bypwb_op_a
      14 => x"0000000000000000", -- id_bypwb_op_b
      15 => x"0000000000000000", -- id_exception
      16 => x"0000000000000000", -- id_op_a
      17 => x"0000000000000005", -- id_src1
      18 => x"0000000000000002", -- id_src2
      19 => x"0000000000000001", -- id_stall
      20 => x"0000000000000000", -- id_stall
      21 => x"0000000000000000", -- id_stall
      22 => x"0000000000000001", -- id_bubble
      23 => x"0000000000003050"  -- id_pc
    );
  end function expected_rv64;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_id_unit_dut
    generic map (
      RTL_VHDL       => RTL_VHDL,
      XLEN           => XLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE
    )
    port map (
      rstn           => rstn,
      clk            => clk,
      ex_stall       => ex_stall,
      du_stall       => du_stall,
      bu_flush       => bu_flush,
      st_flush       => st_flush,
      du_flush       => du_flush,
      bu_nxt_pc      => bu_nxt_pc,
      st_nxt_pc      => st_nxt_pc,
      if_pc          => if_pc,
      if_bp_predict  => if_bp_predict,
      if_instr       => if_instr,
      if_bubble      => if_bubble,
      ex_instr       => ex_instr,
      ex_bubble      => ex_bubble,
      mem_instr      => mem_instr,
      mem_bubble     => mem_bubble,
      wb_instr       => wb_instr,
      wb_bubble      => wb_bubble,
      if_exception   => if_exception,
      ex_exception   => ex_exception,
      mem_exception  => mem_exception,
      wb_exception   => wb_exception,
      st_prv         => st_prv,
      st_xlen        => st_xlen,
      st_tvm         => st_tvm,
      st_tw          => st_tw,
      st_tsr         => st_tsr,
      st_mcounteren  => st_mcounteren,
      st_scounteren  => st_scounteren,
      mem_r          => mem_r,
      wb_r           => wb_r,
      id_stall       => id_stall,
      id_pc          => id_pc,
      id_bp_predict  => id_bp_predict,
      id_instr       => id_instr,
      id_bubble      => id_bubble,
      id_exception   => id_exception,
      id_src1        => id_src1,
      id_src2        => id_src2,
      id_op_a        => id_op_a,
      id_op_b        => id_op_b,
      id_userf_op_a  => id_userf_op_a,
      id_userf_op_b  => id_userf_op_b,
      id_bypex_op_a  => id_bypex_op_a,
      id_bypex_op_b  => id_bypex_op_b,
      id_bypmem_op_a => id_bypmem_op_a,
      id_bypmem_op_b => id_bypmem_op_b,
      id_bypwb_op_a  => id_bypwb_op_a,
      id_bypwb_op_b  => id_bypwb_op_b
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
    variable observed : expected_array_t(1 to 23);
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
      ex_stall      <= '0';
      du_stall      <= '0';
      bu_flush      <= '0';
      st_flush      <= '0';
      du_flush      <= '0';
      bu_nxt_pc     <= (others => '0');
      st_nxt_pc     <= (others => '0');
      if_pc         <= (others => '0');
      if_bp_predict <= (others => '0');
      if_instr      <= (others => '0');
      if_bubble     <= '0';
      ex_instr      <= (others => '0');
      ex_bubble     <= '0';
      mem_instr     <= (others => '0');
      mem_bubble    <= '0';
      wb_instr      <= (others => '0');
      wb_bubble     <= '0';
      if_exception  <= (others => '0');
      ex_exception  <= (others => '0');
      mem_exception <= (others => '0');
      wb_exception  <= (others => '0');
      st_prv        <= (others => '0');
      st_xlen       <= (others => '0');
      st_tvm        <= '0';
      st_tw         <= '0';
      st_tsr        <= '0';
      st_mcounteren <= (others => '0');
      st_scounteren <= (others => '0');
      mem_r         <= (others => '0');
      wb_r          <= (others => '0');
      tick;
      tick;
      rstn          <= '1';
      wait for 1 ns;

      -- Decode ADDI x3,x1,-4 and sign-extend its immediate into operand B.
      st_xlen       <= std_logic_vector(to_unsigned(XLEN / 32, 2));
      st_prv        <= std_logic_vector(to_unsigned(3, 2));
      ex_bubble     <= '1';
      mem_bubble    <= '1';
      wb_bubble     <= '1';
      if_instr      <= std_logic_vector(resize(unsigned'(x"00000000FFC08193"), ILEN));
      if_pc         <= std_logic_vector(to_unsigned(16#2000#, XLEN));
      if_bp_predict <= std_logic_vector(to_unsigned(2, 2));
      tick;
      monitor(id_src1, observed, count);
      monitor(id_pc, observed, count);
      monitor(id_instr, observed, count);
      monitor(id_bp_predict, observed, count);
      monitor(id_op_b, observed, count);
      monitor(id_userf_op_a, observed, count);
      monitor(id_userf_op_b, observed, count);
      monitor(id_bubble, observed, count);
      monitor(id_bypex_op_a, observed, count);
      monitor(id_bypex_op_b, observed, count);
      monitor(id_bypmem_op_a, observed, count);
      monitor(id_bypmem_op_b, observed, count);
      monitor(id_bypwb_op_a, observed, count);
      monitor(id_bypwb_op_b, observed, count);
      monitor(id_exception, observed, count);
      monitor(id_op_a, observed, count);

      -- LW x5,0(x1) followed by ADD x3,x5,x2 must interlock.
      if_pc    <= std_logic_vector(to_unsigned(16#2004#, XLEN));
      if_instr <= std_logic_vector(to_unsigned(16#A283#, ILEN));
      tick;
      if_instr <= std_logic_vector(to_unsigned(16#2281B3#, ILEN));
      wait for 1 ns;
      monitor(id_src1, observed, count);
      monitor(id_src2, observed, count);
      monitor(id_stall, observed, count);

      -- An unrelated source removes the dependency.
      if_instr <= std_logic_vector(to_unsigned(16#2301B3#, ILEN));
      wait for 1 ns;
      monitor(id_stall, observed, count);

      -- Flushing a pending dependency overrides the stall and discards decode.
      if_instr  <= std_logic_vector(to_unsigned(16#2281B3#, ILEN));
      bu_flush  <= '1';
      bu_nxt_pc <= std_logic_vector(to_unsigned(16#3050#, XLEN));
      tick;
      monitor(id_stall, observed, count);
      monitor(id_bubble, observed, count);
      monitor(id_pc, observed, count);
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
    report "OSVVM id checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
