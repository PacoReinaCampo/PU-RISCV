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
--              Bus interface unit                                            --
--              BackBone interface                                            --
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
  use work.peripheral_biu_vhdl_pkg.all;

-- Translate processor BIU requests to BackBone Extended transfers and return completion status.

entity pu_riscv_biu2bb is
  generic (
    -- Processor word width in bits.
    XLEN : integer := 64;
    PLEN : integer := 64
  );
  port (
    -- Active-low reset for the bus interface.
    hresetn : in std_logic;
    -- Clock for the processor and memory links.
    hclk : in std_logic;

    -- BB-Extended Bus
    req_valid : out std_logic;
    req_addr  : out std_logic_vector(PLEN - 1 downto 0);
    rsp_rdata : in  std_logic_vector(XLEN - 1 downto 0);
    req_wdata : out std_logic_vector(XLEN - 1 downto 0);
    req_write : out std_logic;
    rsp_ready : out std_logic;
    req_strb  : out std_logic_vector(XLEN / 8 - 1 downto 0);
    rsp_valid : in  std_logic;
    req_ready : in  std_logic;
    rsp_error : in  std_logic;

    -- BIU Bus (Core ports)
    biu_stb_i : in std_logic;                           -- strobe
    biu_stb_ack_o : out std_logic;                      -- strobe acknowledge; can send new strobe
    biu_d_ack_o : out std_logic;                        -- data acknowledge (send new biu_d_i); for pipelined buses
    biu_adri_i : in  std_logic_vector(PLEN - 1 downto 0);
    biu_adro_o : out std_logic_vector(PLEN - 1 downto 0);
    biu_size_i : in  std_logic_vector(2 downto 0);      -- transfer size
    biu_type_i : in std_logic_vector(2 downto 0);       -- burst type
    biu_prot_i : in std_logic_vector(2 downto 0);       -- protection
    -- Bus transfer attributes.
    biu_lock_i : in  std_logic;
    biu_we_i   : in  std_logic;
    biu_d_i    : in  std_logic_vector(XLEN - 1 downto 0);
    biu_q_o    : out std_logic_vector(XLEN - 1 downto 0);
    biu_ack_o  : out std_logic;                         -- transfer acknowledge
    biu_err_o : out std_logic                           -- transfer error
  );
end entity pu_riscv_biu2bb;

-- Implement the bus handshake and retain the transfer state across wait cycles.

architecture rtl of pu_riscv_biu2bb is

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- BBE-1.0 uses a synchronous reset, derived from the core's HRESETn.
  -- The target sees an aligned address. The BIU retains the byte offset.
  signal reset : std_logic;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Byte lanes per processor word.
  constant LANES : positive := XLEN / 8;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Control states for this transaction.
  type state_t is (IDLE, SEND_REQUEST, WAIT_RESPONSE, REJECT_REQUEST);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Current transfer phase and captured request fields.
  signal state   : state_t;
  signal address : unsigned(PLEN - 1 downto 0);

  -- Low address bits allowed to change in a wrapping burst.
  signal wrap_mask : unsigned(PLEN - 1 downto 0);
  signal size      : natural range 0 to 7;
  signal remaining : natural range 0 to 15;
  signal mask      : unsigned(LANES - 1 downto 0);
  signal complete  : std_logic;

  -- Each BIU burst is decomposed into independent BB-Extended transfers.

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Decode the burst length for this interface.
  function extra_beats (
    -- Encoded BIU burst type.
    kind : std_logic_vector(2 downto 0)
  ) return natural is
  begin
    case kind is
      when WRAP4 | INCR4 => return 3;
      when WRAP8 | INCR8 => return 7;
      when WRAP16 | INCR16 => return 15;
      when others => return 0;
    end case;
  end function;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  reset         <= not hresetn;
  req_valid     <= not reset when state = SEND_REQUEST else '0';
  rsp_ready     <= not reset when state = WAIT_RESPONSE else '0';
  req_addr      <= std_logic_vector(address and not to_unsigned(LANES - 1, PLEN));
  mask          <= not shift_left(to_unsigned(2 ** LANES - 1, LANES), to_integer(shift_left(to_unsigned(1, 8), size)));
  req_strb      <= std_logic_vector(shift_left(mask, to_integer(address mod LANES))) when req_write = '1' else (others => '0');
  complete      <= rsp_ready and rsp_valid;
  biu_adro_o    <= std_logic_vector(address);
  biu_q_o       <= rsp_rdata;
  biu_stb_ack_o <= hresetn and biu_stb_i when state = IDLE else '0';
  biu_ack_o     <= complete and not rsp_error;
  biu_err_o     <= not reset when state = REJECT_REQUEST else complete and rsp_error;
  biu_d_ack_o   <= biu_ack_o and req_write when remaining /= 0 else '0';

  -- Issue one request per beat and wait for its response before advancing.
  p_bb_transfer : process (hclk)

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Requested byte count.
    variable bytes_requested : positive range 1 to 128;

  begin
    if rising_edge(hclk) then
      if reset = '1' then
        state     <= IDLE;
        address   <= (others => '0');
        req_write <= '0';
        req_wdata <= (others => '0');
        size      <= 0;
        remaining <= 0;
        wrap_mask <= (others => '0');
      else
        case state is
          when IDLE =>
            if biu_stb_i = '1' then
              bytes_requested := to_integer(shift_left(to_unsigned(1, 8), to_integer(unsigned(biu_size_i))));
              address         <= unsigned(biu_adri_i);
              req_write       <= biu_we_i;
              req_wdata       <= biu_d_i;
              size            <= to_integer(unsigned(biu_size_i));
              remaining       <= extra_beats(biu_type_i);
              if biu_type_i(0) = '1' then
                wrap_mask <= (others => '1');
              else
                wrap_mask <= to_unsigned((extra_beats(biu_type_i) + 1) * bytes_requested - 1, PLEN);
              end if;
              if biu_lock_i = '1' or bytes_requested > LANES or
              (unsigned(biu_adri_i) and to_unsigned(bytes_requested - 1, PLEN)) /= 0 then
                state <= REJECT_REQUEST;
              else
                state <= SEND_REQUEST;
              end if;
            end if;
          when SEND_REQUEST =>
            if req_ready = '1' then
              state <= WAIT_RESPONSE;
            end if;
          when WAIT_RESPONSE =>
            if rsp_valid = '1' then
              if rsp_error = '1' or remaining = 0 then
                state <= IDLE;
              else
                remaining <= remaining - 1;
                address   <= (address and not wrap_mask) or ((address + to_integer(shift_left(to_unsigned(1, 8), size))) and wrap_mask);
                if req_write = '1' then
                  req_wdata <= biu_d_i;
                end if;
                state <= SEND_REQUEST;
              end if;
            end if;
          when REJECT_REQUEST =>
            state <= IDLE;
        end case;
      end if;
    end if;
  end process p_bb_transfer;

end architecture rtl;
