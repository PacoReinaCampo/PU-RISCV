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
--              AXI4 to AHB-Lite bridge                                       --
--              AXI4 to AHB4 Bridge                                           --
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

-- AXI4 single-beat to AHB-Lite bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
-- AXI supports naturally aligned INCR/FIXED singles without exclusive access.
-- Enables gate admission only. Existing transactions always run to completion.
entity riscv_axi2ahb is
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
    clk          : in    std_logic;
    rst_l        : in    std_logic;
    scan_mode    : in    std_logic;
    bus_clk_en   : in    std_logic;
    clk_override : in    std_logic;
    -- AXI4 write address.
    axi4_aw_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_aw_addr   : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi4_aw_len    : in    std_logic_vector(8 - 1 downto 0);
    axi4_aw_size   : in    std_logic_vector(3 - 1 downto 0);
    axi4_aw_burst  : in    std_logic_vector(2 - 1 downto 0);
    axi4_aw_lock   : in    std_logic;
    axi4_aw_cache  : in    std_logic_vector(4 - 1 downto 0);
    axi4_aw_prot   : in    std_logic_vector(3 - 1 downto 0);
    axi4_aw_qos    : in    std_logic_vector(4 - 1 downto 0);
    axi4_aw_region : in    std_logic_vector(4 - 1 downto 0);
    axi4_aw_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_aw_valid  : in    std_logic;
    axi4_aw_ready  : out   std_logic;
    -- AXI4 write data.
    axi4_w_data  : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi4_w_strb  : in    std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
    axi4_w_last  : in    std_logic;
    axi4_w_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_w_valid : in    std_logic;
    axi4_w_ready : out   std_logic;
    -- AXI4 write response.
    axi4_b_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_b_resp  : out   std_logic_vector(2 - 1 downto 0);
    axi4_b_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_b_valid : out   std_logic;
    axi4_b_ready : in    std_logic;
    -- AXI4 read address.
    axi4_ar_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_ar_addr   : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi4_ar_len    : in    std_logic_vector(8 - 1 downto 0);
    axi4_ar_size   : in    std_logic_vector(3 - 1 downto 0);
    axi4_ar_burst  : in    std_logic_vector(2 - 1 downto 0);
    axi4_ar_lock   : in    std_logic;
    axi4_ar_cache  : in    std_logic_vector(4 - 1 downto 0);
    axi4_ar_prot   : in    std_logic_vector(3 - 1 downto 0);
    axi4_ar_qos    : in    std_logic_vector(4 - 1 downto 0);
    axi4_ar_region : in    std_logic_vector(4 - 1 downto 0);
    axi4_ar_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_ar_valid  : in    std_logic;
    axi4_ar_ready  : out   std_logic;
    -- AXI4 read data.
    axi4_r_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_r_data  : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi4_r_resp  : out   std_logic_vector(2 - 1 downto 0);
    axi4_r_last  : out   std_logic;
    axi4_r_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_r_valid : out   std_logic;
    axi4_r_ready : in    std_logic;
    -- AHB4 address and control.
    ahb4_hsel      : out   std_logic;
    ahb4_haddr     : out   std_logic_vector(AHB_ADDR_WIDTH - 1 downto 0);
    ahb4_htrans    : out   std_logic_vector(2 - 1 downto 0);
    ahb4_hwrite    : out   std_logic;
    ahb4_hsize     : out   std_logic_vector(3 - 1 downto 0);
    ahb4_hburst    : out   std_logic_vector(3 - 1 downto 0);
    ahb4_hprot     : out   std_logic_vector(4 - 1 downto 0);
    ahb4_hmastlock : out   std_logic;
    ahb4_hreadyin  : out   std_logic;
    -- AHB4 write data.
    ahb4_hwdata : out   std_logic_vector(AHB_DATA_WIDTH - 1 downto 0);
    -- AHB4 read data and response.
    ahb4_hrdata    : in    std_logic_vector(AHB_DATA_WIDTH - 1 downto 0);
    ahb4_hreadyout : in    std_logic;
    ahb4_hresp     : in    std_logic
  );
end entity riscv_axi2ahb;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_axi2ahb is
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

  -- One read slot and one independently assembled write slot. A response
  -- retains its slot, including its ID, through downstream backpressure.
  signal src_aw_full : std_logic;
  signal src_w_full  : std_logic;
  signal src_ar_full : std_logic;
  signal src_aw_bad  : std_logic;
  signal src_ar_bad  : std_logic;
  signal src_w_last  : std_logic;
  signal src_drain   : std_logic;
  signal src_aw_len  : std_logic_vector(7 downto 0);
  signal src_ar_len  : std_logic_vector(7 downto 0);
  signal src_aw_addr : std_logic_vector(PLEN - 1 downto 0);
  signal src_ar_addr : std_logic_vector(PLEN - 1 downto 0);
  signal src_aw_size : std_logic_vector(2 downto 0);
  signal src_ar_size : std_logic_vector(2 downto 0);
  signal src_aw_prot : std_logic_vector(2 downto 0);
  signal src_ar_prot : std_logic_vector(2 downto 0);
  signal src_w_data  : std_logic_vector(XLEN - 1 downto 0);
  signal src_w_strb  : std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
  signal src_aw_mask : std_logic_vector(LANES - 1 downto 0);
  signal src_ar_mask : std_logic_vector(LANES - 1 downto 0);

  -- Only an aligned power-of-two group of lanes fits a single AHB transfer.
  signal dst_data_phase : std_logic;
  signal dst_supported  : std_logic;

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
  accept_en <= rst_l and (scan_mode or bus_clk_en or clk_override);

  -- Complete a partially accepted write even if new admissions are disabled.
  axi4_aw_ready <= rst_l and not src_aw_full and (accept_en or src_w_full);
  axi4_w_ready  <= rst_l and (src_drain or (not src_w_full and (accept_en or src_aw_full)));
  axi4_ar_ready <= rst_l and not src_ar_full and accept_en;
  axi4_b_user   <= (others => '0');
  axi4_r_user   <= (others => '0');
  axi4_r_last   <= '1' when src_ar_len = x"00" else '0';

  -- The target supports aligned single-beat FIXED and INCR requests.
  -- Unsupported transactions return SLVERR without touching the peripheral.
  p_src_axi : process (clk, rst_l) is
  begin
    if rst_l = '0' then
      src_aw_full  <= '0';
      src_w_full   <= '0';
      src_ar_full  <= '0';
      src_aw_bad   <= '0';
      src_ar_bad   <= '0';
      src_w_last   <= '0';
      src_drain    <= '0';
      src_aw_len   <= (others => '0');
      src_ar_len   <= (others => '0');
      src_aw_addr  <= (others => '0');
      src_ar_addr  <= (others => '0');
      src_aw_size  <= (others => '0');
      src_ar_size  <= (others => '0');
      src_aw_prot  <= (others => '0');
      src_ar_prot  <= (others => '0');
      src_w_data   <= (others => '0');
      src_w_strb   <= (others => '0');
      src_aw_mask  <= (others => '0');
      src_ar_mask  <= (others => '0');
      axi4_b_id    <= (others => '0');
      axi4_b_resp  <= (others => '0');
      axi4_b_valid <= '0';
      axi4_r_id    <= (others => '0');
      axi4_r_data  <= (others => '0');
      axi4_r_resp  <= (others => '0');
      axi4_r_valid <= '0';
      cmd_valid    <= '0';
      cmd_write    <= '0';
      cmd_addr     <= (others => '0');
      cmd_wdata    <= (others => '0');
      cmd_mask     <= (others => '0');
      cmd_size     <= (others => '0');
      cmd_prot     <= (others => '0');
    elsif rising_edge(clk) then
      if axi4_aw_valid = '1' and axi4_aw_ready = '1' then
        src_aw_full <= '1';
        src_aw_addr <= axi4_aw_addr;
        src_aw_size <= axi4_aw_size;
        src_aw_prot <= axi4_aw_prot;
        src_aw_len  <= axi4_aw_len;
        src_aw_bad  <= axi4_aw_lock or axi4_aw_burst(1);
        src_aw_mask <= lane_mask(axi4_aw_addr, axi4_aw_size);
        axi4_b_id   <= axi4_aw_id;
      end if;

      if axi4_w_valid = '1' and axi4_w_ready = '1' then
        if src_drain = '1' then
          -- The first beat is buffered. AWLEN counts the remaining beats.
          if src_aw_len = x"01" then
            src_drain    <= '0';
            axi4_b_valid <= '1';
            axi4_b_resp  <= "10";
          else
            src_aw_len <= std_logic_vector(unsigned(src_aw_len) - 1);
          end if;
        else
          src_w_full <= '1';
          src_w_data <= axi4_w_data;
          src_w_strb <= axi4_w_strb;
          src_w_last <= axi4_w_last;
        end if;
      end if;

      if axi4_ar_valid = '1' and axi4_ar_ready = '1' then
        src_ar_full <= '1';
        src_ar_addr <= axi4_ar_addr;
        src_ar_size <= axi4_ar_size;
        src_ar_prot <= axi4_ar_prot;
        src_ar_len  <= axi4_ar_len;
        src_ar_bad  <= axi4_ar_lock or axi4_ar_burst(1);
        src_ar_mask <= lane_mask(axi4_ar_addr, axi4_ar_size);
        axi4_r_id   <= axi4_ar_id;
      end if;

      if axi4_b_valid = '1' and axi4_b_ready = '1' then
        axi4_b_valid <= '0';
        src_aw_full  <= '0';
        src_w_full   <= '0';
      end if;
      if axi4_r_valid = '1' and axi4_r_ready = '1' then
        if src_ar_len = x"00" then
          axi4_r_valid <= '0';
          src_ar_full  <= '0';
        else
          -- Reject a burst with exactly ARLEN + 1 error responses.
          src_ar_len <= std_logic_vector(unsigned(src_ar_len) - 1);
        end if;
      end if;

      -- Dispatch a buffered pair first. Its response blocks another write
      -- until accepted, so a queued read always gets the next opportunity.
      if cmd_valid = '1' then
        if cmd_done = '1' then
          cmd_valid <= '0';
          if cmd_write = '1' then
            axi4_b_valid <= '1';
            axi4_b_resp  <= cmd_error & '0';
          else
            axi4_r_valid <= '1';
            axi4_r_resp  <= cmd_error & '0';
            if cmd_error = '1' then
              axi4_r_data <= (others => '0');
            else
              axi4_r_data <= cmd_rdata;
            end if;
          end if;
        end if;
      elsif src_aw_full = '1' and src_w_full = '1' and src_drain = '0' and axi4_b_valid = '0' then
        if src_aw_len /= x"00" then
          src_drain <= '1';
        elsif src_aw_bad = '1' or src_w_last = '0' or src_aw_mask = NO_LANES or
              (unsigned(src_w_strb) and not resize(unsigned(src_aw_mask), AXI_STRB_WIDTH)) /= 0 then
          axi4_b_valid <= '1';
          axi4_b_resp  <= "10";
        elsif unsigned(src_w_strb) = 0 then
          axi4_b_valid <= '1';
          axi4_b_resp  <= "00";
        else
          cmd_valid <= '1';
          cmd_write <= '1';
          cmd_addr  <= src_aw_addr;
          cmd_wdata <= src_w_data;
          cmd_mask  <= src_w_strb(LANES - 1 downto 0);
          cmd_size  <= src_aw_size;
          cmd_prot  <= src_aw_prot;
        end if;
      elsif src_ar_full = '1' and axi4_r_valid = '0' then
        if src_ar_bad = '1' or src_ar_len /= x"00" or src_ar_mask = NO_LANES then
          axi4_r_valid <= '1';
          axi4_r_resp  <= "10";
          axi4_r_data  <= (others => '0');
        else
          cmd_valid <= '1';
          cmd_write <= '0';
          cmd_addr  <= src_ar_addr;
          cmd_wdata <= (others => '0');
          cmd_mask  <= src_ar_mask;
          cmd_size  <= src_ar_size;
          cmd_prot  <= src_ar_prot;
        end if;
      end if;
    end if;
  end process p_src_axi;

  -- Narrow masked writes without shifting the data or touching unselected lanes.
  -- Reject sparse masks locally to avoid multiple accesses to a peripheral.
  p_dst_ahb_lanes : process (all)
  begin
    ahb4_haddr    <= cmd_addr;
    ahb4_hsize    <= cmd_size;
    dst_supported <= not cmd_write;
    if cmd_write = '1' then
      for size_index in 0 to LSB loop
        for lane in 0 to LANES - 1 loop
          if lane mod (2 ** size_index) = 0 and
             cmd_mask = std_logic_vector(shift_left(
                                                     shift_right(unsigned(ALL_LANES), LANES - 2 ** size_index), lane)) then
            ahb4_haddr(LSB - 1 downto 0) <= std_logic_vector(to_unsigned(lane, LSB));
            ahb4_hsize                   <= std_logic_vector(to_unsigned(size_index, 3));
            dst_supported                <= '1';
          end if;
        end loop;
      end loop;
    end if;
  end process p_dst_ahb_lanes;

  -- Single-target AHB-Lite connection with the slave driving global HREADY.
  ahb4_hreadyin  <= ahb4_hreadyout;
  ahb4_hsel      <= cmd_valid and not dst_data_phase and dst_supported;
  ahb4_htrans    <= "10" when ahb4_hsel = '1' else "00";
  ahb4_hburst    <= "000";
  ahb4_hmastlock <= '0';
  ahb4_hprot     <= "00" & cmd_prot(0) & (not cmd_prot(2));
  ahb4_hwrite    <= cmd_write;
  ahb4_hwdata    <= cmd_wdata;
  cmd_rdata      <= ahb4_hrdata;
  cmd_done       <= cmd_valid and (not dst_supported or (dst_data_phase and ahb4_hreadyout));
  cmd_error      <= cmd_done and (not dst_supported or ahb4_hresp);

  -- The pending command holds its payload throughout both phases and all waits.
  p_dst_ahb_transfer : process (clk, rst_l)
  begin
    if rst_l = '0' then
      dst_data_phase <= '0';
    elsif rising_edge(clk) then
      if ahb4_hreadyout = '1' then
        dst_data_phase <= ahb4_hsel;
      end if;
    end if;
  end process p_dst_ahb_transfer;

end architecture rtl;
