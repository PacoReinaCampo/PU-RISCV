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
--              AHB-Lite to AXI4 bridge                                       --
--              AHB4 to AXI4 Bridge                                           --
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

-- AHB-Lite to AXI4 single-beat bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
-- AXI supports naturally aligned INCR/FIXED singles without exclusive access.
-- Enables gate AXI launch only. AHB address and data phases remain active.
entity riscv_ahb2axi is
  generic (
    -- Address and data widths are in bits. Each byte has one strobe.
    AXI_ID_WIDTH   : positive := 10;
    AXI_ADDR_WIDTH : positive := 64;
    AXI_DATA_WIDTH : positive := 64;
    AXI_STRB_WIDTH : positive := AXI_DATA_WIDTH / 8;
    AXI_USER_WIDTH : positive := 10;
    AHB_ADDR_WIDTH : positive := 64;
    AHB_DATA_WIDTH : positive := 64
  );
  port (
    -- Shared rising clock and asynchronous active-low reset.
    clk        : in    std_logic;
    rst_l      : in    std_logic;
    scan_mode  : in    std_logic;
    bus_clk_en : in    std_logic;
    -- AXI4 write address.
    axi4_aw_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_aw_addr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi4_aw_len    : out   std_logic_vector(8 - 1 downto 0);
    axi4_aw_size   : out   std_logic_vector(3 - 1 downto 0);
    axi4_aw_burst  : out   std_logic_vector(2 - 1 downto 0);
    axi4_aw_lock   : out   std_logic;
    axi4_aw_cache  : out   std_logic_vector(4 - 1 downto 0);
    axi4_aw_prot   : out   std_logic_vector(3 - 1 downto 0);
    axi4_aw_qos    : out   std_logic_vector(4 - 1 downto 0);
    axi4_aw_region : out   std_logic_vector(4 - 1 downto 0);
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
    axi4_b_resp  : in    std_logic_vector(2 - 1 downto 0);
    axi4_b_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_b_valid : in    std_logic;
    axi4_b_ready : out   std_logic;
    -- AXI4 read address.
    axi4_ar_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_ar_addr   : out   std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi4_ar_len    : out   std_logic_vector(8 - 1 downto 0);
    axi4_ar_size   : out   std_logic_vector(3 - 1 downto 0);
    axi4_ar_burst  : out   std_logic_vector(2 - 1 downto 0);
    axi4_ar_lock   : out   std_logic;
    axi4_ar_cache  : out   std_logic_vector(4 - 1 downto 0);
    axi4_ar_prot   : out   std_logic_vector(3 - 1 downto 0);
    axi4_ar_qos    : out   std_logic_vector(4 - 1 downto 0);
    axi4_ar_region : out   std_logic_vector(4 - 1 downto 0);
    axi4_ar_user   : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ar_valid  : out   std_logic;
    axi4_ar_ready  : in    std_logic;
    -- AXI4 read data.
    axi4_r_id    : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_r_data  : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi4_r_resp  : in    std_logic_vector(2 - 1 downto 0);
    axi4_r_last  : in    std_logic;
    axi4_r_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_r_valid : in    std_logic;
    axi4_r_ready : out   std_logic;
    -- AHB4 address and control.
    ahb4_hsel      : in    std_logic;
    ahb4_haddr     : in    std_logic_vector(AHB_ADDR_WIDTH - 1 downto 0);
    ahb4_htrans    : in    std_logic_vector(2 - 1 downto 0);
    ahb4_hwrite    : in    std_logic;
    ahb4_hsize     : in    std_logic_vector(3 - 1 downto 0);
    ahb4_hburst    : in    std_logic_vector(3 - 1 downto 0);
    ahb4_hprot     : in    std_logic_vector(4 - 1 downto 0);
    ahb4_hmastlock : in    std_logic;
    ahb4_hreadyin  : in    std_logic;
    -- AHB4 write data.
    ahb4_hwdata : in    std_logic_vector(AHB_DATA_WIDTH - 1 downto 0);
    -- AHB4 read data and response.
    ahb4_hrdata    : out   std_logic_vector(AHB_DATA_WIDTH - 1 downto 0);
    ahb4_hreadyout : out   std_logic;
    ahb4_hresp     : out   std_logic
  );
end entity riscv_ahb2axi;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_ahb2axi is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- The legacy interfaces use independent generic names for equal widths.
  constant PLEN : positive := AXI_ADDR_WIDTH;
  constant XLEN : positive := AXI_DATA_WIDTH;

  -- Lane geometry for a naturally aligned, single-beat command.
  constant LANES     : positive                             := XLEN / 8;
  constant LSB       : positive                             := 2 + XLEN / 64;
  constant FULL_SIZE : std_logic_vector(2 downto 0)         := std_logic_vector(to_unsigned(LSB, 3));
  constant ALL_LANES : std_logic_vector(LANES - 1 downto 0) := (others => '1');
  constant NO_LANES  : std_logic_vector(LANES - 1 downto 0) := (others => '0');

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Preserve the address phase until the corresponding data phase completes.

  type src_state_t is (STATE_IDLE, STATE_WDATA, STATE_HOLD, STATE_WAIT, STATE_OK, STATE_ERROR_FIRST, STATE_ERROR_LAST);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- The source holds all command fields through the completion edge.
  signal accept_en : std_logic;
  signal cmd_valid : std_logic;
  signal cmd_write : std_logic;
  signal cmd_addr  : std_logic_vector(PLEN - 1 downto 0);
  signal cmd_wdata : std_logic_vector(XLEN - 1 downto 0);
  signal cmd_mask  : std_logic_vector(LANES - 1 downto 0);
  signal cmd_size  : std_logic_vector(2 downto 0);
  signal cmd_prot  : std_logic_vector(2 downto 0);
  signal cmd_done  : std_logic;
  signal cmd_error : std_logic;
  signal cmd_rdata : std_logic_vector(XLEN - 1 downto 0);

  -- Current phase of the accepted AHB transfer.
  signal src_state : src_state_t;

  -- Track each command channel separately until the response is consumed.
  signal dst_aw_sent    : std_logic;
  signal dst_w_sent     : std_logic;
  signal dst_ar_sent    : std_logic;
  signal dst_extra_read : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Compare encoded offsets directly, including before the first reset edge.
  function lane_mask (
    -- Byte address and log2 of the transfer size in bytes.
    addr : std_logic_vector(PLEN - 1 downto 0);
    size : std_logic_vector(2 downto 0)
  ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Selected lanes remain empty for unsupported transfers.
    variable mask : std_logic_vector(LANES - 1 downto 0) := NO_LANES;
  begin
    for power in 0 to LSB loop
      for offset in 0 to LANES - 1 loop
        if offset mod (2 ** power) = 0 and
           addr(LSB - 1 downto 0) = std_logic_vector(to_unsigned(offset, LSB)) and
           size = std_logic_vector(to_unsigned(power, 3)) then
          mask(offset + 2 ** power - 1 downto offset) := (others => '1');
        end if;
      end loop;
    end loop;
    return mask;
  end function lane_mask;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Check word size and address geometry before accepting traffic.
  a_geometry : assert (XLEN = 32 or XLEN = 64) and PLEN >= LSB and
    AHB_DATA_WIDTH = XLEN and AHB_ADDR_WIDTH = PLEN and AXI_STRB_WIDTH >= LANES
    report "Unsupported bridge geometry" severity failure;
  accept_en <= rst_l and (scan_mode or bus_clk_en);

  -- AHB-Lite terminates an ERROR with a low-ready cycle and a high-ready cycle.
  ahb4_hresp     <= '1' when src_state = STATE_ERROR_FIRST or src_state = STATE_ERROR_LAST else '0';
  ahb4_hreadyout <= '1' when rst_l = '0' or src_state = STATE_IDLE or
                      src_state = STATE_OK or src_state = STATE_ERROR_LAST else '0';

  -- The last cycle of any response may also accept the next address.
  -- Each NONSEQ or SEQ beat becomes one independent downstream command.
  p_src_ahb_transfer : process (clk, rst_l)
  begin
    if rst_l = '0' then
      src_state   <= STATE_IDLE;
      cmd_valid   <= '0';
      cmd_write   <= '0';
      cmd_addr    <= (others => '0');
      cmd_wdata   <= (others => '0');
      cmd_mask    <= NO_LANES;
      cmd_size    <= (others => '0');
      cmd_prot    <= (others => '0');
      ahb4_hrdata <= (others => '0');
    elsif rising_edge(clk) then
      case src_state is
        when STATE_IDLE | STATE_OK | STATE_ERROR_LAST =>
          if ahb4_hreadyin = '1' then
            src_state <= STATE_IDLE;
            if ahb4_hsel = '1' and ahb4_htrans(1) = '1' then
              cmd_addr  <= ahb4_haddr;
              cmd_write <= ahb4_hwrite;
              cmd_size  <= ahb4_hsize;
              cmd_mask  <= lane_mask(ahb4_haddr, ahb4_hsize);
              cmd_prot  <= (not ahb4_hprot(0)) & '0' & ahb4_hprot(1);
              -- Locks cannot be guaranteed across an independent bus.
              if ahb4_hmastlock = '1' or lane_mask(ahb4_haddr, ahb4_hsize) = NO_LANES then
                src_state <= STATE_ERROR_FIRST;
              elsif ahb4_hwrite = '1' then
                src_state <= STATE_WDATA;
              elsif accept_en = '1' then
                cmd_valid <= '1';
                src_state <= STATE_WAIT;
              else
                src_state <= STATE_HOLD;
              end if;
            end if;
          end if;
        when STATE_WDATA | STATE_HOLD =>
          -- Sample write data exactly once, even when AXI launch is disabled.
          if src_state = STATE_WDATA then
            cmd_wdata <= ahb4_hwdata;
          end if;
          if accept_en = '1' then
            cmd_valid <= '1';
            src_state <= STATE_WAIT;
          else
            src_state <= STATE_HOLD;
          end if;
        when STATE_WAIT =>
          if cmd_done = '1' then
            cmd_valid <= '0';
            if cmd_error = '1' then
              src_state <= STATE_ERROR_FIRST;
            else
              if cmd_write = '0' then
                ahb4_hrdata <= cmd_rdata;
              end if;
              src_state <= STATE_OK;
            end if;
          end if;
        when STATE_ERROR_FIRST =>
          src_state <= STATE_ERROR_LAST;
      end case;
    end if;
  end process p_src_ahb_transfer;

  -- Issue one naturally aligned AXI transfer. ID zero identifies the only
  -- outstanding transaction. Protection follows the accepted request.
  axi4_aw_id     <= (others => '0');
  axi4_aw_addr   <= cmd_addr;
  axi4_aw_len    <= (others => '0');
  axi4_aw_size   <= cmd_size;
  axi4_aw_burst  <= "01";
  axi4_aw_lock   <= '0';
  axi4_aw_cache  <= (others => '0');
  axi4_aw_prot   <= cmd_prot;
  axi4_aw_qos    <= (others => '0');
  axi4_aw_region <= (others => '0');
  axi4_aw_user   <= (others => '0');
  axi4_aw_valid  <= cmd_valid and cmd_write and not dst_aw_sent;

  axi4_w_data  <= cmd_wdata;
  axi4_w_strb  <= std_logic_vector(resize(unsigned(cmd_mask), AXI_STRB_WIDTH));
  axi4_w_last  <= '1';
  axi4_w_user  <= (others => '0');
  axi4_w_valid <= cmd_valid and cmd_write and not dst_w_sent;
  axi4_b_ready <= dst_aw_sent and dst_w_sent;

  axi4_ar_id     <= (others => '0');
  axi4_ar_addr   <= cmd_addr;
  axi4_ar_len    <= (others => '0');
  axi4_ar_size   <= cmd_size;
  axi4_ar_burst  <= "01";
  axi4_ar_lock   <= '0';
  axi4_ar_cache  <= (others => '0');
  axi4_ar_prot   <= cmd_prot;
  axi4_ar_qos    <= (others => '0');
  axi4_ar_region <= (others => '0');
  axi4_ar_user   <= (others => '0');
  axi4_ar_valid  <= cmd_valid and not cmd_write and not dst_ar_sent;
  axi4_r_ready   <= dst_ar_sent;

  cmd_done  <= (axi4_b_ready and axi4_b_valid) or
               (axi4_r_ready and axi4_r_valid and axi4_r_last);
  cmd_error <= '1' when (cmd_write = '1' and
                          (axi4_b_resp /= "00" or axi4_b_id /= (axi4_b_id'range => '0'))) or
                 (cmd_write = '0' and
                 (axi4_r_resp /= "00" or axi4_r_id /= (axi4_r_id'range => '0') or
                   dst_extra_read = '1')) else '0';
  cmd_rdata <= axi4_r_data;

  -- Deassert each VALID only after its own handshake. Drain excess R beats
  -- through RLAST and flag a malformed single-beat response.
  p_dst_axi : process (clk, rst_l) is
  begin
    if rst_l = '0' then
      dst_aw_sent    <= '0';
      dst_w_sent     <= '0';
      dst_ar_sent    <= '0';
      dst_extra_read <= '0';
    elsif rising_edge(clk) then
      if cmd_done = '1' then
        dst_aw_sent    <= '0';
        dst_w_sent     <= '0';
        dst_ar_sent    <= '0';
        dst_extra_read <= '0';
      else
        if axi4_aw_valid = '1' and axi4_aw_ready = '1' then
          dst_aw_sent <= '1';
        end if;
        if axi4_w_valid = '1' and axi4_w_ready = '1' then
          dst_w_sent <= '1';
        end if;
        if axi4_ar_valid = '1' and axi4_ar_ready = '1' then
          dst_ar_sent <= '1';
        end if;
        if axi4_r_valid = '1' and axi4_r_ready = '1' then
          dst_extra_read <= '1';
        end if;
      end if;
    end if;
  end process p_dst_axi;

end architecture rtl;
