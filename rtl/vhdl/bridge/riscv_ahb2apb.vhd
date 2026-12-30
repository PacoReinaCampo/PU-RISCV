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
--              AHB-Lite to APB4 bridge                                       --
--              AHB4 to APB4 Bridge                                           --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- AHB-Lite to APB4 bridge. One downstream transfer at a time.
-- Both ports use the same rising clock, active-low reset and 32/64-bit data width.
-- Byte addresses select little-endian lanes. No clock or data width conversion.
-- APB and BackBone use aligned words. Narrow reads require word-readable targets.
entity riscv_ahb2apb is
  generic (
    -- Address and data widths are in bits. Each byte has one strobe.
    PLEN : positive := 64;
    XLEN : positive := 64
  );
  port (
    -- Shared rising clock and asynchronous active-low reset.
    clk   : in    std_logic;
    rst_l : in    std_logic;
    -- AHB4 address and control.
    ahb4_hsel      : in    std_logic;
    ahb4_haddr     : in    std_logic_vector(PLEN - 1 downto 0);
    ahb4_htrans    : in    std_logic_vector(2 - 1 downto 0);
    ahb4_hwrite    : in    std_logic;
    ahb4_hsize     : in    std_logic_vector(3 - 1 downto 0);
    ahb4_hburst    : in    std_logic_vector(3 - 1 downto 0);
    ahb4_hprot     : in    std_logic_vector(4 - 1 downto 0);
    ahb4_hmastlock : in    std_logic;
    ahb4_hreadyin  : in    std_logic;
    -- AHB4 write data.
    ahb4_hwdata : in    std_logic_vector(XLEN - 1 downto 0);
    -- AHB4 read data and response.
    ahb4_hrdata    : out   std_logic_vector(XLEN - 1 downto 0);
    ahb4_hreadyout : out   std_logic;
    ahb4_hresp     : out   std_logic;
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
end entity riscv_ahb2apb;

-- The registered command retains ownership until the target reports completion.
architecture rtl of riscv_ahb2apb is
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
  -- Types
  ------------------------------------------------------------------------------
  -- Preserve the address phase until the corresponding data phase completes.

  type src_state_t is (STATE_IDLE, STATE_WDATA, STATE_WAIT, STATE_OK, STATE_ERROR_FIRST, STATE_ERROR_LAST);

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

  -- Current phase of the accepted AHB transfer.
  signal src_state : src_state_t;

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

  -- AHB-Lite terminates an ERROR with a low-ready cycle and a high-ready cycle.
  ahb4_hresp     <= '1' when src_state = STATE_ERROR_FIRST or src_state = STATE_ERROR_LAST else '0';
  ahb4_hreadyout <= '1' when rst_l = '0' or (src_state = STATE_IDLE and accept_en = '1') or
                      src_state = STATE_OK or src_state = STATE_ERROR_LAST else '0';

  -- The last cycle of any response may also accept the next address.
  -- Each NONSEQ or SEQ beat becomes one independent downstream command.
  p_src_ahb_transfer : process (clk, rst_l)
  begin
    if rst_l = '0' then
      src_state   <= STATE_IDLE;
      cmd_valid   <= '0';
      cmd_write   <= '0';
      cmd_addr    <= (others => '0');
      cmd_wdata   <= (others => '0');
      cmd_mask    <= NO_LANES;
      cmd_size    <= (others => '0');
      cmd_prot    <= (others => '0');
      ahb4_hrdata <= (others => '0');
    elsif rising_edge(clk) then
      case src_state is
        when STATE_IDLE | STATE_OK | STATE_ERROR_LAST =>
          if ahb4_hreadyin = '1' and ahb4_hreadyout = '1' then
            src_state <= STATE_IDLE;
            if ahb4_hsel = '1' and ahb4_htrans(1) = '1' then
              cmd_addr  <= ahb4_haddr;
              cmd_write <= ahb4_hwrite;
              cmd_size  <= ahb4_hsize;
              cmd_mask  <= lane_mask(ahb4_haddr, ahb4_hsize);
              cmd_prot  <= (not ahb4_hprot(0)) & '0' & ahb4_hprot(1);
              -- Locks cannot be guaranteed across an independent bus.
              if ahb4_hmastlock = '1' or lane_mask(ahb4_haddr, ahb4_hsize) = NO_LANES then
                src_state <= STATE_ERROR_FIRST;
              elsif ahb4_hwrite = '1' then
                src_state <= STATE_WDATA;
              else
                cmd_valid <= '1';
                src_state <= STATE_WAIT;
              end if;
            end if;
          end if;
        when STATE_WDATA =>
          cmd_wdata <= ahb4_hwdata;
          cmd_valid <= '1';
          src_state <= STATE_WAIT;
        when STATE_WAIT =>
          if cmd_done = '1' then
            cmd_valid <= '0';
            if cmd_error = '1' then
              src_state <= STATE_ERROR_FIRST;
            else
              if cmd_write = '0' then
                ahb4_hrdata <= cmd_rdata;
              end if;
              src_state <= STATE_OK;
            end if;
          end if;
        when STATE_ERROR_FIRST =>
          src_state <= STATE_ERROR_LAST;
      end case;
    end if;
  end process p_src_ahb_transfer;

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
