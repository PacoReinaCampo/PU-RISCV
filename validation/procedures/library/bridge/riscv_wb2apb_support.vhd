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
--              WB to APB bridge support                                      --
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
package riscv_wb2apb_procedures_pkg is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Use the same scalar and vector ports for VHDL and mixed-language binding.
  component riscv_wb2apb is
    generic (
      -- Address and data widths are in bits. Each byte has one strobe.
      PLEN : positive := 64;
      XLEN : positive := 64
    );
    port (
      -- Shared rising clock and asynchronous active-low reset.
      clk   : in    std_logic;
      rst_l : in    std_logic;
      -- WishBone control and address.
      wb_cyc_i : in    std_logic;
      wb_stb_i : in    std_logic;
      wb_we_i  : in    std_logic;
      wb_adr_i : in    std_logic_vector(PLEN - 1 downto 0);
      wb_sel_i : in    std_logic_vector(XLEN / 8 - 1 downto 0);
      wb_cti_i : in    std_logic_vector(3 - 1 downto 0);
      wb_bte_i : in    std_logic_vector(2 - 1 downto 0);
      -- WishBone data.
      wb_dat_i : in    std_logic_vector(XLEN - 1 downto 0);
      wb_dat_o : out   std_logic_vector(XLEN - 1 downto 0);
      -- WishBone termination and flow control.
      wb_ack_o : out   std_logic;
      wb_err_o : out   std_logic;
      wb_rty_o : out   std_logic_vector(3 - 1 downto 0);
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
  end component riscv_wb2apb;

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
end package riscv_wb2apb_procedures_pkg;

-- Reference values and clock timing are independent of observed DUT outputs.
package body riscv_wb2apb_procedures_pkg is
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

end package body riscv_wb2apb_procedures_pkg;
