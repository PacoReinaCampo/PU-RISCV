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
--              BackBone to AXI4 bridge                                       --
--              BackBone to AXI4 Bridge                                       --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- BackBone Extended to AXI4 single-beat bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
-- APB and BackBone use aligned words. Narrow reads require word-readable targets.
-- AXI supports naturally aligned INCR/FIXED singles without exclusive access.
entity riscv_bb2axi is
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
    -- BackBone request.
    req_valid : in    std_logic;
    req_ready : out   std_logic;
    req_write : in    std_logic;
    req_addr  : in    std_logic_vector(PLEN - 1 downto 0);
    req_wdata : in    std_logic_vector(XLEN - 1 downto 0);
    req_strb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    -- BackBone response.
    rsp_valid : out   std_logic;
    rsp_ready : in    std_logic;
    rsp_rdata : out   std_logic_vector(XLEN - 1 downto 0);
    rsp_error : out   std_logic;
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
end entity riscv_bb2axi;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_bb2axi is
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

  -- BackBone addresses are byte offsets aligned to the full data word.
  signal src_aligned : std_logic;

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

  -- A pending command or stalled response owns the single BackBone slot.
  req_ready   <= accept_en and not cmd_valid and not rsp_valid;
  src_aligned <= '1' when req_addr(LSB - 1 downto 0) = (LSB - 1 downto 0 => '0') else '0';
  cmd_size    <= FULL_SIZE;
  cmd_prot    <= "000";

  -- Retire empty writes locally and never issue a misaligned request.
  p_src_backbone : process (clk, rst_l)
  begin
    if rst_l = '0' then
      cmd_valid <= '0';
      cmd_write <= '0';
      cmd_addr  <= (others => '0');
      cmd_wdata <= (others => '0');
      cmd_mask  <= NO_LANES;
      rsp_valid <= '0';
      rsp_error <= '0';
      rsp_rdata <= (others => '0');
    elsif rising_edge(clk) then
      if req_valid = '1' and req_ready = '1' then
        rsp_rdata <= (others => '0');
        rsp_error <= not src_aligned;
        if src_aligned = '0' or (req_write = '1' and req_strb = NO_LANES) then
          rsp_valid <= '1';
        else
          cmd_valid <= '1';
          cmd_write <= req_write;
          cmd_addr  <= req_addr;
          cmd_wdata <= req_wdata;
          if req_write = '1' then
            cmd_mask <= req_strb;
          else
            cmd_mask <= ALL_LANES;
          end if;
        end if;
      elsif cmd_valid = '1' and cmd_done = '1' then
        cmd_valid <= '0';
        rsp_valid <= '1';
        rsp_error <= cmd_error;
        if cmd_write = '0' and cmd_error = '0' then
          rsp_rdata <= cmd_rdata;
        end if;
      elsif rsp_valid = '1' and rsp_ready = '1' then
        rsp_valid <= '0';
      end if;
    end if;
  end process p_src_backbone;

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
