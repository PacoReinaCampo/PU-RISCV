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
--              Procedure-based verification                                  --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library ieee;
  use ieee.std_logic_1164.all;
  use work.pu_riscv_pfpu32_sv_unit_testbench_support_pkg.all;
  use ieee.numeric_std.all;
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
    -- Variables
    ----------------------------------------------------------------------------
    -- Count successful vector comparisons.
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
    begin
      source_fmt <= SOURCE_KIND;
      fmt        <= DESTINATION_KIND;
      a          <= RAW_A;
      b          <= RAW_B;
      c          <= RAW_C;
      wait for 1 ns;
      assert unboxed_a = EXPECTED_A and unboxed_b = EXPECTED_B and unboxed_c = EXPECTED_C
        report "PFPU32 unboxing failed at vector " & natural'image(samples) severity failure;
      samples    := samples + 1;
    end procedure check_operands;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    assert XLEN = 32 or XLEN = 64 report "Invalid XLEN" severity failure;
    check_operands("10", "10", X"FFFFFFFFFFFF8000", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFFBC00", X"0000000000008000",
                   X"0000000000000001", X"000000000000BC00");
    check_operands("10", "10", X"7FFFFFFFFFFF8000", X"FFFFFFFFFFFE0001", X"7FFFFFFFFFFFBC00", X"0000000000007E00",
                   X"0000000000007E00", X"0000000000007E00");
    check_operands("10", "00", X"FFFFFFFFFFFF8000", X"FFFFFFFF00000001", X"FFFFFFFFBF800000", X"0000000000008000",
                   X"0000000000000001", X"00000000BF800000");
    check_operands("10", "00", X"7FFFFFFFFFFF8000", X"FFFFFFFE00000001", X"7FFFFFFFBF800000", X"0000000000007E00",
                   X"000000007FC00000", X"000000007FC00000");
    check_operands("10", "01", X"FFFFFFFFFFFF8000", X"0000000000000001", X"BFF0000000000000", X"0000000000008000",
                   X"0000000000000001", X"BFF0000000000000");
    check_operands("10", "01", X"7FFFFFFFFFFF8000", X"0000000000000001", X"3FF0000000000000", X"0000000000007E00",
                   X"0000000000000001", X"3FF0000000000000");
    check_operands("00", "10", X"FFFFFFFF80000000", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFFBC00", X"0000000080000000",
                   X"0000000000000001", X"000000000000BC00");
    check_operands("00", "10", X"7FFFFFFF80000000", X"FFFFFFFFFFFE0001", X"7FFFFFFFFFFFBC00", X"000000007FC00000",
                   X"0000000000007E00", X"0000000000007E00");
    check_operands("00", "00", X"FFFFFFFF80000000", X"FFFFFFFF00000001", X"FFFFFFFFBF800000", X"0000000080000000",
                   X"0000000000000001", X"00000000BF800000");
    check_operands("00", "00", X"7FFFFFFF80000000", X"FFFFFFFE00000001", X"7FFFFFFFBF800000", X"000000007FC00000",
                   X"000000007FC00000", X"000000007FC00000");
    check_operands("00", "01", X"FFFFFFFF80000000", X"0000000000000001", X"BFF0000000000000", X"0000000080000000",
                   X"0000000000000001", X"BFF0000000000000");
    check_operands("00", "01", X"7FFFFFFF80000000", X"0000000000000001", X"3FF0000000000000", X"000000007FC00000",
                   X"0000000000000001", X"3FF0000000000000");
    check_operands("01", "10", X"8000000000000000", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFFBC00", X"8000000000000000",
                   X"0000000000000001", X"000000000000BC00");
    check_operands("01", "10", X"0000000000000000", X"FFFFFFFFFFFE0001", X"7FFFFFFFFFFFBC00", X"0000000000000000",
                   X"0000000000007E00", X"0000000000007E00");
    check_operands("01", "00", X"8000000000000000", X"FFFFFFFF00000001", X"FFFFFFFFBF800000", X"8000000000000000",
                   X"0000000000000001", X"00000000BF800000");
    check_operands("01", "00", X"0000000000000000", X"FFFFFFFE00000001", X"7FFFFFFFBF800000", X"0000000000000000",
                   X"000000007FC00000", X"000000007FC00000");
    check_operands("01", "01", X"8000000000000000", X"0000000000000001", X"BFF0000000000000", X"8000000000000000",
                   X"0000000000000001", X"BFF0000000000000");
    check_operands("01", "01", X"0000000000000000", X"0000000000000001", X"3FF0000000000000", X"0000000000000000",
                   X"0000000000000001", X"3FF0000000000000");
    assert samples = 18 report "Incomplete pfpu32 sequence" severity failure;
    report "PROCEDURES pfpu32 XLEN=" & positive'image(XLEN) & " checks=" & natural'image(samples);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_test;

end architecture test;
