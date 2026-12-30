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
--              Bus functional model - Model package                          --
--              VHDL procedures / AXI4                                        --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2020-2021 by the author(s)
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
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use work.pu_riscv_bfm_pkg.all;

-- Native procedures for the BFM test.
package pu_riscv_bfm_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Read and validate all required observations.
  procedure check_bfm (
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- A complete set of independently sampled BIU reads.
    constant OBSERVED : in responses_t
  );
end package pu_riscv_bfm_procedures_pkg;

package body pu_riscv_bfm_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Preserve all four-state values until the comparison is complete.
  procedure monitor_read (
    -- One acknowledged BFM read and its independently predicted data.
    constant ITEM : in response_t;
    -- Track ordering and variation across all reads.
    variable sb : inout bfm_scoreboard_t
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not is_x(ITEM.address) and not is_x(ITEM.expected) and not is_x(ITEM.actual)
      report "Unknown BFM response at cycle " & positive'image(ITEM.cycle) severity failure;
    check_response(sb, ITEM);
  end procedure monitor_read;

  -- Process the complete run before the caller can report a pass.
  procedure check_bfm (
    -- A complete set of independently sampled BIU reads.
    constant OBSERVED : in responses_t
  ) is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Sample data is checked for metavalues before comparison.
    variable item : response_t;
    -- Coverage counts responses after comparison.
    variable sb : bfm_scoreboard_t := EMPTY_BFM;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    for slot in OBSERVED'range loop
      item := OBSERVED(slot);
      monitor_read(item, sb);
    end loop;
    assert sb.samples = OBSERVED'length report "Insufficient BFM reads" severity failure;
    assert sb.covered(ADDRESS_CHANGE) report "Expected two BFM addresses" severity failure;
    assert sb.covered(DATA_CHANGE) report "Expected two BFM data values" severity failure;
    report "Checked BFM reads " & natural'image(sb.samples);
  end procedure check_bfm;

end package body pu_riscv_bfm_procedures_pkg;
