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
--              pu_riscv_id OSVVM support package                             --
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
package pu_riscv_id_unit_osvvm_pkg is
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
end package pu_riscv_id_unit_osvvm_pkg;

-- Compare every observation, including repeated values and zero responses.
package body pu_riscv_id_unit_osvvm_pkg is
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
    -- 1 = id_src1
    -- 2 = id_pc
    -- 3 = id_instr
    -- 4 = id_bp_predict
    -- 5 = id_op_b
    -- 6 = id_userf_op_a
    -- 7 = id_userf_op_b
    -- 8 = id_bubble
    -- 9 = id_bypex_op_a
    -- 10 = id_bypex_op_b
    -- 11 = id_bypmem_op_a
    -- 12 = id_bypmem_op_b
    -- 13 = id_bypwb_op_a
    -- 14 = id_bypwb_op_b
    -- 15 = id_exception
    -- 16 = id_op_a
    -- 17 = id_src2
    -- 18 = id_stall
    -- The ordered pin list corresponds to the monitor calls below the driver.
    constant PIN_ID : integer_vector(1 to 23) := (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 1, 17, 18, 18, 18, 8, 2);

    ----------------------------------------------------------------------------
    -- Types
    ----------------------------------------------------------------------------
    -- Suppress duplicate bins for the same pin and response class.

    type hit_table_t is array (1 to 18, 0 to 3) of boolean;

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

end package body pu_riscv_id_unit_osvvm_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Use a common pin view for the component and the selected RTL binding.
entity pu_riscv_id_unit_dut is
  generic (
    -- Select the DUT binding and pass through its architectural configuration.
    RTL_VHDL       : boolean;
    XLEN           : integer;
    ILEN           : integer;
    EXCEPTION_SIZE : integer
  );
  port (
    -- The selected DUT and the stimulus process share these reset, clock and data pins.
    rstn           : in    std_logic;
    clk            : in    std_logic;
    ex_stall       : in    std_logic;
    du_stall       : in    std_logic;
    bu_flush       : in    std_logic;
    st_flush       : in    std_logic;
    du_flush       : in    std_logic;
    bu_nxt_pc      : in    std_logic_vector(XLEN - 1 downto 0);
    st_nxt_pc      : in    std_logic_vector(XLEN - 1 downto 0);
    if_pc          : in    std_logic_vector(XLEN - 1 downto 0);
    if_bp_predict  : in    std_logic_vector(1 downto 0);
    if_instr       : in    std_logic_vector(ILEN - 1 downto 0);
    if_bubble      : in    std_logic;
    ex_instr       : in    std_logic_vector(ILEN - 1 downto 0);
    ex_bubble      : in    std_logic;
    mem_instr      : in    std_logic_vector(ILEN - 1 downto 0);
    mem_bubble     : in    std_logic;
    wb_instr       : in    std_logic_vector(ILEN - 1 downto 0);
    wb_bubble      : in    std_logic;
    if_exception   : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    ex_exception   : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    mem_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    wb_exception   : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    st_prv         : in    std_logic_vector(1 downto 0);
    st_xlen        : in    std_logic_vector(1 downto 0);
    st_tvm         : in    std_logic;
    st_tw          : in    std_logic;
    st_tsr         : in    std_logic;
    st_mcounteren  : in    std_logic_vector(XLEN - 1 downto 0);
    st_scounteren  : in    std_logic_vector(XLEN - 1 downto 0);
    mem_r          : in    std_logic_vector(XLEN - 1 downto 0);
    wb_r           : in    std_logic_vector(XLEN - 1 downto 0);
    id_stall       : out   std_logic;
    id_pc          : out   std_logic_vector(XLEN - 1 downto 0);
    id_bp_predict  : out   std_logic_vector(1 downto 0);
    id_instr       : out   std_logic_vector(ILEN - 1 downto 0);
    id_bubble      : out   std_logic;
    id_exception   : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    id_src1        : out   std_logic_vector(4 downto 0);
    id_src2        : out   std_logic_vector(4 downto 0);
    id_op_a        : out   std_logic_vector(XLEN - 1 downto 0);
    id_op_b        : out   std_logic_vector(XLEN - 1 downto 0);
    id_userf_op_a  : out   std_logic;
    id_userf_op_b  : out   std_logic;
    id_bypex_op_a  : out   std_logic;
    id_bypex_op_b  : out   std_logic;
    id_bypmem_op_a : out   std_logic;
    id_bypmem_op_b : out   std_logic;
    id_bypwb_op_a  : out   std_logic;
    id_bypwb_op_b  : out   std_logic
  );
end entity pu_riscv_id_unit_dut;
