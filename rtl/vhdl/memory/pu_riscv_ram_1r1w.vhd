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
--              Memory - 1R1W RAM Block                                       --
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

-- Independent read and write ports with collision handling.
entity pu_riscv_ram_1r1w is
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

    -- Write side
    waddr_i : in    std_logic_vector(ABITS - 1 downto 0);
    din_i   : in    std_logic_vector(DBITS - 1 downto 0);
    we_i    : in    std_logic;
    be_i    : in    std_logic_vector((DBITS + 7) / 8 - 1 downto 0);

    -- Read side
    raddr_i : in    std_logic_vector(ABITS - 1 downto 0);
    re_i    : in    std_logic;
    dout_o  : out   std_logic_vector(DBITS - 1 downto 0)
  );
end pu_riscv_ram_1r1w;

-- Select the storage implementation and track simultaneous accesses to the same address.
architecture rtl of pu_riscv_ram_1r1w is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_ram_1r1w_generic
    generic (
      -- Address and data widths.
      ABITS : integer := 10;
      DBITS : integer := 32
    );
    port (
      -- Reset and clock connections.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      -- Write address and payload.
      waddr_i : in    std_logic_vector(ABITS - 1 downto 0);
      din_i   : in    std_logic_vector(DBITS - 1 downto 0);
      we_i    : in    std_logic;
      be_i    : in    std_logic_vector((DBITS + 7) / 8 - 1 downto 0);

      -- Read address and data.
      raddr_i : in    std_logic_vector(ABITS - 1 downto 0);
      dout_o  : out   std_logic_vector(DBITS - 1 downto 0)
    );
  end component;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Read and write collision handling.
  -- Only selected byte lanes bypass the registered old word on a collision.
  signal bypass_mask : std_logic_vector((DBITS + 7) / 8 - 1 downto 0);
  signal mem_dout    : std_logic_vector(DBITS - 1 downto 0);
  signal din_dly     : std_logic_vector(DBITS - 1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Select inferred storage for the generic technology.
  gen_generic_memory : if (TECHNOLOGY = "GENERIC") generate
    -- GENERIC  -- inferrable memory
    u_ram : pu_riscv_ram_1r1w_generic
      generic map (
        ABITS => ABITS,
        DBITS => DBITS
      )
      port map (
        rst_ni => rst_ni,
        clk_i  => clk_i,

        waddr_i => waddr_i,
        din_i   => din_i,
        we_i    => we_i,
        be_i    => be_i,

        raddr_i => raddr_i,
        dout_o  => mem_dout
      );

  end generate gen_generic_memory;

  -- Align the collision mask and write data with the synchronous read port.
  p_detect_contention : process (clk_i)
  begin
    if rising_edge(clk_i) then
      din_dly <= din_i;
      if we_i = '1' and re_i = '1' and raddr_i = waddr_i then
        bypass_mask <= be_i;
      else
        bypass_mask <= (others => '0');
      end if;
    end if;
  end process p_detect_contention;

  -- Disabled lanes keep their stored bits, including a partial final byte.
  gen_bypass_bit : for bit_index in 0 to DBITS - 1 generate
    select_data : dout_o(bit_index) <= din_dly(bit_index) when bypass_mask(bit_index / 8) = '1'
                                         else mem_dout(bit_index);
  end generate gen_bypass_bit;

end architecture rtl;
