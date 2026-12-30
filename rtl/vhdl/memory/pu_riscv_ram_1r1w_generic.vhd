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
--              Memory - Technology Independent (Inferrable) Memory Wrapper   --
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
  use work.vhdl_pkg.all;

-- Inferred memory with separate read and write ports.
entity pu_riscv_ram_1r1w_generic is
  generic (
    -- Address and data widths.
    ABITS : integer := 10;
    DBITS : integer := 32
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
    dout_o  : out   std_logic_vector(DBITS - 1 downto 0)
  );
end pu_riscv_ram_1r1w_generic;

-- Apply write enables to individual lanes while sampling the read port.
architecture rtl of pu_riscv_ram_1r1w_generic is
  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  signal mem_array : std_logic_matrix_t(2 ** ABITS - 1 downto 0)(DBITS - 1 downto 0);  -- memory array

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- A single driver owns the entire array, including partially enabled words.
  -- Both write and byte enables are active high on this port.
  p_write_word : process (clk_i)
  begin
    if rising_edge(clk_i) then
      if we_i = '1' then
        for bit_index in 0 to DBITS - 1 loop
          if be_i(bit_index / 8) = '1' then
            mem_array(to_integer(unsigned(waddr_i)))(bit_index) <= din_i(bit_index);
          end if;
        end loop;
      end if;
    end if;
  end process p_write_word;

  -- Return the stored word on a simultaneous read and write.
  p_read_data : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      -- Preserve unknown data on speculative reads before reset instead of
      -- selecting a real word at address zero.
      if is_x(raddr_i) then
        dout_o <= (others => 'X');
      else
        dout_o <= mem_array(to_integer(unsigned(raddr_i)));
      end if;
    end if;
  end process p_read_data;

end architecture rtl;
