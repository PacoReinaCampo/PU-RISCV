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
--              AMBA4 APB Bus Interface                                       --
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

-- Single outstanding command initiator.
entity peripheral_bfm_master_apb4 is
  generic (
    -- Widths in bits.
    XLEN : positive := 64;
    PLEN : positive := 64
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk     : in    std_logic;
    hreset_n : in    std_logic;
    -- Hold the request or response until both valid and ready are asserted.
    cmd_valid    : in    std_logic;
    cmd_ready    : out   std_logic;
    cmd_addr     : in    std_logic_vector(PLEN - 1 downto 0);
    cmd_write    : in    std_logic;
    cmd_wdata    : in    std_logic_vector(XLEN - 1 downto 0);
    cmd_strb     : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    result_valid : out   std_logic;
    result_ready : in    std_logic;
    result_rdata : out   std_logic_vector(XLEN - 1 downto 0);
    result_error : out   std_logic;
    -- APB4 selection and control.
    psel    : out   std_logic;
    penable : out   std_logic;
    pwrite  : out   std_logic;
    pprot   : out   std_logic_vector(3 - 1 downto 0);
    -- APB4 address, write data and byte strobes.
    paddr  : out   std_logic_vector(PLEN - 1 downto 0);
    pwdata : out   std_logic_vector(XLEN - 1 downto 0);
    pstrb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    -- APB4 read data and response.
    prdata  : in    std_logic_vector(XLEN - 1 downto 0);
    pready  : in    std_logic;
    pslverr : in    std_logic
  );
end entity peripheral_bfm_master_apb4;

-- Single outstanding command initiator.
architecture rtl of peripheral_bfm_master_apb4 is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- One transaction occupies the initiator through result acceptance.

  type state_t is (STATE_IDLE, STATE_SETUP_PHASE, STATE_ACCESS_PHASE, STATE_RESPONSE);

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
  -- Peripheral access is unprivileged data. PSEL remains asserted during wait states.
  pprot   <= "000";
  psel    <= '1' when state = STATE_SETUP_PHASE or state = STATE_ACCESS_PHASE else '0';
  penable <= '1' when state = STATE_ACCESS_PHASE else '0';

  cmd_ready    <= '1' when hreset_n = '1' and state = STATE_IDLE else '0';
  result_valid <= '1' when state = STATE_RESPONSE else '0';

  -- Capture payload once, then retain it through waits and result backpressure.
  p_transfer : process (hclk, hreset_n)
  begin
    if hreset_n = '0' then
      state        <= STATE_IDLE;
      result_error <= '0';
      result_rdata <= (others => '0');
      paddr        <= (others => '0');
      pwrite       <= '0';
      pwdata       <= (others => '0');
      pstrb        <= (others => '0');
    elsif rising_edge(hclk) then
      case state is
        when STATE_IDLE =>
          if cmd_valid = '1' then
            paddr  <= cmd_addr;
            pwrite <= cmd_write;
            pwdata <= cmd_wdata;
            pstrb  <= cmd_strb when cmd_write = '1' else (others => '0');
            state  <= STATE_SETUP_PHASE;
          end if;
        when STATE_SETUP_PHASE =>
          state <= STATE_ACCESS_PHASE;
        when STATE_ACCESS_PHASE =>
          if pready = '1' then
            result_error <= pslverr;
            if pwrite = '1' or pslverr = '1' then
              result_rdata <= (others => '0');
            else
              result_rdata <= prdata;
            end if;
            state <= STATE_RESPONSE;
          end if;
        when STATE_RESPONSE =>
          if result_ready = '1' then
            state <= STATE_IDLE;
          end if;
      end case;
    end if;
  end process p_transfer;

end architecture rtl;
