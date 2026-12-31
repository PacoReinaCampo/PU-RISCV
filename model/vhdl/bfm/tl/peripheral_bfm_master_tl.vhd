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
--              Bus functional model for the master                           --
--              TileLink Bus Interface                                        --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2022-2025 by the author(s)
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

-- Issue one aligned word command at a time and hold its result until accepted.
entity peripheral_bfm_master_tl is
  generic (
    -- Widths in bits of the data, address and project source fields.
    XLEN         : positive := 64;
    PLEN         : positive := 64;
    AXI_ID_WIDTH : positive := 10
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk         : in    std_logic;
    hreset_n     : in    std_logic;
    cmd_valid    : in    std_logic;
    cmd_ready    : out   std_logic;
    cmd_write    : in    std_logic;
    cmd_addr     : in    std_logic_vector(PLEN - 1 downto 0);
    cmd_wdata    : in    std_logic_vector(XLEN - 1 downto 0);
    cmd_strb     : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    result_valid : out   std_logic;
    result_ready : in    std_logic;
    result_rdata : out   std_logic_vector(XLEN - 1 downto 0);
    result_error : out   std_logic;
    -- TileLink request a.
    tl_a_valid   : out   std_logic;
    tl_a_ready   : in    std_logic;
    tl_a_opcode  : out   std_logic_vector(2 downto 0);
    tl_a_param   : out   std_logic_vector(2 downto 0);
    tl_a_size    : out   std_logic_vector(2 downto 0);
    tl_a_source  : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    tl_a_address : out   std_logic_vector(PLEN - 1 downto 0);
    tl_a_mask    : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    tl_a_data    : out   std_logic_vector(XLEN - 1 downto 0);
    tl_a_corrupt : out   std_logic;
    -- TileLink response d.
    tl_d_valid   : in    std_logic;
    tl_d_ready   : out   std_logic;
    tl_d_opcode  : in    std_logic_vector(2 downto 0);
    tl_d_param   : in    std_logic_vector(1 downto 0);
    tl_d_size    : in    std_logic_vector(2 downto 0);
    tl_d_source  : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    tl_d_sink    : in    std_logic;
    tl_d_denied  : in    std_logic;
    tl_d_data    : in    std_logic_vector(XLEN - 1 downto 0);
    tl_d_corrupt : in    std_logic
  );
end entity peripheral_bfm_master_tl;

-- A single outstanding transfer always uses source zero.
architecture rtl of peripheral_bfm_master_tl is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- The address selects a whole word. The mask selects individual write lanes.
  constant WORD_SIZE  : natural                      := 1 + XLEN / 32;
  constant OPCODE_GET : std_logic_vector(2 downto 0) := "100";

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Track ownership on the request, response and local result channels.

  type state_t is (STATE_IDLE, STATE_REQUEST, STATE_RESPONSE, STATE_DELIVER);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Retain the current phase until its handshake completes.
  signal state : state_t;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Expected a 32-bit or 64-bit data bus" severity failure;
  cmd_ready    <= hreset_n when state = STATE_IDLE else '0';
  result_valid <= hreset_n when state = STATE_DELIVER else '0';
  tl_a_valid   <= hreset_n when state = STATE_REQUEST else '0';
  tl_a_param   <= (others => '0');
  tl_a_source  <= (others => '0');
  tl_a_size    <= std_logic_vector(to_unsigned(WORD_SIZE, 3));
  tl_a_corrupt <= '0';
  tl_d_ready   <= hreset_n when state = STATE_RESPONSE else '0';

  -- Capture input payload once and retire the response only after the handshake.
  p_transfer : process (hclk, hreset_n)
  begin
    if hreset_n = '0' then
      state        <= STATE_IDLE;
      tl_a_address <= (others => '0');
      tl_a_data    <= (others => '0');
      tl_a_mask    <= (others => '0');
      tl_a_opcode  <= (others => '0');
      result_error <= '0';
      result_rdata <= (others => '0');
    elsif rising_edge(hclk) then
      case state is
        when STATE_IDLE =>
          if cmd_valid = '1' then
            tl_a_address <= cmd_addr;
            if cmd_write = '1' then
              tl_a_data <= cmd_wdata;
              tl_a_mask <= cmd_strb;
              if cmd_strb = (cmd_strb'range => '1') then
                tl_a_opcode <= "000";
              else
                tl_a_opcode <= "001";
              end if;
            else
              tl_a_data   <= (others => '0');
              tl_a_mask   <= (others => '1');
              tl_a_opcode <= OPCODE_GET;
            end if;
            result_rdata <= (others => '0');
            result_error <= '0';
            if unsigned(cmd_addr(WORD_SIZE - 1 downto 0)) /= 0 then
              state        <= STATE_DELIVER;
              result_error <= '1';
            else
              state <= STATE_REQUEST;
            end if;
          end if;
        when STATE_REQUEST =>
          if tl_a_ready = '1' then
            state <= STATE_RESPONSE;
          end if;
        when STATE_RESPONSE =>
          if tl_d_valid = '1' then
            if tl_d_denied /= '0' or tl_d_corrupt /= '0' or unsigned(tl_d_size) /= WORD_SIZE or
               unsigned(tl_d_source) /= 0 or tl_d_param /= "00" or tl_d_sink /= '0' or
               (tl_a_opcode = OPCODE_GET and tl_d_opcode /= "001") or
               (tl_a_opcode /= OPCODE_GET and tl_d_opcode /= "000") then
              result_error <= '1';
            end if;
            if tl_a_opcode = OPCODE_GET then
              result_rdata <= tl_d_data;
            end if;
            state <= STATE_DELIVER;
          end if;
        when STATE_DELIVER =>
          if result_ready = '1' then
            state <= STATE_IDLE;
          end if;
      end case;
    end if;
  end process p_transfer;

end architecture rtl;
