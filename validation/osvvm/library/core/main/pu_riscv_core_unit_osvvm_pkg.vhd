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
--              pu_riscv_core OSVVM support package                           --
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

library osvvm;
  use osvvm.AlertLogPkg.all;
  use osvvm.CoveragePkg.all;
  use osvvm.ScoreboardPkg_int.all;

-- The local monitor preserves unknown bits and samples in request order.
package pu_riscv_core_unit_osvvm_pkg is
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
end package pu_riscv_core_unit_osvvm_pkg;

-- Compare every observation, including repeated values and zero responses.
package body pu_riscv_core_unit_osvvm_pkg is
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

  -- Check each ordinal exactly once, with an explicit end-of-test count.
  procedure check_sequence (
    -- Expected and captured samples with the actual number of observations.
    constant REFERENCE : in expected_array_t;
    constant OBSERVED  : in expected_array_t;
    constant COUNT     : in natural
  ) is
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Each ordinal selects an observed pin for the response cross.
    -- 1 = st_prv
    -- 2 = if_flush
    -- 3 = st_pmpcfg(0)
    -- 4 = st_pmpaddr(0)
    -- 5 = bu_cacheflush
    -- 6 = dbg_ack
    -- 7 = dbg_bp
    -- 8 = dbg_dato
    -- 9 = if_stall
    -- 10 = if_nxt_pc
    -- 11 = dmem_req
    -- 12 = dmem_adr
    -- 13 = dmem_size
    -- 14 = dmem_we
    -- 15 = dmem_d
    -- The ordered pin list corresponds to the monitor calls below the driver.
    constant PIN_ID : integer_vector(1 to 22) := (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 2, 10, 10, 10, 11, 2, 10, 11, 12, 13, 14, 15);

    ----------------------------------------------------------------------------
    -- Types
    ----------------------------------------------------------------------------
    -- Suppress duplicate bins for the same pin and response class.

    type hit_table_t is array (1 to 15, 0 to 3) of boolean;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Split words into four lanes and track unique coverage goals.
    variable lanes   : ScoreboardIDType;
    variable points  : CoverageIDType;
    variable planned : hit_table_t := (others => (others => false));

    ----------------------------------------------------------------------------
    -- Functions
    ----------------------------------------------------------------------------
    -- Distinguish zero, asserted control, narrow data and upper-word data.
    function value_class (
      -- Normalized response from the reference or captured bus.
      value : word_t
    ) return natural is
    begin
      if value = x"0000000000000000" then
        return 0;
      elsif value = x"0000000000000001" then
        return 1;
      elsif value(63 downto 32) = x"00000000" then
        return 2;
      end if;
      return 3;
    end function value_class;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    assert COUNT > 0 and COUNT = REFERENCE'length and COUNT = OBSERVED'length
      report "Missing component observations" severity failure;
    lanes  := NewID("Expected unit output lanes");
    points := NewID("Output by response class");
    for i in REFERENCE'range loop
      if not planned(PIN_ID(i), value_class(REFERENCE(i))) then
        AddCross(points, GenBin(PIN_ID(i)), GenBin(value_class(REFERENCE(i))));
        planned(PIN_ID(i), value_class(REFERENCE(i))) := true;
      end if;
      for lane in 0 to 3 loop
        Push(lanes, to_integer(unsigned(REFERENCE(i)(16 * lane + 15 downto 16 * lane))));
      end loop;
    end loop;
    for i in REFERENCE'range loop
      AffirmIf(not is_x(OBSERVED(i)), "Binary sample " & positive'image(i));
      for lane in 0 to 3 loop
        Check(lanes, to_integer(unsigned(OBSERVED(i)(16 * lane + 15 downto 16 * lane))));
      end loop;
      AffirmIf(OBSERVED(i) = REFERENCE(i), "Component sample " & positive'image(i));
      if not is_x(OBSERVED(i)) and OBSERVED(i) = REFERENCE(i) then
        ICover(points, integer_vector'(PIN_ID(i), value_class(OBSERVED(i))));
      end if;
    end loop;
    AffirmIf(Empty(lanes) and GetCheckCount(lanes) = 4 * COUNT, "Scoreboard drain");
    AffirmIf(IsCovered(points), "Every required output and response class was checked");
    ReportAlerts;
    assert GetAlertCount = 0 and GetAffirmCount >= COUNT
      report "OSVVM component verification failed" severity failure;
  end procedure check_sequence;

end package body pu_riscv_core_unit_osvvm_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Use a common pin view for the component and the selected RTL binding.
entity pu_riscv_core_unit_dut is
  generic (
    -- Select the DUT binding and pass through its architectural configuration.
    RTL_VHDL              : boolean;
    XLEN                  : integer;
    PLEN                  : integer;
    ILEN                  : integer;
    EXCEPTION_SIZE        : integer;
    PC_INIT               : std_logic_vector(63 downto 0);
    HAS_USER              : std_logic;
    HAS_SUPER             : std_logic;
    HAS_HYPER             : std_logic;
    HAS_BPU               : std_logic;
    HAS_FPU               : std_logic;
    HAS_MMU               : std_logic;
    HAS_RVA               : std_logic;
    HAS_RVM               : std_logic;
    HAS_RVC               : std_logic;
    IS_RV32E              : std_logic;
    MULT_LATENCY          : integer;
    BREAKPOINTS           : integer;
    PMA_CNT               : integer;
    PMP_CNT               : integer;
    BP_GLOBAL_BITS        : integer;
    BP_LOCAL_BITS         : integer;
    BP_LOCAL_BITS_LSB     : integer;
    DU_ADDR_SIZE          : integer;
    MAX_BREAKPOINTS       : integer;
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
    -- The selected DUT and the stimulus process share these reset, clock and data pins.
    rstn                 : in    std_logic;
    clk                  : in    std_logic;
    if_stall_nxt_pc      : in    std_logic;
    if_parcel            : in    std_logic_vector(PARCEL_SIZE - 1 downto 0);
    if_parcel_pc         : in    std_logic_vector(XLEN - 1 downto 0);
    if_parcel_valid      : in    std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
    if_parcel_misaligned : in    std_logic;
    if_parcel_page_fault : in    std_logic;
    dmem_q               : in    std_logic_vector(XLEN - 1 downto 0);
    dmem_ack             : in    std_logic;
    dmem_err             : in    std_logic;
    dmem_misaligned      : in    std_logic;
    dmem_page_fault      : in    std_logic;
    ext_nmi              : in    std_logic;
    ext_tint             : in    std_logic;
    ext_sint             : in    std_logic;
    ext_int              : in    std_logic_vector(3 downto 0);
    dbg_stall            : in    std_logic;
    dbg_strb             : in    std_logic;
    dbg_we               : in    std_logic;
    dbg_addr             : in    std_logic_vector(PLEN - 1 downto 0);
    dbg_dati             : in    std_logic_vector(XLEN - 1 downto 0);
    if_nxt_pc            : out   std_logic_vector(XLEN - 1 downto 0);
    if_stall             : out   std_logic;
    if_flush             : out   std_logic;
    dmem_adr             : out   std_logic_vector(XLEN - 1 downto 0);
    dmem_d               : out   std_logic_vector(XLEN - 1 downto 0);
    dmem_we              : out   std_logic;
    dmem_size            : out   std_logic_vector(2 downto 0);
    dmem_req             : out   std_logic;
    st_prv               : out   std_logic_vector(1 downto 0);
    st_pmpcfg            : out   std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
    st_pmpaddr           : out   std_logic_matrix_t(PMP_CNT - 1 downto 0)(XLEN - 1 downto 0);
    bu_cacheflush        : out   std_logic;
    dbg_dato             : out   std_logic_vector(XLEN - 1 downto 0);
    dbg_ack              : out   std_logic;
    dbg_bp               : out   std_logic
  );
end entity pu_riscv_core_unit_dut;
