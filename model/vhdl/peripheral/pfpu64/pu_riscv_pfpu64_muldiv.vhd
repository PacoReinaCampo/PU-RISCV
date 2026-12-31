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
--              Iterative division and square root                            --
--              PFPU64                                                        --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2015-2016 by the author(s)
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
  use work.pu_riscv_pfpu32_rnd_pkg.all;

-- Share one restoring subtractor between FDIV and FSQRT at all three precisions.

entity pu_riscv_pfpu64_muldiv is
  port (
    -- Sample the request on start and hold busy while generating result digits.
    clk         : in    std_logic;
    rstn        : in    std_logic;
    start_i     : in    std_logic;
    plan_i      : in    fp_plan_t;
    busy_o      : out   std_logic;
    magnitude_o : out   fp_wide_t
  );
end entity pu_riscv_pfpu64_muldiv;

-- Deliver one quotient bit or consume one radicand bit pair per active clock.
architecture rtl of pu_riscv_pfpu64_muldiv is
  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Preserve partial digits and the remainder between successive iterations.
  signal remaining : natural range 0 to 61;
  signal radicand  : unsigned(121 downto 0);
  signal residual  : unsigned(62 downto 0);
  signal digits    : unsigned(60 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  busy_o <= '1' when remaining /= 0 else '0';
  -- Place the leading digit at bit 124. Preserve the nonzero remainder as sticky.
  magnitude_o <= "000" & digits & (63 downto 1 => '0') & (or residual);

  -- Operands remain registered in the request until busy_o deasserts.
  p_iterate : process (clk, rstn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Form the next trial subtraction from the saved recurrence state.
    variable source     : unsigned(121 downto 0);
    variable partial    : unsigned(60 downto 0);
    variable active     : unsigned(62 downto 0);
    variable trial      : unsigned(62 downto 0);
    variable difference : unsigned(63 downto 0);
  begin
    if rstn = '0' then
      remaining <= 0;
      digits    <= (others => '0');
      radicand  <= (others => '0');
      residual  <= (others => '0');
    elsif rising_edge(clk) then
      if remaining /= 0 then
        remaining <= remaining - 1;
        active    := residual;
        partial   := digits;
        source    := radicand;
        if remaining = 61 then
          partial := (others => '0');
          active  := resize(plan_i.numerator, active'length);
          if plan_i.root then
            active := (others => '0');
            source := shift_left(resize(plan_i.numerator, source'length), 68);
            if plan_i.odd then
              source := shift_left(source, 1);
            end if;
          end if;
        end if;
        if plan_i.root then
          active := active(60 downto 0) & source(121 downto 120);
          trial  := partial & "01";
        else
          trial := resize(plan_i.denominator, trial'length);
        end if;
        difference := ('0' & active) - ('0' & trial);
        if difference(63) = '0' then
          active := difference(62 downto 0);
        end if;
        digits   <= partial(59 downto 0) & not difference(63);
        radicand <= shift_left(source, 2);
        if plan_i.root then
          residual <= active;
        else
          residual <= shift_left(active, 1);
        end if;
      elsif start_i = '1' then
        remaining <= 61;
      end if;
    end if;
  end process p_iterate;

end architecture rtl;
