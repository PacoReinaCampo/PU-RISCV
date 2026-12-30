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
--              pu_riscv_execution unit testbench                             --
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
  use work.pu_riscv_execution_unit_procedures_pkg.all;

-- Drive and sample the execution DUT directly at RV32 or RV64.
entity pu_riscv_execution_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_execution_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_execution_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant ILEN           : integer                       := 64;
  constant EXCEPTION_SIZE : integer                       := 16;
  constant BP_GLOBAL_BITS : integer                       := 2;
  constant HAS_RVC        : std_logic                     := '1';
  constant HAS_RVA        : std_logic                     := '1';
  constant HAS_RVM        : std_logic                     := '1';
  constant MULT_LATENCY   : integer                       := 1;
  constant PC_INIT        : std_logic_vector(63 downto 0) := x"0000000080000000";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn            : std_logic;
  signal clk             : std_logic;
  signal wb_stall        : std_logic;
  signal id_pc           : std_logic_vector(XLEN - 1 downto 0);
  signal id_bp_predict   : std_logic_vector(1 downto 0);
  signal id_bubble       : std_logic;
  signal id_instr        : std_logic_vector(ILEN - 1 downto 0);
  signal id_exception    : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal mem_exception   : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal wb_exception    : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal id_userf_op_a   : std_logic;
  signal id_userf_op_b   : std_logic;
  signal id_bypex_op_a   : std_logic;
  signal id_bypex_op_b   : std_logic;
  signal id_bypmem_op_a  : std_logic;
  signal id_bypmem_op_b  : std_logic;
  signal id_bypwb_op_a   : std_logic;
  signal id_bypwb_op_b   : std_logic;
  signal id_op_a         : std_logic_vector(XLEN - 1 downto 0);
  signal id_op_b         : std_logic_vector(XLEN - 1 downto 0);
  signal rf_srcv1        : std_logic_vector(XLEN - 1 downto 0);
  signal rf_srcv2        : std_logic_vector(XLEN - 1 downto 0);
  signal mem_r           : std_logic_vector(XLEN - 1 downto 0);
  signal wb_r            : std_logic_vector(XLEN - 1 downto 0);
  signal st_prv          : std_logic_vector(1 downto 0);
  signal st_xlen         : std_logic_vector(1 downto 0);
  signal st_flush        : std_logic;
  signal st_csr_rval     : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_ack        : std_logic;
  signal dmem_q          : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_misaligned : std_logic;
  signal dmem_page_fault : std_logic;
  signal du_stall        : std_logic;
  signal du_stall_dly    : std_logic;
  signal du_flush        : std_logic;
  signal du_we_pc        : std_logic;
  signal du_dato         : std_logic_vector(XLEN - 1 downto 0);
  signal du_ie           : std_logic_vector(31 downto 0);

  -- Sample only the component outputs.
  signal ex_stall      : std_logic;
  signal ex_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal bu_nxt_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal bu_flush      : std_logic;
  signal bu_cacheflush : std_logic;
  signal bu_bp_predict : std_logic_vector(1 downto 0);
  signal bu_bp_history : std_logic_vector(BP_GLOBAL_BITS - 1 downto 0);
  signal bu_bp_btaken  : std_logic;
  signal bu_bp_update  : std_logic;
  signal ex_bubble     : std_logic;
  signal ex_instr      : std_logic_vector(ILEN - 1 downto 0);
  signal ex_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal ex_r          : std_logic_vector(XLEN - 1 downto 0);
  signal ex_csr_reg    : std_logic_vector(11 downto 0);
  signal ex_csr_wval   : std_logic_vector(XLEN - 1 downto 0);
  signal ex_csr_we     : std_logic;
  signal dmem_adr      : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_d        : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_req      : std_logic;
  signal dmem_we       : std_logic;
  signal dmem_size     : std_logic_vector(2 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000002000",  -- ex_pc
      2 => x"0000000000000010",  -- ex_r
      3 => x"0000000000000000",  -- ex_bubble
      4 => x"0000000000000000",  -- ex_stall
      5 => x"0000000000000000",  -- dmem_req
      6 => x"0000000000000000",  -- bu_bp_btaken
      7 => x"0000000000000000",  -- bu_bp_history
      8 => x"0000000000000000",  -- bu_bp_predict
      9 => x"0000000000000000",  -- bu_bp_update
      10 => x"0000000000000000", -- bu_cacheflush
      11 => x"0000000000000000", -- bu_flush
      12 => x"0000000000002004", -- bu_nxt_pc
      13 => x"0000000000000000", -- ex_exception
      14 => x"0000000000000000", -- ex_csr_we
      15 => x"0000000000000013", -- ex_r
      16 => x"0000000000002004", -- ex_pc
      17 => x"0000000000000001", -- ex_stall
      18 => x"00000000002081B3", -- ex_instr
      19 => x"0000000000000013", -- ex_r
      20 => x"0000000000002004", -- ex_pc
      21 => x"0000000000000000", -- ex_stall
      22 => x"0000000000000026", -- ex_r
      23 => x"0000000000002008", -- ex_pc
      24 => x"0000000000000340", -- ex_csr_reg
      25 => x"0000000000000001", -- ex_csr_we
      26 => x"0000000076543210", -- ex_csr_wval
      27 => x"00000000000000AA", -- ex_r
      28 => x"0000000000000000", -- ex_csr_we
      29 => x"0000000000000001", -- dmem_req
      30 => x"0000000000000001", -- dmem_we
      31 => x"0000000000000002", -- dmem_size
      32 => x"0000000000000180", -- dmem_adr
      33 => x"0000000000005A5A", -- dmem_d
      34 => x"0000000000000000"  -- ex_csr_we
    );
  end function expected_rv32;

  -- The wider configuration changes at least one architectural result.
  function expected_rv64 return expected_array_t is
  begin
    return (
      1 => x"0000000000002000",  -- ex_pc
      2 => x"0000000000000010",  -- ex_r
      3 => x"0000000000000000",  -- ex_bubble
      4 => x"0000000000000000",  -- ex_stall
      5 => x"0000000000000000",  -- dmem_req
      6 => x"0000000000000000",  -- bu_bp_btaken
      7 => x"0000000000000000",  -- bu_bp_history
      8 => x"0000000000000000",  -- bu_bp_predict
      9 => x"0000000000000000",  -- bu_bp_update
      10 => x"0000000000000000", -- bu_cacheflush
      11 => x"0000000000000000", -- bu_flush
      12 => x"0000000000002004", -- bu_nxt_pc
      13 => x"0000000000000000", -- ex_exception
      14 => x"0000000000000000", -- ex_csr_we
      15 => x"0000000000000013", -- ex_r
      16 => x"0000000000002004", -- ex_pc
      17 => x"0000000000000001", -- ex_stall
      18 => x"00000000002081B3", -- ex_instr
      19 => x"0000000000000013", -- ex_r
      20 => x"0000000000002004", -- ex_pc
      21 => x"0000000000000000", -- ex_stall
      22 => x"0000000000000026", -- ex_r
      23 => x"0000000000002008", -- ex_pc
      24 => x"0000000000000340", -- ex_csr_reg
      25 => x"0000000000000001", -- ex_csr_we
      26 => x"8123456776543210", -- ex_csr_wval
      27 => x"00000000000000AA", -- ex_r
      28 => x"0000000000000000", -- ex_csr_we
      29 => x"0000000000000001", -- dmem_req
      30 => x"0000000000000001", -- dmem_we
      31 => x"0000000000000002", -- dmem_size
      32 => x"0000000000000180", -- dmem_adr
      33 => x"0000000000005A5A", -- dmem_d
      34 => x"0000000000000000"  -- ex_csr_we
    );
  end function expected_rv64;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_execution_unit_dut
    generic map (
      RTL_VHDL       => RTL_VHDL,
      XLEN           => XLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE,
      BP_GLOBAL_BITS => BP_GLOBAL_BITS,
      HAS_RVC        => HAS_RVC,
      HAS_RVA        => HAS_RVA,
      HAS_RVM        => HAS_RVM,
      MULT_LATENCY   => MULT_LATENCY,
      PC_INIT        => PC_INIT
    )
    port map (
      rstn            => rstn,
      clk             => clk,
      wb_stall        => wb_stall,
      id_pc           => id_pc,
      id_bp_predict   => id_bp_predict,
      id_bubble       => id_bubble,
      id_instr        => id_instr,
      id_exception    => id_exception,
      mem_exception   => mem_exception,
      wb_exception    => wb_exception,
      id_userf_op_a   => id_userf_op_a,
      id_userf_op_b   => id_userf_op_b,
      id_bypex_op_a   => id_bypex_op_a,
      id_bypex_op_b   => id_bypex_op_b,
      id_bypmem_op_a  => id_bypmem_op_a,
      id_bypmem_op_b  => id_bypmem_op_b,
      id_bypwb_op_a   => id_bypwb_op_a,
      id_bypwb_op_b   => id_bypwb_op_b,
      id_op_a         => id_op_a,
      id_op_b         => id_op_b,
      rf_srcv1        => rf_srcv1,
      rf_srcv2        => rf_srcv2,
      mem_r           => mem_r,
      wb_r            => wb_r,
      st_prv          => st_prv,
      st_xlen         => st_xlen,
      st_flush        => st_flush,
      st_csr_rval     => st_csr_rval,
      dmem_ack        => dmem_ack,
      dmem_q          => dmem_q,
      dmem_misaligned => dmem_misaligned,
      dmem_page_fault => dmem_page_fault,
      du_stall        => du_stall,
      du_stall_dly    => du_stall_dly,
      du_flush        => du_flush,
      du_we_pc        => du_we_pc,
      du_dato         => du_dato,
      du_ie           => du_ie,
      ex_stall        => ex_stall,
      ex_pc           => ex_pc,
      bu_nxt_pc       => bu_nxt_pc,
      bu_flush        => bu_flush,
      bu_cacheflush   => bu_cacheflush,
      bu_bp_predict   => bu_bp_predict,
      bu_bp_history   => bu_bp_history,
      bu_bp_btaken    => bu_bp_btaken,
      bu_bp_update    => bu_bp_update,
      ex_bubble       => ex_bubble,
      ex_instr        => ex_instr,
      ex_exception    => ex_exception,
      ex_r            => ex_r,
      ex_csr_reg      => ex_csr_reg,
      ex_csr_wval     => ex_csr_wval,
      ex_csr_we       => ex_csr_we,
      dmem_adr        => dmem_adr,
      dmem_d          => dmem_d,
      dmem_req        => dmem_req,
      dmem_we         => dmem_we,
      dmem_size       => dmem_size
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
    variable observed : expected_array_t(1 to 34);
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
      rstn            <= '0';
      clk             <= '0';
      wb_stall        <= '0';
      id_pc           <= (others => '0');
      id_bp_predict   <= (others => '0');
      id_bubble       <= '0';
      id_instr        <= (others => '0');
      id_exception    <= (others => '0');
      mem_exception   <= (others => '0');
      wb_exception    <= (others => '0');
      id_userf_op_a   <= '0';
      id_userf_op_b   <= '0';
      id_bypex_op_a   <= '0';
      id_bypex_op_b   <= '0';
      id_bypmem_op_a  <= '0';
      id_bypmem_op_b  <= '0';
      id_bypwb_op_a   <= '0';
      id_bypwb_op_b   <= '0';
      id_op_a         <= (others => '0');
      id_op_b         <= (others => '0');
      rf_srcv1        <= (others => '0');
      rf_srcv2        <= (others => '0');
      mem_r           <= (others => '0');
      wb_r            <= (others => '0');
      st_prv          <= (others => '0');
      st_xlen         <= (others => '0');
      st_flush        <= '0';
      st_csr_rval     <= (others => '0');
      dmem_ack        <= '0';
      dmem_q          <= (others => '0');
      dmem_misaligned <= '0';
      dmem_page_fault <= '0';
      du_stall        <= '0';
      du_stall_dly    <= '0';
      du_flush        <= '0';
      du_we_pc        <= '0';
      du_dato         <= (others => '0');
      du_ie           <= (others => '0');
      tick;
      tick;
      rstn            <= '1';
      wait for 1 ns;

      -- ADD x3,x1,x2 takes both register file sources instead of decoded data.
      st_xlen       <= std_logic_vector(to_unsigned(XLEN / 32, 2));
      id_pc         <= std_logic_vector(to_unsigned(16#2000#, XLEN));
      id_instr      <= std_logic_vector(to_unsigned(16#2081B3#, ILEN));
      id_userf_op_a <= '1';
      id_userf_op_b <= '1';
      rf_srcv1      <= std_logic_vector(to_unsigned(7, XLEN));
      rf_srcv2      <= std_logic_vector(to_unsigned(9, XLEN));
      tick;
      monitor(ex_pc, observed, count);
      monitor(ex_r, observed, count);
      monitor(ex_bubble, observed, count);
      monitor(ex_stall, observed, count);
      monitor(dmem_req, observed, count);
      monitor(bu_bp_btaken, observed, count);
      monitor(bu_bp_history, observed, count);
      monitor(bu_bp_predict, observed, count);
      monitor(bu_bp_update, observed, count);
      monitor(bu_cacheflush, observed, count);
      monitor(bu_flush, observed, count);
      monitor(bu_nxt_pc, observed, count);
      monitor(ex_exception, observed, count);
      monitor(ex_csr_we, observed, count);

      -- EX forwarding has priority over MEM. Source B uses WB forwarding.
      id_pc          <= std_logic_vector(to_unsigned(16#2004#, XLEN));
      id_bypex_op_a  <= '1';
      id_bypmem_op_a <= '1';
      id_bypwb_op_b  <= '1';
      mem_r          <= std_logic_vector(to_unsigned(41, XLEN));
      wb_r           <= std_logic_vector(to_unsigned(3, XLEN));
      tick;
      monitor(ex_r, observed, count);
      monitor(ex_pc, observed, count);

      -- Backpressure freezes the instruction, PC and result together.
      id_instr <= std_logic_vector(to_unsigned(16#402081B3#, ILEN));
      id_pc    <= std_logic_vector(to_unsigned(16#2008#, XLEN));
      wb_stall <= '1';
      tick;
      monitor(ex_stall, observed, count);
      monitor(ex_instr, observed, count);
      monitor(ex_r, observed, count);
      monitor(ex_pc, observed, count);

      -- Release backpressure and execute SUB using MEM and WB sources.
      id_bypex_op_a <= '0';
      wb_stall      <= '0';
      tick;
      monitor(ex_stall, observed, count);
      monitor(ex_r, observed, count);
      monitor(ex_pc, observed, count);

      -- CSRRW x3,mscratch,x1 returns the old CSR and writes every bit of x1.
      id_bypmem_op_a <= '0';
      id_bypwb_op_b  <= '0';
      id_instr       <= std_logic_vector(to_unsigned(16#340091F3#, ILEN));
      st_csr_rval    <= std_logic_vector(to_unsigned(16#AA#, XLEN));
      rf_srcv1       <= std_logic_vector(resize(unsigned'(x"8123456776543210"), XLEN));
      tick;
      monitor(ex_csr_reg, observed, count);
      monitor(ex_csr_we, observed, count);
      monitor(ex_csr_wval, observed, count);
      monitor(ex_r, observed, count);

      -- A squashed CSR instruction must not write architectural state.
      id_bubble <= '1';
      tick;
      monitor(ex_csr_we, observed, count);

      -- SW x2,0(x1) must issue a single naturally aligned word transaction.
      id_bubble <= '0';
      id_instr  <= std_logic_vector(to_unsigned(16#20A023#, ILEN));
      rf_srcv1  <= std_logic_vector(to_unsigned(16#180#, XLEN));
      rf_srcv2  <= std_logic_vector(to_unsigned(16#5A5A#, XLEN));
      tick;
      monitor(dmem_req, observed, count);
      monitor(dmem_we, observed, count);
      monitor(dmem_size, observed, count);
      monitor(dmem_adr, observed, count);
      monitor(dmem_d, observed, count);
      monitor(ex_csr_we, observed, count);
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
    report "PROCEDURES execution checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
