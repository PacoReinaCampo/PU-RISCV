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
--              APB4 to Wishbone bridge                                       --
--              APB4 to WishBone Bridge                                       --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- APB4 to Wishbone Classic bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
-- APB and BackBone use aligned words. Narrow reads require word-readable targets.
entity riscv_apb2wb is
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
    -- WishBone control and address.
    wb_cyc_o : out   std_logic;
    wb_stb_o : out   std_logic;
    wb_we_o  : out   std_logic;
    wb_adr_o : out   std_logic_vector(PLEN - 1 downto 0);
    wb_sel_o : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    wb_cti_o : out   std_logic_vector(3 - 1 downto 0);
    wb_bte_o : out   std_logic_vector(2 - 1 downto 0);
    -- WishBone data.
    wb_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
    wb_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
    -- WishBone termination and flow control.
    wb_ack_i : in    std_logic;
    wb_err_i : in    std_logic;
    wb_rty_i : in    std_logic_vector(3 - 1 downto 0)
  );
end entity riscv_apb2wb;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_apb2wb is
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

  -- A retry is a terminal error because a replay could duplicate a side effect.
  signal dst_retry : std_logic;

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

  -- Present a word-aligned byte address. SEL retains the original byte lanes.
  wb_adr_o <= std_logic_vector(shift_left(shift_right(unsigned(cmd_addr), LSB), LSB));
  wb_sel_o <= cmd_mask;
  wb_dat_o <= cmd_wdata;
  wb_we_o  <= cmd_write;
  wb_cyc_o <= cmd_valid;
  wb_stb_o <= cmd_valid;
  wb_cti_o <= "000";
  wb_bte_o <= "00";

  -- Keep the entire Classic cycle active until a qualified termination.
  dst_retry <= wb_rty_i(2) or wb_rty_i(1) or wb_rty_i(0);
  cmd_done  <= cmd_valid and (wb_ack_i or wb_err_i or dst_retry);
  cmd_error <= cmd_valid and (wb_err_i or dst_retry);
  cmd_rdata <= wb_dat_i;
end architecture rtl;
