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
--              pu_riscv_biu test type package                                --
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
package pu_riscv_biu_unit_types_pkg is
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
end package pu_riscv_biu_unit_types_pkg;

-- Compare every observation, including repeated values and zero responses.
package body pu_riscv_biu_unit_types_pkg is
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

end package body pu_riscv_biu_unit_types_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Use a common pin view for the component and the selected RTL binding.
entity pu_riscv_biu_unit_dut is
  generic (
    -- Select the DUT binding and pass through its architectural configuration.
    RTL_VHDL              : boolean;
    XLEN                  : integer;
    PLEN                  : integer;
    PC_INIT               : std_logic_vector(63 downto 0);
    HAS_USER              : std_logic;
    HAS_SUPER             : std_logic;
    HAS_HYPER             : std_logic;
    HAS_BPU               : std_logic;
    HAS_FPU               : std_logic;
    HAS_MMU               : std_logic;
    HAS_RVM               : std_logic;
    HAS_RVA               : std_logic;
    HAS_RVC               : std_logic;
    IS_RV32E              : std_logic;
    MULT_LATENCY          : integer;
    BREAKPOINTS           : integer;
    PMA_CNT               : integer;
    PMP_CNT               : integer;
    BP_GLOBAL_BITS        : integer;
    BP_LOCAL_BITS         : integer;
    BP_LOCAL_BITS_LSB     : integer;
    ICACHE_SIZE           : integer;
    ICACHE_BLOCK_SIZE     : integer;
    ICACHE_WAYS           : integer;
    ICACHE_REPLACE_ALG    : integer;
    ITCM_SIZE             : integer;
    DCACHE_SIZE           : integer;
    DCACHE_BLOCK_SIZE     : integer;
    DCACHE_WAYS           : integer;
    DCACHE_REPLACE_ALG    : integer;
    DTCM_SIZE             : integer;
    WRITEBUFFER_SIZE      : integer;
    TECHNOLOGY            : string;
    MNMIVEC_DEFAULT       : std_logic_vector(63 downto 0);
    MTVEC_DEFAULT         : std_logic_vector(63 downto 0);
    HTVEC_DEFAULT         : std_logic_vector(63 downto 0);
    STVEC_DEFAULT         : std_logic_vector(63 downto 0);
    UTVEC_DEFAULT         : std_logic_vector(63 downto 0);
    JEDEC_BANK            : integer;
    JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0);
    HARTID                : integer;
    PARCEL_SIZE           : integer
  );
  port (
    -- Processor control and transfer signals crossing the DUT boundary.
    hreset_n     : in    std_logic;
    hclk         : in    std_logic;
    pma_cfg_i    : in    std_logic_matrix_t(PMA_CNT - 1 downto 0)(13 downto 0);
    pma_adr_i    : in    std_logic_matrix_t(PMA_CNT - 1 downto 0)(XLEN - 1 downto 0);
    ibiu_stb_ack : in    std_logic;
    ibiu_d_ack   : in    std_logic;
    ibiu_adro    : in    std_logic_vector(PLEN - 1 downto 0);
    ibiu_q       : in    std_logic_vector(XLEN - 1 downto 0);
    ibiu_ack     : in    std_logic;
    ibiu_err     : in    std_logic;
    dbiu_stb_ack : in    std_logic;
    dbiu_d_ack   : in    std_logic;
    dbiu_adro    : in    std_logic_vector(PLEN - 1 downto 0);
    dbiu_q       : in    std_logic_vector(XLEN - 1 downto 0);
    dbiu_ack     : in    std_logic;
    dbiu_err     : in    std_logic;
    ext_nmi      : in    std_logic;
    ext_tint     : in    std_logic;
    ext_sint     : in    std_logic;
    ext_int      : in    std_logic_vector(3 downto 0);
    dbg_stall    : in    std_logic;
    dbg_strb     : in    std_logic;
    dbg_we       : in    std_logic;
    dbg_addr     : in    std_logic_vector(PLEN - 1 downto 0);
    dbg_dati     : in    std_logic_vector(XLEN - 1 downto 0);
    ibiu_stb     : out   std_logic;
    ibiu_adri    : out   std_logic_vector(PLEN - 1 downto 0);
    ibiu_size    : out   std_logic_vector(2 downto 0);
    ibiu_type    : out   std_logic_vector(2 downto 0);
    ibiu_we      : out   std_logic;
    ibiu_lock    : out   std_logic;
    ibiu_prot    : out   std_logic_vector(2 downto 0);
    ibiu_d       : out   std_logic_vector(XLEN - 1 downto 0);
    dbiu_stb     : out   std_logic;
    dbiu_adri    : out   std_logic_vector(PLEN - 1 downto 0);
    dbiu_size    : out   std_logic_vector(2 downto 0);
    dbiu_type    : out   std_logic_vector(2 downto 0);
    dbiu_we      : out   std_logic;
    dbiu_lock    : out   std_logic;
    dbiu_prot    : out   std_logic_vector(2 downto 0);
    dbiu_d       : out   std_logic_vector(XLEN - 1 downto 0);
    dbg_dato     : out   std_logic_vector(XLEN - 1 downto 0);
    dbg_ack      : out   std_logic;
    dbg_bp       : out   std_logic
  );
end entity pu_riscv_biu_unit_dut;
