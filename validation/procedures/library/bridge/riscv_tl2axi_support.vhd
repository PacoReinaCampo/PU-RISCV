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
--              TL to AXI bridge support                                      --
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
package riscv_tl2axi_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_tl2axi is
    generic (
      -- Address and data widths are in bits. Each byte has one strobe.
      PLEN            : positive := 64;
      XLEN            : positive := 64;
      AXI_ID_WIDTH    : positive := 10;
      AXI_USER_WIDTH  : positive := 10;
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
  end component riscv_tl2axi;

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
end package riscv_tl2axi_procedures_pkg;

-- Reference values and clock timing are independent of observed DUT outputs.
package body riscv_tl2axi_procedures_pkg is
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

end package body riscv_tl2axi_procedures_pkg;
