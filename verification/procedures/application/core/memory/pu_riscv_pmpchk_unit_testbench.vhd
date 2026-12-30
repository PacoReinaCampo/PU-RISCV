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
--              pu_riscv_pmpchk unit testbench                                --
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
  use work.pu_riscv_pmpchk_unit_procedures_pkg.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Drive and sample the pmpchk DUT directly at RV32 or RV64.
entity pu_riscv_pmpchk_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_pmpchk_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_pmpchk_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant PLEN    : integer := XLEN;
  constant PMP_CNT : integer := 16;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal st_pmpcfg_i   : std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
  signal st_pmpaddr_i  : std_logic_matrix_t(PMP_CNT - 1 downto 0)(XLEN - 1 downto 0);
  signal st_prv_i      : std_logic_vector(1 downto 0);
  signal instruction_i : std_logic;
  signal req_i         : std_logic;
  signal adr_i         : std_logic_vector(PLEN - 1 downto 0);
  signal size_i        : std_logic_vector(2 downto 0);
  signal we_i          : std_logic;

  -- Sample only the component outputs.
  signal exception_o : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001", -- exception_o
      2 => x"0000000000000000", -- exception_o
      3 => x"0000000000000000", -- exception_o
      4 => x"0000000000000001", -- exception_o
      5 => x"0000000000000001", -- exception_o
      6 => x"0000000000000000", -- exception_o
      7 => x"0000000000000001", -- exception_o
      8 => x"0000000000000000"  -- exception_o
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_pmpchk_unit_dut
    generic map (
      RTL_VHDL => RTL_VHDL,
      XLEN     => XLEN,
      PLEN     => PLEN,
      PMP_CNT  => PMP_CNT
    )
    port map (
      st_pmpcfg_i   => st_pmpcfg_i,
      st_pmpaddr_i  => st_pmpaddr_i,
      st_prv_i      => st_prv_i,
      instruction_i => instruction_i,
      req_i         => req_i,
      adr_i         => adr_i,
      size_i        => size_i,
      we_i          => we_i,
      exception_o   => exception_o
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
    variable observed : expected_array_t(1 to 8);
    variable count    : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Allow combinational decoding to settle.
    procedure tick is
    begin
      wait for 10 ns;
    end procedure tick;

    -- Apply directed transactions and capture responses after settling.
    procedure exercise is
    begin
      st_pmpcfg_i   <= (others => (others => '0'));
      st_pmpaddr_i  <= (others => (others => '0'));
      st_prv_i      <= (others => '0');
      instruction_i <= '0';
      req_i         <= '0';
      adr_i         <= (others => '0');
      size_i        <= (others => '0');
      we_i          <= '0';
      tick;
      tick;

      -- A user access to an unmatched address fails while machine mode can proceed.
      req_i    <= '1';
      adr_i    <= std_logic_vector(to_unsigned(16#FFC#, PLEN));
      size_i   <= std_logic_vector(to_unsigned(2, 3));
      wait for 1 ns;
      monitor(exception_o, observed, count);
      st_prv_i <= std_logic_vector(to_unsigned(3, 2));
      wait for 1 ns;
      monitor(exception_o, observed, count);

      -- Entry zero grants user reads below 4096 bytes and blocks writes and fetches.
      st_prv_i        <= (others => '0');
      st_pmpaddr_i(0) <= std_logic_vector(to_unsigned(16#400#, XLEN));
      st_pmpcfg_i(0)  <= std_logic_vector(to_unsigned(9, 8));
      wait for 1 ns;
      monitor(exception_o, observed, count);
      instruction_i   <= '1';
      wait for 1 ns;
      monitor(exception_o, observed, count);
      instruction_i   <= '0';
      we_i            <= '1';
      wait for 1 ns;
      monitor(exception_o, observed, count);

      -- Locking this entry extends the write restriction to machine mode.
      st_prv_i       <= std_logic_vector(to_unsigned(3, 2));
      wait for 1 ns;
      monitor(exception_o, observed, count);
      st_pmpcfg_i(0) <= std_logic_vector(to_unsigned(16#89#, 8));
      wait for 1 ns;
      monitor(exception_o, observed, count);
      req_i          <= '0';
      wait for 1 ns;
      monitor(exception_o, observed, count);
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
    report "PROCEDURES pmpchk checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
