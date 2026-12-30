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
--              VHDL types / TileLink                                         --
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
  signal tl_a_valid    : std_logic;
  signal tl_a_ready    : std_logic;
  signal tl_a_opcode   : std_logic_vector(2 downto 0);
  signal tl_a_param    : std_logic_vector(2 downto 0);
  signal tl_a_size     : std_logic_vector(2 downto 0);
  signal tl_a_source   : std_logic_vector(10 - 1 downto 0);
  signal tl_a_address  : std_logic_vector(PLEN - 1 downto 0);
  signal tl_a_mask     : std_logic_vector(XLEN / 8 - 1 downto 0);
  signal tl_a_data     : std_logic_vector(XLEN - 1 downto 0);
  signal tl_a_corrupt  : std_logic;
  signal tl_d_valid    : std_logic;
  signal tl_d_ready    : std_logic;
  signal tl_d_opcode   : std_logic_vector(2 downto 0);
  signal tl_d_param    : std_logic_vector(1 downto 0);
  signal tl_d_size     : std_logic_vector(2 downto 0);
  signal tl_d_source   : std_logic_vector(10 - 1 downto 0);
  signal tl_d_sink     : std_logic;
  signal tl_d_denied   : std_logic;
  signal tl_d_data     : std_logic_vector(XLEN - 1 downto 0);
  signal tl_d_corrupt  : std_logic;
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
  u_adapter : entity work.pu_riscv_biu2tl
    generic map (
      XLEN => XLEN,
      PLEN => PLEN
    )
    port map (
      hresetn       => hresetn,
      hclk          => hclk,
      tl_a_valid    => tl_a_valid,
      tl_a_ready    => tl_a_ready,
      tl_a_opcode   => tl_a_opcode,
      tl_a_param    => tl_a_param,
      tl_a_size     => tl_a_size,
      tl_a_source   => tl_a_source,
      tl_a_address  => tl_a_address,
      tl_a_mask     => tl_a_mask,
      tl_a_data     => tl_a_data,
      tl_a_corrupt  => tl_a_corrupt,
      tl_d_valid    => tl_d_valid,
      tl_d_ready    => tl_d_ready,
      tl_d_opcode   => tl_d_opcode,
      tl_d_param    => tl_d_param,
      tl_d_size     => tl_d_size,
      tl_d_source   => tl_d_source,
      tl_d_sink     => tl_d_sink,
      tl_d_denied   => tl_d_denied,
      tl_d_data     => tl_d_data,
      tl_d_corrupt  => tl_d_corrupt,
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
    variable ref_tl_a_valid    : std_logic;
    variable ref_tl_a_ready    : std_logic;
    variable ref_tl_a_opcode   : std_logic_vector(2 downto 0);
    variable ref_tl_a_param    : std_logic_vector(2 downto 0);
    variable ref_tl_a_size     : std_logic_vector(2 downto 0);
    variable ref_tl_a_source   : std_logic_vector(10 - 1 downto 0);
    variable ref_tl_a_address  : std_logic_vector(PLEN - 1 downto 0);
    variable ref_tl_a_mask     : std_logic_vector(XLEN / 8 - 1 downto 0);
    variable ref_tl_a_data     : std_logic_vector(XLEN - 1 downto 0);
    variable ref_tl_a_corrupt  : std_logic;
    variable ref_tl_d_valid    : std_logic;
    variable ref_tl_d_ready    : std_logic;
    variable ref_tl_d_opcode   : std_logic_vector(2 downto 0);
    variable ref_tl_d_param    : std_logic_vector(1 downto 0);
    variable ref_tl_d_size     : std_logic_vector(2 downto 0);
    variable ref_tl_d_source   : std_logic_vector(10 - 1 downto 0);
    variable ref_tl_d_sink     : std_logic;
    variable ref_tl_d_denied   : std_logic;
    variable ref_tl_d_data     : std_logic_vector(XLEN - 1 downto 0);
    variable ref_tl_d_corrupt  : std_logic;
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
      read(row, ref_tl_a_valid);
      read(row, ref_tl_a_ready);
      read(row, ref_tl_a_opcode);
      read(row, ref_tl_a_param);
      read(row, ref_tl_a_size);
      read(row, ref_tl_a_source);
      read(row, ref_tl_a_address);
      read(row, ref_tl_a_mask);
      read(row, ref_tl_a_data);
      read(row, ref_tl_a_corrupt);
      read(row, ref_tl_d_valid);
      read(row, ref_tl_d_ready);
      read(row, ref_tl_d_opcode);
      read(row, ref_tl_d_param);
      read(row, ref_tl_d_size);
      read(row, ref_tl_d_source);
      read(row, ref_tl_d_sink);
      read(row, ref_tl_d_denied);
      read(row, ref_tl_d_data);
      read(row, ref_tl_d_corrupt);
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
      hresetn      <= ref_hresetn;
      tl_a_ready   <= ref_tl_a_ready;
      tl_d_valid   <= ref_tl_d_valid;
      tl_d_opcode  <= ref_tl_d_opcode;
      tl_d_param   <= ref_tl_d_param;
      tl_d_size    <= ref_tl_d_size;
      tl_d_source  <= ref_tl_d_source;
      tl_d_sink    <= ref_tl_d_sink;
      tl_d_denied  <= ref_tl_d_denied;
      tl_d_data    <= ref_tl_d_data;
      tl_d_corrupt <= ref_tl_d_corrupt;
      biu_stb_i    <= ref_biu_stb_i;
      biu_adri_i   <= ref_biu_adri_i;
      biu_size_i   <= ref_biu_size_i;
      biu_type_i   <= ref_biu_type_i;
      biu_prot_i   <= ref_biu_prot_i;
      biu_lock_i   <= ref_biu_lock_i;
      biu_we_i     <= ref_biu_we_i;
      biu_d_i      <= ref_biu_d_i;
      wait for 2 ns;

      if hresetn = '0' then
        reset_seen := true;
      elsif reset_seen then
        assert hresetn = '1' report "Unknown reset in active trace" severity failure;
        compare("tl_a_valid", ref_tl_a_valid, tl_a_valid);
        compare("tl_a_opcode", ref_tl_a_opcode, tl_a_opcode);
        compare("tl_a_param", ref_tl_a_param, tl_a_param);
        compare("tl_a_size", ref_tl_a_size, tl_a_size);
        compare("tl_a_source", ref_tl_a_source, tl_a_source);
        compare("tl_a_address", ref_tl_a_address, tl_a_address);
        compare("tl_a_mask", ref_tl_a_mask, tl_a_mask);
        compare("tl_a_data", ref_tl_a_data, tl_a_data);
        compare("tl_a_corrupt", ref_tl_a_corrupt, tl_a_corrupt);
        compare("tl_d_ready", ref_tl_d_ready, tl_d_ready);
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
