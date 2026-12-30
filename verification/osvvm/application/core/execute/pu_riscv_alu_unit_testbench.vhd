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
--              pu_riscv_alu unit testbench                                   --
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
  use work.pu_riscv_alu_unit_osvvm_pkg.all;

library osvvm;
  use osvvm.RandomPkg.all;
  use osvvm.CoveragePkg.all;
  use osvvm.AlertLogPkg.all;

-- Drive and sample the alu DUT directly at RV32 or RV64.
entity pu_riscv_alu_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_alu_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_alu_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant ILEN    : integer   := 64;
  constant HAS_RVC : std_logic := '1';

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn        : std_logic;
  signal clk         : std_logic;
  signal ex_stall    : std_logic;
  signal id_pc       : std_logic_vector(XLEN - 1 downto 0);
  signal id_bubble   : std_logic;
  signal id_instr    : std_logic_vector(ILEN - 1 downto 0);
  signal op_a        : std_logic_vector(XLEN - 1 downto 0);
  signal op_b        : std_logic_vector(XLEN - 1 downto 0);
  signal st_csr_rval : std_logic_vector(XLEN - 1 downto 0);
  signal st_xlen     : std_logic_vector(1 downto 0);

  -- Sample only the component outputs.
  signal alu_bubble  : std_logic;
  signal alu_r       : std_logic_vector(XLEN - 1 downto 0);
  signal ex_csr_reg  : std_logic_vector(11 downto 0);
  signal ex_csr_wval : std_logic_vector(XLEN - 1 downto 0);
  signal ex_csr_we   : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000000",  -- alu_bubble
      2 => x"000000000000002A",  -- alu_r
      3 => x"0000000000000000",  -- ex_csr_we
      4 => x"000000000000002A",  -- alu_r
      5 => x"0000000000000020",  -- alu_r
      6 => x"0000000000000001",  -- alu_r
      7 => x"0000000000000000",  -- alu_r
      8 => x"0000000000000000",  -- alu_r
      9 => x"0000000000000001",  -- alu_bubble
      10 => x"0000000000000000", -- ex_csr_we
      11 => x"0000000000000340", -- ex_csr_reg
      12 => x"0000000000000001", -- ex_csr_we
      13 => x"00000000F00DCAFE", -- ex_csr_wval
      14 => x"00000000000000AA", -- alu_r
      15 => x"0000000000000000", -- ex_csr_we
      16 => x"0000000000000000", -- ex_csr_we
      17 => x"00000000000000AA", -- alu_r
      18 => x"0000000000000001", -- ex_csr_we
      19 => x"0000000000000340", -- ex_csr_reg
      20 => x"00000000000000A0", -- ex_csr_wval
      21 => x"00000000000000AA"  -- alu_r
    );
  end function expected_rv32;

  -- The wider configuration changes at least one architectural result.
  function expected_rv64 return expected_array_t is
  begin
    return (
      1 => x"0000000000000000",  -- alu_bubble
      2 => x"000000000000002A",  -- alu_r
      3 => x"0000000000000000",  -- ex_csr_we
      4 => x"000000000000002A",  -- alu_r
      5 => x"0000000000000020",  -- alu_r
      6 => x"0000000000000001",  -- alu_r
      7 => x"0000000000000000",  -- alu_r
      8 => x"0000000000000000",  -- alu_r
      9 => x"0000000000000001",  -- alu_bubble
      10 => x"0000000000000000", -- ex_csr_we
      11 => x"0000000000000340", -- ex_csr_reg
      12 => x"0000000000000001", -- ex_csr_we
      13 => x"ABCD1234F00DCAFE", -- ex_csr_wval
      14 => x"00000000000000AA", -- alu_r
      15 => x"0000000000000000", -- ex_csr_we
      16 => x"0000000000000000", -- ex_csr_we
      17 => x"00000000000000AA", -- alu_r
      18 => x"0000000000000001", -- ex_csr_we
      19 => x"0000000000000340", -- ex_csr_reg
      20 => x"00000000000000A0", -- ex_csr_wval
      21 => x"00000000000000AA"  -- alu_r
    );
  end function expected_rv64;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_alu_unit_dut
    generic map (
      RTL_VHDL => RTL_VHDL,
      XLEN     => XLEN,
      ILEN     => ILEN,
      HAS_RVC  => HAS_RVC
    )
    port map (
      rstn        => rstn,
      clk         => clk,
      ex_stall    => ex_stall,
      id_pc       => id_pc,
      id_bubble   => id_bubble,
      id_instr    => id_instr,
      op_a        => op_a,
      op_b        => op_b,
      st_csr_rval => st_csr_rval,
      st_xlen     => st_xlen,
      alu_bubble  => alu_bubble,
      alu_r       => alu_r,
      ex_csr_reg  => ex_csr_reg,
      ex_csr_wval => ex_csr_wval,
      ex_csr_we   => ex_csr_we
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
    variable observed : expected_array_t(1 to 21);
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

    -- Sweep all sign pairs with repeatable random lower bits at the active XLEN.
    procedure exercise_signed_add is
      --------------------------------------------------------------------------
      -- Constants
      --------------------------------------------------------------------------
      -- Select each sign independently of the random low bits.
      constant SIGN_BITS : std_logic_vector(0 to 1) := "01";

      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- Track the seeded stimulus, sign cross and predicted sum.
      variable random_data   : RandomPType;
      variable signs         : CoverageIDType;
      variable left_operand  : std_logic_vector(XLEN - 1 downto 0);
      variable right_operand : std_logic_vector(XLEN - 1 downto 0);
      variable expected_sum  : std_logic_vector(XLEN - 1 downto 0);
    begin
      random_data.InitSeed(24121);
      signs    := NewID("ADD operand signs");
      AddCross(signs, GenBin(0, 1), GenBin(0, 1));
      id_instr <= std_logic_vector(to_unsigned(16#2081B3#, ILEN));
      for pair in 0 to 3 loop
        left_operand            := random_data.RandSlv(XLEN);
        right_operand           := random_data.RandSlv(XLEN);
        left_operand(XLEN - 1)  := SIGN_BITS(pair / 2);
        right_operand(XLEN - 1) := SIGN_BITS(pair mod 2);
        expected_sum            := std_logic_vector(unsigned(left_operand) + unsigned(right_operand));
        op_a                    <= left_operand;
        op_b                    <= right_operand;
        tick;
        report "ADD seed=24121 left=" & to_hstring(left_operand) & " right=" & to_hstring(right_operand);
        AffirmIf(alu_r = expected_sum and alu_bubble = '0' and ex_csr_we = '0',
                 "ADD result and side effects");
        if alu_r = expected_sum and alu_bubble = '0' and ex_csr_we = '0' then
          ICover(signs, integer_vector'(pair / 2, pair mod 2));
        end if;
      end loop;
      AffirmIf(IsCovered(signs), "All ADD sign combinations checked");
    end procedure exercise_signed_add;

    -- Apply directed transactions and capture responses after settling.
    procedure exercise is
    begin
      rstn        <= '0';
      clk         <= '0';
      ex_stall    <= '0';
      id_pc       <= (others => '0');
      id_bubble   <= '0';
      id_instr    <= (others => '0');
      op_a        <= (others => '0');
      op_b        <= (others => '0');
      st_csr_rval <= (others => '0');
      st_xlen     <= (others => '0');
      tick;
      tick;
      rstn        <= '1';
      wait for 1 ns;

      -- ADD x3,x1,x2. Check both issue and the arithmetic result.
      st_xlen  <= std_logic_vector(to_unsigned(XLEN / 32, 2));
      id_instr <= std_logic_vector(to_unsigned(16#2081B3#, ILEN));
      op_a     <= std_logic_vector(to_unsigned(37, XLEN));
      op_b     <= std_logic_vector(to_unsigned(5, XLEN));
      tick;
      monitor(alu_bubble, observed, count);
      monitor(alu_r, observed, count);
      monitor(ex_csr_we, observed, count);

      -- A stalled SUB cannot overwrite the previous sum.
      id_instr <= std_logic_vector(to_unsigned(16#402081B3#, ILEN));
      ex_stall <= '1';
      tick;
      monitor(alu_r, observed, count);
      ex_stall <= '0';
      tick;
      monitor(alu_r, observed, count);

      -- All ones represents -1 for SLT and the largest register for SLTU.
      op_a     <= (others => '1');
      op_b     <= std_logic_vector(to_unsigned(1, XLEN));
      id_instr <= std_logic_vector(to_unsigned(16#20A1B3#, ILEN));
      tick;
      monitor(alu_r, observed, count);
      id_instr <= std_logic_vector(to_unsigned(16#20B1B3#, ILEN));
      tick;
      monitor(alu_r, observed, count);

      -- Addition wraps at the active register width.
      id_instr  <= std_logic_vector(to_unsigned(16#2081B3#, ILEN));
      tick;
      monitor(alu_r, observed, count);
      id_bubble <= '1';
      tick;
      monitor(alu_bubble, observed, count);
      monitor(ex_csr_we, observed, count);

      -- CSRRW x3,mscratch,x1 returns the old CSR and writes every bit of x1.
      id_bubble   <= '0';
      id_instr    <= std_logic_vector(to_unsigned(16#340091F3#, ILEN));
      st_csr_rval <= std_logic_vector(to_unsigned(16#AA#, XLEN));
      op_a        <= std_logic_vector(resize(unsigned'(x"ABCD1234F00DCAFE"), XLEN));
      tick;
      monitor(ex_csr_reg, observed, count);
      monitor(ex_csr_we, observed, count);
      monitor(ex_csr_wval, observed, count);
      monitor(alu_r, observed, count);

      -- A squashed CSR instruction must not write architectural state.
      id_bubble <= '1';
      tick;
      monitor(ex_csr_we, observed, count);

      -- CSRRS with x0 is read-only. CSRRCI with mask 10 clears selected bits.
      id_bubble <= '0';
      id_instr  <= std_logic_vector(to_unsigned(16#340021F3#, ILEN));
      op_a      <= (others => '0');
      tick;
      monitor(ex_csr_we, observed, count);
      monitor(alu_r, observed, count);
      id_instr  <= std_logic_vector(to_unsigned(16#340571F3#, ILEN));
      op_b      <= std_logic_vector(to_unsigned(10, XLEN));
      tick;
      monitor(ex_csr_we, observed, count);
      monitor(ex_csr_reg, observed, count);
      monitor(ex_csr_wval, observed, count);
      monitor(alu_r, observed, count);
    end procedure exercise;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    exercise;
    exercise_signed_add;
    if XLEN = 32 then
      check_sequence(expected_rv32, observed, count);
    else
      check_sequence(expected_rv64, observed, count);
    end if;
    report "OSVVM alu checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
