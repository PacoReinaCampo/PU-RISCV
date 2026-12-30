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
--              Memory - 1RW (SP) Memory Block                                --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2017-2018 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Shared read and write port memory wrapper.
entity pu_riscv_ram_1rw is
  generic (
    -- Address and data widths.
    ABITS      : integer := 10;
    DBITS      : integer := 32;
    TECHNOLOGY : string  := "GENERIC"
  );
  port (
    -- Reset and clock connections.
    rst_ni : in    std_logic;
    clk_i  : in    std_logic;

    -- Request address and attributes.
    addr_i : in    std_logic_vector(ABITS - 1 downto 0);
    we_i   : in    std_logic;
    be_i   : in    std_logic_vector((DBITS + 7) / 8 - 1 downto 0);
    din_i  : in    std_logic_vector(DBITS - 1 downto 0);
    dout_o : out   std_logic_vector(DBITS - 1 downto 0)
  );
end pu_riscv_ram_1rw;

-- Select the implementation for the shared address port.
architecture rtl of pu_riscv_ram_1rw is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_ram_1rw_generic
    generic (
      -- Address and data widths.
      ABITS : integer := 10;
      DBITS : integer := 32
    );
    port (
      -- Reset and clock connections.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      -- Request address and attributes.
      addr_i : in    std_logic_vector(ABITS - 1 downto 0);
      we_i   : in    std_logic;
      be_i   : in    std_logic_vector((DBITS + 7) / 8 - 1 downto 0);
      din_i  : in    std_logic_vector(DBITS - 1 downto 0);
      dout_o : out   std_logic_vector(DBITS - 1 downto 0)
    );
  end component;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Select inferred storage for the generic technology.
  gen_generic_memory : if (TECHNOLOGY = "GENERIC") generate
    -- GENERIC -- inferrable memory
    u_ram : pu_riscv_ram_1rw_generic
      generic map (
        ABITS => ABITS,
        DBITS => DBITS
      )
      port map (
        rst_ni => rst_ni,
        clk_i  => clk_i,

        addr_i => addr_i,
        we_i   => we_i,
        be_i   => be_i,
        din_i  => din_i,
        dout_o => dout_o
      );

  end generate gen_generic_memory;

end rtl;
