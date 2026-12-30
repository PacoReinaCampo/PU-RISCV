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
--              Wishbone to TileLink bridge                                   --
--              WishBone to TileLink Bridge                                   --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Wishbone Classic to TileLink UL bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
entity riscv_wb2tl is
  generic (
    -- Address and data widths are in bits. Each byte has one strobe.
    PLEN            : positive := 64;
    XLEN            : positive := 64;
    TL_SOURCE_WIDTH : positive := 10
  );
  port (
    -- Shared rising clock and asynchronous active-low reset.
    clk   : in    std_logic;
    rst_l : in    std_logic;
    -- WishBone control and address.
    wb_cyc_i : in    std_logic;
    wb_stb_i : in    std_logic;
    wb_we_i  : in    std_logic;
    wb_adr_i : in    std_logic_vector(PLEN - 1 downto 0);
    wb_sel_i : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    wb_cti_i : in    std_logic_vector(3 - 1 downto 0);
    wb_bte_i : in    std_logic_vector(2 - 1 downto 0);
    -- WishBone data.
    wb_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
    wb_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
    -- WishBone termination and flow control.
    wb_ack_o : out   std_logic;
    wb_err_o : out   std_logic;
    wb_rty_o : out   std_logic_vector(3 - 1 downto 0);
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
end entity riscv_wb2tl;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_wb2tl is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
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

  -- Classic permits a single outstanding request. Discard abandoned responses.
  signal src_selected  : std_logic;
  signal src_aborted   : std_logic;
  signal src_response  : std_logic;
  signal src_failed    : std_logic;
  signal src_supported : std_logic;
  signal src_address   : std_logic_vector(PLEN - 1 downto 0);
  signal src_size      : std_logic_vector(2 downto 0);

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

  -- CTI and BTE are informational on this non-pipelined Classic port.
  src_selected <= rst_l and wb_cyc_i and wb_stb_i;
  wb_ack_o     <= src_selected and src_response and not src_failed;
  wb_err_o     <= src_selected and src_response and src_failed;
  wb_rty_o     <= "000";
  cmd_prot     <= "000";

  -- Accept word addresses with SEL or matching byte addresses from the BIU.
  -- Never widen sparse reads. Aligned sparse writes use the original mask.
  p_src_wb_lanes : process (all)
  begin
    src_address   <= wb_adr_i;
    src_size      <= FULL_SIZE;
    src_supported <= '0';
    if wb_adr_i(LSB - 1 downto 0) = (LSB - 1 downto 0 => '0') then
      src_supported <= wb_we_i;
    end if;
    for size_index in 0 to LSB loop
      for lane in 0 to LANES - 1 loop
        if lane mod (2 ** size_index) = 0 and
           (wb_adr_i(LSB - 1 downto 0) = (LSB - 1 downto 0 => '0') or
            wb_adr_i(LSB - 1 downto 0) = std_logic_vector(to_unsigned(lane, LSB))) and
           wb_sel_i = std_logic_vector(shift_left(shift_right(unsigned(ALL_LANES),
             LANES - 2 ** size_index), lane)) then
          src_address(LSB - 1 downto 0) <= std_logic_vector(to_unsigned(lane, LSB));
          src_size                      <= std_logic_vector(to_unsigned(size_index, 3));
          src_supported                 <= '1';
        end if;
      end loop;
    end loop;
  end process p_src_wb_lanes;

  -- Drain any issued command on abort. Never return it to a later cycle.
  p_src_wb_cycle : process (clk, rst_l)
  begin
    if rst_l = '0' then
      src_response <= '0';
      src_failed   <= '0';
      src_aborted  <= '0';
      cmd_valid    <= '0';
      cmd_write    <= '0';
      cmd_addr     <= (others => '0');
      cmd_wdata    <= (others => '0');
      cmd_mask     <= NO_LANES;
      cmd_size     <= (others => '0');
      wb_dat_o     <= (others => '0');
    elsif rising_edge(clk) then
      if cmd_valid = '1' then
        if src_selected = '0' then
          src_aborted <= '1';
        end if;
        if cmd_done = '1' then
          cmd_valid    <= '0';
          src_response <= src_selected and not src_aborted;
          src_failed   <= cmd_error;
          if cmd_error = '1' or cmd_write = '1' then
            wb_dat_o <= (others => '0');
          else
            wb_dat_o <= cmd_rdata;
          end if;
        end if;
      elsif src_response = '1' then
        src_response <= '0';
      elsif src_selected = '1' and accept_en = '1' then
        src_aborted <= '0';
        if src_supported = '0' or wb_sel_i = NO_LANES then
          src_response <= '1';
          src_failed   <= not src_supported;
          wb_dat_o     <= (others => '0');
        else
          cmd_valid <= '1';
          cmd_addr  <= src_address;
          cmd_size  <= src_size;
          cmd_mask  <= wb_sel_i;
          cmd_write <= wb_we_i;
          cmd_wdata <= wb_dat_i;
        end if;
      end if;
    end if;
  end process p_src_wb_cycle;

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
