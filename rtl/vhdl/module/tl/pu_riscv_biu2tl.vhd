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
--              TileLink interface                                            --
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
--   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Translate processor BIU requests to TileLink UL transfers and return completion status.

entity pu_riscv_biu2tl is
  generic (
    -- Processor word width in bits.
    XLEN : integer := 64;
    PLEN : integer := 64;
    -- Transaction identifier width in bits.
    AXI_ID_WIDTH   : integer := 10;
    AXI_ADDR_WIDTH : integer := 64;
    AXI_DATA_WIDTH : integer := 64;
    AXI_STRB_WIDTH : integer := 10;
    AXI_USER_WIDTH : integer := 10;
    AHB_ADDR_WIDTH : integer := 64;
    AHB_DATA_WIDTH : integer := 64
  );
  port (
    -- Active-low reset for the bus interface.
    hresetn : in std_logic;
    -- Clock for the processor and memory links.
    hclk : in std_logic;

    -- TL-UL with a single outstanding source on this link.
    tl_a_valid   : out std_logic;
    tl_a_ready   : in  std_logic;
    tl_a_opcode  : out std_logic_vector(2 downto 0);
    tl_a_param   : out std_logic_vector(2 downto 0);
    tl_a_size    : out std_logic_vector(2 downto 0);
    tl_a_source  : out std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    tl_a_address : out std_logic_vector(PLEN - 1 downto 0);
    tl_a_mask    : out std_logic_vector(XLEN / 8 - 1 downto 0);
    tl_a_data    : out std_logic_vector(XLEN - 1 downto 0);
    tl_a_corrupt : out std_logic;
    tl_d_valid   : in  std_logic;
    tl_d_ready   : out std_logic;
    tl_d_opcode  : in  std_logic_vector(2 downto 0);
    tl_d_param   : in  std_logic_vector(1 downto 0);
    tl_d_size    : in  std_logic_vector(2 downto 0);
    tl_d_source  : in  std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    tl_d_sink    : in  std_logic;
    tl_d_denied  : in  std_logic;
    tl_d_data    : in  std_logic_vector(XLEN - 1 downto 0);
    tl_d_corrupt : in  std_logic;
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
end entity pu_riscv_biu2tl;

-- Implement the bus handshake and retain the transfer state across wait cycles.

architecture rtl of pu_riscv_biu2tl is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Byte lanes per processor word.
  constant LANES : positive := XLEN / 8;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Control states for this transaction.
  type state_t is (STATE_IDLE, STATE_REQUEST, STATE_RESPONSE, STATE_REJECT_ACCESS);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Current transfer phase and captured request fields.
  signal state : state_t;

  -- Number of additional beats in the BIU burst.
  signal beats_left : natural range 0 to 15;

  -- Low address bits allowed to change in a wrapping burst.
  signal wrap_mask : unsigned(PLEN - 1 downto 0);
  signal address   : unsigned(PLEN - 1 downto 0);
  signal data      : std_logic_vector(XLEN - 1 downto 0);
  signal size      : std_logic_vector(2 downto 0);
  signal writing   : std_logic;
  signal failed    : std_logic;
  signal done      : std_logic;
  signal byte_mask : unsigned(LANES - 1 downto 0);

  -- Convert the encoded transfer size to a byte count.

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Convert the encoded size into a byte count.
  function byte_count (
    -- Logarithm of the transfer size in bytes.
    encoded : std_logic_vector(2 downto 0)
  ) return positive is
  begin
    return to_integer(shift_left(to_unsigned(1, 8), to_integer(unsigned(encoded))));
  end function;

  -- Split each BIU burst into naturally aligned single-beat messages.

  -- Decode the burst length for this interface.
  function burst_length (
    -- Encoded BIU burst type.
    kind : std_logic_vector(2 downto 0)
  ) return positive is
  begin
    case kind(2 downto 1) is
      when "01" => return 4;
      when "10" => return 8;
      when "11" => return 16;
      when others => return 1;
    end case;
  end function;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  tl_a_valid   <= '1' when state = STATE_REQUEST else '0';
  tl_a_opcode  <= "000" when writing = '1' else "100";
  tl_a_param   <= (others => '0');
  tl_a_size    <= size;
  tl_a_source  <= (others => '0');
  tl_a_address <= std_logic_vector(address);
  byte_mask    <= shift_left(to_unsigned(1, LANES), byte_count(size)) - 1 when state = STATE_REQUEST else (others => '0');
  tl_a_mask    <= std_logic_vector(shift_left(byte_mask, to_integer(address mod LANES))) when state = STATE_REQUEST else (others => '0');
  tl_a_data    <= data;
  tl_a_corrupt <= '0';
  tl_d_ready   <= '1' when state = STATE_RESPONSE else '0';

  -- Accept a single matching AccessAck or AccessAckData per request.
  done          <= tl_d_ready and tl_d_valid;
  failed        <= '1' when tl_d_denied = '1' or tl_d_corrupt = '1' or
                     tl_d_source /= (tl_d_source'range => '0') or tl_d_size /= size or
                     tl_d_param /= "00" or tl_d_opcode /= ("00" & not writing) else '0';
  biu_adro_o    <= std_logic_vector(address);
  biu_q_o       <= tl_d_data;
  biu_stb_ack_o <= hresetn and biu_stb_i when state = STATE_IDLE else '0';
  biu_ack_o     <= done and not failed;
  biu_err_o     <= '1' when state = STATE_REJECT_ACCESS else done and failed;
  biu_d_ack_o   <= biu_ack_o and writing when beats_left /= 0 else '0';

  -- Hold the active beat until the bus returns its response.
  p_transfer : process (hclk, hresetn)

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Transfer length in bytes.
    variable bytes     : positive;
    variable increment : unsigned(PLEN - 1 downto 0);

  begin
    if hresetn = '0' then
      state      <= STATE_IDLE;
      beats_left <= 0;
      wrap_mask  <= (others => '0');
      address    <= (others => '0');
      data       <= (others => '0');
      size       <= (others => '0');
      writing    <= '0';
    elsif rising_edge(hclk) then
      case state is
        when STATE_IDLE =>
          if biu_stb_i = '1' then
            address <= unsigned(biu_adri_i);
            if biu_we_i = '1' then
              data <= biu_d_i;
            else
              data <= (others => '0');
            end if;
            size       <= biu_size_i;
            writing    <= biu_we_i;
            bytes      := byte_count(biu_size_i);
            beats_left <= burst_length(biu_type_i) - 1;
            if biu_type_i(0) = '1' then
              wrap_mask <= (others => '1');
            else
              wrap_mask <= to_unsigned(burst_length(biu_type_i) * bytes - 1, PLEN);
            end if;
            if biu_lock_i = '1' or bytes > LANES or (unsigned(biu_adri_i) and to_unsigned(bytes - 1, PLEN)) /= 0 then
              state <= STATE_REJECT_ACCESS;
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
            if failed = '1' or beats_left = 0 then
              state <= STATE_IDLE;
            else
              beats_left <= beats_left - 1;
              increment  := shift_left(to_unsigned(1, PLEN), to_integer(unsigned(size)));
              address    <= (address and not wrap_mask) or ((address + increment) and wrap_mask);
              if writing = '1' then
                data <= biu_d_i;
              end if;
              state <= STATE_REQUEST;
            end if;
          end if;
        when STATE_REJECT_ACCESS =>
          state <= STATE_IDLE;
      end case;
    end if;
  end process p_transfer;

end architecture rtl;
