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
--              AMBA4 APB Bus Interface                                       --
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

-- Translate processor BIU requests to APB4 transfers and return completion status.

entity pu_riscv_biu2apb4 is
  generic (
    -- Processor word width in bits.
    XLEN : integer := 64;
    PLEN : integer := 64
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk    : in    std_logic;
    hresetn : in    std_logic;

    -- APB4 selection and control.
    psel    : out   std_logic;
    penable : out   std_logic;
    pwrite  : out   std_logic;
    pprot   : out   std_logic_vector(2 downto 0);
    -- APB4 address, write data and byte strobes.
    paddr  : out   std_logic_vector(PLEN - 1 downto 0);
    pwdata : out   std_logic_vector(XLEN - 1 downto 0);
    pstrb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    -- APB4 read data and response.
    prdata  : in    std_logic_vector(XLEN - 1 downto 0);
    pready  : in    std_logic;
    pslverr : in    std_logic;

    -- BIU Bus (Core ports)
    biu_stb_i     : in    std_logic;                    -- strobe
    biu_stb_ack_o : out   std_logic;                    -- strobe acknowledge; can send new strobe
    biu_d_ack_o   : out   std_logic;                    -- data acknowledge (send new biu_d_i); for pipelined buses
    biu_adri_i    : in    std_logic_vector(PLEN - 1 downto 0);
    biu_adro_o    : out   std_logic_vector(PLEN - 1 downto 0);
    biu_size_i    : in    std_logic_vector(2 downto 0); -- transfer size
    biu_type_i    : in    std_logic_vector(2 downto 0); -- burst type
    biu_prot_i    : in    std_logic_vector(2 downto 0); -- protection
    -- Bus transfer attributes.
    biu_lock_i : in    std_logic;
    biu_we_i   : in    std_logic;
    biu_d_i    : in    std_logic_vector(XLEN - 1 downto 0);
    biu_q_o    : out   std_logic_vector(XLEN - 1 downto 0);
    biu_ack_o  : out   std_logic; -- transfer acknowledge
    biu_err_o  : out   std_logic  -- transfer error
  );
end entity pu_riscv_biu2apb4;

-- Implement the bus handshake and retain the transfer state across wait cycles.

architecture rtl of pu_riscv_biu2apb4 is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- hclk and hresetn drive both interfaces. RV64 uses the extended data path.
  constant LANES : positive := XLEN / 8;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Control states for this transaction.

  type state_t is (IDLE, SETUP, ACCESS_PHASE, REJECT_REQUEST);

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

  -- Each BIU burst is decomposed into independent APB transfers.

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
  psel          <= '1' when state = SETUP or state = ACCESS_PHASE else '0';
  penable       <= '1' when state = ACCESS_PHASE else '0';
  paddr         <= std_logic_vector(address and not to_unsigned(LANES - 1, PLEN));
  mask          <= not shift_left(to_unsigned(2 ** LANES - 1, LANES), to_integer(shift_left(to_unsigned(1, 8), size)));
  pstrb         <= std_logic_vector(shift_left(mask, to_integer(address mod LANES))) when pwrite = '1' else (others => '0');
  complete      <= penable and pready;
  biu_adro_o    <= std_logic_vector(address);
  biu_q_o       <= prdata;
  biu_stb_ack_o <= hresetn and biu_stb_i when state = IDLE else '0';
  biu_ack_o     <= complete and not pslverr;
  biu_err_o     <= '1' when state = REJECT_REQUEST else complete and pslverr;
  biu_d_ack_o   <= biu_ack_o and pwrite when remaining /= 0 else '0';

  -- Latch all request fields before SETUP and hold them during wait cycles.
  p_apb_transfer : process (hclk, hresetn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Requested byte count.
    variable bytes_requested : positive range 1 to 128;
  begin
    if hresetn = '0' then
      state     <= IDLE;
      address   <= (others => '0');
      pwrite    <= '0';
      pwdata    <= (others => '0');
      pprot     <= (others => '0');
      size      <= 0;
      remaining <= 0;
      wrap_mask <= (others => '0');
    elsif rising_edge(hclk) then
      case state is
        when IDLE =>
          if biu_stb_i = '1' then
            bytes_requested := to_integer(shift_left(to_unsigned(1, 8), to_integer(unsigned(biu_size_i))));
            address         <= unsigned(biu_adri_i);
            pwrite          <= biu_we_i;
            pwdata          <= biu_d_i;
            -- Instruction, secure, privileged. Cacheability has no APB field.
            pprot     <= (not biu_prot_i(0)) & '0' & biu_prot_i(1);
            size      <= to_integer(unsigned(biu_size_i));
            remaining <= extra_beats(biu_type_i);
            if biu_type_i(0) = '1' then
              wrap_mask <= (others => '1');
            else
              wrap_mask <= to_unsigned((extra_beats(biu_type_i) + 1) * bytes_requested - 1, PLEN);
            end if;
            if biu_lock_i = '1' or bytes_requested > LANES or
              (unsigned(biu_adri_i) and to_unsigned(bytes_requested - 1, PLEN)) /= 0 then
              state <= REJECT_REQUEST;
            else
              state <= SETUP;
            end if;
          end if;
        when SETUP =>
          state <= ACCESS_PHASE;
        when ACCESS_PHASE =>
          if pready = '1' then
            if pslverr = '1' or remaining = 0 then
              state <= IDLE;
            else
              remaining <= remaining - 1;
              address   <= (address and not wrap_mask) or ((address + to_integer(shift_left(to_unsigned(1, 8), size))) and wrap_mask);
              if pwrite = '1' then
                pwdata <= biu_d_i;
              end if;
              state <= SETUP;
            end if;
          end if;
        when REJECT_REQUEST =>
          state <= IDLE;
      end case;
    end if;
  end process p_apb_transfer;

end architecture rtl;
