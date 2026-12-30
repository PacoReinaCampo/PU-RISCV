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
--              Bus functional model for the generic slave                    --
--              AMBA4 AXI4 Bus Interface                                      --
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

-- Single-beat AXI memory with independent address and data slots.
entity peripheral_bfm_slave_generic_axi4 is
  generic (
    -- Storage geometry and interface configuration.
    XLEN           : positive := 64;
    PLEN           : positive := 64;
    MEMORY_DEPTH   : positive := 256;
    AXI_ID_WIDTH   : positive := 10;
    AXI_USER_WIDTH : positive := 10
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk     : in    std_logic;
    hreset_n : in    std_logic;
    -- AXI4 write address.
    axi4_aw_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_aw_addr   : in    std_logic_vector(PLEN - 1 downto 0);
    axi4_aw_len    : in    std_logic_vector(7 downto 0);
    axi4_aw_size   : in    std_logic_vector(2 downto 0);
    axi4_aw_burst  : in    std_logic_vector(1 downto 0);
    axi4_aw_lock   : in    std_logic;
    axi4_aw_cache  : in    std_logic_vector(3 downto 0);
    axi4_aw_prot   : in    std_logic_vector(2 downto 0);
    axi4_aw_qos    : in    std_logic_vector(3 downto 0);
    axi4_aw_region : in    std_logic_vector(3 downto 0);
    axi4_aw_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_aw_valid  : in    std_logic;
    axi4_aw_ready  : out   std_logic;
    -- AXI4 write data.
    axi4_w_data  : in    std_logic_vector(XLEN - 1 downto 0);
    axi4_w_strb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    axi4_w_last  : in    std_logic;
    axi4_w_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_w_valid : in    std_logic;
    axi4_w_ready : out   std_logic;
    -- AXI4 write response.
    axi4_b_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_b_resp  : out   std_logic_vector(1 downto 0);
    axi4_b_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_b_valid : out   std_logic;
    axi4_b_ready : in    std_logic;
    -- AXI4 read address.
    axi4_ar_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_ar_addr   : in    std_logic_vector(PLEN - 1 downto 0);
    axi4_ar_len    : in    std_logic_vector(7 downto 0);
    axi4_ar_size   : in    std_logic_vector(2 downto 0);
    axi4_ar_burst  : in    std_logic_vector(1 downto 0);
    axi4_ar_lock   : in    std_logic;
    axi4_ar_cache  : in    std_logic_vector(3 downto 0);
    axi4_ar_prot   : in    std_logic_vector(2 downto 0);
    axi4_ar_qos    : in    std_logic_vector(3 downto 0);
    axi4_ar_region : in    std_logic_vector(3 downto 0);
    axi4_ar_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ar_valid  : in    std_logic;
    axi4_ar_ready  : out   std_logic;
    -- AXI4 read data.
    axi4_r_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_r_data  : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_r_resp  : out   std_logic_vector(1 downto 0);
    axi4_r_last  : out   std_logic;
    axi4_r_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_r_valid : out   std_logic;
    axi4_r_ready : in    std_logic
  );
end entity peripheral_bfm_slave_generic_axi4;

-- Buffer independent write channels and retain each read response until accepted.
architecture rtl of peripheral_bfm_slave_generic_axi4 is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Storage is bounded independently of the physical address width.
  constant LANES : positive := XLEN / 8;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Derive the word width from the data port.

  subtype word_t is std_logic_vector(XLEN - 1 downto 0);

  -- Index memory by word after removing the byte offset.

  type memory_t is array (0 to MEMORY_DEPTH - 1) of word_t;

  -- Generate the little-endian lanes for a naturally aligned transfer.

  subtype mask_t is std_logic_vector(LANES - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Each write channel owns a slot until both halves are available.
  constant EMPTY_MASK : mask_t                       := (others => '0');
  constant OKAY       : std_logic_vector(1 downto 0) := "00";
  constant SLVERR     : std_logic_vector(1 downto 0) := "10";
  constant DECERR     : std_logic_vector(1 downto 0) := "11";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Store words locally and update only the selected byte lanes.
  signal memory : memory_t;

  -- Hold address and payload state independently until a complete write is available.
  signal address_full   : std_logic;
  signal data_full      : std_logic;
  signal write_id       : std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
  signal write_index    : natural range 0 to MEMORY_DEPTH;
  signal write_mask     : mask_t;
  signal write_data     : word_t;
  signal write_strobe   : mask_t;
  signal write_last     : std_logic;
  signal write_rejected : boolean;
  signal read_remaining : natural range 0 to 255;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Return a sentinel for invalid addresses before any integer conversion.
  function decode (
    -- Byte address of the transfer.
    address : std_logic_vector
  ) return natural is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Keep the offset in bytes until after the bounds check.
    variable byte_index : natural;
  begin
    if is_x(address) then
      return MEMORY_DEPTH;
    end if;
    if unsigned(address) >= MEMORY_DEPTH * LANES then
      return MEMORY_DEPTH;
    end if;
    byte_index := to_integer(unsigned(address));
    return byte_index / LANES;
  end function decode;

  -- Return an empty mask for a misaligned or out-of-range request.
  function byte_mask (
    -- Byte address and encoded transfer size.
    address : std_logic_vector;
    size    : std_logic_vector
  ) return mask_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Select the bytes covered by the current transfer.
    variable enables : mask_t := (others => '0');
    variable offset  : natural;
    variable count   : positive;
  begin
    if decode(address) = MEMORY_DEPTH or is_x(size) then
      return enables;
    end if;
    count  := to_integer(shift_left(to_unsigned(1, 8), to_integer(unsigned(size))));
    offset := to_integer(unsigned(address)) mod LANES;
    if count <= LANES and (unsigned(address) and to_unsigned(count - 1, address'length)) = 0 then
      for lane in enables'range loop
        if lane >= offset and lane < offset + count then
          enables(lane) := '1';
        end if;
      end loop;
    end if;
    return enables;
  end function byte_mask;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64
    report "Expected a 32-bit or 64-bit data bus" severity failure;

  -- READY depends only on registered state. Sidebands carry no access policy.
  axi4_aw_ready <= not address_full and not axi4_b_valid;
  axi4_w_ready  <= not data_full and not axi4_b_valid;
  axi4_ar_ready <= not axi4_r_valid;
  axi4_b_user   <= (others => '0');
  axi4_r_user   <= (others => '0');

  -- Accept AW and W in either order. Unsupported bursts drain to WLAST with no write.
  p_write : process (hclk, hreset_n)
  begin
    if hreset_n = '0' then
      memory         <= (others => (others => '0'));
      address_full   <= '0';
      data_full      <= '0';
      axi4_b_valid   <= '0';
      axi4_b_resp    <= OKAY;
      axi4_b_id      <= (others => '0');
      write_rejected <= false;
      write_index    <= 0;
      write_mask     <= EMPTY_MASK;
      write_strobe   <= EMPTY_MASK;
      write_data     <= (others => '0');
      write_last     <= '0';
      write_id       <= (others => '0');
    elsif rising_edge(hclk) then
      if axi4_b_ready = '1' then
        axi4_b_valid <= '0';
      end if;
      if axi4_aw_valid = '1' and axi4_aw_ready = '1' then
        address_full   <= '1';
        write_id       <= axi4_aw_id;
        write_index    <= decode(axi4_aw_addr);
        write_mask     <= byte_mask(axi4_aw_addr, axi4_aw_size);
        write_rejected <= axi4_aw_len /= x"00" or axi4_aw_lock /= '0' or axi4_aw_burst(1) /= '0';
      end if;
      if axi4_w_valid = '1' and axi4_w_ready = '1' then
        data_full    <= '1';
        write_data   <= axi4_w_data;
        write_strobe <= axi4_w_strb;
        write_last   <= axi4_w_last;
      end if;
      if address_full = '1' and data_full = '1' then
        data_full <= '0';
        if write_last = '0' then
          write_rejected <= true;
        else
          address_full <= '0';
          axi4_b_id    <= write_id;
          axi4_b_valid <= '1';
          if write_index = MEMORY_DEPTH then
            axi4_b_resp <= DECERR;
          elsif write_rejected or write_mask = EMPTY_MASK or (write_strobe and write_mask) /= write_strobe then
            axi4_b_resp <= SLVERR;
          else
            axi4_b_resp <= OKAY;
            for lane in 0 to LANES - 1 loop
              if write_strobe(lane) = '1' then
                memory(write_index)(8 * lane + 7 downto 8 * lane) <= write_data(8 * lane + 7 downto 8 * lane);
              end if;
            end loop;
          end if;
        end if;
      end if;
    end if;
  end process p_write;

  -- Sample old data for coincident reads and writes. Preserve R payload on stalls.
  -- Unsupported reads still return ARLEN+1 error beats with the original ID.
  p_read : process (hclk, hreset_n)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Decode the request before indexing the local storage.
    variable word_index : natural range 0 to MEMORY_DEPTH;
  begin
    if hreset_n = '0' then
      axi4_r_valid   <= '0';
      axi4_r_data    <= (others => '0');
      axi4_r_resp    <= OKAY;
      axi4_r_id      <= (others => '0');
      axi4_r_last    <= '0';
      read_remaining <= 0;
    elsif rising_edge(hclk) then
      if axi4_ar_valid = '1' and axi4_ar_ready = '1' then
        word_index     := decode(axi4_ar_addr);
        axi4_r_valid   <= '1';
        axi4_r_id      <= axi4_ar_id;
        axi4_r_data    <= (others => '0');
        read_remaining <= to_integer(unsigned(axi4_ar_len));
        if axi4_ar_len = x"00" then
          axi4_r_last <= '1';
        else
          axi4_r_last <= '0';
        end if;
        if word_index = MEMORY_DEPTH then
          axi4_r_resp <= DECERR;
        elsif axi4_ar_len /= x"00" or axi4_ar_burst(1) /= '0' or axi4_ar_lock /= '0' or
              byte_mask(axi4_ar_addr, axi4_ar_size) = EMPTY_MASK then
          axi4_r_resp <= SLVERR;
        else
          axi4_r_resp <= OKAY;
          axi4_r_data <= memory(word_index);
        end if;
      elsif axi4_r_valid = '1' and axi4_r_ready = '1' then
        if read_remaining = 0 then
          axi4_r_valid <= '0';
          axi4_r_last  <= '0';
        else
          read_remaining <= read_remaining - 1;
          if read_remaining = 1 then
            axi4_r_last <= '1';
          end if;
        end if;
      end if;
    end if;
  end process p_read;

end architecture rtl;
