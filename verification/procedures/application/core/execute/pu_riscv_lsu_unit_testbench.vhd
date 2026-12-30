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
--              pu_riscv_lsu unit testbench                                   --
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
  use work.pu_riscv_lsu_unit_procedures_pkg.all;

-- Drive and sample the lsu DUT directly at RV32 or RV64.
entity pu_riscv_lsu_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_lsu_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_lsu_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant ILEN           : integer := 64;
  constant EXCEPTION_SIZE : integer := 16;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rstn            : std_logic;
  signal clk             : std_logic;
  signal ex_stall        : std_logic;
  signal id_bubble       : std_logic;
  signal id_instr        : std_logic_vector(ILEN - 1 downto 0);
  signal id_exception    : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal ex_exception    : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal mem_exception   : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal wb_exception    : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal op_a            : std_logic_vector(XLEN - 1 downto 0);
  signal op_b            : std_logic_vector(XLEN - 1 downto 0);
  signal st_xlen         : std_logic_vector(1 downto 0);
  signal dmem_ack        : std_logic;
  signal dmem_q          : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_misaligned : std_logic;
  signal dmem_page_fault : std_logic;

  -- Sample only the component outputs.
  signal lsu_stall     : std_logic;
  signal lsu_bubble    : std_logic;
  signal lsu_r         : std_logic_vector(XLEN - 1 downto 0);
  signal lsu_exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
  signal dmem_adr      : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_d        : std_logic_vector(XLEN - 1 downto 0);
  signal dmem_req      : std_logic;
  signal dmem_we       : std_logic;
  signal dmem_size     : std_logic_vector(2 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",  -- dmem_req
      2 => x"0000000000000000",  -- dmem_we
      3 => x"0000000000000002",  -- dmem_size
      4 => x"000000000000100C",  -- dmem_adr
      5 => x"0000000000000000",  -- lsu_bubble
      6 => x"0000000000000000",  -- lsu_exception
      7 => x"0000000000000000",  -- lsu_r
      8 => x"0000000000000000",  -- lsu_stall
      9 => x"0000000000000001",  -- dmem_req
      10 => x"0000000000000001", -- dmem_we
      11 => x"0000000000000000", -- dmem_size
      12 => x"0000000000001001", -- dmem_adr
      13 => x"0000000000007800", -- dmem_d
      14 => x"0000000000000000", -- dmem_req
      15 => x"0000000000000001", -- lsu_bubble
      16 => x"0000000000000000"  -- dmem_req
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_lsu_unit_dut
    generic map (
      RTL_VHDL       => RTL_VHDL,
      XLEN           => XLEN,
      ILEN           => ILEN,
      EXCEPTION_SIZE => EXCEPTION_SIZE
    )
    port map (
      rstn            => rstn,
      clk             => clk,
      ex_stall        => ex_stall,
      id_bubble       => id_bubble,
      id_instr        => id_instr,
      id_exception    => id_exception,
      ex_exception    => ex_exception,
      mem_exception   => mem_exception,
      wb_exception    => wb_exception,
      op_a            => op_a,
      op_b            => op_b,
      st_xlen         => st_xlen,
      dmem_ack        => dmem_ack,
      dmem_q          => dmem_q,
      dmem_misaligned => dmem_misaligned,
      dmem_page_fault => dmem_page_fault,
      lsu_stall       => lsu_stall,
      lsu_bubble      => lsu_bubble,
      lsu_r           => lsu_r,
      lsu_exception   => lsu_exception,
      dmem_adr        => dmem_adr,
      dmem_d          => dmem_d,
      dmem_req        => dmem_req,
      dmem_we         => dmem_we,
      dmem_size       => dmem_size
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
    variable observed : expected_array_t(1 to 16);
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
      rstn            <= '0';
      clk             <= '0';
      ex_stall        <= '0';
      id_bubble       <= '0';
      id_instr        <= (others => '0');
      id_exception    <= (others => '0');
      ex_exception    <= (others => '0');
      mem_exception   <= (others => '0');
      wb_exception    <= (others => '0');
      op_a            <= (others => '0');
      op_b            <= (others => '0');
      st_xlen         <= (others => '0');
      dmem_ack        <= '0';
      dmem_q          <= (others => '0');
      dmem_misaligned <= '0';
      dmem_page_fault <= '0';
      tick;
      tick;
      rstn            <= '1';
      wait for 1 ns;

      -- LW x3,12(x1) selects a four-byte read at the computed address.
      st_xlen  <= std_logic_vector(to_unsigned(XLEN / 32, 2));
      id_instr <= std_logic_vector(to_unsigned(16#C0A183#, ILEN));
      op_a     <= std_logic_vector(to_unsigned(16#1000#, XLEN));
      op_b     <= std_logic_vector(to_unsigned(12, XLEN));
      tick;
      monitor(dmem_req, observed, count);
      monitor(dmem_we, observed, count);
      monitor(dmem_size, observed, count);
      monitor(dmem_adr, observed, count);
      monitor(lsu_bubble, observed, count);
      monitor(lsu_exception, observed, count);
      monitor(lsu_r, observed, count);
      monitor(lsu_stall, observed, count);

      -- SB x2,1(x1) writes only the low byte into the second lane.
      id_instr <= std_logic_vector(to_unsigned(16#2080A3#, ILEN));
      op_b     <= std_logic_vector(to_unsigned(16#12345678#, XLEN));
      tick;
      monitor(dmem_req, observed, count);
      monitor(dmem_we, observed, count);
      monitor(dmem_size, observed, count);
      monitor(dmem_adr, observed, count);
      monitor(dmem_d, observed, count);

      -- Suppress store side effects on a prior exception and on a bubble.
      mem_exception <= std_logic_vector(to_unsigned(1, EXCEPTION_SIZE));
      tick;
      monitor(dmem_req, observed, count);
      monitor(lsu_bubble, observed, count);
      mem_exception <= (others => '0');
      id_bubble     <= '1';
      tick;
      monitor(dmem_req, observed, count);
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
    report "PROCEDURES lsu checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
