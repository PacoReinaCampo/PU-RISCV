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
--              pu_riscv_bp unit testbench                                    --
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
  use work.pu_riscv_bp_unit_procedures_pkg.all;

-- Drive and sample the bp DUT directly at RV32 or RV64.
entity pu_riscv_bp_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_bp_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_bp_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant HAS_BPU           : std_logic                     := '1';
  constant BP_GLOBAL_BITS    : integer                       := 2;
  constant BP_LOCAL_BITS     : integer                       := 10;
  constant BP_LOCAL_BITS_LSB : integer                       := 2;
  constant TECHNOLOGY        : string                        := "GENERIC";
  constant AVOID_X           : std_logic                     := '0';
  constant PC_INIT           : std_logic_vector(63 downto 0) := x"0000000080000000";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rst_ni          : std_logic;
  signal clk_i           : std_logic;
  signal id_stall_i      : std_logic;
  signal if_parcel_pc_i  : std_logic_vector(XLEN - 1 downto 0);
  signal ex_pc_i         : std_logic_vector(XLEN - 1 downto 0);
  signal bu_bp_history_i : std_logic_vector(BP_GLOBAL_BITS - 1 downto 0);
  signal bu_bp_predict_i : std_logic_vector(1 downto 0);
  signal bu_bp_btaken_i  : std_logic;
  signal bu_bp_update_i  : std_logic;

  -- Sample only the component outputs.
  signal bp_bp_predict_o : std_logic_vector(1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000002", -- bp_bp_predict_o
      2 => x"0000000000000002", -- bp_bp_predict_o
      3 => x"0000000000000000", -- bp_bp_predict_o
      4 => x"0000000000000001", -- bp_bp_predict_o
      5 => x"0000000000000002"  -- bp_bp_predict_o
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_bp_unit_dut
    generic map (
      RTL_VHDL          => RTL_VHDL,
      XLEN              => XLEN,
      HAS_BPU           => HAS_BPU,
      BP_GLOBAL_BITS    => BP_GLOBAL_BITS,
      BP_LOCAL_BITS     => BP_LOCAL_BITS,
      BP_LOCAL_BITS_LSB => BP_LOCAL_BITS_LSB,
      TECHNOLOGY        => TECHNOLOGY,
      AVOID_X           => AVOID_X,
      PC_INIT           => PC_INIT
    )
    port map (
      rst_ni          => rst_ni,
      clk_i           => clk_i,
      id_stall_i      => id_stall_i,
      if_parcel_pc_i  => if_parcel_pc_i,
      ex_pc_i         => ex_pc_i,
      bu_bp_history_i => bu_bp_history_i,
      bu_bp_predict_i => bu_bp_predict_i,
      bu_bp_btaken_i  => bu_bp_btaken_i,
      bu_bp_update_i  => bu_bp_update_i,
      bp_bp_predict_o => bp_bp_predict_o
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
    variable observed : expected_array_t(1 to 5);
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
      rst_ni          <= '0';
      clk_i           <= '0';
      id_stall_i      <= '0';
      if_parcel_pc_i  <= (others => '0');
      ex_pc_i         <= (others => '0');
      bu_bp_history_i <= (others => '0');
      bu_bp_predict_i <= (others => '0');
      bu_bp_btaken_i  <= '0';
      bu_bp_update_i  <= '0';
      tick;
      tick;
      rst_ni          <= '1';
      wait for 1 ns;

      -- Train a taken prediction and sample the synchronous RAM one cycle later.
      if_parcel_pc_i  <= std_logic_vector(resize(unsigned'(x"0000000080000040"), XLEN));
      ex_pc_i         <= std_logic_vector(resize(unsigned'(x"0000000080000040"), XLEN));
      bu_bp_predict_i <= std_logic_vector(to_unsigned(2, 2));
      bu_bp_btaken_i  <= '1';
      bu_bp_update_i  <= '1';
      tick;
      bu_bp_update_i  <= '0';
      tick;
      monitor(bp_bp_predict_o, observed, count);

      -- Keep the stalled fetch address while training a different entry.
      id_stall_i      <= '1';
      if_parcel_pc_i  <= std_logic_vector(resize(unsigned'(x"0000000080000044"), XLEN));
      ex_pc_i         <= std_logic_vector(resize(unsigned'(x"0000000080000044"), XLEN));
      bu_bp_predict_i <= (others => '0');
      bu_bp_btaken_i  <= '0';
      bu_bp_update_i  <= '1';
      tick;
      monitor(bp_bp_predict_o, observed, count);
      bu_bp_update_i  <= '0';
      id_stall_i      <= '0';
      tick;
      monitor(bp_bp_predict_o, observed, count);

      -- A taken outcome moves the second prediction out of the strong not-taken state.
      bu_bp_btaken_i <= '1';
      bu_bp_update_i <= '1';
      tick;
      bu_bp_update_i <= '0';
      tick;
      monitor(bp_bp_predict_o, observed, count);
      if_parcel_pc_i <= std_logic_vector(resize(unsigned'(x"0000000080000040"), XLEN));
      tick;
      monitor(bp_bp_predict_o, observed, count);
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
    report "PROCEDURES bp checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
