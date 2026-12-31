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
--              AMBA4 AXI4 Bus Interface                                      --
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
  use work.peripheral_biu_vhdl_pkg.all;

-- Translate processor BIU requests to AXI4 transfers and return completion status.

entity pu_riscv_biu2axi4 is
  generic (
    -- Processor word width in bits.
    XLEN : integer := 64;
    PLEN : integer := 64;
    -- Transaction identifier width in bits.
    AXI_ID_WIDTH   : integer := 10;
    AXI_ADDR_WIDTH : integer := PLEN;
    AXI_DATA_WIDTH : integer := XLEN;
    AXI_STRB_WIDTH : integer := AXI_DATA_WIDTH / 8;
    AXI_USER_WIDTH : integer := 10;
    AHB_ADDR_WIDTH : integer := 64;
    AHB_DATA_WIDTH : integer := 64
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk    : in    std_logic;
    hresetn : in    std_logic;

    -- AXI4 write address.
    axi4_aw_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_aw_addr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi4_aw_len    : out   std_logic_vector(7 downto 0);
    axi4_aw_size   : out   std_logic_vector(2 downto 0);
    axi4_aw_burst  : out   std_logic_vector(1 downto 0);
    axi4_aw_lock   : out   std_logic;
    axi4_aw_cache  : out   std_logic_vector(3 downto 0);
    axi4_aw_prot   : out   std_logic_vector(2 downto 0);
    axi4_aw_qos    : out   std_logic_vector(3 downto 0);
    axi4_aw_region : out   std_logic_vector(3 downto 0);
    axi4_aw_user   : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_aw_valid  : out   std_logic;
    axi4_aw_ready  : in    std_logic;
    -- AXI4 write data.
    axi4_w_data  : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi4_w_strb  : out   std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
    axi4_w_last  : out   std_logic;
    axi4_w_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_w_valid : out   std_logic;
    axi4_w_ready : in    std_logic;
    -- AXI4 write response.
    axi4_b_id    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_b_resp  : in    std_logic_vector(1 downto 0);
    axi4_b_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_b_valid : in    std_logic;
    axi4_b_ready : out   std_logic;
    -- AXI4 read address.
    axi4_ar_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_ar_addr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi4_ar_len    : out   std_logic_vector(7 downto 0);
    axi4_ar_size   : out   std_logic_vector(2 downto 0);
    axi4_ar_burst  : out   std_logic_vector(1 downto 0);
    axi4_ar_lock   : out   std_logic;
    axi4_ar_cache  : out   std_logic_vector(3 downto 0);
    axi4_ar_prot   : out   std_logic_vector(2 downto 0);
    axi4_ar_qos    : out   std_logic_vector(3 downto 0);
    axi4_ar_region : out   std_logic_vector(3 downto 0);
    axi4_ar_user   : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ar_valid  : out   std_logic;
    axi4_ar_ready  : in    std_logic;
    -- AXI4 read data.
    axi4_r_id    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_r_data  : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi4_r_resp  : in    std_logic_vector(1 downto 0);
    axi4_r_last  : in    std_logic;
    axi4_r_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_r_valid : in    std_logic;
    axi4_r_ready : out   std_logic;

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
end entity pu_riscv_biu2axi4;

-- Implement the bus handshake and retain the transfer state across wait cycles.

architecture rtl of pu_riscv_biu2axi4 is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Split BIU bursts into one outstanding AXI transfer per cache word.
  constant AXI_BYTES : positive := AXI_DATA_WIDTH / 8;
  constant CPU_BYTES : positive := XLEN / 8;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Determine the encoded number of additional beats.
  function burst_length_minus_one (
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

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Track the outstanding BIU request until its response.
  signal busy      : std_logic;
  signal writing   : std_logic;
  signal remaining : natural range 0 to 15;

  -- Low address bits allowed to change in a wrapping burst.
  signal wrap_mask  : unsigned(PLEN - 1 downto 0);
  signal size_q     : std_logic_vector(2 downto 0);
  signal prot_q     : std_logic_vector(2 downto 0);
  signal write_data : std_logic_vector(XLEN - 1 downto 0);
  signal response   : std_logic;
  signal failed     : std_logic;
  signal lane       : natural range 0 to AXI_BYTES - 1;
  signal word_lane  : natural range 0 to AXI_BYTES - 1;
  signal enables    : unsigned(AXI_BYTES - 1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  lane      <= to_integer(unsigned(biu_adro_o(6 downto 0))) mod AXI_BYTES when busy = '1' else 0;
  word_lane <= (lane / CPU_BYTES) * CPU_BYTES;
  enables   <= shift_left(to_unsigned(1, AXI_BYTES), to_integer(shift_left(to_unsigned(1, 8), to_integer(unsigned(size_q))))) - 1
               when busy = '1' else (others => '0');

  response <= (axi4_r_ready and axi4_r_valid) or (axi4_b_ready and axi4_b_valid);
  failed   <= axi4_b_resp(1) or (or axi4_b_id) when writing = '1' else
              axi4_r_resp(1) or (or axi4_r_id) or not axi4_r_last;

  biu_stb_ack_o <= hresetn and not busy and biu_stb_i;
  biu_err_o     <= response and failed;
  biu_ack_o     <= response and not failed;
  biu_d_ack_o   <= biu_ack_o and writing;
  biu_q_o       <= std_logic_vector(resize(shift_right(unsigned(axi4_r_data), word_lane * 8), XLEN));

  axi4_aw_id     <= (others => '0');
  axi4_aw_addr   <= std_logic_vector(resize(unsigned(biu_adro_o), AXI_ADDR_WIDTH));
  axi4_aw_len    <= (others => '0');
  axi4_aw_size   <= size_q;
  axi4_aw_burst  <= "01";
  axi4_aw_cache  <= "1111" when prot_q(2) = '1' else "0000";
  axi4_aw_prot   <= not prot_q(0) & '0' & prot_q(1);
  axi4_aw_qos    <= (others => '0');
  axi4_aw_region <= (others => '0');
  axi4_aw_user   <= (others => '0');
  axi4_ar_id     <= (others => '0');
  axi4_ar_addr   <= axi4_aw_addr;
  axi4_ar_len    <= (others => '0');
  axi4_ar_size   <= size_q;
  axi4_ar_burst  <= "01";
  axi4_ar_cache  <= axi4_aw_cache;
  axi4_ar_prot   <= axi4_aw_prot;
  axi4_ar_lock   <= axi4_aw_lock;
  axi4_ar_qos    <= (others => '0');
  axi4_ar_region <= (others => '0');
  axi4_ar_user   <= (others => '0');
  axi4_w_data    <= std_logic_vector(shift_left(resize(unsigned(write_data), AXI_DATA_WIDTH), word_lane * 8));
  axi4_w_strb    <= std_logic_vector(resize(shift_left(enables, lane), AXI_STRB_WIDTH));
  axi4_w_last    <= '1';
  axi4_w_user    <= (others => '0');
  axi4_b_ready   <= busy and writing and not axi4_aw_valid and not axi4_w_valid;
  axi4_r_ready   <= busy and not writing and not axi4_ar_valid;

  -- The address and data channels retire independently. Only the response
  -- advances the BIU burst, preserving payloads during arbitrary stalls.
  p_transfer : process (hclk, hresetn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Encoded burst length.
    variable length_i  : natural range 0 to 15;
    variable increment : unsigned(PLEN - 1 downto 0);
  begin
    if hresetn = '0' then
      busy          <= '0';
      writing       <= '0';
      axi4_aw_valid <= '0';
      axi4_ar_valid <= '0';
      axi4_w_valid  <= '0';
      axi4_aw_lock  <= '0';
      biu_adro_o    <= (others => '0');
      remaining     <= 0;
      wrap_mask     <= (others => '0');
      size_q        <= (others => '0');
      prot_q        <= (others => '0');
      write_data    <= (others => '0');
    elsif rising_edge(hclk) then
      if biu_stb_ack_o = '1' then
        busy          <= '1';
        writing       <= biu_we_i;
        axi4_aw_valid <= biu_we_i;
        axi4_w_valid  <= biu_we_i;
        axi4_ar_valid <= not biu_we_i;
        axi4_aw_lock  <= biu_lock_i;
        biu_adro_o    <= biu_adri_i;
        length_i      := burst_length_minus_one(biu_type_i);
        remaining     <= length_i;
        if biu_type_i(0) = '0' and length_i /= 0 then
          wrap_mask <= shift_left(to_unsigned(length_i + 1, PLEN), to_integer(unsigned(biu_size_i))) - 1;
        else
          wrap_mask <= (others => '1');
        end if;
        size_q     <= biu_size_i;
        prot_q     <= biu_prot_i;
        write_data <= biu_d_i;
      elsif response = '1' then
        if failed = '1' or remaining = 0 then
          busy <= '0';
        else
          remaining     <= remaining - 1;
          increment     := shift_left(to_unsigned(1, PLEN), to_integer(unsigned(size_q)));
          biu_adro_o    <= std_logic_vector((unsigned(biu_adro_o) and not wrap_mask) or
                                            ((unsigned(biu_adro_o) + increment) and wrap_mask));
          write_data    <= biu_d_i;
          axi4_aw_valid <= writing;
          axi4_w_valid  <= writing;
          axi4_ar_valid <= not writing;
        end if;
      else
        if axi4_aw_ready = '1' then
          axi4_aw_valid <= '0';
        end if;
        if axi4_w_ready = '1' then
          axi4_w_valid <= '0';
        end if;
        if axi4_ar_ready = '1' then
          axi4_ar_valid <= '0';
        end if;
      end if;
    end if;
  end process p_transfer;

end architecture rtl;
