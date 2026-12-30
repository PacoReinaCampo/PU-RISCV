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
--              AXI to AHB bridge support                                     --
--              Procedure-based verification                                  --
--                                                                            --
--------------------------------------------------------------------------------

-- SPDX-License-Identifier: MIT
--------------------------------------------------------------------------------
-- Author(s):
--   PU-RISCV contributors

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Keep the component contract and timing helpers local to this bridge.
package riscv_axi2ahb_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_axi2ahb is
    generic (
      -- Address and data widths are in bits. Each byte has one strobe.
      AXI_ID_WIDTH   : positive := 10;
      AXI_ADDR_WIDTH : positive := 64;
      AXI_DATA_WIDTH : positive := 64;
      AXI_STRB_WIDTH : positive := AXI_DATA_WIDTH / 8;
      AXI_USER_WIDTH : positive := 10;
      AHB_ADDR_WIDTH : positive := 64;
      AHB_DATA_WIDTH : positive := 64
    );
    port (
      -- Shared rising clock and asynchronous active-low reset.
      clk          : in    std_logic;
      rst_l        : in    std_logic;
      scan_mode    : in    std_logic;
      bus_clk_en   : in    std_logic;
      clk_override : in    std_logic;
      -- AXI4 write address.
      axi4_aw_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
      axi4_aw_addr   : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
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
      axi4_w_data  : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
      axi4_w_strb  : in    std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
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
      axi4_ar_addr   : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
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
      axi4_r_data  : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
      axi4_r_resp  : out   std_logic_vector(2 - 1 downto 0);
      axi4_r_last  : out   std_logic;
      axi4_r_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
      axi4_r_valid : out   std_logic;
      axi4_r_ready : in    std_logic;
      -- AHB4 address and control.
      ahb4_hsel      : out   std_logic;
      ahb4_haddr     : out   std_logic_vector(AHB_ADDR_WIDTH - 1 downto 0);
      ahb4_htrans    : out   std_logic_vector(2 - 1 downto 0);
      ahb4_hwrite    : out   std_logic;
      ahb4_hsize     : out   std_logic_vector(3 - 1 downto 0);
      ahb4_hburst    : out   std_logic_vector(3 - 1 downto 0);
      ahb4_hprot     : out   std_logic_vector(4 - 1 downto 0);
      ahb4_hmastlock : out   std_logic;
      ahb4_hreadyin  : out   std_logic;
      -- AHB4 write data.
      ahb4_hwdata : out   std_logic_vector(AHB_DATA_WIDTH - 1 downto 0);
      -- AHB4 read data and response.
      ahb4_hrdata    : in    std_logic_vector(AHB_DATA_WIDTH - 1 downto 0);
      ahb4_hreadyout : in    std_logic;
      ahb4_hresp     : in    std_logic
    );
  end component riscv_axi2ahb;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Select the expected bus response without reading the DUT output.
  function choose (
    -- The condition chooses between two equally sized transfer fields.
    flag     : std_logic;
    on_true  : std_logic_vector;
    on_false : std_logic_vector
  ) return std_logic_vector;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Advance the clock by one period and sample after register updates.
  procedure tick (
    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- Drive only the clock connected to this bridge instance.
    signal clk : out std_logic
  );
end package riscv_axi2ahb_procedures_pkg;

-- Reference values and clock timing are independent of observed DUT outputs.
package body riscv_axi2ahb_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Select the expected bus response without reading the DUT output.
  function choose (
    -- The condition chooses between two equally sized transfer fields.
    flag     : std_logic;
    on_true  : std_logic_vector;
    on_false : std_logic_vector
  ) return std_logic_vector is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    if flag = '1' then
      return on_true;
    end if;
    return on_false;
  end function choose;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Advance the clock by one period and sample after register updates.
  procedure tick (
    -- Drive only the clock connected to this bridge instance.
    signal clk : out std_logic
  ) is
  begin
    wait for 5 ns;
    clk <= '1';
    wait for 5 ns;
    clk <= '0';
  end procedure tick;

end package body riscv_axi2ahb_procedures_pkg;
