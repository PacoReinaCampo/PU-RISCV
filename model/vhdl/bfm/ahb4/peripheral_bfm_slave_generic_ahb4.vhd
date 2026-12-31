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

-- AHB memory. TECHNOLOGY is retained for compatibility with the generic SV model.
entity peripheral_design_ahb4 is
  generic (
    -- Storage geometry and interface configuration.
    MEMORY_SIZE       : natural  := 0;
    MEMORY_DEPTH      : natural  := 256;
    HADDR_SIZE        : positive := 8;
    HDATA_SIZE        : positive := 32;
    TECHNOLOGY        : string   := "GENERIC";
    REGISTERED_OUTPUT : string   := "NO"
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk    : in    std_logic;
    hresetn : in    std_logic;
    -- AHB4 address and control.
    hsel      : in    std_logic;
    haddr     : in    std_logic_vector(HADDR_SIZE - 1 downto 0);
    htrans    : in    std_logic_vector(1 downto 0);
    hwrite    : in    std_logic;
    hsize     : in    std_logic_vector(2 downto 0);
    hburst    : in    std_logic_vector(2 downto 0);
    hprot     : in    std_logic_vector(3 downto 0);
    hmastlock : in    std_logic;
    hready    : in    std_logic;
    -- AHB4 write data.
    hwdata : in    std_logic_vector(HDATA_SIZE - 1 downto 0);
    -- AHB4 read data and response.
    hrdata    : out   std_logic_vector(HDATA_SIZE - 1 downto 0);
    hreadyout : out   std_logic;
    hresp     : out   std_logic
  );
end entity peripheral_design_ahb4;

-- Latch qualified addresses and commit byte writes in the following AHB data phase.
architecture rtl of peripheral_design_ahb4 is

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- A byte-sized configuration may increase the minimum number of words.
  function depth return positive is
    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    -- Convert the configured storage capacity to a word count.
    constant SIZE_IN_WORDS : natural := MEMORY_SIZE / (HDATA_SIZE / 8);

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    if SIZE_IN_WORDS > MEMORY_DEPTH then
      return SIZE_IN_WORDS;
    end if;
    return MEMORY_DEPTH;
  end function depth;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Use a depth large enough for both capacity specifications.
  constant WORDS : positive := depth;

  -- Storage is bounded independently of the physical address width.
  constant LANES : positive := HDATA_SIZE / 8;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Derive the word width from the data port.

  subtype word_t is std_logic_vector(HDATA_SIZE - 1 downto 0);

  -- Index memory by word after removing the byte offset.

  type memory_t is array (0 to WORDS - 1) of word_t;

  -- Generate the little-endian lanes for a naturally aligned transfer.

  subtype mask_t is std_logic_vector(LANES - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- The address phase selects a word and a lane mask for the next data phase.
  constant EMPTY_MASK : mask_t := (others => '0');

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Store words locally and update only the selected byte lanes.
  signal memory : memory_t;

  -- Retain the decoded word and pending data phase controls.
  signal word_index   : natural range 0 to WORDS - 1;
  signal byte_enable  : mask_t;
  signal writing      : std_logic;
  signal error_phase  : std_logic;
  signal wait_cycle   : std_logic;
  signal delayed_read : word_t;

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
      return WORDS;
    end if;
    if unsigned(address) >= WORDS * LANES then
      return WORDS;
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
    if decode(address) = WORDS or is_x(size) then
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
  assert HDATA_SIZE = 8 or HDATA_SIZE = 16 or HDATA_SIZE = 32 or HDATA_SIZE = 64 or
         HDATA_SIZE = 128 or HDATA_SIZE = 256 or HDATA_SIZE = 512 or HDATA_SIZE = 1024
    report "Unsupported HSIZE encoding for the selected bus width" severity failure;
  hresp     <= error_phase;
  hreadyout <= not wait_cycle;
  hrdata    <= delayed_read when REGISTERED_OUTPUT /= "NO" else memory(word_index);

  -- HPROT and HMASTLOCK do not restrict access to this single-initiator target.
  -- Each beat of HBURST supplies its own address. IDLE and BUSY create no data phase.
  p_pipeline : process (hclk, hresetn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Select the bytes covered by the current transfer.
    variable enables : mask_t;
  begin
    if hresetn = '0' then
      memory       <= (others => (others => '0'));
      writing      <= '0';
      word_index   <= 0;
      byte_enable  <= EMPTY_MASK;
      error_phase  <= '0';
      wait_cycle   <= '0';
      delayed_read <= (others => '0');
    elsif rising_edge(hclk) then
      if wait_cycle = '1' then
        wait_cycle   <= '0';
        delayed_read <= memory(word_index);
      elsif hready = '1' then
        if writing = '1' then
          for lane in 0 to LANES - 1 loop
            if byte_enable(lane) = '1' then
              memory(word_index)(8 * lane + 7 downto 8 * lane) <= hwdata(8 * lane + 7 downto 8 * lane);
            end if;
          end loop;
        end if;
        writing     <= '0';
        error_phase <= '0';
        if hsel = '1' and htrans(1) = '1' then
          enables := byte_mask(haddr, hsize);
          if enables = EMPTY_MASK then
            -- HRESP remains high for both the stalled and completing cycles.
            error_phase <= '1';
            wait_cycle  <= '1';
          else
            word_index  <= decode(haddr);
            byte_enable <= enables;
            writing     <= hwrite;
            if REGISTERED_OUTPUT /= "NO" and hwrite = '0' then
              wait_cycle <= '1';
            end if;
          end if;
        end if;
      end if;
    end if;
  end process p_pipeline;

end architecture rtl;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- AHB-Lite memory with pipelined data phases and a two-cycle error response.
entity peripheral_bfm_slave_generic_ahb4 is
  generic (
    -- Storage geometry and interface configuration.
    XLEN         : positive := 64;
    PLEN         : positive := 64;
    MEMORY_DEPTH : positive := 256
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk     : in    std_logic;
    hreset_n : in    std_logic;
    -- AHB4 address and control.
    haddr  : in    std_logic_vector(PLEN - 1 downto 0);
    htrans : in    std_logic_vector(1 downto 0);
    hwrite : in    std_logic;
    hsize  : in    std_logic_vector(2 downto 0);
    hburst : in    std_logic_vector(2 downto 0);
    hready : out   std_logic;
    -- AHB4 write data.
    hwdata : in    std_logic_vector(XLEN - 1 downto 0);
    -- AHB4 read data and response.
    hrdata : out   std_logic_vector(XLEN - 1 downto 0);
    hresp  : out   std_logic
  );
end entity peripheral_bfm_slave_generic_ahb4;

-- Feed the single responder's ready signal back to its address acceptance logic.
architecture rtl of peripheral_bfm_slave_generic_ahb4 is

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- A single target drives both the master and the local HREADY feedback.
  signal ready : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  hready <= ready;

  -- Connect the compatibility ports to the local target.
  u_target : entity work.peripheral_design_ahb4
    generic map (
      MEMORY_DEPTH => MEMORY_DEPTH,
      HDATA_SIZE   => XLEN,
      HADDR_SIZE   => PLEN
    )
    port map (
      hresetn   => hreset_n,
      hclk      => hclk,
      hsel      => '1',
      haddr     => haddr,
      hwdata    => hwdata,
      hrdata    => hrdata,
      hwrite    => hwrite,
      hsize     => hsize,
      hburst    => hburst,
      hprot     => "0000",
      htrans    => htrans,
      hmastlock => '0',
      hreadyout => ready,
      hready    => ready,
      hresp     => hresp
    );

end architecture rtl;
