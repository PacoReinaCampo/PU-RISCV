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
--              pu_riscv_bu unit testbench                                    --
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
  use work.pu_riscv_bu_unit_procedures_pkg.all;

-- Drive and sample the bu DUT directly at RV32 or RV64.
entity pu_riscv_bu_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_bu_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_bu_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant ILEN           : integer                       := 64;
  constant EXCEPTION_SIZE : integer                       := 16;
  constant PC_INIT        : std_logic_vector(63 downto 0) := x"0000000080000000";
  constant BP_GLOBAL_BITS : integer                       := 2;
  constant HAS_RVC        : std_logic                     := '1';

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn          : std_logic;
  signal clk           : std_logic;
  signal ex_stall      : std_logic;
  signal st_flush      : std_logic;
  signal id_pc         : std_logic_vector(XLEN - 1 downto 0);
  signal id_bp_predict : std_logic_vector(1 downto 0);
  signal id_bubble     : std_logic;
  signal id_instr      : std_logic_vector(ILEN - 1 downto 0);
  signal id_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal ex_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal mem_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal wb_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal op_a          : std_logic_vector(XLEN - 1 downto 0);
  signal op_b          : std_logic_vector(XLEN - 1 downto 0);
  signal du_stall      : std_logic;
  signal du_flush      : std_logic;
  signal du_we_pc      : std_logic;
  signal du_dato       : std_logic_vector(XLEN - 1 downto 0);
  signal du_ie         : std_logic_vector(31 downto 0);

  -- Sample only the component outputs.
  signal bu_nxt_pc     : std_logic_vector(XLEN - 1 downto 0);
  signal bu_flush      : std_logic;
  signal bu_cacheflush : std_logic;
  signal bu_bp_predict : std_logic_vector(1 downto 0);
  signal bu_bp_history : std_logic_vector(BP_GLOBAL_BITS - 1 downto 0);
  signal bu_bp_btaken  : std_logic;
  signal bu_bp_update  : std_logic;
  signal bu_exception  : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- bu_bp_update
      2 => x"0000000000000001",  -- bu_bp_btaken
      3 => x"0000000000001208",  -- bu_nxt_pc
      4 => x"0000000000000001",  -- bu_flush
      5 => x"0000000000000000",  -- bu_cacheflush
      6 => x"0000000000000000",  -- bu_exception
      7 => x"0000000000000000",  -- bu_bp_history
      8 => x"0000000000000000",  -- bu_flush
      9 => x"0000000000000003",  -- bu_bp_predict
      10 => x"0000000000000001", -- bu_bp_history
      11 => x"0000000000000000", -- bu_bp_btaken
      12 => x"0000000000001204", -- bu_nxt_pc
      13 => x"0000000000000001", -- bu_flush
      14 => x"0000000000000003", -- bu_bp_history
      15 => x"0000000000002402", -- bu_nxt_pc
      16 => x"0000000000000000", -- bu_bp_update
      17 => x"0000000000000001"  -- bu_flush
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_bu_unit_dut
    generic map (
      RTL_VHDL       => RTL_VHDL,
      XLEN           => XLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE,
      PC_INIT        => PC_INIT,
      BP_GLOBAL_BITS => BP_GLOBAL_BITS,
      HAS_RVC        => HAS_RVC
    )
    port map (
      rstn          => rstn,
      clk           => clk,
      ex_stall      => ex_stall,
      st_flush      => st_flush,
      id_pc         => id_pc,
      id_bp_predict => id_bp_predict,
      id_bubble     => id_bubble,
      id_instr      => id_instr,
      id_exception  => id_exception,
      ex_exception  => ex_exception,
      mem_exception => mem_exception,
      wb_exception  => wb_exception,
      op_a          => op_a,
      op_b          => op_b,
      du_stall      => du_stall,
      du_flush      => du_flush,
      du_we_pc      => du_we_pc,
      du_dato       => du_dato,
      du_ie         => du_ie,
      bu_nxt_pc     => bu_nxt_pc,
      bu_flush      => bu_flush,
      bu_cacheflush => bu_cacheflush,
      bu_bp_predict => bu_bp_predict,
      bu_bp_history => bu_bp_history,
      bu_bp_btaken  => bu_bp_btaken,
      bu_bp_update  => bu_bp_update,
      bu_exception  => bu_exception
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
    variable observed : expected_array_t(1 to 17);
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
      st_flush      <= '0';
      id_pc         <= (others => '0');
      id_bp_predict <= (others => '0');
      id_bubble     <= '0';
      id_instr      <= (others => '0');
      id_exception  <= (others => '0');
      ex_exception  <= (others => '0');
      mem_exception <= (others => '0');
      wb_exception  <= (others => '0');
      op_a          <= (others => '0');
      op_b          <= (others => '0');
      du_stall      <= '0';
      du_flush      <= '0';
      du_we_pc      <= '0';
      du_dato       <= (others => '0');
      du_ie         <= (others => '0');
      tick;
      tick;
      rstn          <= '1';
      wait for 1 ns;

      -- BEQ x1,x2,+8 with a predicted fall-through must redirect on equality.
      id_instr <= std_logic_vector(to_unsigned(16#208463#, ILEN));
      id_pc    <= std_logic_vector(to_unsigned(16#1200#, XLEN));
      op_a     <= std_logic_vector(to_unsigned(7, XLEN));
      op_b     <= std_logic_vector(to_unsigned(7, XLEN));
      tick;
      monitor(bu_bp_update, observed, count);
      monitor(bu_bp_btaken, observed, count);
      monitor(bu_nxt_pc, observed, count);
      monitor(bu_flush, observed, count);
      monitor(bu_cacheflush, observed, count);
      monitor(bu_exception, observed, count);
      monitor(bu_bp_history, observed, count);

      -- Correctly predicted taken branches leave the pipeline intact.
      id_bp_predict <= std_logic_vector(to_unsigned(3, 2));
      tick;
      monitor(bu_flush, observed, count);
      monitor(bu_bp_predict, observed, count);
      monitor(bu_bp_history, observed, count);

      -- A failed comparison recovers at the sequential address.
      op_b <= std_logic_vector(to_unsigned(9, XLEN));
      tick;
      monitor(bu_bp_btaken, observed, count);
      monitor(bu_nxt_pc, observed, count);
      monitor(bu_flush, observed, count);
      monitor(bu_bp_history, observed, count);

      -- JALR clears the low address bit and bypasses branch prediction.
      id_instr <= std_logic_vector(to_unsigned(16#3080E7#, ILEN));
      op_a     <= std_logic_vector(to_unsigned(16#2400#, XLEN));
      op_b     <= std_logic_vector(to_unsigned(3, XLEN));
      tick;
      monitor(bu_nxt_pc, observed, count);
      monitor(bu_bp_update, observed, count);
      monitor(bu_flush, observed, count);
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
    report "PROCEDURES bu checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
