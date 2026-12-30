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
--              TileLink to AHB-Lite bridge                                   --
--              TileLink to AHB4 Bridge                                       --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- TileLink UL to AHB-Lite bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
entity riscv_tl2ahb is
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
    -- TileLink request a.
    tl_a_valid   : in    std_logic;
    tl_a_ready   : out   std_logic;
    tl_a_opcode  : in    std_logic_vector(3 - 1 downto 0);
    tl_a_param   : in    std_logic_vector(3 - 1 downto 0);
    tl_a_size    : in    std_logic_vector(3 - 1 downto 0);
    tl_a_source  : in    std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
    tl_a_address : in    std_logic_vector(PLEN - 1 downto 0);
    tl_a_mask    : in    std_logic_vector(XLEN / 8 - 1 downto 0);
    tl_a_data    : in    std_logic_vector(XLEN - 1 downto 0);
    tl_a_corrupt : in    std_logic;
    -- TileLink response d.
    tl_d_valid   : out   std_logic;
    tl_d_ready   : in    std_logic;
    tl_d_opcode  : out   std_logic_vector(3 - 1 downto 0);
    tl_d_param   : out   std_logic_vector(2 - 1 downto 0);
    tl_d_size    : out   std_logic_vector(3 - 1 downto 0);
    tl_d_source  : out   std_logic_vector(TL_SOURCE_WIDTH - 1 downto 0);
    tl_d_sink    : out   std_logic;
    tl_d_denied  : out   std_logic;
    tl_d_data    : out   std_logic_vector(XLEN - 1 downto 0);
    tl_d_corrupt : out   std_logic;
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
end entity riscv_tl2ahb;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_tl2ahb is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Lane geometry for a naturally aligned, single-beat command.
  constant LANES     : positive                             := XLEN / 8;
  constant LSB       : positive                             := 2 + XLEN / 64;
  constant FULL_SIZE : std_logic_vector(2 downto 0)         := std_logic_vector(to_unsigned(LSB, 3));
  constant ALL_LANES : std_logic_vector(LANES - 1 downto 0) := (others => '1');
  constant NO_LANES  : std_logic_vector(LANES - 1 downto 0) := (others => '0');

  -- TileLink-UL opcodes and byte lanes for the current A-channel offer.
  constant OPCODE_TL_GET     : std_logic_vector(2 downto 0) := "100";
  constant OPCODE_TL_FULL    : std_logic_vector(2 downto 0) := "000";
  constant OPCODE_TL_PARTIAL : std_logic_vector(2 downto 0) := "001";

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

  -- Validate opcode and enabled lanes against the transfer size.
  signal src_expected_mask : std_logic_vector(LANES - 1 downto 0);
  signal src_request_ok    : std_logic;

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

  -- A single outstanding transfer owns both the command and its D response.
  tl_a_ready <= rst_l and accept_en and not cmd_valid and not tl_d_valid;
  tl_d_param <= "00";
  tl_d_sink  <= '0';
  cmd_prot   <= "000";

  -- Reject unsupported opcodes, corrupt data and out-of-range byte enables.
  src_expected_mask <= lane_mask(tl_a_address, tl_a_size);
  src_request_ok    <= '1' when tl_a_corrupt = '0' and tl_a_param = "000" and
                         src_expected_mask /= NO_LANES and
                         (((tl_a_opcode = OPCODE_TL_GET or tl_a_opcode = OPCODE_TL_FULL) and
                          tl_a_mask = src_expected_mask) or
                         (tl_a_opcode = OPCODE_TL_PARTIAL and (tl_a_mask and not src_expected_mask) = NO_LANES))
                         else '0';

  -- Return the original source and size even for a locally denied request.
  p_src_tilelink : process (clk, rst_l)
  begin
    if rst_l = '0' then
      cmd_valid    <= '0';
      cmd_write    <= '0';
      cmd_addr     <= (others => '0');
      cmd_wdata    <= (others => '0');
      cmd_mask     <= NO_LANES;
      cmd_size     <= (others => '0');
      tl_d_valid   <= '0';
      tl_d_opcode  <= (others => '0');
      tl_d_size    <= (others => '0');
      tl_d_source  <= (others => '0');
      tl_d_denied  <= '0';
      tl_d_corrupt <= '0';
      tl_d_data    <= (others => '0');
    elsif rising_edge(clk) then
      if tl_a_valid = '1' and tl_a_ready = '1' then
        if tl_a_opcode = OPCODE_TL_GET then
          tl_d_opcode  <= "001";
          tl_d_corrupt <= not src_request_ok;
        else
          tl_d_opcode  <= "000";
          tl_d_corrupt <= '0';
        end if;
        tl_d_size   <= tl_a_size;
        tl_d_source <= tl_a_source;
        tl_d_data   <= (others => '0');
        tl_d_denied <= not src_request_ok;
        if src_request_ok = '1' and tl_a_mask /= NO_LANES then
          cmd_valid <= '1';
          if tl_a_opcode = OPCODE_TL_GET then
            cmd_write <= '0';
          else
            cmd_write <= '1';
          end if;
          cmd_addr  <= tl_a_address;
          cmd_wdata <= tl_a_data;
          cmd_mask  <= tl_a_mask;
          cmd_size  <= tl_a_size;
        else
          -- An empty PutPartialData is acknowledged without a bus access.
          tl_d_valid <= '1';
        end if;
      elsif cmd_valid = '1' and cmd_done = '1' then
        cmd_valid    <= '0';
        tl_d_valid   <= '1';
        tl_d_denied  <= cmd_error;
        tl_d_corrupt <= cmd_error and not cmd_write;
        if cmd_write = '0' and cmd_error = '0' then
          tl_d_data <= cmd_rdata;
        end if;
      elsif tl_d_valid = '1' and tl_d_ready = '1' then
        tl_d_valid <= '0';
      end if;
    end if;
  end process p_src_tilelink;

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
