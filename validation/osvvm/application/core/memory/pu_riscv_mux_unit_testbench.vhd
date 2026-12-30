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
--              pu_riscv_mux unit testbench                                   --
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
  use work.pu_riscv_mux_unit_osvvm_pkg.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Drive and sample the mux DUT directly at RV32 or RV64.
entity pu_riscv_mux_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_mux_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_mux_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant PLEN  : integer := XLEN;
  constant PORTS : integer := 2;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rst_ni        : std_logic;
  signal clk_i         : std_logic;
  signal biu_req_i     : std_logic_vector(PORTS - 1 downto 0);
  signal biu_adri_i    : std_logic_matrix_t(PORTS - 1 downto 0)(PLEN - 1 downto 0);
  signal biu_size_i    : std_logic_matrix_t(PORTS - 1 downto 0)(2 downto 0);
  signal biu_type_i    : std_logic_matrix_t(PORTS - 1 downto 0)(2 downto 0);
  signal biu_lock_i    : std_logic_vector(PORTS - 1 downto 0);
  signal biu_prot_i    : std_logic_matrix_t(PORTS - 1 downto 0)(2 downto 0);
  signal biu_we_i      : std_logic_vector(PORTS - 1 downto 0);
  signal biu_d_i       : std_logic_matrix_t(PORTS - 1 downto 0)(XLEN - 1 downto 0);
  signal biu_req_ack_i : std_logic;
  signal biu_d_ack_i   : std_logic;
  signal biu_adro_i    : std_logic_vector(PLEN - 1 downto 0);
  signal biu_q_i       : std_logic_vector(XLEN - 1 downto 0);
  signal biu_ack_i     : std_logic;
  signal biu_err_i     : std_logic;

  -- Sample only the component outputs.
  signal biu_req_ack_o : std_logic_vector(PORTS - 1 downto 0);
  signal biu_d_ack_o   : std_logic_vector(PORTS - 1 downto 0);
  signal biu_ack_o     : std_logic_vector(PORTS - 1 downto 0);
  signal biu_err_o     : std_logic_vector(PORTS - 1 downto 0);
  signal biu_req_o     : std_logic;
  signal biu_adri_o    : std_logic_vector(PLEN - 1 downto 0);
  signal biu_size_o    : std_logic_vector(2 downto 0);
  signal biu_type_o    : std_logic_vector(2 downto 0);
  signal biu_lock_o    : std_logic;
  signal biu_prot_o    : std_logic_vector(2 downto 0);
  signal biu_we_o      : std_logic;
  signal biu_d_o       : std_logic_vector(XLEN - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- biu_req_o
      2 => x"0000000000000080",  -- biu_adri_o
      3 => x"0000000000000001",  -- biu_we_o
      4 => x"00000000000055AA",  -- biu_d_o
      5 => x"0000000000000002",  -- biu_req_ack_o
      6 => x"0000000000000001",  -- biu_lock_o
      7 => x"0000000000000002",  -- biu_size_o
      8 => x"0000000000000000",  -- biu_type_o
      9 => x"0000000000000005",  -- biu_prot_o
      10 => x"0000000000000002", -- biu_ack_o
      11 => x"0000000000000001", -- biu_req_ack_o
      12 => x"0000000000000040", -- biu_adri_o
      13 => x"0000000000000000", -- biu_we_o
      14 => x"0000000000000002", -- biu_d_ack_o
      15 => x"0000000000000000", -- biu_req_o
      16 => x"0000000000000001", -- biu_err_o
      17 => x"0000000000000001", -- biu_req_ack_o, first grant
      18 => x"0000000000000000", -- biu_req_o, still waiting
      19 => x"0000000000000000", -- biu_req_ack_o, no early grant
      20 => x"0000000000000001", -- biu_ack_o, original owner
      21 => x"0000000000000002", -- biu_req_ack_o, new owner
      22 => x"0000000000000002"  -- biu_err_o, new owner
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_mux_unit_dut
    generic map (
      RTL_VHDL => RTL_VHDL,
      XLEN     => XLEN,
      PLEN     => PLEN,
      PORTS    => PORTS
    )
    port map (
      rst_ni        => rst_ni,
      clk_i         => clk_i,
      biu_req_i     => biu_req_i,
      biu_adri_i    => biu_adri_i,
      biu_size_i    => biu_size_i,
      biu_type_i    => biu_type_i,
      biu_lock_i    => biu_lock_i,
      biu_prot_i    => biu_prot_i,
      biu_we_i      => biu_we_i,
      biu_d_i       => biu_d_i,
      biu_req_ack_i => biu_req_ack_i,
      biu_d_ack_i   => biu_d_ack_i,
      biu_adro_i    => biu_adro_i,
      biu_q_i       => biu_q_i,
      biu_ack_i     => biu_ack_i,
      biu_err_i     => biu_err_i,
      biu_req_ack_o => biu_req_ack_o,
      biu_d_ack_o   => biu_d_ack_o,
      biu_ack_o     => biu_ack_o,
      biu_err_o     => biu_err_o,
      biu_req_o     => biu_req_o,
      biu_adri_o    => biu_adri_o,
      biu_size_o    => biu_size_o,
      biu_type_o    => biu_type_o,
      biu_lock_o    => biu_lock_o,
      biu_prot_o    => biu_prot_o,
      biu_we_o      => biu_we_o,
      biu_d_o       => biu_d_o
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
    variable observed : expected_array_t(1 to 22);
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
      rst_ni        <= '0';
      clk_i         <= '0';
      biu_req_i     <= (others => '0');
      biu_adri_i    <= (others => (others => '0'));
      biu_size_i    <= (others => (others => '0'));
      biu_type_i    <= (others => (others => '0'));
      biu_lock_i    <= (others => '0');
      biu_prot_i    <= (others => (others => '0'));
      biu_we_i      <= (others => '0');
      biu_d_i       <= (others => (others => '0'));
      biu_req_ack_i <= '0';
      biu_d_ack_i   <= '0';
      biu_adro_i    <= (others => '0');
      biu_q_i       <= (others => '0');
      biu_ack_i     <= '0';
      biu_err_i     <= '0';
      tick;
      tick;
      rst_ni        <= '1';
      wait for 1 ns;

      -- Port one wins simultaneous requests. Only that port sees the address grant.
      biu_adri_i(0) <= std_logic_vector(to_unsigned(64, PLEN));
      biu_adri_i(1) <= std_logic_vector(to_unsigned(16#80#, PLEN));
      biu_d_i(1)    <= std_logic_vector(to_unsigned(16#55AA#, XLEN));
      biu_we_i      <= std_logic_vector(to_unsigned(2, PORTS));
      biu_size_i(1) <= "010";
      biu_lock_i(1) <= '1';
      biu_prot_i(1) <= "101";
      biu_req_i     <= std_logic_vector(to_unsigned(3, PORTS));
      biu_req_ack_i <= '1';
      wait for 1 ns;
      monitor(biu_req_o, observed, count);
      monitor(biu_adri_o, observed, count);
      monitor(biu_we_o, observed, count);
      monitor(biu_d_o, observed, count);
      monitor(biu_req_ack_o, observed, count);
      monitor(biu_lock_o, observed, count);
      monitor(biu_size_o, observed, count);
      monitor(biu_type_o, observed, count);
      monitor(biu_prot_o, observed, count);
      tick;

      -- Back-to-back transfers return the previous response during the next grant.
      biu_req_i     <= std_logic_vector(to_unsigned(1, PORTS));
      biu_ack_i     <= '1';
      biu_adro_i    <= std_logic_vector(to_unsigned(16#80#, PLEN));
      biu_q_i       <= std_logic_vector(to_unsigned(16#AA55#, XLEN));
      biu_d_ack_i   <= '1';
      wait for 1 ns;
      monitor(biu_ack_o, observed, count);
      monitor(biu_req_ack_o, observed, count);
      monitor(biu_adri_o, observed, count);
      monitor(biu_we_o, observed, count);
      monitor(biu_d_ack_o, observed, count);
      tick;
      biu_req_i     <= (others => '0');
      biu_req_ack_i <= '0';
      biu_ack_i     <= '0';
      biu_d_ack_i   <= '0';
      biu_err_i     <= '1';
      wait for 1 ns;
      monitor(biu_req_o, observed, count);
      monitor(biu_err_o, observed, count);
      tick;

      -- Hold the response to port zero while port one is requesting a read.
      biu_err_i     <= '0';
      biu_we_i      <= "00";
      biu_req_i     <= "01";
      biu_req_ack_i <= '1';
      wait for 1 ns;
      monitor(biu_req_ack_o, observed, count);
      tick;
      biu_req_i     <= "10";
      wait for 1 ns;
      monitor(biu_req_o, observed, count);
      monitor(biu_req_ack_o, observed, count);
      tick;

      -- Check both owners on the handoff edge and route the later error to port one.
      biu_ack_i     <= '1';
      wait for 1 ns;
      monitor(biu_ack_o, observed, count);
      monitor(biu_req_ack_o, observed, count);
      tick;
      biu_req_i     <= "00";
      biu_req_ack_i <= '0';
      biu_ack_i     <= '0';
      tick;
      biu_err_i     <= '1';
      wait for 1 ns;
      monitor(biu_err_o, observed, count);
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
    report "OSVVM mux checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
