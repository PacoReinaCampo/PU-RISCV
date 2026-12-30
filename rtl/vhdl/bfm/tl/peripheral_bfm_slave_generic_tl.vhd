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
--              TileLink Bus Interface                                        --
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

-- TileLink UL memory for single-beat Get, PutFullData and PutPartialData.
entity peripheral_bfm_slave_generic_tl is
  generic (
    -- Storage geometry and interface configuration.
    XLEN         : positive := 64;
    PLEN         : positive := 64;
    MEMORY_DEPTH : positive := 256;
    AXI_ID_WIDTH : positive := 10
  );
  port (
    -- Rising bus clock and asynchronous active-low reset.
    hclk     : in    std_logic;
    hreset_n : in    std_logic;
    -- TileLink request a.
    tl_a_valid   : in    std_logic;
    tl_a_ready   : out   std_logic;
    tl_a_opcode  : in    std_logic_vector(2 downto 0);
    tl_a_param   : in    std_logic_vector(2 downto 0);
    tl_a_size    : in    std_logic_vector(2 downto 0);
    tl_a_source  : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    tl_a_address : in    std_logic_vector(PLEN - 1 downto 0);
    tl_a_mask    : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    tl_a_data    : in    std_logic_vector(XLEN - 1 downto 0);
    tl_a_corrupt : in    std_logic;
    -- TileLink response d.
    tl_d_valid   : out   std_logic;
    tl_d_ready   : in    std_logic;
    tl_d_opcode  : out   std_logic_vector(2 downto 0);
    tl_d_param   : out   std_logic_vector(1 downto 0);
    tl_d_size    : out   std_logic_vector(2 downto 0);
    tl_d_source  : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    tl_d_sink    : out   std_logic;
    tl_d_denied  : out   std_logic;
    tl_d_data    : out   std_logic_vector(XLEN - 1 downto 0);
    tl_d_corrupt : out   std_logic
  );
end entity peripheral_bfm_slave_generic_tl;

-- Retain the D-channel response and source tag across backpressure.
architecture rtl of peripheral_bfm_slave_generic_tl is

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
  -- The endpoint accepts uncached, single-beat requests only.
  constant OPCODE_PUT_FULL    : std_logic_vector(2 downto 0) := "000";
  constant OPCODE_PUT_PARTIAL : std_logic_vector(2 downto 0) := "001";
  constant OPCODE_GET         : std_logic_vector(2 downto 0) := "100";
  constant EMPTY_MASK         : mask_t                       := (others => '0');

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Store words locally and update only the selected byte lanes.
  signal memory : memory_t;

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

  -- The D response owns its source ID until accepted.
  tl_a_ready <= hreset_n and not tl_d_valid;
  tl_d_sink  <= '0';
  tl_d_param <= "00";

  -- Reject malformed requests before any byte write.
  p_respond : process (hclk, hreset_n)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Decode the request before indexing the local storage.
    variable word_index    : natural range 0 to MEMORY_DEPTH;
    variable expected      : mask_t;
    variable valid_request : boolean;
  begin
    if hreset_n = '0' then
      memory       <= (others => (others => '0'));
      tl_d_valid   <= '0';
      tl_d_size    <= (others => '0');
      tl_d_source  <= (others => '0');
      tl_d_data    <= (others => '0');
      tl_d_denied  <= '0';
      tl_d_corrupt <= '0';
      tl_d_opcode  <= "000";
    elsif rising_edge(hclk) then
      if tl_a_valid = '1' and tl_a_ready = '1' then
        word_index    := decode(tl_a_address);
        expected      := byte_mask(tl_a_address, tl_a_size);
        valid_request := expected /= EMPTY_MASK and tl_a_corrupt = '0' and tl_a_param = "000";
        if tl_a_opcode = OPCODE_PUT_PARTIAL then
          valid_request := valid_request and not is_x(tl_a_mask) and (tl_a_mask and expected) = tl_a_mask;
        else
          valid_request := valid_request and (tl_a_opcode = OPCODE_GET or tl_a_opcode = OPCODE_PUT_FULL)
                           and tl_a_mask = expected;
        end if;

        tl_d_valid   <= '1';
        tl_d_size    <= tl_a_size;
        tl_d_source  <= tl_a_source;
        tl_d_denied  <= '0';
        tl_d_corrupt <= '0';
        tl_d_opcode  <= "000";
        tl_d_data    <= (others => '0');
        if tl_a_opcode = OPCODE_GET then
          tl_d_opcode <= "001";
        end if;
        if not valid_request then
          tl_d_denied <= '1';
          if tl_a_opcode = OPCODE_GET then
            tl_d_corrupt <= '1';
          end if;
        elsif tl_a_opcode = OPCODE_GET then
          tl_d_data <= memory(word_index);
        else
          for lane in 0 to LANES - 1 loop
            if tl_a_mask(lane) = '1' then
              memory(word_index)(8 * lane + 7 downto 8 * lane) <= tl_a_data(8 * lane + 7 downto 8 * lane);
            end if;
          end loop;
        end if;
      elsif tl_d_ready = '1' then
        tl_d_valid <= '0';
      end if;
    end if;
  end process p_respond;

end architecture rtl;
