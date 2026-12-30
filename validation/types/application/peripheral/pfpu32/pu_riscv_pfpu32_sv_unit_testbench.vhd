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
--              PU-RISCV CPU                                                  --
--              Single and half precision operand checks                      --
--              Type-oriented verification                                    --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.pu_riscv_pfpu32_sv_unit_testbench_types_pkg.all;
-- Check the combinational operand interface provided by the SystemVerilog front end.
entity pu_riscv_pfpu32_sv_unit_testbench is
  generic (
    -- Width of the enclosing processor.
    XLEN : positive := 32
  );
end entity pu_riscv_pfpu32_sv_unit_testbench;

-- Exercise each pair of source and target formats with valid and malformed boxes.
architecture test of pu_riscv_pfpu32_sv_unit_testbench is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- IEEE payloads and precision tags.

  subtype word_t is std_logic_vector(63 downto 0);

  -- Distinguish half, single and double precision.

  subtype format_t is std_logic_vector(1 downto 0);

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- The DUT exposes three independent operands.
  component pu_riscv_pfpu32_top is
    port (
      -- Supply three boxed operands and check the corresponding unboxed values.
      a_i          : in    word_t;
      b_i          : in    word_t;
      c_i          : in    word_t;
      source_fmt_i : in    format_t;
      fmt_i        : in    format_t;
      a_o          : out   word_t;
      b_o          : out   word_t;
      c_o          : out   word_t
    );
  end component pu_riscv_pfpu32_top;

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------
  -- Only protected methods can update the test's transaction counts.
  shared variable scoreboard : scoreboard_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Apply all input bits before sampling the three outputs.
  signal a          : word_t;
  signal b          : word_t;
  signal c          : word_t;
  signal source_fmt : format_t;
  signal fmt        : format_t;
  signal unboxed_a  : word_t;
  signal unboxed_b  : word_t;
  signal unboxed_c  : word_t;

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Bind the unboxing logic to the SystemVerilog component.
  u_dut : component pu_riscv_pfpu32_top
    port map (
      a_i          => a,
      b_i          => b,
      c_i          => c,
      source_fmt_i => source_fmt,
      fmt_i        => fmt,
      a_o          => unboxed_a,
      b_o          => unboxed_b,
      c_o          => unboxed_c
    );

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Apply independent known-answer vectors and check the number of completed comparisons.
  p_test : process
    ----------------------------------------------------------------------------
    -- Types
    ----------------------------------------------------------------------------
    -- Each replay entry supplies the input and the independent reference bits.

    type vector_t is record
      -- Keep the operands and the expected response in one entry.
      source_kind      : format_t;
      destination_kind : format_t;
      raw_a            : word_t;
      raw_b            : word_t;
      raw_c            : word_t;
      expected_a       : word_t;
      expected_b       : word_t;
      expected_c       : word_t;
    end record;

    -- Index replay entries in issue order.

    type replay_t is array (positive range <>) of vector_t;

    ----------------------------------------------------------------------------
    -- Functions
    ----------------------------------------------------------------------------
    -- Return immutable known-answer vectors in their original issue order.
    function replay_vectors return replay_t is
    begin
      return (
        ("10", "10", X"FFFFFFFFFFFF8000", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFFBC00", X"0000000000008000",
                     X"0000000000000001", X"000000000000BC00"),
        ("10", "10", X"7FFFFFFFFFFF8000", X"FFFFFFFFFFFE0001", X"7FFFFFFFFFFFBC00", X"0000000000007E00",
                     X"0000000000007E00", X"0000000000007E00"),
        ("10", "00", X"FFFFFFFFFFFF8000", X"FFFFFFFF00000001", X"FFFFFFFFBF800000", X"0000000000008000",
                     X"0000000000000001", X"00000000BF800000"),
        ("10", "00", X"7FFFFFFFFFFF8000", X"FFFFFFFE00000001", X"7FFFFFFFBF800000", X"0000000000007E00",
                     X"000000007FC00000", X"000000007FC00000"),
        ("10", "01", X"FFFFFFFFFFFF8000", X"0000000000000001", X"BFF0000000000000", X"0000000000008000",
                     X"0000000000000001", X"BFF0000000000000"),
        ("10", "01", X"7FFFFFFFFFFF8000", X"0000000000000001", X"3FF0000000000000", X"0000000000007E00",
                     X"0000000000000001", X"3FF0000000000000"),
        ("00", "10", X"FFFFFFFF80000000", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFFBC00", X"0000000080000000",
                     X"0000000000000001", X"000000000000BC00"),
        ("00", "10", X"7FFFFFFF80000000", X"FFFFFFFFFFFE0001", X"7FFFFFFFFFFFBC00", X"000000007FC00000",
                     X"0000000000007E00", X"0000000000007E00"),
        ("00", "00", X"FFFFFFFF80000000", X"FFFFFFFF00000001", X"FFFFFFFFBF800000", X"0000000080000000",
                     X"0000000000000001", X"00000000BF800000"),
        ("00", "00", X"7FFFFFFF80000000", X"FFFFFFFE00000001", X"7FFFFFFFBF800000", X"000000007FC00000",
                     X"000000007FC00000", X"000000007FC00000"),
        ("00", "01", X"FFFFFFFF80000000", X"0000000000000001", X"BFF0000000000000", X"0000000080000000",
                     X"0000000000000001", X"BFF0000000000000"),
        ("00", "01", X"7FFFFFFF80000000", X"0000000000000001", X"3FF0000000000000", X"000000007FC00000",
                     X"0000000000000001", X"3FF0000000000000"),
        ("01", "10", X"8000000000000000", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFFBC00", X"8000000000000000",
                     X"0000000000000001", X"000000000000BC00"),
        ("01", "10", X"0000000000000000", X"FFFFFFFFFFFE0001", X"7FFFFFFFFFFFBC00", X"0000000000000000",
                     X"0000000000007E00", X"0000000000007E00"),
        ("01", "00", X"8000000000000000", X"FFFFFFFF00000001", X"FFFFFFFFBF800000", X"8000000000000000",
                     X"0000000000000001", X"00000000BF800000"),
        ("01", "00", X"0000000000000000", X"FFFFFFFE00000001", X"7FFFFFFFBF800000", X"0000000000000000",
                     X"000000007FC00000", X"000000007FC00000"),
        ("01", "01", X"8000000000000000", X"0000000000000001", X"BFF0000000000000", X"8000000000000000",
                     X"0000000000000001", X"BFF0000000000000"),
        ("01", "01", X"0000000000000000", X"0000000000000001", X"3FF0000000000000", X"0000000000000000",
                     X"0000000000000001", X"3FF0000000000000")
      );
    end function replay_vectors;

    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Bind the replay once at elaboration.
    constant REPLAY : replay_t := replay_vectors;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Count completed checks, excluding reset and idle periods.
    variable samples : natural := 0;
    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Allow one nanosecond for the mixed-language combinational boundary.
    procedure check_operands (
      -- Compare each operand with its expected payload at the selected precision.
      constant SOURCE_KIND      : in format_t;
      constant DESTINATION_KIND : in format_t;
      constant RAW_A            : in word_t;
      constant RAW_B            : in word_t;
      constant RAW_C            : in word_t;
      constant EXPECTED_A       : in word_t;
      constant EXPECTED_B       : in word_t;
      constant EXPECTED_C       : in word_t
    ) is
      -- Select the coverage bin from the stimulus.
      variable tag : scenario_t;
    begin
      source_fmt <= SOURCE_KIND;
      fmt        <= DESTINATION_KIND;
      a          <= RAW_A;
      b          <= RAW_B;
      c          <= RAW_C;
      wait for 1 ns;
      assert not is_x(SOURCE_KIND & DESTINATION_KIND) and SOURCE_KIND /= "11" and DESTINATION_KIND /= "11"
        report "Illegal replay precision" severity failure;
      tag        := scenario_t'val(3 * to_integer(unsigned(SOURCE_KIND)) + to_integer(unsigned(DESTINATION_KIND)));
      scoreboard.compare("unboxed operands",
                         sample(tag, EXPECTED_A & EXPECTED_B & EXPECTED_C),
                         sample(tag, unboxed_a & unboxed_b & unboxed_c));
      assert unboxed_a = EXPECTED_A and unboxed_b = EXPECTED_B and unboxed_c = EXPECTED_C
        report "PFPU32 unboxing failed at vector " & natural'image(samples) severity failure;
      scoreboard.complete(tag);
      samples    := samples + 1;
    end procedure check_operands;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    assert XLEN = 32 or XLEN = 64 report "Invalid XLEN" severity failure;
    for index in REPLAY'range loop
      check_operands(
                     REPLAY(index).source_kind,
                     REPLAY(index).destination_kind,
                     REPLAY(index).raw_a,
                     REPLAY(index).raw_b,
                     REPLAY(index).raw_c,
                     REPLAY(index).expected_a,
                     REPLAY(index).expected_b,
                     REPLAY(index).expected_c
                   );
    end loop;
    assert samples = 18 report "Incomplete pfpu32 sequence" severity failure;
    scoreboard.finish;
    report "TYPES pfpu32 XLEN=" & positive'image(XLEN) & " checks=" & natural'image(samples);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_test;

  -- Bound the test independently of handshake progress.
  p_timeout : process
  begin
    wait for 20 us;
    assert false report "Testbench timeout" severity failure;
    wait;
  end process p_timeout;

end architecture test;
