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
--              BackBone Bus Interface                                        --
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

-- Single-outstanding BackBone initiator with buffered command and response.
entity peripheral_bfm_master_bb is
  generic (
    -- Data width in bits for this transfer path.
    XLEN : positive := 64;
    PLEN : positive := 64
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk         : in    std_logic;
    hreset_n     : in    std_logic;
    cmd_valid    : in    std_logic;
    cmd_write    : in    std_logic;
    cmd_addr     : in    std_logic_vector(PLEN - 1 downto 0);
    cmd_wdata    : in    std_logic_vector(XLEN - 1 downto 0);
    cmd_strb     : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    cmd_ready    : out   std_logic;
    result_valid : out   std_logic;
    result_rdata : out   std_logic_vector(XLEN - 1 downto 0);
    result_error : out   std_logic;
    result_ready : in    std_logic;
    -- BackBone request.
    req_valid : out   std_logic;
    req_ready : in    std_logic;
    req_write : out   std_logic;
    req_addr  : out   std_logic_vector(PLEN - 1 downto 0);
    req_wdata : out   std_logic_vector(XLEN - 1 downto 0);
    req_strb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    -- BackBone response.
    rsp_valid : in    std_logic;
    rsp_ready : out   std_logic;
    rsp_rdata : in    std_logic_vector(XLEN - 1 downto 0);
    rsp_error : in    std_logic
  );
end entity peripheral_bfm_master_bb;

-- The command source can change its inputs immediately after acceptance.
architecture rtl of peripheral_bfm_master_bb is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Keep the bus idle until reset releases and a command is captured.

  type state_t is (STATE_IDLE, STATE_ISSUE, STATE_RECEIVE_DATA, STATE_PRESENT_RESULT);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Retain the current phase until its handshake completes.
  signal state : state_t;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  cmd_ready    <= '1' when hreset_n = '1' and state = STATE_IDLE else '0';
  result_valid <= '1' when hreset_n = '1' and state = STATE_PRESENT_RESULT else '0';
  req_valid    <= '1' when hreset_n = '1' and state = STATE_ISSUE else '0';
  rsp_ready    <= '1' when hreset_n = '1' and state = STATE_RECEIVE_DATA else '0';

  -- Preserve the request across wait states and the result across stalls.
  p_control : process (hclk)
  begin
    if rising_edge(hclk) then
      if hreset_n = '0' then
        state        <= STATE_IDLE;
        req_write    <= '0';
        req_addr     <= (others => '0');
        req_wdata    <= (others => '0');
        req_strb     <= (others => '0');
        result_rdata <= (others => '0');
        result_error <= '0';
      else
        case state is
          when STATE_IDLE =>
            if cmd_valid = '1' then
              req_write <= cmd_write;
              req_addr  <= cmd_addr;
              req_wdata <= cmd_wdata;
              req_strb  <= cmd_strb;
              state     <= STATE_ISSUE;
            end if;
          when STATE_ISSUE =>
            if req_ready = '1' then
              state <= STATE_RECEIVE_DATA;
            end if;
          when STATE_RECEIVE_DATA =>
            if rsp_valid = '1' then
              result_rdata <= rsp_rdata;
              result_error <= rsp_error;
              state        <= STATE_PRESENT_RESULT;
            end if;
          when STATE_PRESENT_RESULT =>
            if result_ready = '1' then
              state <= STATE_IDLE;
            end if;
        end case;
      end if;
    end if;
  end process p_control;

end architecture rtl;
