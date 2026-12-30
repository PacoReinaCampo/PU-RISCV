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
--              pu_riscv_divider unit testbench                               --
--              VHDL procedures                                               --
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
  use work.pu_riscv_divider_unit_procedures_pkg.all;

-- Drive and sample the divider DUT directly at RV32 or RV64.
entity pu_riscv_divider_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_divider_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_divider_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant ILEN : integer := 64;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn      : std_logic;
  signal clk       : std_logic;
  signal ex_stall  : std_logic;
  signal id_bubble : std_logic;
  signal id_instr  : std_logic_vector(ILEN - 1 downto 0);
  signal op_a      : std_logic_vector(XLEN - 1 downto 0);
  signal op_b      : std_logic_vector(XLEN - 1 downto 0);
  signal st_xlen   : std_logic_vector(1 downto 0);

  -- Sample only the component outputs.
  signal div_stall  : std_logic;
  signal div_bubble : std_logic;
  signal div_r      : std_logic_vector(XLEN - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- div_stall
      2 => x"0000000000000001",  -- div_bubble
      3 => x"0000000000000001",  -- div_stall
      4 => x"0000000000000000",  -- div_stall
      5 => x"0000000000000000",  -- div_bubble
      6 => x"000000000000000E",  -- div_r
      7 => x"0000000000000000",  -- div_stall
      8 => x"0000000000000000",  -- div_bubble
      9 => x"00000000FFFFFFFD",  -- div_r
      10 => x"00000000FFFFFFFF", -- div_r
      11 => x"0000000000000000", -- div_stall
      12 => x"0000000000000000"  -- div_bubble
    );
  end function expected_rv32;

  -- Ordered reference responses for RV64, independent of the sampled pins.
  function expected_rv64 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- div_stall
      2 => x"0000000000000001",  -- div_bubble
      3 => x"0000000000000001",  -- div_stall
      4 => x"0000000000000000",  -- div_stall
      5 => x"0000000000000000",  -- div_bubble
      6 => x"000000000000000E",  -- div_r
      7 => x"0000000000000000",  -- div_stall
      8 => x"0000000000000000",  -- div_bubble
      9 => x"FFFFFFFFFFFFFFFD",  -- div_r
      10 => x"FFFFFFFFFFFFFFFF", -- div_r
      11 => x"0000000000000000", -- div_stall
      12 => x"0000000000000000"  -- div_bubble
    );
  end function expected_rv64;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_divider_unit_dut
    generic map (
      RTL_VHDL => RTL_VHDL,
      XLEN     => XLEN,
      ILEN     => ILEN
    )
    port map (
      rstn       => rstn,
      clk        => clk,
      ex_stall   => ex_stall,
      id_bubble  => id_bubble,
      id_instr   => id_instr,
      op_a       => op_a,
      op_b       => op_b,
      st_xlen    => st_xlen,
      div_stall  => div_stall,
      div_bubble => div_bubble,
      div_r      => div_r
    );

  -- A missing completion cannot leave the simulator running indefinitely.
  p_timeout : process
  begin
    wait for 100 us;
    assert false report "Component verification timeout" severity failure;
    wait;
  end process p_timeout;

  -- Own the stimulus, completed samples and expected sequence selection.
  p_verify : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The monitor must supply exactly one value for every oracle entry.
    variable observed : expected_array_t(1 to 12);
    variable count    : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Drive edges explicitly. Sample one nanosecond after the falling edge.
    procedure tick is
    begin
      wait for 4 ns;
      clk <= '1';
      wait for 5 ns;
      clk <= '0';
      wait for 1 ns;
    end procedure tick;

    -- Apply directed transactions and capture responses after settling.
    procedure exercise is
    begin
      rstn      <= '0';
      clk       <= '0';
      ex_stall  <= '0';
      id_bubble <= '0';
      id_instr  <= (others => '0');
      op_a      <= (others => '0');
      op_b      <= (others => '0');
      st_xlen   <= (others => '0');
      tick;
      tick;
      rstn      <= '1';
      wait for 1 ns;

      -- DIV x3,x1,x2 must stall through XLEN iterative quotient steps.
      st_xlen  <= std_logic_vector(to_unsigned(XLEN / 32, 2));
      id_instr <= std_logic_vector(to_unsigned(16#220C1B3#, ILEN));
      op_a     <= std_logic_vector(to_unsigned(101, XLEN));
      op_b     <= std_logic_vector(to_unsigned(7, XLEN));
      tick;
      monitor(div_stall, observed, count);
      monitor(div_bubble, observed, count);
      ex_stall <= '1';
      for iteration in 1 to XLEN loop
        tick;
      end loop;
      monitor(div_stall, observed, count);
      tick;
      monitor(div_stall, observed, count);
      monitor(div_bubble, observed, count);
      monitor(div_r, observed, count);

      -- The signed remainder has the dividend's sign.
      ex_stall <= '0';
      id_instr <= std_logic_vector(to_unsigned(16#220E1B3#, ILEN));
      op_a     <= std_logic_vector(to_signed(-101, XLEN));
      tick;
      ex_stall <= '1';
      for iteration in 1 to XLEN + 1 loop
        tick;
      end loop;
      monitor(div_stall, observed, count);
      monitor(div_bubble, observed, count);
      monitor(div_r, observed, count);

      -- Division by zero returns all ones without entering the iteration loop.
      ex_stall <= '0';
      id_instr <= std_logic_vector(to_unsigned(16#220C1B3#, ILEN));
      op_a     <= std_logic_vector(to_unsigned(37, XLEN));
      op_b     <= (others => '0');
      tick;
      monitor(div_r, observed, count);
      monitor(div_stall, observed, count);
      monitor(div_bubble, observed, count);
    end procedure exercise;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    exercise;
    if XLEN = 32 then
      check_sequence(expected_rv32, observed, count);
    else
      check_sequence(expected_rv64, observed, count);
    end if;
    report "PROCEDURES divider checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
