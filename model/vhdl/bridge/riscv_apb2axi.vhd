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
--              APB4 to AXI4 bridge                                           --
--              APB4 to AXI4 Bridge                                           --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- APB4 to AXI4 single-beat bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
-- APB and BackBone use aligned words. Narrow reads require word-readable targets.
-- AXI supports naturally aligned INCR/FIXED singles without exclusive access.
entity riscv_apb2axi is
  generic (
    -- Address and data widths are in bits. Each byte has one strobe.
    PLEN           : positive := 64;
    XLEN           : positive := 64;
    AXI_ID_WIDTH   : positive := 10;
    AXI_USER_WIDTH : positive := 10
  );
  port (
    -- Shared rising clock and asynchronous active-low reset.
    clk   : in    std_logic;
    rst_l : in    std_logic;
    -- APB4 selection and control.
    psel    : in    std_logic;
    penable : in    std_logic;
    pwrite  : in    std_logic;
    pprot   : in    std_logic_vector(3 - 1 downto 0);
    -- APB4 address, write data and byte strobes.
    paddr  : in    std_logic_vector(PLEN - 1 downto 0);
    pwdata : in    std_logic_vector(XLEN - 1 downto 0);
    pstrb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    -- APB4 read data and response.
    prdata  : out   std_logic_vector(XLEN - 1 downto 0);
    pready  : out   std_logic;
    pslverr : out   std_logic;
    -- AXI4 write address.
    axi4_aw_id     : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi4_aw_addr   : out   std_logic_vector(PLEN - 1 downto 0);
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
    axi4_w_data  : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_w_strb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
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
    axi4_ar_addr   : out   std_logic_vector(PLEN - 1 downto 0);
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
    axi4_r_data  : in    std_logic_vector(XLEN - 1 downto 0);
    axi4_r_resp  : in    std_logic_vector(2 - 1 downto 0);
    axi4_r_last  : in    std_logic;
    axi4_r_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi4_r_valid : in    std_logic;
    axi4_r_ready : out   std_logic
  );
end entity riscv_apb2axi;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_apb2axi is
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

  -- Track the selected SETUP and retain the result until ACCESS completes.
  signal src_setup    : std_logic;
  signal src_response : std_logic;
  signal src_error    : std_logic;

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
  a_geometry : assert (XLEN = 32 or XLEN = 64) and PLEN >= LSB
    report "Unsupported bridge geometry" severity failure;
  accept_en <= rst_l;

  -- Only a selected ACCESS can observe a terminal response.
  pready   <= psel and penable and src_response;
  pslverr  <= pready and src_error;
  cmd_size <= FULL_SIZE;

  -- Preserve PPROT for destinations supporting AMBA protection attributes.
  -- Never start an external transfer before ACCESS or issue it twice on waits.
  p_src_apb : process (clk, rst_l)
  begin
    if rst_l = '0' then
      src_setup    <= '0';
      src_response <= '0';
      src_error    <= '0';
      cmd_valid    <= '0';
      cmd_write    <= '0';
      cmd_addr     <= (others => '0');
      cmd_wdata    <= (others => '0');
      cmd_mask     <= NO_LANES;
      cmd_prot     <= (others => '0');
      prdata       <= (others => '0');
    elsif rising_edge(clk) then
      if cmd_valid = '1' then
        if cmd_done = '1' then
          cmd_valid    <= '0';
          src_response <= '1';
          src_error    <= cmd_error;
          if cmd_write = '0' and cmd_error = '0' then
            prdata <= cmd_rdata;
          end if;
        end if;
      elsif src_response = '1' then
        if pready = '1' then
          src_response <= '0';
        end if;
      elsif psel = '1' and penable = '0' then
        src_setup <= '1';
        cmd_write <= pwrite;
        cmd_addr  <= paddr;
        cmd_wdata <= pwdata;
        if pwrite = '1' then
          cmd_mask <= pstrb;
        else
          cmd_mask <= ALL_LANES;
        end if;
        cmd_prot <= pprot;
        prdata   <= (others => '0');
        if lane_mask(paddr, FULL_SIZE) = NO_LANES or
           (pwrite = '0' and pstrb /= NO_LANES) then
          src_error <= '1';
        else
          src_error <= '0';
        end if;
      elsif psel = '0' then
        src_setup <= '0';
      elsif src_setup = '1' and accept_en = '1' then
        src_setup <= '0';
        -- Misalignment and illegal read strobes fail. Empty writes are no-ops.
        if src_error = '1' or cmd_mask = NO_LANES then
          src_response <= '1';
        else
          cmd_valid <= '1';
        end if;
      end if;
    end if;
  end process p_src_apb;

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
