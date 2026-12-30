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
--              Bus transaction replay                                        --
--              VHDL procedures / Wishbone                                    --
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
  use std.textio.all;

-- Compare the native adapter against an instruction or data port capture.

entity pu_riscv_bus_replay is
  generic (
    -- Widths must match the processor used to produce the trace.
    XLEN       : positive := 32;
    TRACE_FILE : string   := "ibiu.txt"
  );
end entity pu_riscv_bus_replay;

-- Each trace row samples the adapter just before a rising clock edge.

architecture replay of pu_riscv_bus_replay is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- The simulation harness matches physical address and CPU data widths.
  constant PLEN : positive := XLEN;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- The independent replay clock allows combinational signals to settle.
  signal hclk : std_logic := '0';

  -- Adapter inputs come from the trace, outputs from the VHDL implementation.
  signal hresetn       : std_logic;
  signal wb_cyc_o      : std_logic;
  signal wb_stb_o      : std_logic;
  signal wb_we_o       : std_logic;
  signal wb_adr_o      : std_logic_vector(PLEN - 1 downto 0);
  signal wb_sel_o      : std_logic_vector(XLEN / 8 - 1 downto 0);
  signal wb_cti_o      : std_logic_vector(2 downto 0);
  signal wb_bte_o      : std_logic_vector(1 downto 0);
  signal wb_dat_i      : std_logic_vector(XLEN - 1 downto 0);
  signal wb_dat_o      : std_logic_vector(XLEN - 1 downto 0);
  signal wb_ack_i      : std_logic;
  signal wb_err_i      : std_logic;
  signal wb_rty_i      : std_logic_vector(2 downto 0);
  signal biu_stb_i     : std_logic;
  signal biu_stb_ack_o : std_logic;
  signal biu_d_ack_o   : std_logic;
  signal biu_adri_i    : std_logic_vector(PLEN - 1 downto 0);
  signal biu_adro_o    : std_logic_vector(PLEN - 1 downto 0);
  signal biu_size_i    : std_logic_vector(2 downto 0);
  signal biu_type_i    : std_logic_vector(2 downto 0);
  signal biu_prot_i    : std_logic_vector(2 downto 0);
  signal biu_lock_i    : std_logic;
  signal biu_we_i      : std_logic;
  signal biu_d_i       : std_logic_vector(XLEN - 1 downto 0);
  signal biu_q_o       : std_logic_vector(XLEN - 1 downto 0);
  signal biu_ack_o     : std_logic;
  signal biu_err_o     : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Bind every input and output explicitly to detect interface drift.
  u_adapter : entity work.pu_riscv_biu2wb
    generic map (
      XLEN => XLEN,
      PLEN => PLEN
    )
    port map (
      hresetn       => hresetn,
      hclk          => hclk,
      wb_adr_o      => wb_adr_o,
      wb_dat_o      => wb_dat_o,
      wb_sel_o      => wb_sel_o,
      wb_we_o       => wb_we_o,
      wb_stb_o      => wb_stb_o,
      wb_cyc_o      => wb_cyc_o,
      wb_cti_o      => wb_cti_o,
      wb_bte_o      => wb_bte_o,
      wb_dat_i      => wb_dat_i,
      wb_ack_i      => wb_ack_i,
      wb_err_i      => wb_err_i,
      wb_rty_i      => wb_rty_i,
      biu_stb_i     => biu_stb_i,
      biu_stb_ack_o => biu_stb_ack_o,
      biu_d_ack_o   => biu_d_ack_o,
      biu_adri_i    => biu_adri_i,
      biu_adro_o    => biu_adro_o,
      biu_size_i    => biu_size_i,
      biu_type_i    => biu_type_i,
      biu_prot_i    => biu_prot_i,
      biu_lock_i    => biu_lock_i,
      biu_we_i      => biu_we_i,
      biu_d_i       => biu_d_i,
      biu_q_o       => biu_q_o,
      biu_ack_o     => biu_ack_o,
      biu_err_o     => biu_err_o
    );

  -- Drive inputs during the low phase, then compare and advance the adapter.
  p_replay : process
    ----------------------------------------------------------------------------
    -- Files
    ----------------------------------------------------------------------------
    file stream : text open read_mode is TRACE_FILE;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Track completeness separately from numerical comparisons.
    variable row        : line;
    variable cycle      : natural := 0;
    variable transfers  : natural := 0;
    variable reset_seen : boolean := false;
    variable complete   : boolean := false;

    -- The trace contains both stimulus and expected responses in port order.
    variable ref_hresetn       : std_logic;
    variable ref_wb_adr_o      : std_logic_vector(PLEN - 1 downto 0);
    variable ref_wb_dat_o      : std_logic_vector(XLEN - 1 downto 0);
    variable ref_wb_sel_o      : std_logic_vector(XLEN / 8 - 1 downto 0);
    variable ref_wb_we_o       : std_logic;
    variable ref_wb_stb_o      : std_logic;
    variable ref_wb_cyc_o      : std_logic;
    variable ref_wb_cti_o      : std_logic_vector(2 downto 0);
    variable ref_wb_bte_o      : std_logic_vector(1 downto 0);
    variable ref_wb_dat_i      : std_logic_vector(XLEN - 1 downto 0);
    variable ref_wb_ack_i      : std_logic;
    variable ref_wb_err_i      : std_logic;
    variable ref_wb_rty_i      : std_logic_vector(2 downto 0);
    variable ref_biu_stb_i     : std_logic;
    variable ref_biu_stb_ack_o : std_logic;
    variable ref_biu_d_ack_o   : std_logic;
    variable ref_biu_adri_i    : std_logic_vector(PLEN - 1 downto 0);
    variable ref_biu_adro_o    : std_logic_vector(PLEN - 1 downto 0);
    variable ref_biu_size_i    : std_logic_vector(2 downto 0);
    variable ref_biu_type_i    : std_logic_vector(2 downto 0);
    variable ref_biu_prot_i    : std_logic_vector(2 downto 0);
    variable ref_biu_lock_i    : std_logic;
    variable ref_biu_we_i      : std_logic;
    variable ref_biu_d_i       : std_logic_vector(XLEN - 1 downto 0);
    variable ref_biu_q_o       : std_logic_vector(XLEN - 1 downto 0);
    variable ref_biu_ack_o     : std_logic;
    variable ref_biu_err_o     : std_logic;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Ignore only unknown reference bits. A known bit must match exactly.
    procedure compare (
      -- Name of the signal being compared.
      constant LABEL_TEXT : in string;
      -- Reference bits from the captured adapter.
      constant EXPECTED : in std_logic;
      -- Output of the VHDL adapter in this cycle.
      constant ACTUAL : in std_logic
    ) is
    begin
      assert is_x(EXPECTED) or EXPECTED = ACTUAL
        report TRACE_FILE & " cycle " & natural'image(cycle) & " mismatch on " & LABEL_TEXT
        severity failure;
    end procedure compare;

    -- Check each defined bit even if other lanes are still uninitialized.

    procedure compare (
      -- Name of the signal being compared.
      constant LABEL_TEXT : in string;
      -- Reference bits from the captured adapter.
      constant EXPECTED : in std_logic_vector;
      -- Output of the VHDL adapter in this cycle.
      constant ACTUAL : in std_logic_vector
    ) is
    begin
      for idx in EXPECTED'range loop
        if not is_x(EXPECTED(idx)) and EXPECTED(idx) /= ACTUAL(idx) then
          report TRACE_FILE & " cycle " & natural'image(cycle) & " mismatch on " & LABEL_TEXT &
                 " expected " & to_string(EXPECTED) & " got " & to_string(ACTUAL)
            severity failure;
        end if;
      end loop;
    end procedure compare;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    while not endfile(stream) loop
      readline(stream, row);

      if row.all = "END" then
        complete := true;
        exit;
      end if;

      cycle := cycle + 1;
      -- Icarus writes unknown and high-impedance digits in lower case.
      for idx in row.all'range loop
        if row(idx) = 'x' then
          row(idx) := 'X';
        elsif row(idx) = 'z' then
          row(idx) := 'Z';
        end if;
      end loop;
      read(row, ref_hresetn);
      read(row, ref_wb_adr_o);
      read(row, ref_wb_dat_o);
      read(row, ref_wb_sel_o);
      read(row, ref_wb_we_o);
      read(row, ref_wb_stb_o);
      read(row, ref_wb_cyc_o);
      read(row, ref_wb_cti_o);
      read(row, ref_wb_bte_o);
      read(row, ref_wb_dat_i);
      read(row, ref_wb_ack_i);
      read(row, ref_wb_err_i);
      read(row, ref_wb_rty_i);
      read(row, ref_biu_stb_i);
      read(row, ref_biu_stb_ack_o);
      read(row, ref_biu_d_ack_o);
      read(row, ref_biu_adri_i);
      read(row, ref_biu_adro_o);
      read(row, ref_biu_size_i);
      read(row, ref_biu_type_i);
      read(row, ref_biu_prot_i);
      read(row, ref_biu_lock_i);
      read(row, ref_biu_we_i);
      read(row, ref_biu_d_i);
      read(row, ref_biu_q_o);
      read(row, ref_biu_ack_o);
      read(row, ref_biu_err_o);
      assert row'length = 0 report "Extra data in adapter trace" severity failure;
      hresetn    <= ref_hresetn;
      wb_dat_i   <= ref_wb_dat_i;
      wb_ack_i   <= ref_wb_ack_i;
      wb_err_i   <= ref_wb_err_i;
      wb_rty_i   <= ref_wb_rty_i;
      biu_stb_i  <= ref_biu_stb_i;
      biu_adri_i <= ref_biu_adri_i;
      biu_size_i <= ref_biu_size_i;
      biu_type_i <= ref_biu_type_i;
      biu_prot_i <= ref_biu_prot_i;
      biu_lock_i <= ref_biu_lock_i;
      biu_we_i   <= ref_biu_we_i;
      biu_d_i    <= ref_biu_d_i;
      wait for 2 ns;

      if hresetn = '0' then
        reset_seen := true;
      elsif reset_seen then
        assert hresetn = '1' report "Unknown reset in active trace" severity failure;
        compare("wb_adr_o", ref_wb_adr_o, wb_adr_o);
        compare("wb_dat_o", ref_wb_dat_o, wb_dat_o);
        compare("wb_sel_o", ref_wb_sel_o, wb_sel_o);
        compare("wb_we_o", ref_wb_we_o, wb_we_o);
        compare("wb_stb_o", ref_wb_stb_o, wb_stb_o);
        compare("wb_cyc_o", ref_wb_cyc_o, wb_cyc_o);
        compare("wb_cti_o", ref_wb_cti_o, wb_cti_o);
        compare("wb_bte_o", ref_wb_bte_o, wb_bte_o);
        compare("biu_stb_ack_o", ref_biu_stb_ack_o, biu_stb_ack_o);
        compare("biu_d_ack_o", ref_biu_d_ack_o, biu_d_ack_o);
        compare("biu_adro_o", ref_biu_adro_o, biu_adro_o);
        compare("biu_q_o", ref_biu_q_o, biu_q_o);
        compare("biu_ack_o", ref_biu_ack_o, biu_ack_o);
        compare("biu_err_o", ref_biu_err_o, biu_err_o);
        if biu_ack_o = '1' then
          transfers := transfers + 1;
        end if;
      end if;

      hclk <= '1';
      wait for 2 ns;
      hclk <= '0';
      wait for 1 ns;
    end loop;
    assert complete and endfile(stream) report "Truncated trace or data after END" severity failure;
    assert reset_seen and transfers > 0 report "No completed transfers after reset" severity failure;
    report "BUS REPLAY PASSED " & TRACE_FILE & " cycles " & natural'image(cycle) &
           " transfers " & natural'image(transfers);
    std.env.finish;
    wait;
  end process p_replay;

end architecture replay;
