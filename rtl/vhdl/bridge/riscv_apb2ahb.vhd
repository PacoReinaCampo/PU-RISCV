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
--              APB4 to AHB-Lite bridge                                       --
--              APB4 to AHB4 Bridge                                           --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- APB4 to AHB-Lite bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
-- APB and BackBone use aligned words. Narrow reads require word-readable targets.
entity riscv_apb2ahb is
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
    -- AHB4 address and control.
    ahb4_hsel      : out   std_logic;
    ahb4_haddr     : out   std_logic_vector(PLEN - 1 downto 0);
    ahb4_htrans    : out   std_logic_vector(2 - 1 downto 0);
    ahb4_hwrite    : out   std_logic;
    ahb4_hsize     : out   std_logic_vector(3 - 1 downto 0);
    ahb4_hburst    : out   std_logic_vector(3 - 1 downto 0);
    ahb4_hprot     : out   std_logic_vector(4 - 1 downto 0);
    ahb4_hmastlock : out   std_logic;
    ahb4_hreadyin  : out   std_logic;
    -- AHB4 write data.
    ahb4_hwdata : out   std_logic_vector(XLEN - 1 downto 0);
    -- AHB4 read data and response.
    ahb4_hrdata    : in    std_logic_vector(XLEN - 1 downto 0);
    ahb4_hreadyout : in    std_logic;
    ahb4_hresp     : in    std_logic
  );
end entity riscv_apb2ahb;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_apb2ahb is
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
