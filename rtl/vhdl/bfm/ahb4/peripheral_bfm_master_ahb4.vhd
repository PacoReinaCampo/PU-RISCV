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
--              AMBA4 AHB-Lite Bus Interface                                  --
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
entity peripheral_bfm_master_ahb4 is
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
    -- AHB4 address and control.
    haddr  : out   std_logic_vector(PLEN - 1 downto 0);
    htrans : out   std_logic_vector(2 - 1 downto 0);
    hwrite : out   std_logic;
    hsize  : out   std_logic_vector(3 - 1 downto 0);
    hburst : out   std_logic_vector(3 - 1 downto 0);
    hready : in    std_logic;
    -- AHB4 write data.
    hwdata : out   std_logic_vector(XLEN - 1 downto 0);
    -- AHB4 read data and response.
    hrdata : in    std_logic_vector(XLEN - 1 downto 0);
    hresp  : in    std_logic
  );
end entity peripheral_bfm_master_ahb4;

-- Single outstanding command initiator.
architecture rtl of peripheral_bfm_master_ahb4 is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- One transaction occupies the initiator through result acceptance.
  constant LANES    : positive := XLEN / 8;
  constant OFF_BITS : positive := 2 + XLEN / 64;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Track one command from acceptance to result delivery.

  type state_t is (STATE_IDLE, STATE_ADDRESS_PHASE, STATE_DATA_PHASE, STATE_RESPONSE);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Retain the current phase until its handshake completes.
  signal state : state_t;

  -- Registered address and transfer size follow the accepted byte strobes.
  signal transfer_address : std_logic_vector(PLEN - 1 downto 0);
  signal transfer_size    : std_logic_vector(2 downto 0);
  signal legal_command    : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Expected a 32-bit or 64-bit data bus" severity failure;
  -- Encode one naturally aligned contiguous write. Read commands access a full word.
  p_decode_command : process (cmd_addr, cmd_write, cmd_strb)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Byte mask and offset for the candidate transfer.
    variable mask   : std_logic_vector(LANES - 1 downto 0);
    variable offset : std_logic_vector(OFF_BITS - 1 downto 0);
  begin
    offset           := cmd_addr(OFF_BITS - 1 downto 0);
    transfer_address <= cmd_addr;
    transfer_size    <= std_logic_vector(to_unsigned(OFF_BITS, 3));
    legal_command    <= '0';
    if cmd_write = '0' and offset = (offset'range => '0') then
      legal_command <= '1';
    elsif cmd_write = '1' then
      for size in 0 to OFF_BITS loop
        for lane in 0 to LANES - 1 loop
          if lane mod (2 ** size) = 0 then
            mask                                   := (others => '0');
            mask(lane + 2 ** size - 1 downto lane) := (others => '1');
            if cmd_strb = mask and (offset = (offset'range => '0') or
               offset = std_logic_vector(to_unsigned(lane, OFF_BITS))) then
              transfer_address(OFF_BITS - 1 downto 0) <= std_logic_vector(to_unsigned(lane, OFF_BITS));
              transfer_size                           <= std_logic_vector(to_unsigned(size, 3));
              legal_command                           <= '1';
            end if;
          end if;
        end loop;
      end loop;
    end if;
  end process p_decode_command;

  -- Each transaction is a SINGLE transfer with one NONSEQ address phase.
  htrans <= "10" when state = STATE_ADDRESS_PHASE else "00";
  hburst <= "000";

  cmd_ready    <= '1' when hreset_n = '1' and state = STATE_IDLE else '0';
  result_valid <= '1' when state = STATE_RESPONSE else '0';

  -- Capture payload once, then retain it through waits and result backpressure.
  p_transfer : process (hclk, hreset_n)
  begin
    if hreset_n = '0' then
      state        <= STATE_IDLE;
      result_error <= '0';
      result_rdata <= (others => '0');
      haddr        <= (others => '0');
      hwrite       <= '0';
      hwdata       <= (others => '0');
      hsize        <= (others => '0');
    elsif rising_edge(hclk) then
      case state is
        when STATE_IDLE =>
          if cmd_valid = '1' then
            haddr  <= transfer_address;
            hwrite <= cmd_write;
            hwdata <= cmd_wdata;
            hsize  <= transfer_size;
            if legal_command = '1' then
              state <= STATE_ADDRESS_PHASE;
            else
              state        <= STATE_RESPONSE;
              result_error <= '1';
              result_rdata <= (others => '0');
            end if;
          end if;
        when STATE_ADDRESS_PHASE =>
          if hready = '1' then
            state <= STATE_DATA_PHASE;
          end if;
        when STATE_DATA_PHASE =>
          if hready = '1' then
            result_error <= hresp;
            if hwrite = '1' or hresp = '1' then
              result_rdata <= (others => '0');
            else
              result_rdata <= hrdata;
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
