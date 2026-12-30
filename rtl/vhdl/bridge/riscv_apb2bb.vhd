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
--              APB4 to BackBone bridge                                       --
--              APB4 to BackBone Bridge                                       --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- APB4 to BackBone Extended bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
-- APB and BackBone use aligned words. Narrow reads require word-readable targets.
entity riscv_apb2bb is
  generic (
    -- Address and data widths are in bits. Each byte has one strobe.
    PLEN : positive := 64;
    XLEN : positive := 64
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
    -- BackBone request.
    req_valid : out   std_logic;
    req_ready : in    std_logic;
    req_write : out   std_logic;
    req_addr  : out   std_logic_vector(PLEN - 1 downto 0);
    req_wdata : out   std_logic_vector(XLEN - 1 downto 0);
    req_strb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    -- BackBone response.
    rsp_valid : in    std_logic;
    rsp_ready : out   std_logic;
    rsp_rdata : in    std_logic_vector(XLEN - 1 downto 0);
    rsp_error : in    std_logic
  );
end entity riscv_apb2bb;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_apb2bb is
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

  -- Track the selected SETUP and retain the result until ACCESS completes.
  signal src_setup    : std_logic;
  signal src_response : std_logic;
  signal src_error    : std_logic;

  -- Separate request acceptance from the registered BackBone response.
  signal dst_wait_reply : std_logic;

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

  -- Byte enables retain their lane positions relative to the aligned word.
  req_addr  <= std_logic_vector(shift_left(shift_right(unsigned(cmd_addr), LSB), LSB));
  req_valid <= cmd_valid and not dst_wait_reply;
  req_write <= cmd_write;
  req_wdata <= cmd_wdata;
  req_strb  <= cmd_mask when cmd_write = '1' else NO_LANES;
  rsp_ready <= dst_wait_reply;
  cmd_done  <= dst_wait_reply and rsp_valid;
  cmd_error <= rsp_error;
  cmd_rdata <= rsp_rdata;

  -- Suppress duplicate requests until the accepted command completes.
  p_dst_backbone : process (clk, rst_l)
  begin
    if rst_l = '0' then
      dst_wait_reply <= '0';
    elsif rising_edge(clk) then
      if cmd_done = '1' then
        dst_wait_reply <= '0';
      elsif req_valid = '1' and req_ready = '1' then
        dst_wait_reply <= '1';
      end if;
    end if;
  end process p_dst_backbone;

end architecture rtl;
