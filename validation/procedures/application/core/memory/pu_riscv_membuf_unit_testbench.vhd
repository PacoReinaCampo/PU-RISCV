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
--              pu_riscv_membuf unit testbench                                --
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
  use work.pu_riscv_membuf_unit_procedures_pkg.all;

-- Drive and sample the membuf DUT directly at RV32 or RV64.
entity pu_riscv_membuf_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_membuf_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_membuf_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant DEPTH : integer := 2;
  constant DBITS : integer := XLEN;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rst_ni : std_logic;
  signal clk_i  : std_logic;
  signal clr_i  : std_logic;
  signal ena_i  : std_logic;
  signal req_i  : std_logic;
  signal d_i    : std_logic_vector(DBITS - 1 downto 0);
  signal ack_i  : std_logic;

  -- Sample only the component outputs.
  signal req_o   : std_logic;
  signal q_o     : std_logic_vector(DBITS - 1 downto 0);
  signal empty_o : std_logic;
  signal full_o  : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- empty_o
      2 => x"0000000000000000",  -- full_o
      3 => x"0000000000000001",  -- req_o
      4 => x"000000000000005A",  -- q_o
      5 => x"0000000000000000",  -- req_o
      6 => x"0000000000000000",  -- empty_o
      7 => x"00000000000000A5",  -- q_o
      8 => x"0000000000000001",  -- full_o
      9 => x"0000000000000001",  -- req_o
      10 => x"0000000000000001", -- empty_o
      11 => x"0000000000000000", -- req_o
      12 => x"0000000000000000", -- full_o
      13 => x"0000000000000000", -- req_o
      14 => x"0000000000000001", -- req_o
      15 => x"0000000000000033"  -- q_o
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_membuf_unit_dut
    generic map (
      RTL_VHDL => RTL_VHDL,
      DEPTH    => DEPTH,
      DBITS    => DBITS
    )
    port map (
      rst_ni  => rst_ni,
      clk_i   => clk_i,
      clr_i   => clr_i,
      ena_i   => ena_i,
      req_i   => req_i,
      d_i     => d_i,
      ack_i   => ack_i,
      req_o   => req_o,
      q_o     => q_o,
      empty_o => empty_o,
      full_o  => full_o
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
    variable observed : expected_array_t(1 to 15);
    variable count    : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Drive edges explicitly. Sample one nanosecond after the falling edge.
    procedure tick is
    begin
      wait for 4 ns;
      clk_i <= '1';
      wait for 5 ns;
      clk_i <= '0';
      wait for 1 ns;
    end procedure tick;

    -- Apply directed transactions and capture responses after settling.
    procedure exercise is
    begin
      rst_ni <= '0';
      clk_i  <= '0';
      clr_i  <= '0';
      ena_i  <= '0';
      req_i  <= '0';
      d_i    <= (others => '0');
      ack_i  <= '0';
      tick;
      tick;
      rst_ni <= '1';
      wait for 1 ns;

      -- The first request bypasses the empty FIFO and becomes outstanding.
      ena_i <= '1';
      req_i <= '1';
      d_i   <= std_logic_vector(to_unsigned(90, DBITS));
      wait for 1 ns;
      monitor(empty_o, observed, count);
      monitor(full_o, observed, count);
      monitor(req_o, observed, count);
      monitor(q_o, observed, count);
      tick;

      -- A second request waits for the first acknowledgement.
      d_i   <= std_logic_vector(to_unsigned(16#A5#, DBITS));
      wait for 1 ns;
      monitor(req_o, observed, count);
      tick;
      req_i <= '0';
      d_i   <= std_logic_vector(to_unsigned(51, DBITS));
      wait for 1 ns;
      monitor(empty_o, observed, count);
      monitor(q_o, observed, count);
      monitor(full_o, observed, count);
      ack_i <= '1';
      wait for 1 ns;
      monitor(req_o, observed, count);
      tick;
      monitor(empty_o, observed, count);
      monitor(req_o, observed, count);
      monitor(full_o, observed, count);
      tick;

      -- Clear prevents a new request from crossing the empty buffer.
      ack_i <= '0';
      req_i <= '1';
      clr_i <= '1';
      wait for 1 ns;
      monitor(req_o, observed, count);
      tick;
      clr_i <= '0';
      wait for 1 ns;
      monitor(req_o, observed, count);
      monitor(q_o, observed, count);
    end procedure exercise;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    exercise;
    if XLEN = 32 then
      check_sequence(expected_rv32, observed, count);
    else
      check_sequence(expected_rv32, observed, count);
    end if;
    report "PROCEDURES membuf checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
