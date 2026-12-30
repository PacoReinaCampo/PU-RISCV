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
--              pu_riscv_execution test type package                          --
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

-- The local monitor preserves unknown bits and samples in request order.
package pu_riscv_execution_unit_types_pkg is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Preserve each sample in a fixed-width word for both architectural widths.

  subtype word_t is std_logic_vector(63 downto 0);

  -- The positive array index is the expected observation ordinal.

  type expected_array_t is array (positive range <>) of word_t;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Sample a scalar or vector without interpreting its signedness.
  procedure monitor (
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Value sampled directly from the component output.
    constant ACTUAL : in std_logic;
    -- Append to the sample buffer and advance its valid count.
    variable observed : inout expected_array_t;
    variable count    : inout natural
  );
  -- Capture all bits of a vector as one ordered observation.
  procedure monitor (
    -- Value sampled directly from the component output.
    constant ACTUAL : in std_logic_vector;
    -- Append to the sample buffer and advance its valid count.
    variable observed : inout expected_array_t;
    variable count    : inout natural
  );

  -- The reference is immutable and independent of all DUT pins.
  procedure check_sequence (
    -- Expected and captured samples with the actual number of observations.
    constant REFERENCE : in expected_array_t;
    constant OBSERVED  : in expected_array_t;
    constant COUNT     : in natural
  );
end package pu_riscv_execution_unit_types_pkg;

-- Compare every observation, including repeated values and zero responses.
package body pu_riscv_execution_unit_types_pkg is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Each sample has an ordinal and retains all four-state pin values.

  type observation_t is record
    -- Match the captured word to the same position in the expected sequence.
    ordinal : positive;
    value   : word_t;
  end record;

  -- Classify each observation and retain the status by ordinal.

  type result_t is (UNSEEN, MATCHED, MISMATCHED, NONBINARY);

  -- Keep one classification result per expected sample.

  type coverage_t is array (positive range <>) of result_t;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- A scalar always occupies bit zero of the sampled word.
  procedure monitor (
    -- Value sampled directly from the component output.
    constant ACTUAL : in std_logic;
    -- Append to the sample buffer and advance its valid count.
    variable observed : inout expected_array_t;
    variable count    : inout natural
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    monitor(std_logic_vector'(0 => ACTUAL), observed, count);
  end procedure monitor;

  -- Reject excess samples before updating the bounded monitor buffer.
  procedure monitor (
    -- Value sampled directly from the component output.
    constant ACTUAL : in std_logic_vector;
    -- Append to the sample buffer and advance its valid count.
    variable observed : inout expected_array_t;
    variable count    : inout natural
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert count < observed'length report "Unexpected component observation" severity failure;
    count           := count + 1;
    observed(count) := std_logic_vector(resize(unsigned(ACTUAL), word_t'length));
  end procedure monitor;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Classify an actual record without mutating the reference or monitor.
  function classify (
    -- Compare this numbered sample against the immutable reference array.
    sample   : observation_t;
    expected : expected_array_t
  ) return result_t is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if is_x(sample.value) then
      return NONBINARY;
    elsif sample.value = expected(sample.ordinal) then
      return MATCHED;
    end if;
    return MISMATCHED;
  end function classify;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Check each ordinal exactly once, with an explicit end-of-test count.
  procedure check_sequence (
    -- Expected and captured samples with the actual number of observations.
    constant REFERENCE : in expected_array_t;
    constant OBSERVED  : in expected_array_t;
    constant COUNT     : in natural
  ) is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Only this process owns the checked transaction and coverage records.
    variable sample   : observation_t;
    variable coverage : coverage_t(REFERENCE'range) := (others => UNSEEN);
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert COUNT > 0 and COUNT = REFERENCE'length and COUNT = OBSERVED'length
      report "Missing component observations" severity failure;
    for i in REFERENCE'range loop
      sample      := (ordinal => i, value => OBSERVED(i));
      coverage(i) := classify(sample, REFERENCE);
      assert coverage(i) = MATCHED
        report "Sample " & positive'image(i) & " expected " & to_hstring(REFERENCE(i)) &
               " observed " & to_hstring(OBSERVED(i)) severity failure;
    end loop;
    for i in coverage'range loop
      assert coverage(i) = MATCHED report "Missing coverage point" severity failure;
    end loop;
  end procedure check_sequence;

end package body pu_riscv_execution_unit_types_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Use a common pin view for the component and the selected RTL binding.
entity pu_riscv_execution_unit_dut is
  generic (
    -- Select the DUT binding and pass through its architectural configuration.
    RTL_VHDL       : boolean;
    XLEN           : integer;
    ILEN           : integer;
    EXCEPTION_SIZE : integer;
    BP_GLOBAL_BITS : integer;
    HAS_RVC        : std_logic;
    HAS_RVA        : std_logic;
    HAS_RVM        : std_logic;
    MULT_LATENCY   : integer;
    PC_INIT        : std_logic_vector(63 downto 0)
  );
  port (
    -- The selected DUT and the stimulus process share these reset, clock and data pins.
    rstn            : in    std_logic;
    clk             : in    std_logic;
    wb_stall        : in    std_logic;
    id_pc           : in    std_logic_vector(XLEN - 1 downto 0);
    id_bp_predict   : in    std_logic_vector(1 downto 0);
    id_bubble       : in    std_logic;
    id_instr        : in    std_logic_vector(ILEN - 1 downto 0);
    id_exception    : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    mem_exception   : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    wb_exception    : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    id_userf_op_a   : in    std_logic;
    id_userf_op_b   : in    std_logic;
    id_bypex_op_a   : in    std_logic;
    id_bypex_op_b   : in    std_logic;
    id_bypmem_op_a  : in    std_logic;
    id_bypmem_op_b  : in    std_logic;
    id_bypwb_op_a   : in    std_logic;
    id_bypwb_op_b   : in    std_logic;
    id_op_a         : in    std_logic_vector(XLEN - 1 downto 0);
    id_op_b         : in    std_logic_vector(XLEN - 1 downto 0);
    rf_srcv1        : in    std_logic_vector(XLEN - 1 downto 0);
    rf_srcv2        : in    std_logic_vector(XLEN - 1 downto 0);
    mem_r           : in    std_logic_vector(XLEN - 1 downto 0);
    wb_r            : in    std_logic_vector(XLEN - 1 downto 0);
    st_prv          : in    std_logic_vector(1 downto 0);
    st_xlen         : in    std_logic_vector(1 downto 0);
    st_flush        : in    std_logic;
    st_csr_rval     : in    std_logic_vector(XLEN - 1 downto 0);
    dmem_ack        : in    std_logic;
    dmem_q          : in    std_logic_vector(XLEN - 1 downto 0);
    dmem_misaligned : in    std_logic;
    dmem_page_fault : in    std_logic;
    du_stall        : in    std_logic;
    du_stall_dly    : in    std_logic;
    du_flush        : in    std_logic;
    du_we_pc        : in    std_logic;
    du_dato         : in    std_logic_vector(XLEN - 1 downto 0);
    du_ie           : in    std_logic_vector(31 downto 0);
    ex_stall        : out   std_logic;
    ex_pc           : out   std_logic_vector(XLEN - 1 downto 0);
    bu_nxt_pc       : out   std_logic_vector(XLEN - 1 downto 0);
    bu_flush        : out   std_logic;
    bu_cacheflush   : out   std_logic;
    bu_bp_predict   : out   std_logic_vector(1 downto 0);
    bu_bp_history   : out   std_logic_vector(BP_GLOBAL_BITS - 1 downto 0);
    bu_bp_btaken    : out   std_logic;
    bu_bp_update    : out   std_logic;
    ex_bubble       : out   std_logic;
    ex_instr        : out   std_logic_vector(ILEN - 1 downto 0);
    ex_exception    : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    ex_r            : out   std_logic_vector(XLEN - 1 downto 0);
    ex_csr_reg      : out   std_logic_vector(11 downto 0);
    ex_csr_wval     : out   std_logic_vector(XLEN - 1 downto 0);
    ex_csr_we       : out   std_logic;
    dmem_adr        : out   std_logic_vector(XLEN - 1 downto 0);
    dmem_d          : out   std_logic_vector(XLEN - 1 downto 0);
    dmem_req        : out   std_logic;
    dmem_we         : out   std_logic;
    dmem_size       : out   std_logic_vector(2 downto 0)
  );
end entity pu_riscv_execution_unit_dut;
