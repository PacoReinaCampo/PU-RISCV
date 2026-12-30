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
--              pu_riscv_rf unit testbench                                    --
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
  use work.pu_riscv_rf_unit_procedures_pkg.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Drive and sample the rf DUT directly at RV32 or RV64.
entity pu_riscv_rf_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_rf_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_rf_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant AR_BITS : integer := 5;
  constant RDPORTS : integer := 2;
  constant WRPORTS : integer := 1;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn     : std_logic;
  signal clk      : std_logic;
  signal rf_src1  : std_logic_matrix_t(RDPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
  signal rf_src2  : std_logic_matrix_t(RDPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
  signal rf_dst   : std_logic_matrix_t(WRPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
  signal rf_dstv  : std_logic_matrix_t(WRPORTS - 1 downto 0)(XLEN - 1 downto 0);
  signal rf_we    : std_logic_vector(WRPORTS - 1 downto 0);
  signal du_stall : std_logic;
  signal du_we_rf : std_logic;
  signal du_dato  : std_logic_vector(XLEN - 1 downto 0);
  signal du_addr  : std_logic_vector(11 downto 0);

  -- Sample only the component outputs.
  signal rf_srcv1   : std_logic_matrix_t(RDPORTS - 1 downto 0)(XLEN - 1 downto 0);
  signal rf_srcv2   : std_logic_matrix_t(RDPORTS - 1 downto 0)(XLEN - 1 downto 0);
  signal du_dati_rf : std_logic_vector(XLEN - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000000", -- rf_srcv1[0]
      2 => x"0000000000000000", -- du_dati_rf
      3 => x"0000000089ABCDEF", -- rf_srcv1[0]
      4 => x"0000000089ABCDEF", -- rf_srcv2[1]
      5 => x"0000000000000000", -- rf_srcv1[1]
      6 => x"0000000010203040", -- du_dati_rf
      7 => x"0000000010203040"  -- rf_srcv2[1]
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_rf_unit_dut
    generic map (
      RTL_VHDL => RTL_VHDL,
      XLEN     => XLEN,
      AR_BITS  => AR_BITS,
      RDPORTS  => RDPORTS,
      WRPORTS  => WRPORTS
    )
    port map (
      rstn       => rstn,
      clk        => clk,
      rf_src1    => rf_src1,
      rf_src2    => rf_src2,
      rf_dst     => rf_dst,
      rf_dstv    => rf_dstv,
      rf_we      => rf_we,
      du_stall   => du_stall,
      du_we_rf   => du_we_rf,
      du_dato    => du_dato,
      du_addr    => du_addr,
      rf_srcv1   => rf_srcv1,
      rf_srcv2   => rf_srcv2,
      du_dati_rf => du_dati_rf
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
    variable observed : expected_array_t(1 to 7);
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
      rstn     <= '0';
      clk      <= '0';
      rf_src1  <= (others => (others => '0'));
      rf_src2  <= (others => (others => '0'));
      rf_dst   <= (others => (others => '0'));
      rf_dstv  <= (others => (others => '0'));
      rf_we    <= (others => '0');
      du_stall <= '0';
      du_we_rf <= '0';
      du_dato  <= (others => '0');
      du_addr  <= (others => '0');
      tick;
      tick;
      rstn     <= '1';
      wait for 1 ns;

      -- A write to x0 must be invisible to normal and debug reads.
      rf_we(0)   <= '1';
      rf_dstv(0) <= (others => '1');
      tick;
      tick;
      monitor(rf_srcv1(0), observed, count);
      monitor(du_dati_rf, observed, count);

      -- Read x5 on two independent ports after the registered read latency.
      rf_dst(0)  <= std_logic_vector(to_unsigned(5, AR_BITS));
      rf_dstv(0) <= std_logic_vector(resize(unsigned'(x"0000000089ABCDEF"), XLEN));
      rf_src1(0) <= std_logic_vector(to_unsigned(5, AR_BITS));
      rf_src2(1) <= std_logic_vector(to_unsigned(5, AR_BITS));
      tick;
      rf_we(0)   <= '0';
      tick;
      monitor(rf_srcv1(0), observed, count);
      monitor(rf_srcv2(1), observed, count);
      monitor(rf_srcv1(1), observed, count);

      -- A debug write overrides a competing pipeline write.
      du_stall   <= '1';
      du_we_rf   <= '1';
      du_addr    <= std_logic_vector(to_unsigned(5, 12));
      du_dato    <= std_logic_vector(to_unsigned(16#10203040#, XLEN));
      rf_we(0)   <= '1';
      rf_dstv(0) <= std_logic_vector(resize(unsigned'(x"00000000FFFFAAAA"), XLEN));
      tick;
      monitor(du_dati_rf, observed, count);
      rf_we(0)   <= '0';
      du_we_rf   <= '0';
      du_stall   <= '0';
      tick;
      monitor(rf_srcv2(1), observed, count);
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
    report "PROCEDURES rf checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
