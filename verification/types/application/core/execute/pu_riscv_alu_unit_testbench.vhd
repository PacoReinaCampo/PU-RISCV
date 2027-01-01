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
--              VHDL types                                                    --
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
  use work.pu_riscv_alu_unit_types_pkg.all;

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
      13 => x"0000000080000001", -- ex_csr_wval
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
      13 => x"C0FFEE0080000001", -- ex_csr_wval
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

    -- Each transaction owns its input pair and the independent bitwise oracle.
    procedure exercise_logical_ops is
      --------------------------------------------------------------------------
      -- Types
      --------------------------------------------------------------------------
      -- Index the logical vectors by ALU operation.

      type operation_t is (OP_AND, OP_OR, OP_XOR);

      -- Keep each encoding with its source registers and reference result.

      type transaction_t is record
        -- Encode one logical operation and its two 64-bit inputs.
        opcode         : natural;
        left_operand   : word_t;
        right_operand  : word_t;
        expected_value : word_t;
      end record;

      -- Require one vector per operation.

      type transaction_set_t is array (operation_t) of transaction_t;

      --------------------------------------------------------------------------
      -- Constants
      --------------------------------------------------------------------------
      -- Use complementary masks to expose swapped logical operators.
      constant TRANSACTIONS : transaction_set_t := (OP_AND => (16#20F1B3#, x"FFFF0000FFFF0000", x"5555555555555555", x"5555000055550000"), OP_OR  => (16#20E1B3#, x"FFFF0000FFFF0000", x"5555555555555555", x"FFFF5555FFFF5555"), OP_XOR => (16#20C1B3#, x"FFFF0000FFFF0000", x"5555555555555555", x"AAAA5555AAAA5555"));

    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    begin
      for op in operation_t loop
        id_instr <= std_logic_vector(to_unsigned(TRANSACTIONS(op).opcode, ILEN));
        op_a     <= TRANSACTIONS(op).left_operand(XLEN - 1 downto 0);
        op_b     <= TRANSACTIONS(op).right_operand(XLEN - 1 downto 0);
        tick;
        assert alu_r = TRANSACTIONS(op).expected_value(XLEN - 1 downto 0)
          and alu_bubble = '0' and ex_csr_we = '0'
          report "Logical transaction failed " & operation_t'image(op) severity failure;
      end loop;
    end procedure exercise_logical_ops;

    -- Exercise the registered count tree, including each one-hot source bit.
    procedure exercise_counts is
      -- The immediate distinguishes CLZ, CTZ and CPOP. Bit 3 selects W.

      type count_op_t is (COUNT_LEADING, COUNT_TRAILING, COUNT_POPULATION);

      -- Keep the complete register, including ignored upper word bits.

      subtype operand_t is std_logic_vector(XLEN - 1 downto 0);

      -- Carry a complete transaction and its oracle through a possible stall.

      type count_item_t is record
        -- Keep the intended operation independent of the instruction bits.
        operation : count_op_t;
        source    : operand_t;
        encoding  : natural;
        expected  : natural range 0 to XLEN;
      end record count_item_t;

      -- A serial reference avoids the DUT's tree topology and masks.
      function reference_count (
        -- Select the reduction, source register and number of active low bits.
        constant KIND   : in count_op_t;
        constant VALUE  : in operand_t;
        constant BITS   : in positive
      ) return natural is
        -- Increment only for a set bit within the active range.
        variable population : natural := 0;
      begin
        for bit_index in 0 to BITS - 1 loop
          case KIND is
            when COUNT_LEADING =>
              if VALUE(BITS - 1 - bit_index) = '1' then
                return bit_index;
              end if;
            when COUNT_TRAILING =>
              if VALUE(bit_index) = '1' then
                return bit_index;
              end if;
            when COUNT_POPULATION =>
              if VALUE(bit_index) = '1' then
                population := population + 1;
              end if;
          end case;
        end loop;
        if KIND = COUNT_POPULATION then
          return population;
        end if;
        return BITS;
      end function reference_count;

      -- Advance coverage only after a stable, side-effect-free response.
      variable source_bits : operand_t;
      variable width_bits  : positive;
      variable checked     : natural := 0;

      -- Count verified responses by operation, independent of execution order.

      type hit_count_t is array (count_op_t) of natural;

      -- Start a fresh coverage tally for this sweep.
      variable hits : hit_count_t := (others => 0);

      -- Check one registered result and its write enables after the active edge.
      procedure check_item (
        -- The request includes the independently computed result.
        constant ITEM : in count_item_t
      ) is
      begin
        id_instr             <= std_logic_vector(to_unsigned(ITEM.encoding, ILEN));
        op_a                 <= ITEM.source;
        tick;
        assert alu_r = std_logic_vector(to_unsigned(ITEM.expected, XLEN)) and alu_bubble = '0' and ex_csr_we = '0'
          report "Count mismatch " & count_op_t'image(ITEM.operation) & " source=" & to_hstring(ITEM.source)
          severity failure;
        hits(ITEM.operation) := hits(ITEM.operation) + 1;
        checked              := checked + 1;
      end procedure check_item;

    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    begin
      -- With W encodings, high one-hot operands must produce a zero word.
      for form in 0 to XLEN / 32 - 1 loop
        width_bits := XLEN - 32 * form;
        for pattern in 0 to XLEN + 4 loop
          if pattern = XLEN then
            source_bits := (others => '0');
          elsif pattern = XLEN + 1 then
            source_bits := (others => '1');
          elsif pattern = XLEN + 2 then
            source_bits := std_logic_vector(resize(unsigned'(x"5A3CC395F0811028"), XLEN));
          elsif pattern = XLEN + 3 then
            source_bits := std_logic_vector(resize(unsigned'(x"AAAAAAAAAAAAAAAA"), XLEN));
          elsif pattern = XLEN + 4 then
            source_bits := std_logic_vector(shift_left(to_unsigned(3, XLEN), width_bits / 2 - 1));
          else
            source_bits          := (others => '0');
            source_bits(pattern) := '1';
          end if;
          -- Poison the ignored half so an incorrect full-width W reduction fails.
          if form = 1 and pattern /= XLEN + 3 then
            source_bits(XLEN - 1 downto 32) := (others => '1');
          end if;
          for kind in count_op_t loop
            check_item((kind, source_bits, 16#60009193# + count_op_t'pos(kind) * 16#100000# + 8 * form,
                        reference_count(kind, source_bits, width_bits)));
          end loop;
        end loop;
      end loop;
      for kind in count_op_t loop
        assert hits(kind) = (XLEN / 32) * (XLEN + 5) report "Incomplete operation coverage" severity failure;
      end loop;
      assert checked = 3 * (XLEN / 32) * (XLEN + 5) report "Incomplete count sweep" severity failure;

      -- Hold CPOP(all ones) while a dependent ADD waits, then consume the held value.
      op_a     <= (others => '1');
      id_instr <= std_logic_vector(to_unsigned(16#60209193#, ILEN));
      tick;
      assert alu_r = std_logic_vector(to_unsigned(XLEN, XLEN)) and alu_bubble = '0' and ex_csr_we = '0'
        report "Incorrect population count before stall" severity failure;
      op_a     <= alu_r;
      op_b     <= std_logic_vector(to_unsigned(1, XLEN));
      id_instr <= std_logic_vector(to_unsigned(16#218233#, ILEN));
      ex_stall <= '1';
      tick;
      assert alu_r = std_logic_vector(to_unsigned(XLEN, XLEN)) and alu_bubble = '0' and ex_csr_we = '0'
        report "Count overwritten during stall" severity failure;
      ex_stall <= '0';
      tick;
      assert alu_r = std_logic_vector(to_unsigned(XLEN + 1, XLEN)) and alu_bubble = '0' and ex_csr_we = '0'
        report "Dependent ADD result lost on release" severity failure;
      report "P0 count vectors=" & natural'image(checked) & " hold and release checked";
    end procedure exercise_counts;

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
      op_a        <= std_logic_vector(resize(unsigned'(x"C0FFEE0080000001"), XLEN));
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
    exercise_logical_ops;
    exercise_counts;
    if XLEN = 32 then
      check_sequence(expected_rv32, observed, count);
    else
      check_sequence(expected_rv64, observed, count);
    end if;
    report "TYPES alu checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
