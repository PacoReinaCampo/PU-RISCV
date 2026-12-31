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
--              WishBone B4 Bus Interface                                     --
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
  use ieee.math_real.all;
  use work.peripheral_wb_vhdl_pkg.all;
  use work.peripheral_biu_vhdl_pkg.all;
  use work.vhdl_pkg.all;

-- Translate processor BIU requests to Wishbone Classic transfers and return completion status.

entity pu_riscv_biu2wb is
  generic (
    -- Processor word width in bits.
    XLEN : integer := 64;
    PLEN : integer := 64
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk    : in    std_logic;
    hresetn : in    std_logic;

    -- WishBone control and address.
    wb_cyc_o : out   std_logic;
    wb_stb_o : out   std_logic;
    wb_we_o  : out   std_logic;
    wb_adr_o : out   std_logic_vector(PLEN - 1 downto 0);
    wb_sel_o : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    wb_cti_o : out   std_logic_vector(2 downto 0);
    wb_bte_o : out   std_logic_vector(1 downto 0);
    -- WishBone data.
    wb_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
    wb_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
    -- WishBone termination and flow control.
    wb_ack_i : in    std_logic;
    wb_err_i : in    std_logic;
    wb_rty_i : in    std_logic_vector(2 downto 0);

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
end entity pu_riscv_biu2wb;

-- Implement the bus handshake and retain the transfer state across wait cycles.

architecture rtl of pu_riscv_biu2wb is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Byte lanes per processor word.
  constant LANES  : positive := XLEN / 8;
  constant OFFSET : positive := natural(log2(real(LANES)));

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Control states for this transaction.

  type state_t is (IDLE, TRANSFER, GAP, REJECT_REQUEST);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Current transfer phase and captured request fields.
  signal state : state_t;

  -- Match the asynchronous reset value before the first lane decode.
  signal address : unsigned(PLEN - 1 downto 0) := (others => '0');

  -- Low address bits allowed to change in a wrapping burst.
  signal wrap_mask : unsigned(PLEN - 1 downto 0);
  signal size      : natural range 0 to 7;
  signal remaining : natural range 0 to 15;
  signal writing   : std_logic;
  signal active    : std_logic;
  signal retry     : std_logic;
  signal complete  : std_logic;
  signal lane_mask : unsigned(LANES - 1 downto 0);

  -- Expand fixed BIU bursts into independent Classic transfers.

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
  -- Byte addresses and little-endian lanes. The existing retry vector is
  -- treated as a single retry indication if any bit is high.
  active        <= '1' when state = TRANSFER else '0';
  retry         <= '0' when wb_rty_i = "000" else '1';
  complete      <= active and wb_ack_i and not wb_err_i and not retry;
  lane_mask     <= not shift_left(to_unsigned(2 ** LANES - 1, LANES), to_integer(shift_left(to_unsigned(1, 8), size)));
  wb_sel_o      <= std_logic_vector(shift_left(lane_mask, to_integer(address(OFFSET - 1 downto 0))));
  wb_adr_o      <= std_logic_vector(address);
  wb_we_o       <= writing;
  wb_cyc_o      <= active;
  wb_stb_o      <= active;
  wb_cti_o      <= WB_CTI_CLASSIC;
  wb_bte_o      <= WB_BTE_LINEAR;
  biu_stb_ack_o <= hresetn and biu_stb_i when state = IDLE else '0';
  biu_adro_o    <= std_logic_vector(address);
  biu_q_o       <= wb_dat_i;
  biu_ack_o     <= complete;
  biu_err_o     <= '1' when state = REJECT_REQUEST else active and wb_err_i;
  biu_d_ack_o   <= complete and writing when remaining /= 0 else '0';

  -- Hold all request fields through waits. Retry inserts a full idle cycle
  -- and replays the same beat without acknowledging the BIU.
  p_wishbone_cycle : process (hclk, hresetn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Size of the selected transfer.
    variable transfer_size  : natural range 0 to 7;
    variable extra          : natural range 0 to 15;
    variable transfer_bytes : unsigned(PLEN - 1 downto 0);
  begin
    if hresetn = '0' then
      state     <= IDLE;
      address   <= (others => '0');
      wb_dat_o  <= (others => '0');
      writing   <= '0';
      size      <= 0;
      remaining <= 0;
      wrap_mask <= (others => '0');
    elsif rising_edge(hclk) then
      case state is
        when IDLE =>
          if biu_stb_i = '1' then
            transfer_size  := to_integer(unsigned(biu_size_i));
            transfer_bytes := shift_left(to_unsigned(1, PLEN), transfer_size);
            extra          := extra_beats(biu_type_i);
            address        <= unsigned(biu_adri_i);
            wb_dat_o       <= biu_d_i;
            writing        <= biu_we_i;
            size           <= transfer_size;
            remaining      <= extra;
            if biu_type_i(0) = '1' then
              wrap_mask <= (others => '1');
            else
              wrap_mask <= shift_left(to_unsigned(extra + 1, PLEN), transfer_size) - 1;
            end if;
            if biu_lock_i = '1' or transfer_size > OFFSET or
               (unsigned(biu_adri_i) and (transfer_bytes - 1)) /= 0 then
              state <= REJECT_REQUEST;
            else
              state <= TRANSFER;
            end if;
          end if;
        when TRANSFER =>
          if wb_err_i = '1' then
            state <= IDLE;
          elsif retry = '1' then
            state <= GAP;
          elsif wb_ack_i = '1' then
            if remaining = 0 then
              state <= IDLE;
            else
              remaining <= remaining - 1;
              address   <= (address and not wrap_mask) or
                         ((address + shift_left(to_unsigned(1, PLEN), size)) and wrap_mask);
              if writing = '1' then
                wb_dat_o <= biu_d_i;
              end if;
              state <= GAP;
            end if;
          end if;
        when GAP => state <= TRANSFER;
        when REJECT_REQUEST => state <= IDLE;
      end case;
    end if;
  end process p_wishbone_cycle;

end architecture rtl;
