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
--              pu_riscv_pmachk unit testbench                                --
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
  use work.pu_riscv_pmachk_unit_procedures_pkg.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Drive and sample the pmachk DUT directly at RV32 or RV64.
entity pu_riscv_pmachk_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_pmachk_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_pmachk_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant PLEN    : integer := XLEN;
  constant PMA_CNT : integer := 4;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal pma_cfg_i     : std_logic_matrix_t(PMA_CNT - 1 downto 0)(13 downto 0);
  signal pma_adr_i     : std_logic_matrix_t(PMA_CNT - 1 downto 0)(XLEN - 1 downto 0);
  signal instruction_i : std_logic;
  signal req_i         : std_logic;
  signal adr_i         : std_logic_vector(PLEN - 1 downto 0);
  signal size_i        : std_logic_vector(2 downto 0);
  signal lock_i        : std_logic;
  signal we_i          : std_logic;
  signal misaligned_i  : std_logic;

  -- Sample only the component outputs.
  signal pma_o             : std_logic_vector(13 downto 0);
  signal exception_o       : std_logic;
  signal misaligned_o      : std_logic;
  signal is_cache_access_o : std_logic;
  signal is_ext_access_o   : std_logic;
  signal is_tcm_access_o   : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000000",  -- exception_o
      2 => x"0000000000000001",  -- is_cache_access_o
      3 => x"0000000000000000",  -- is_ext_access_o
      4 => x"0000000000001961",  -- pma_o
      5 => x"0000000000000001",  -- exception_o
      6 => x"0000000000000000",  -- is_cache_access_o
      7 => x"0000000000000001",  -- exception_o
      8 => x"0000000000000001",  -- misaligned_o
      9 => x"0000000000000000",  -- is_cache_access_o
      10 => x"0000000000000001", -- is_ext_access_o
      11 => x"0000000000000000", -- is_cache_access_o
      12 => x"0000000000002801", -- pma_o
      13 => x"0000000000000001", -- is_tcm_access_o
      14 => x"0000000000000000", -- is_ext_access_o
      15 => x"0000000000003861", -- pma_o
      16 => x"0000000000000000", -- full-space low word
      17 => x"0000000000000000", -- full-space high word
      18 => x"0000000000000001", -- cacheable access
      19 => x"0000000000000001", -- wrapping access
      20 => x"0000000000000000", -- high NA4
      21 => x"0000000000000001", -- below high NA4
      22 => x"0000000000000001", -- empty TOR
      23 => x"0000000000000001", -- last word of NAPOT
      24 => x"0000000000000001", -- first word of adjacent TOR
      25 => x"0000000000000001"  -- beyond adjacent TOR
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_pmachk_unit_dut
    generic map (
      RTL_VHDL => RTL_VHDL,
      XLEN     => XLEN,
      PLEN     => PLEN,
      PMA_CNT  => PMA_CNT
    )
    port map (
      pma_cfg_i         => pma_cfg_i,
      pma_adr_i         => pma_adr_i,
      instruction_i     => instruction_i,
      req_i             => req_i,
      adr_i             => adr_i,
      size_i            => size_i,
      lock_i            => lock_i,
      we_i              => we_i,
      misaligned_i      => misaligned_i,
      pma_o             => pma_o,
      exception_o       => exception_o,
      misaligned_o      => misaligned_o,
      is_cache_access_o => is_cache_access_o,
      is_ext_access_o   => is_ext_access_o,
      is_tcm_access_o   => is_tcm_access_o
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
    variable observed : expected_array_t(1 to 25);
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
      pma_cfg_i     <= (others => (others => '0'));
      pma_adr_i     <= (others => (others => '0'));
      instruction_i <= '0';
      req_i         <= '0';
      adr_i         <= (others => '0');
      size_i        <= (others => '0');
      lock_i        <= '0';
      we_i          <= '0';
      misaligned_i  <= '0';
      tick;
      tick;

      -- Restrict the first 4 KiB to cacheable read-only main memory with TOR matching.
      pma_cfg_i(0) <= std_logic_vector(to_unsigned(16#1901#, 14));
      pma_adr_i(0) <= std_logic_vector(to_unsigned(16#400#, XLEN));
      req_i        <= '1';
      adr_i        <= std_logic_vector(to_unsigned(16#FFC#, PLEN));
      size_i       <= std_logic_vector(to_unsigned(2, 3));
      wait for 1 ns;
      monitor(exception_o, observed, count);
      monitor(is_cache_access_o, observed, count);
      monitor(is_ext_access_o, observed, count);
      monitor(pma_o, observed, count);
      we_i         <= '1';
      wait for 1 ns;
      monitor(exception_o, observed, count);
      monitor(is_cache_access_o, observed, count);

      -- The first address beyond the exclusive upper bound is inaccessible.
      we_i         <= '0';
      adr_i        <= std_logic_vector(to_unsigned(16#1000#, PLEN));
      wait for 1 ns;
      monitor(exception_o, observed, count);
      adr_i        <= std_logic_vector(to_unsigned(16#102#, PLEN));
      misaligned_i <= '1';
      wait for 1 ns;
      monitor(misaligned_o, observed, count);
      monitor(is_cache_access_o, observed, count);

      -- Reclassify the same region as readable I/O, then tightly coupled memory.
      misaligned_i <= '0';
      adr_i        <= std_logic_vector(to_unsigned(16#100#, PLEN));
      pma_cfg_i(0) <= std_logic_vector(to_unsigned(16#2801#, 14));
      wait for 1 ns;
      monitor(is_ext_access_o, observed, count);
      monitor(is_cache_access_o, observed, count);
      monitor(pma_o, observed, count);
      pma_cfg_i(0) <= std_logic_vector(to_unsigned(16#3801#, 14));
      wait for 1 ns;
      monitor(is_tcm_access_o, observed, count);
      monitor(is_ext_access_o, observed, count);
      monitor(pma_o, observed, count);
      -- The last byte is valid. A wider transfer there would wrap to zero.
      pma_cfg_i(0) <= std_logic_vector(to_unsigned(16#1903#, 14));
      pma_adr_i(0) <= std_logic_vector(shift_right(not to_unsigned(0, XLEN), 3));
      adr_i        <= (others => '0');
      wait for 1 ns;
      monitor(exception_o, observed, count);
      adr_i        <= (1 downto 0 => '0', others => '1');
      wait for 1 ns;
      monitor(exception_o, observed, count);
      monitor(is_cache_access_o, observed, count);
      adr_i        <= (others => '1');
      wait for 1 ns;
      monitor(exception_o, observed, count);

      -- A four-byte naturally aligned range may end at the last byte.
      pma_cfg_i(0) <= std_logic_vector(to_unsigned(16#1902#, 14));
      pma_adr_i(0) <= std_logic_vector(shift_right(not to_unsigned(0, XLEN), 2));
      adr_i        <= (1 downto 0 => '0', others => '1');
      wait for 1 ns;
      monitor(exception_o, observed, count);
      adr_i        <= (2 downto 0 => '0', others => '1');
      wait for 1 ns;
      monitor(exception_o, observed, count);

      -- Empty TOR followed by adjacent NAPOT and TOR regions.
      pma_cfg_i(0) <= std_logic_vector(to_unsigned(16#1901#, 14));
      pma_adr_i(0) <= (others => '0');
      adr_i        <= (others => '0');
      wait for 1 ns;
      monitor(exception_o, observed, count);
      pma_cfg_i(0) <= std_logic_vector(to_unsigned(16#1903#, 14));
      pma_cfg_i(1) <= std_logic_vector(to_unsigned(16#2801#, 14));
      pma_adr_i(1) <= std_logic_vector(to_unsigned(4, XLEN));
      adr_i        <= std_logic_vector(to_unsigned(4, PLEN));
      wait for 1 ns;
      monitor(is_cache_access_o, observed, count);
      adr_i        <= std_logic_vector(to_unsigned(8, PLEN));
      wait for 1 ns;
      monitor(is_ext_access_o, observed, count);
      adr_i        <= std_logic_vector(to_unsigned(16, PLEN));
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
    report "PROCEDURES pmachk checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
