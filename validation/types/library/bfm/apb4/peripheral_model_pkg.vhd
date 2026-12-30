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
--              VHDL types / APB4                                             --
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

-- The single scenario process owns the transaction records and scoreboard state.
package pu_riscv_types_bfm_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Check each stored response and require both variation bins.
  procedure check_bfm (
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Completed read responses in the order observed on the bus.
    constant OBSERVED : in responses_t
  );
end package pu_riscv_types_bfm_pkg;

-- The count must agree with the entire array of completed responses.
package body pu_riscv_types_bfm_pkg is
  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Coverage is sampled only after the actual and predicted values agree.
  procedure check_bfm (
    -- Completed read responses in the order observed on the bus.
    constant OBSERVED : in responses_t
  ) is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The comparison model is not shared across processes.
    variable sb : bfm_scoreboard_t := EMPTY_BFM;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    for slot in OBSERVED'range loop
      check_response(sb, OBSERVED(slot));
    end loop;
    assert sb.samples = OBSERVED'length report "Missing BFM reads" severity failure;
    for bin in variation_t loop
      assert sb.covered(bin) report "Missing BFM coverage " & variation_t'image(bin) severity failure;
    end loop;
    report "Matched BFM reads " & natural'image(sb.samples);
  end procedure check_bfm;

end package body pu_riscv_types_bfm_pkg;
