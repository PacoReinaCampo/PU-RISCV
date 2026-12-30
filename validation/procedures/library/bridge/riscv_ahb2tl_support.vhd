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
--              AHB to TL bridge support                                      --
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
package riscv_ahb2tl_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_ahb2tl is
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
  end component riscv_ahb2tl;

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
end package riscv_ahb2tl_procedures_pkg;

-- Reference values and clock timing are independent of observed DUT outputs.
package body riscv_ahb2tl_procedures_pkg is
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

end package body riscv_ahb2tl_procedures_pkg;
