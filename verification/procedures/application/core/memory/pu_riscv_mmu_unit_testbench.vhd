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
--              pu_riscv_mmu unit testbench                                   --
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
  use work.pu_riscv_mmu_unit_procedures_pkg.all;

-- Drive and sample the mmu DUT directly at RV32 or RV64.
entity pu_riscv_mmu_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_mmu_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_mmu_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant PLEN : integer := XLEN;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rst_ni  : std_logic;
  signal clk_i   : std_logic;
  signal clr_i   : std_logic;
  signal vreq_i  : std_logic;
  signal vadr_i  : std_logic_vector(XLEN - 1 downto 0);
  signal vsize_i : std_logic_vector(2 downto 0);
  signal vlock_i : std_logic;
  signal vprot_i : std_logic_vector(2 downto 0);
  signal vwe_i   : std_logic;
  signal vd_i    : std_logic_vector(XLEN - 1 downto 0);
  signal pq_i    : std_logic_vector(XLEN - 1 downto 0);
  signal pack_i  : std_logic;

  -- Sample only the component outputs.
  signal preq_o       : std_logic;
  signal padr_o       : std_logic_vector(PLEN - 1 downto 0);
  signal psize_o      : std_logic_vector(2 downto 0);
  signal plock_o      : std_logic;
  signal pprot_o      : std_logic_vector(2 downto 0);
  signal pwe_o        : std_logic;
  signal pd_o         : std_logic_vector(XLEN - 1 downto 0);
  signal page_fault_o : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- preq_o
      2 => x"0000000080000000",  -- padr_o
      3 => x"0000000000000002",  -- psize_o
      4 => x"0000000000000001",  -- plock_o
      5 => x"0000000000000005",  -- pprot_o
      6 => x"0000000000000001",  -- pwe_o
      7 => x"000000001234ABCD",  -- pd_o
      8 => x"0000000000000000",  -- page_fault_o
      9 => x"0000000000000000",  -- preq_o
      10 => x"0000000000000001", -- preq_o
      11 => x"0000000000000000", -- pwe_o
      12 => x"0000000000000080", -- padr_o
      13 => x"0000000000000000"  -- preq_o
    );
  end function expected_rv32;

  -- Ordered reference responses for RV64, independent of the sampled pins.
  function expected_rv64 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- preq_o
      2 => x"8000000000000000",  -- padr_o
      3 => x"0000000000000002",  -- psize_o
      4 => x"0000000000000001",  -- plock_o
      5 => x"0000000000000005",  -- pprot_o
      6 => x"0000000000000001",  -- pwe_o
      7 => x"000000001234ABCD",  -- pd_o
      8 => x"0000000000000000",  -- page_fault_o
      9 => x"0000000000000000",  -- preq_o
      10 => x"0000000000000001", -- preq_o
      11 => x"0000000000000000", -- pwe_o
      12 => x"0000000000000080", -- padr_o
      13 => x"0000000000000000"  -- preq_o
    );
  end function expected_rv64;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_mmu_unit_dut
    generic map (
      RTL_VHDL => RTL_VHDL,
      XLEN     => XLEN,
      PLEN     => PLEN
    )
    port map (
      rst_ni       => rst_ni,
      clk_i        => clk_i,
      clr_i        => clr_i,
      vreq_i       => vreq_i,
      vadr_i       => vadr_i,
      vsize_i      => vsize_i,
      vlock_i      => vlock_i,
      vprot_i      => vprot_i,
      vwe_i        => vwe_i,
      vd_i         => vd_i,
      pq_i         => pq_i,
      pack_i       => pack_i,
      preq_o       => preq_o,
      padr_o       => padr_o,
      psize_o      => psize_o,
      plock_o      => plock_o,
      pprot_o      => pprot_o,
      pwe_o        => pwe_o,
      pd_o         => pd_o,
      page_fault_o => page_fault_o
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
    variable observed : expected_array_t(1 to 13);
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

    -- Change all fields at consecutive rising edges, including the high half on RV64.
    procedure check_replacement is
      --------------------------------------------------------------------------
      -- Constants
      --------------------------------------------------------------------------
      -- Truncate the distinct physical address and payload patterns to the active width.
      constant WRITE_ADDRESS : std_logic_vector(XLEN - 1 downto 0) := std_logic_vector(resize(unsigned'(X"001ABCDE76543210"), XLEN));
      constant WRITE_VALUE   : std_logic_vector(XLEN - 1 downto 0) := std_logic_vector(resize(unsigned'(X"FEDCBA9876543210"), XLEN));

    -- The next request must replace the write on the following edge.
    begin
      vreq_i  <= '1';
      vadr_i  <= WRITE_ADDRESS;
      vsize_i <= "010";
      vlock_i <= '1';
      vprot_i <= "110";
      vwe_i   <= '1';
      vd_i    <= WRITE_VALUE;
      tick;
      assert preq_o = '1' and padr_o = WRITE_ADDRESS and pd_o = WRITE_VALUE and
             psize_o = "010" and plock_o = '1' and pprot_o = "110" and pwe_o = '1' and page_fault_o = '0'
        report "MMU write payload lost" severity failure;
      pack_i  <= '1';
      vadr_i  <= not WRITE_ADDRESS;
      vsize_i <= "001";
      vlock_i <= '0';
      vprot_i <= "001";
      vwe_i   <= '0';
      tick;
      assert preq_o = '1' and padr_o = not WRITE_ADDRESS and
             psize_o = "001" and plock_o = '0' and pprot_o = "001" and pwe_o = '0' and page_fault_o = '0'
        report "MMU consecutive request mixed control fields" severity failure;
      clr_i   <= '1';
      vwe_i   <= '1';
      tick;
      assert preq_o = '0' report "MMU clear did not override the incoming write" severity failure;
      clr_i   <= '0';
      vreq_i  <= '0';
      tick;
      assert preq_o = '0' and page_fault_o = '0' report "MMU replay after clear" severity failure;
      pack_i  <= '0';
    end procedure check_replacement;

    -- Apply directed transactions and capture responses after settling.
    procedure exercise is
    begin
      rst_ni  <= '0';
      clk_i   <= '0';
      clr_i   <= '0';
      vreq_i  <= '0';
      vadr_i  <= (others => '0');
      vsize_i <= (others => '0');
      vlock_i <= '0';
      vprot_i <= (others => '0');
      vwe_i   <= '0';
      vd_i    <= (others => '0');
      pq_i    <= (others => '0');
      pack_i  <= '0';
      tick;
      tick;
      rst_ni  <= '1';
      wait for 1 ns;

      -- The current translation stage forwards the virtual address unchanged.
      vreq_i  <= '1';
      vadr_i  <= std_logic_vector(shift_left(to_unsigned(1, XLEN), XLEN - 1));
      vsize_i <= std_logic_vector(to_unsigned(2, 3));
      vlock_i <= '1';
      vprot_i <= std_logic_vector(to_unsigned(5, 3));
      vwe_i   <= '1';
      vd_i    <= std_logic_vector(to_unsigned(16#1234ABCD#, XLEN));
      tick;
      monitor(preq_o, observed, count);
      monitor(padr_o, observed, count);
      monitor(psize_o, observed, count);
      monitor(plock_o, observed, count);
      monitor(pprot_o, observed, count);
      monitor(pwe_o, observed, count);
      monitor(pd_o, observed, count);
      monitor(page_fault_o, observed, count);

      -- A clear kills the request. A later read starts a new address phase.
      clr_i  <= '1';
      tick;
      monitor(preq_o, observed, count);
      clr_i  <= '0';
      vwe_i  <= '0';
      vadr_i <= std_logic_vector(to_unsigned(16#80#, XLEN));
      tick;
      monitor(preq_o, observed, count);
      monitor(pwe_o, observed, count);
      monitor(padr_o, observed, count);
      vreq_i <= '0';
      tick;
      monitor(preq_o, observed, count);
    end procedure exercise;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    exercise;
    check_replacement;
    if XLEN = 32 then
      check_sequence(expected_rv32, observed, count);
    else
      check_sequence(expected_rv64, observed, count);
    end if;
    report "PROCEDURES mmu checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
