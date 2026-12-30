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
--              OSVVM verification                                            --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library osvvm;
  use osvvm.AlertLogPkg.all;
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;

library ieee;
  use ieee.std_logic_1164.all;
  use work.pu_riscv_pfpu32_sv_unit_testbench_support_pkg.all;
  use ieee.numeric_std.all;

-- Observe the SystemVerilog operand unboxer at the actual three-port boundary.
entity pu_riscv_pfpu32_sv_unit_testbench is
  generic (
    -- The source registers remain 64 bits for either processor word size.
    XLEN : positive := 32
  );
end entity pu_riscv_pfpu32_sv_unit_testbench;

-- Check every precision pair in both normal and invalid-box scenarios.
architecture test of pu_riscv_pfpu32_sv_unit_testbench is

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Keep the complete bit pattern including the upper boxing bits.

  subtype operand_t is std_logic_vector(63 downto 0);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- The combinational stage is sampled one nanosecond after driving inputs.
  signal a          : operand_t;
  signal b          : operand_t;
  signal c          : operand_t;
  signal source_fmt : std_logic_vector(1 downto 0);
  signal fmt        : std_logic_vector(1 downto 0);
  signal unboxed_a  : operand_t;
  signal unboxed_b  : operand_t;
  signal unboxed_c  : operand_t;

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Verify all three ports in the same delta-cycle sequence.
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
  -- Predict before driving. Count completed transactions after the queue drains.
  p_transactions : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Track precision combinations separately from field checks.
    variable responses : ScoreboardIDType;
    variable coverage  : CoverageIDType;
    variable completed : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Queue each reference operand as four unsigned fields.
    procedure predict (
      -- Literal expected value independent of the implementation.
      constant EXPECTED : in operand_t
    ) is
    begin
      for lane in 0 to 3 loop
        Push(responses, to_integer(unsigned(EXPECTED(16 * lane + 15 downto 16 * lane))));
      end loop;
    end procedure predict;

    -- Reject meta-values before calling the numeric conversion.
    procedure observe (
      -- Sampled output from one operand port.
      constant ACTUAL : in operand_t
    ) is
    begin
      AffirmIf(not is_x(ACTUAL), "Unknown unboxed operand");
      if not is_x(ACTUAL) then
        for lane in 0 to 3 loop
          Check(responses, to_integer(unsigned(ACTUAL(16 * lane + 15 downto 16 * lane))));
        end loop;
      end if;
    end procedure observe;

    -- Drive a complete source and destination precision pair.
    procedure check_operands (
      -- Precision encodings, input registers and reference results.
      constant SOURCE_FORMAT      : in natural;
      constant INSTRUCTION_FORMAT : in natural;
      constant RAW_A              : in operand_t;
      constant RAW_B              : in operand_t;
      constant RAW_C              : in operand_t;
      constant EXPECTED_A         : in operand_t;
      constant EXPECTED_B         : in operand_t;
      constant EXPECTED_C         : in operand_t
    ) is
    begin
      predict(EXPECTED_A);
      predict(EXPECTED_B);
      predict(EXPECTED_C);
      source_fmt <= std_logic_vector(to_unsigned(SOURCE_FORMAT, 2));
      fmt        <= std_logic_vector(to_unsigned(INSTRUCTION_FORMAT, 2));
      a          <= RAW_A;
      b          <= RAW_B;
      c          <= RAW_C;
      wait for 1 ns;
      observe(unboxed_a);
      observe(unboxed_b);
      observe(unboxed_c);
      AffirmIf(Empty(responses), "Operand queue not drained");
      if GetAlertCount = 0 then
        ICover(coverage, integer_vector'(SOURCE_FORMAT, INSTRUCTION_FORMAT));
        completed := completed + 1;
      end if;
    end procedure check_operands;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    assert XLEN = 32 or XLEN = 64 report "Unsupported XLEN" severity failure;
    responses := NewID("Expected unboxed operands");
    coverage  := NewID("Source by instruction format");
    AddCross(coverage, 2, GenBin(0, 2), GenBin(0, 2));

    -- Include negative zero, subnormals, invalid boxes and unmodified doubles.
    check_operands(2, 2, X"FFFFFFFFFFFF8000", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFFBC00",
                   X"0000000000008000", X"0000000000000001", X"000000000000BC00");
    check_operands(2, 2, X"7FFFFFFFFFFF8000", X"FFFFFFFFFFFE0001", X"7FFFFFFFFFFFBC00",
                   X"0000000000007E00", X"0000000000007E00", X"0000000000007E00");
    check_operands(2, 0, X"FFFFFFFFFFFF8000", X"FFFFFFFF00000001", X"FFFFFFFFBF800000",
                   X"0000000000008000", X"0000000000000001", X"00000000BF800000");
    check_operands(2, 0, X"7FFFFFFFFFFF8000", X"FFFFFFFE00000001", X"7FFFFFFFBF800000",
                   X"0000000000007E00", X"000000007FC00000", X"000000007FC00000");
    check_operands(2, 1, X"FFFFFFFFFFFF8000", X"0000000000000001", X"BFF0000000000000",
                   X"0000000000008000", X"0000000000000001", X"BFF0000000000000");
    check_operands(2, 1, X"7FFFFFFFFFFF8000", X"0000000000000001", X"3FF0000000000000",
                   X"0000000000007E00", X"0000000000000001", X"3FF0000000000000");
    check_operands(0, 2, X"FFFFFFFF80000000", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFFBC00",
                   X"0000000080000000", X"0000000000000001", X"000000000000BC00");
    check_operands(0, 2, X"7FFFFFFF80000000", X"FFFFFFFFFFFE0001", X"7FFFFFFFFFFFBC00",
                   X"000000007FC00000", X"0000000000007E00", X"0000000000007E00");
    check_operands(0, 0, X"FFFFFFFF80000000", X"FFFFFFFF00000001", X"FFFFFFFFBF800000",
                   X"0000000080000000", X"0000000000000001", X"00000000BF800000");
    check_operands(0, 0, X"7FFFFFFF80000000", X"FFFFFFFE00000001", X"7FFFFFFFBF800000",
                   X"000000007FC00000", X"000000007FC00000", X"000000007FC00000");
    check_operands(0, 1, X"FFFFFFFF80000000", X"0000000000000001", X"BFF0000000000000",
                   X"0000000080000000", X"0000000000000001", X"BFF0000000000000");
    check_operands(0, 1, X"7FFFFFFF80000000", X"0000000000000001", X"3FF0000000000000",
                   X"000000007FC00000", X"0000000000000001", X"3FF0000000000000");
    check_operands(1, 2, X"8000000000000000", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFFBC00",
                   X"8000000000000000", X"0000000000000001", X"000000000000BC00");
    check_operands(1, 2, X"0000000000000000", X"FFFFFFFFFFFE0001", X"7FFFFFFFFFFFBC00",
                   X"0000000000000000", X"0000000000007E00", X"0000000000007E00");
    check_operands(1, 0, X"8000000000000000", X"FFFFFFFF00000001", X"FFFFFFFFBF800000",
                   X"8000000000000000", X"0000000000000001", X"00000000BF800000");
    check_operands(1, 0, X"0000000000000000", X"FFFFFFFE00000001", X"7FFFFFFFBF800000",
                   X"0000000000000000", X"000000007FC00000", X"000000007FC00000");
    check_operands(1, 1, X"8000000000000000", X"0000000000000001", X"BFF0000000000000",
                   X"8000000000000000", X"0000000000000001", X"BFF0000000000000");
    check_operands(1, 1, X"0000000000000000", X"0000000000000001", X"3FF0000000000000",
                   X"0000000000000000", X"0000000000000001", X"3FF0000000000000");

    AffirmIf(completed = 18, "Incorrect vector count");
    AffirmIf(Empty(responses) and GetCheckCount(responses) = 216, "Incomplete operand checks");
    AffirmIf(IsCovered(coverage), "Missing format pair");
    ReportAlerts;
    assert GetAlertCount = 0 and GetAffirmCount > 0 report "OSVVM operand failure" severity failure;
    report "OSVVM pfpu32 XLEN=" & positive'image(XLEN) & " checks=" & natural'image(completed);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_transactions;

  -- Guard the complete transaction sequence.
  p_timeout : process
  begin
    wait for 1 us;
    assert false report "OSVVM operand timeout" severity failure;
  end process p_timeout;

end architecture test;
