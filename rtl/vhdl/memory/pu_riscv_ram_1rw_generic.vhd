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
--              Memory - Technology Independent (Inferrable) 1RW RAM Memory   --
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

-- Inferred memory with a shared read and write port.
entity pu_riscv_ram_1rw_generic is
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
end pu_riscv_ram_1rw_generic;

-- Partition writes by byte lane and handle a partially populated final byte.
architecture rtl of pu_riscv_ram_1rw_generic is
  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  signal mem_array : std_logic_matrix_t(2 ** ABITS - 1 downto 0)(DBITS - 1 downto 0);  -- memory array

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- A single driver owns the entire array, including partially enabled words.
  -- Both write and byte enables are active low on this port.
  p_write_word : process (clk_i)
  begin
    if rising_edge(clk_i) then
      if we_i = '0' then
        -- Use one enable per byte so the FPGA can pack a wide cache line
        -- into byte-write RAMs instead of inferring one memory per bit.
        for lane in 0 to (DBITS + 7) / 8 - 1 loop
          if be_i(lane) = '0' then
            if lane * 8 + 8 <= DBITS then
              mem_array(to_integer(unsigned(addr_i)))(lane * 8 + 7 downto lane * 8) <= din_i(lane * 8 + 7 downto lane * 8);
            else
              -- A partial tag lane contains only the remaining high bits.
              mem_array(to_integer(unsigned(addr_i)))(DBITS - 1 downto lane * 8) <= din_i(DBITS - 1 downto lane * 8);
            end if;
          end if;
        end loop;
      end if;
    end if;
  end process p_write_word;

  -- Return the stored word on a simultaneous read and write.
  p_read_data : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      -- A speculative read before reset has no defined word address.
      if is_x(addr_i) then
        dout_o <= (others => 'X');
      else
        dout_o <= mem_array(to_integer(unsigned(addr_i)));
      end if;
    end if;
  end process p_read_data;

end architecture rtl;
