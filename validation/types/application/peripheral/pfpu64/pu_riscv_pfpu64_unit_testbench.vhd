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
--              Floating-point result and exception checks                    --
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
  use work.pu_riscv_pfpu64_unit_testbench_types_pkg.all;

-- Directed operands and expected bit patterns do not use DUT arithmetic.
entity pu_riscv_pfpu64_unit_testbench is
  generic (
    -- Select the processor word width in bits.
    XLEN : positive := 32
  );
end entity pu_riscv_pfpu64_unit_testbench;

-- Drive timed requests and check the sampled records against the replay.
architecture test of pu_riscv_pfpu64_unit_testbench is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Keep the test data independent of the selected implementation.

  subtype fp_bits_t is std_logic_vector(63 downto 0);

  -- Encode the RISC-V rounding mode in three bits.

  subtype fp_mode_t is std_logic_vector(2 downto 0);

  -- Compare exception flags together with the 64-bit payload.

  subtype fp_result_t is std_logic_vector(68 downto 0);

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------
  -- Only protected methods can update the test's transaction counts.
  shared variable scoreboard : scoreboard_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- The driver changes inputs between rising edges and releases active-low reset after initialization.
  signal clk             : std_logic                     := '0';
  signal rstn            : std_logic                     := '0';
  signal issue           : std_logic                     := '0';
  signal instruction     : std_logic_vector(31 downto 0) := (others => '0');
  signal a               : fp_bits_t                     := (others => '0');
  signal b               : fp_bits_t                     := (others => '0');
  signal c               : fp_bits_t                     := (others => '0');
  signal integer_operand : fp_bits_t                     := (others => '0');
  signal frm             : fp_mode_t                     := (others => '0');
  signal busy            : std_logic;
  signal result          : fp_result_t;

begin
  ------------------------------------------------------------------------------
  -- Instances
  ------------------------------------------------------------------------------
  -- Connect the operand plan or result interface to the directed stimulus.
  u_dut : entity work.pu_riscv_pfpu64_unit_dut
    port map (
      clk       => clk,
      rstn      => rstn,
      issue_i   => issue,
      insn_i    => instruction,
      rfa_i     => a,
      rfb_i     => b,
      rfc_i     => c,
      integer_i => integer_operand,
      frm_i     => frm,
      busy_o    => busy,
      result_o  => result
    );

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Check the response of each independent vector before issuing the next.
  p_test : process
    ----------------------------------------------------------------------------
    -- Types
    ----------------------------------------------------------------------------
    -- Each replay entry supplies the input and the independent reference bits.

    type vector_t is record
      -- Keep the operands and the expected response in one entry.
      op        : std_logic_vector(31 downto 0);
      lhs       : fp_bits_t;
      rhs       : fp_bits_t;
      addend    : fp_bits_t;
      int_value : fp_bits_t;
      rounding  : fp_mode_t;
      expected  : fp_bits_t;
      flags     : std_logic_vector(4 downto 0);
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
        -- Binary16 operations with exact IEEE bit-pattern expectations.
        -- Exact addition.
        (X"04000053", X"FFFFFFFFFFFF3C00", X"FFFFFFFFFFFF4000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF4200", "00000"),
        -- Subnormal addition.
        (X"04000053", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF0002", "00000"),
        -- Exact multiplication.
        (X"14000053", X"FFFFFFFFFFFF3E00", X"FFFFFFFFFFFF4000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF4200", "00000"),
        -- Fused cancellation leaves the exact residual -2^(-2f).
        (X"04000043", X"FFFFFFFFFFFF3C01", X"FFFFFFFFFFFF3BFE", X"FFFFFFFFFFFFBC00",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF8010", "00000"),
        -- Invalid infinity times zero.
        (X"14000053", X"FFFFFFFFFFFF7C00", X"FFFFFFFFFFFF0000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF7E00", "10000"),
        -- Signaling NaN raises NV.
        (X"04000053", X"FFFFFFFFFFFF7C01", X"FFFFFFFFFFFF3C00", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF7E00", "10000"),
        -- Positive overflow raises OF and NX.
        (X"14000053", X"FFFFFFFFFFFF7BFF", X"FFFFFFFFFFFF4000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF7C00", "00101"),
        -- Half of the smallest subnormal raises UF and NX.
        (X"14000053", X"FFFFFFFFFFFF0001", X"FFFFFFFFFFFF3800", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF0000", "00011"),
        -- Malformed NaN box becomes a quiet NaN.
        (X"04000053", X"0000000000003C00", X"FFFFFFFFFFFF4000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF7E00", "00000"),
        -- Ordered less-than.
        (X"A4001053", X"FFFFFFFFFFFFBC00", X"FFFFFFFFFFFF4000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"0000000000000001", "00000"),
        -- Convert 1.5 to integer with RNE.
        (X"C4000053", X"FFFFFFFFFFFF3E00", X"FFFFFFFFFFFF0000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"0000000000000002", "00001"),
        -- Convert signed word to floating point.
        (X"D4000053", X"FFFFFFFFFFFF0000", X"FFFFFFFFFFFF0000", X"FFFFFFFFFFFF0000",
                     X"00000000FFFFFFFE", "000", X"FFFFFFFFFFFFC000", "00000"),
        -- RNE positive tie.
        (X"04007053", X"FFFFFFFFFFFF3C00", X"FFFFFFFFFFFF1000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF3C00", "00001"),
        -- RNE negative tie.
        (X"04000053", X"FFFFFFFFFFFFBC00", X"FFFFFFFFFFFF9000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "001", X"FFFFFFFFFFFFBC00", "00001"),
        -- RTZ positive tie.
        (X"04007053", X"FFFFFFFFFFFF3C00", X"FFFFFFFFFFFF1000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "001", X"FFFFFFFFFFFF3C00", "00001"),
        -- RTZ negative tie.
        (X"04001053", X"FFFFFFFFFFFFBC00", X"FFFFFFFFFFFF9000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "010", X"FFFFFFFFFFFFBC00", "00001"),
        -- RDN positive tie.
        (X"04007053", X"FFFFFFFFFFFF3C00", X"FFFFFFFFFFFF1000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "010", X"FFFFFFFFFFFF3C00", "00001"),
        -- RDN negative tie.
        (X"04002053", X"FFFFFFFFFFFFBC00", X"FFFFFFFFFFFF9000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "011", X"FFFFFFFFFFFFBC01", "00001"),
        -- RUP positive tie.
        (X"04007053", X"FFFFFFFFFFFF3C00", X"FFFFFFFFFFFF1000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "011", X"FFFFFFFFFFFF3C01", "00001"),
        -- RUP negative tie.
        (X"04003053", X"FFFFFFFFFFFFBC00", X"FFFFFFFFFFFF9000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "100", X"FFFFFFFFFFFFBC00", "00001"),
        -- RMM positive tie.
        (X"04007053", X"FFFFFFFFFFFF3C00", X"FFFFFFFFFFFF1000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "100", X"FFFFFFFFFFFF3C01", "00001"),
        -- RMM negative tie.
        (X"04004053", X"FFFFFFFFFFFFBC00", X"FFFFFFFFFFFF9000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFFBC01", "00001"),
        -- Finite divide by zero raises DZ.
        (X"1C000053", X"FFFFFFFFFFFF3C00", X"FFFFFFFFFFFF0000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF7C00", "01000"),
        -- Iterative division.
        (X"1C000053", X"FFFFFFFFFFFF4200", X"FFFFFFFFFFFF4000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF3E00", "00000"),
        -- Iterative square root.
        (X"5C000053", X"FFFFFFFFFFFF4400", X"FFFFFFFFFFFF0000", X"FFFFFFFFFFFF0000",
                     X"0000000000000000", "000", X"FFFFFFFFFFFF4000", "00000"),

        -- Binary32 operations with exact IEEE bit-pattern expectations.
        -- Exact addition.
        (X"00000053", X"FFFFFFFF3F800000", X"FFFFFFFF40000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF40400000", "00000"),
        -- Subnormal addition.
        (X"00000053", X"FFFFFFFF00000001", X"FFFFFFFF00000001", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF00000002", "00000"),
        -- Exact multiplication.
        (X"10000053", X"FFFFFFFF3FC00000", X"FFFFFFFF40000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF40400000", "00000"),
        -- Fused cancellation leaves the exact residual -2^(-2f).
        (X"00000043", X"FFFFFFFF3F800001", X"FFFFFFFF3F7FFFFE", X"FFFFFFFFBF800000",
                     X"0000000000000000", "000", X"FFFFFFFFA8800000", "00000"),
        -- Invalid infinity times zero.
        (X"10000053", X"FFFFFFFF7F800000", X"FFFFFFFF00000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF7FC00000", "10000"),
        -- Signaling NaN raises NV.
        (X"00000053", X"FFFFFFFF7F800001", X"FFFFFFFF3F800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF7FC00000", "10000"),
        -- Positive overflow raises OF and NX.
        (X"10000053", X"FFFFFFFF7F7FFFFF", X"FFFFFFFF40000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF7F800000", "00101"),
        -- Half of the smallest subnormal raises UF and NX.
        (X"10000053", X"FFFFFFFF00000001", X"FFFFFFFF3F000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF00000000", "00011"),
        -- Malformed NaN box becomes a quiet NaN.
        (X"00000053", X"000000003F800000", X"FFFFFFFF40000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF7FC00000", "00000"),
        -- Ordered less-than.
        (X"A0001053", X"FFFFFFFFBF800000", X"FFFFFFFF40000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"0000000000000001", "00000"),
        -- Convert 1.5 to integer with RNE.
        (X"C0000053", X"FFFFFFFF3FC00000", X"FFFFFFFF00000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"0000000000000002", "00001"),
        -- Convert signed word to floating point.
        (X"D0000053", X"FFFFFFFF00000000", X"FFFFFFFF00000000", X"FFFFFFFF00000000",
                     X"00000000FFFFFFFE", "000", X"FFFFFFFFC0000000", "00000"),
        -- RNE positive tie.
        (X"00007053", X"FFFFFFFF3F800000", X"FFFFFFFF33800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF3F800000", "00001"),
        -- RNE negative tie.
        (X"00000053", X"FFFFFFFFBF800000", X"FFFFFFFFB3800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "001", X"FFFFFFFFBF800000", "00001"),
        -- RTZ positive tie.
        (X"00007053", X"FFFFFFFF3F800000", X"FFFFFFFF33800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "001", X"FFFFFFFF3F800000", "00001"),
        -- RTZ negative tie.
        (X"00001053", X"FFFFFFFFBF800000", X"FFFFFFFFB3800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "010", X"FFFFFFFFBF800000", "00001"),
        -- RDN positive tie.
        (X"00007053", X"FFFFFFFF3F800000", X"FFFFFFFF33800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "010", X"FFFFFFFF3F800000", "00001"),
        -- RDN negative tie.
        (X"00002053", X"FFFFFFFFBF800000", X"FFFFFFFFB3800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "011", X"FFFFFFFFBF800001", "00001"),
        -- RUP positive tie.
        (X"00007053", X"FFFFFFFF3F800000", X"FFFFFFFF33800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "011", X"FFFFFFFF3F800001", "00001"),
        -- RUP negative tie.
        (X"00003053", X"FFFFFFFFBF800000", X"FFFFFFFFB3800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "100", X"FFFFFFFFBF800000", "00001"),
        -- RMM positive tie.
        (X"00007053", X"FFFFFFFF3F800000", X"FFFFFFFF33800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "100", X"FFFFFFFF3F800001", "00001"),
        -- RMM negative tie.
        (X"00004053", X"FFFFFFFFBF800000", X"FFFFFFFFB3800000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFFBF800001", "00001"),
        -- Finite divide by zero raises DZ.
        (X"18000053", X"FFFFFFFF3F800000", X"FFFFFFFF00000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF7F800000", "01000"),
        -- Iterative division.
        (X"18000053", X"FFFFFFFF40400000", X"FFFFFFFF40000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF3FC00000", "00000"),
        -- Iterative square root.
        (X"58000053", X"FFFFFFFF40800000", X"FFFFFFFF00000000", X"FFFFFFFF00000000",
                     X"0000000000000000", "000", X"FFFFFFFF40000000", "00000"),

        -- Binary64 operations with exact IEEE bit-pattern expectations.
        -- Exact addition.
        (X"02000053", X"3FF0000000000000", X"4000000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"4008000000000000", "00000"),
        -- Subnormal addition.
        (X"02000053", X"0000000000000001", X"0000000000000001", X"0000000000000000",
                     X"0000000000000000", "000", X"0000000000000002", "00000"),
        -- Exact multiplication.
        (X"12000053", X"3FF8000000000000", X"4000000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"4008000000000000", "00000"),
        -- Fused cancellation leaves the exact residual -2^(-2f).
        (X"02000043", X"3FF0000000000001", X"3FEFFFFFFFFFFFFE", X"BFF0000000000000",
                     X"0000000000000000", "000", X"B970000000000000", "00000"),
        -- Invalid infinity times zero.
        (X"12000053", X"7FF0000000000000", X"0000000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"7FF8000000000000", "10000"),
        -- Signaling NaN raises NV.
        (X"02000053", X"7FF0000000000001", X"3FF0000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"7FF8000000000000", "10000"),
        -- Positive overflow raises OF and NX.
        (X"12000053", X"7FEFFFFFFFFFFFFF", X"4000000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"7FF0000000000000", "00101"),
        -- Half of the smallest subnormal raises UF and NX.
        (X"12000053", X"0000000000000001", X"3FE0000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"0000000000000000", "00011"),
        -- Ordered less-than.
        (X"A2001053", X"BFF0000000000000", X"4000000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"0000000000000001", "00000"),
        -- Convert 1.5 to integer with RNE.
        (X"C2000053", X"3FF8000000000000", X"0000000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"0000000000000002", "00001"),
        -- Convert signed word to floating point.
        (X"D2000053", X"0000000000000000", X"0000000000000000", X"0000000000000000",
                     X"00000000FFFFFFFE", "000", X"C000000000000000", "00000"),
        -- RNE positive tie.
        (X"02007053", X"3FF0000000000000", X"3CA0000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"3FF0000000000000", "00001"),
        -- RNE negative tie.
        (X"02000053", X"BFF0000000000000", X"BCA0000000000000", X"0000000000000000",
                     X"0000000000000000", "001", X"BFF0000000000000", "00001"),
        -- RTZ positive tie.
        (X"02007053", X"3FF0000000000000", X"3CA0000000000000", X"0000000000000000",
                     X"0000000000000000", "001", X"3FF0000000000000", "00001"),
        -- RTZ negative tie.
        (X"02001053", X"BFF0000000000000", X"BCA0000000000000", X"0000000000000000",
                     X"0000000000000000", "010", X"BFF0000000000000", "00001"),
        -- RDN positive tie.
        (X"02007053", X"3FF0000000000000", X"3CA0000000000000", X"0000000000000000",
                     X"0000000000000000", "010", X"3FF0000000000000", "00001"),
        -- RDN negative tie.
        (X"02002053", X"BFF0000000000000", X"BCA0000000000000", X"0000000000000000",
                     X"0000000000000000", "011", X"BFF0000000000001", "00001"),
        -- RUP positive tie.
        (X"02007053", X"3FF0000000000000", X"3CA0000000000000", X"0000000000000000",
                     X"0000000000000000", "011", X"3FF0000000000001", "00001"),
        -- RUP negative tie.
        (X"02003053", X"BFF0000000000000", X"BCA0000000000000", X"0000000000000000",
                     X"0000000000000000", "100", X"BFF0000000000000", "00001"),
        -- RMM positive tie.
        (X"02007053", X"3FF0000000000000", X"3CA0000000000000", X"0000000000000000",
                     X"0000000000000000", "100", X"3FF0000000000001", "00001"),
        -- RMM negative tie.
        (X"02004053", X"BFF0000000000000", X"BCA0000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"BFF0000000000001", "00001"),
        -- Finite divide by zero raises DZ.
        (X"1A000053", X"3FF0000000000000", X"0000000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"7FF0000000000000", "01000"),
        -- Iterative division.
        (X"1A000053", X"4008000000000000", X"4000000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"3FF8000000000000", "00000"),
        -- Iterative square root.
        (X"5A000053", X"4010000000000000", X"0000000000000000", X"0000000000000000",
                     X"0000000000000000", "000", X"4000000000000000", "00000")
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
    -- Advance the clock for a full cycle and allow registered responses to settle.
    procedure tick is
    begin
      wait for 4 ns;
      clk <= '1';
      wait for 5 ns;
      clk <= '0';
      wait for 1 ns;
    end procedure tick;

    -- Compare the five exception flags and all bits of the boxed result.
    procedure execute_vector (
      -- The caller supplies reference values independently of the DUT.
      constant OP        : in std_logic_vector(31 downto 0);
      constant LHS       : in fp_bits_t;
      constant RHS       : in fp_bits_t;
      constant ADDEND    : in fp_bits_t;
      constant INT_VALUE : in fp_bits_t;
      constant ROUNDING  : in fp_mode_t;
      constant EXPECTED  : in fp_bits_t;
      constant FLAGS     : in std_logic_vector(4 downto 0)
    ) is
      -- Select the coverage bin from the stimulus.
      variable tag : scenario_t;
      -- Count sampled clock edges while the operation is pending.
      variable cycles : natural := 0;
    begin
      instruction     <= OP;
      a               <= LHS;
      b               <= RHS;
      c               <= ADDEND;
      integer_operand <= INT_VALUE;
      frm             <= ROUNDING;
      issue           <= '1';
      tick;
      issue           <= '0';
      while busy = '1' and cycles < 67 loop
        assert result = fp_result_t'(others => '0') report "Early FP result" severity failure;
        tick;
        cycles := cycles + 1;
      end loop;
      assert busy = '0' report "PFPU64 did not complete" severity failure;
      if OP(6 downto 0) = "1010011" and (OP(31 downto 27) = "00011" or OP(31 downto 27) = "01011") then
        assert cycles = 67 report "Unexpected iterative PFPU latency " & natural'image(cycles) severity failure;
      else
        assert cycles = 6 report "Unexpected direct PFPU latency " & natural'image(cycles) severity failure;
      end if;
      case OP(26 downto 25) is
        when "00" => tag := SINGLE_PRECISION;
        when "01" => tag := DOUBLE_PRECISION;
        when "10" => tag := HALF_PRECISION;
        when others =>
          assert false report "Illegal replay precision" severity failure;
      end case;
      scoreboard.compare("flags and result", sample(tag, FLAGS & EXPECTED), sample(tag, result));
      assert result = FLAGS & EXPECTED
        report "Vector " & integer'image(samples) & " op=" & to_hstring(OP) & " got " & to_hstring(result) &
               " expected " & to_hstring(FLAGS & EXPECTED) severity failure;
      scoreboard.complete(tag);
      samples := samples + 1;
    end procedure execute_vector;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    assert XLEN = 32 or XLEN = 64 report "Invalid XLEN" severity failure;
    tick;
    assert busy = '0' and result = fp_result_t'(others => '0') report "PFPU64 reset" severity failure;
    rstn <= '1';
    for index in REPLAY'range loop
      execute_vector(
                     REPLAY(index).op,
                     REPLAY(index).lhs,
                     REPLAY(index).rhs,
                     REPLAY(index).addend,
                     REPLAY(index).int_value,
                     REPLAY(index).rounding,
                     REPLAY(index).expected,
                     REPLAY(index).flags
                   );
    end loop;
    assert samples = 74 report "Incomplete pfpu64 sequence" severity failure;
    scoreboard.finish;
    report "TYPES pfpu64 XLEN=" & positive'image(XLEN) & " checks=" & natural'image(samples);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_test;

  -- Abort if a handshake or a result never arrives.
  p_timeout : process
  begin
    wait for 100 us;
    assert false report "pfpu64 timeout" severity failure;
  end process p_timeout;

end architecture test;
