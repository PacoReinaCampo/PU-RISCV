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
--              BackBone to APB4 bridge                                       --
--              BackBone to APB4 Bridge                                       --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- BackBone Extended to APB4 bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
-- APB and BackBone use aligned words. Narrow reads require word-readable targets.
entity riscv_bb2apb is
  generic (
    -- Address and data widths are in bits. Each byte has one strobe.
    PLEN : positive := 64;
    XLEN : positive := 64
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
    -- APB4 selection and control.
    psel    : out   std_logic;
    penable : out   std_logic;
    pwrite  : out   std_logic;
    pprot   : out   std_logic_vector(3 - 1 downto 0);
    -- APB4 address, write data and byte strobes.
    paddr  : out   std_logic_vector(PLEN - 1 downto 0);
    pwdata : out   std_logic_vector(XLEN - 1 downto 0);
    pstrb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    -- APB4 read data and response.
    prdata  : in    std_logic_vector(XLEN - 1 downto 0);
    pready  : in    std_logic;
    pslverr : in    std_logic
  );
end entity riscv_bb2apb;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_bb2apb is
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

  -- BackBone addresses are byte offsets aligned to the full data word.
  signal src_aligned : std_logic;

  -- A low phase bit selects SETUP for each new request.
  signal dst_access : std_logic;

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

  -- APB addresses select aligned words. Preserve byte positions and protection.
  psel      <= cmd_valid;
  penable   <= cmd_valid and dst_access;
  paddr     <= std_logic_vector(shift_left(shift_right(unsigned(cmd_addr), LSB), LSB));
  pprot     <= cmd_prot;
  pwrite    <= cmd_write;
  pwdata    <= cmd_wdata;
  pstrb     <= cmd_mask when cmd_write = '1' else NO_LANES;
  cmd_done  <= psel and penable and pready;
  cmd_error <= cmd_done and pslverr;
  cmd_rdata <= prdata;

  -- Hold ACCESS across wait states and return to SETUP after each completion.
  p_dst_apb : process (clk, rst_l)
  begin
    if rst_l = '0' then
      dst_access <= '0';
    elsif rising_edge(clk) then
      dst_access <= cmd_valid and not cmd_done;
    end if;
  end process p_dst_apb;

end architecture rtl;
