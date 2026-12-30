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
--              AXI4 to TileLink bridge                                       --
--              AXI4 to TileLink Bridge                                       --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- AXI4 single-beat to TileLink UL bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
-- AXI supports naturally aligned INCR/FIXED singles without exclusive access.
entity riscv_axi2tl is
  generic (
    -- Address and data widths are in bits. Each byte has one strobe.
    PLEN            : positive := 64;
    XLEN            : positive := 64;
    AXI_ID_WIDTH    : positive := 10;
    AXI_USER_WIDTH  : positive := 10;
    TL_SOURCE_WIDTH : positive := 10
  );
  port (
    -- Shared rising clock and asynchronous active-low reset.
    clk   : in    std_logic;
    rst_l : in    std_logic;
    -- AXI4 write address.
    axi4_aw_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_aw_addr   : in    std_logic_vector(PLEN - 1 downto 0);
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
    axi4_w_data  : in    std_logic_vector(XLEN - 1 downto 0);
    axi4_w_strb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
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
    axi4_ar_addr   : in    std_logic_vector(PLEN - 1 downto 0);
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
    axi4_r_data  : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_r_resp  : out   std_logic_vector(2 - 1 downto 0);
    axi4_r_last  : out   std_logic;
    axi4_r_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_r_valid : out   std_logic;
    axi4_r_ready : in    std_logic;
    -- TileLink request a.
    tl_a_valid   : out   std_logic;
    tl_a_ready   : in    std_logic;
    tl_a_opcode  : out   std_logic_vector(3 - 1 downto 0);
    tl_a_param   : out   std_logic_vector(3 - 1 downto 0);
    tl_a_size    : out   std_logic_vector(3 - 1 downto 0);
    tl_a_source  : out   std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
    tl_a_address : out   std_logic_vector(PLEN - 1 downto 0);
    tl_a_mask    : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    tl_a_data    : out   std_logic_vector(XLEN - 1 downto 0);
    tl_a_corrupt : out   std_logic;
    -- TileLink response d.
    tl_d_valid   : in    std_logic;
    tl_d_ready   : out   std_logic;
    tl_d_opcode  : in    std_logic_vector(3 - 1 downto 0);
    tl_d_param   : in    std_logic_vector(2 - 1 downto 0);
    tl_d_size    : in    std_logic_vector(3 - 1 downto 0);
    tl_d_source  : in    std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
    tl_d_sink    : in    std_logic;
    tl_d_denied  : in    std_logic;
    tl_d_data    : in    std_logic_vector(XLEN - 1 downto 0);
    tl_d_corrupt : in    std_logic
  );
end entity riscv_axi2tl;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_axi2tl is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Only physical byte lanes require strobes.
  constant AXI_STRB_WIDTH : positive := XLEN / 8;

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

  -- One fixed source ID is sufficient while at most one D reply is pending.
  signal dst_wait_reply      : std_logic;
  signal dst_expected_opcode : std_logic_vector(2 downto 0);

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
  a_geometry : assert (XLEN = 32 or XLEN = 64) and PLEN >= LSB
    report "Unsupported bridge geometry" severity failure;
  accept_en <= rst_l;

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

  -- Keep the command stable until the target accepts it, then suppress reissue.
  tl_a_valid   <= cmd_valid and not dst_wait_reply;
  tl_a_address <= cmd_addr;
  tl_a_data    <= cmd_wdata;
  tl_a_size    <= cmd_size;
  tl_a_mask    <= cmd_mask;
  tl_a_param   <= "000";
  tl_a_source  <= (others => '0');
  tl_a_corrupt <= '0';
  tl_a_opcode  <= "100" when cmd_write = '0' else
                  "000" when cmd_mask = lane_mask(cmd_addr, cmd_size) else "001";

  -- A legal response may arrive in the same cycle as the A handshake.
  tl_d_ready          <= cmd_valid;
  cmd_done            <= tl_d_ready and tl_d_valid and (dst_wait_reply or tl_a_ready);
  cmd_rdata           <= tl_d_data;
  dst_expected_opcode <= "000" when cmd_write = '1' else "001";
  cmd_error           <= '1' when tl_d_denied = '1' or tl_d_corrupt = '1' or
                           tl_d_source /= (tl_d_source'range => '0') or tl_d_size /= cmd_size or
                           tl_d_opcode /= dst_expected_opcode or tl_d_param /= "00" else '0';

  -- Completion takes priority when the target has zero response latency.
  p_dst_tilelink : process (clk, rst_l)
  begin
    if rst_l = '0' then
      dst_wait_reply <= '0';
    elsif rising_edge(clk) then
      if cmd_done = '1' then
        dst_wait_reply <= '0';
      elsif tl_a_valid = '1' and tl_a_ready = '1' then
        dst_wait_reply <= '1';
      end if;
    end if;
  end process p_dst_tilelink;

end architecture rtl;
