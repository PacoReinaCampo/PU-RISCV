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
--              Core - Register File                                          --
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

-- Integer register storage and source selection.
entity pu_riscv_rf is
  generic (
    -- Processor word size and interface dimensions.
    XLEN    : integer := 64;
    AR_BITS : integer := 5;
    RDPORTS : integer := 2;
    WRPORTS : integer := 1
  );
  port (
    -- Reset and clock connections.
    rstn : in    std_logic;
    clk  : in    std_logic;

    -- Register File read
    rf_src1  : in    std_logic_matrix_t(RDPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
    rf_src2  : in    std_logic_matrix_t(RDPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
    rf_srcv1 : out   std_logic_matrix_t(RDPORTS - 1 downto 0)(XLEN - 1 downto 0);
    rf_srcv2 : out   std_logic_matrix_t(RDPORTS - 1 downto 0)(XLEN - 1 downto 0);

    -- Register File write
    rf_dst  : in    std_logic_matrix_t(WRPORTS - 1 downto 0)(AR_BITS - 1 downto 0);
    rf_dstv : in    std_logic_matrix_t(WRPORTS - 1 downto 0)(XLEN - 1 downto 0);
    rf_we   : in    std_logic_vector(WRPORTS - 1 downto 0);

    -- Debug Interface
    du_stall   : in    std_logic;
    du_we_rf   : in    std_logic;
    du_dato    : in    std_logic_vector(XLEN - 1 downto 0);     -- output from debug unit
    du_dati_rf : out   std_logic_vector(XLEN - 1 downto 0);
    du_addr    : in    std_logic_vector(11 downto 0)
  );
end pu_riscv_rf;

-- Track zero-register reads independently of writes to the register array.
architecture rtl of pu_riscv_rf is
  -- ////////////////////////////////////////////////////////////--

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Actual register file
  signal rf : std_logic_matrix_t(2 ** AR_BITS - 1 downto 0)(XLEN - 1 downto 0);

  -- read data from register file
  signal src1_is_x0 : std_logic_vector(RDPORTS - 1 downto 0);
  signal src2_is_x0 : std_logic_vector(RDPORTS - 1 downto 0);
  signal dout1      : std_logic_matrix_t(RDPORTS - 1 downto 0)(XLEN - 1 downto 0);
  signal dout2      : std_logic_matrix_t(RDPORTS - 1 downto 0)(XLEN - 1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Capture both operands and their x0 qualifiers on the same rising edge.
  gen_read_ports : for i in 0 to RDPORTS - 1 generate
    -- per Altera's recommendations. Prevents bypass logic
    p_read_source_a : process (clk)
    begin
      if (rising_edge(clk)) then
        -- An unresolved source before reset does not select register zero.
        if is_x(rf_src1(i)) then
          dout1(i) <= (others => 'X');
        else
          dout1(i) <= rf(to_integer(unsigned(rf_src1(i))));
        end if;
      end if;
    end process p_read_source_a;

    -- On the rising edge of clk, read source b.
    p_read_source_b : process (clk)
    begin
      if (rising_edge(clk)) then
        -- An unresolved source before reset does not select register zero.
        if is_x(rf_src2(i)) then
          dout2(i) <= (others => 'X');
        else
          dout2(i) <= rf(to_integer(unsigned(rf_src2(i))));
        end if;
      end if;
    end process p_read_source_b;

    -- Match the zero register qualifier to the registered read data.
    p_detect_zero_source_a : process (clk)
    begin
      if (rising_edge(clk)) then
        src1_is_x0(i) <= reduce_nor(rf_src1(i));
      end if;
    end process p_detect_zero_source_a;

    -- On the rising edge of clk, detect zero source b.
    p_detect_zero_source_b : process (clk)
    begin
      if (rising_edge(clk)) then
        src2_is_x0(i) <= reduce_nor(rf_src2(i));
      end if;
    end process p_detect_zero_source_b;

    rf_srcv1(i) <= (others => '0') when src1_is_x0(i) = '1' else dout1(i);
    rf_srcv2(i) <= (others => '0') when src2_is_x0(i) = '1' else dout2(i);
  end generate gen_read_ports;

  -- Debug reads bypass the synchronous operand ports and also return zero for x0.
  du_dati_rf <= rf(to_integer(unsigned(du_addr(AR_BITS - 1 downto 0))))
                when (reduce_or(du_addr(AR_BITS - 1 downto 0)) = '1') else (others => '0');

  -- Give each register a single owner and decode all write enables explicitly.
  -- Debug writes take precedence. Higher port indices win coincident writes.
  gen_registers : for word_index in 0 to 2 ** AR_BITS - 1 generate
    -- Fixed address decoding prevents inference of a multi-write block RAM.
    constant WORD_ADDRESS : std_logic_vector(AR_BITS - 1 downto 0) := std_logic_vector(to_unsigned(word_index, AR_BITS));

  begin
    -- Apply both retirements at the same clock edge.
    p_write_register : process (clk)
    begin
      if rising_edge(clk) then
        if du_we_rf = '1' then
          if du_addr(AR_BITS - 1 downto 0) = WORD_ADDRESS then
            rf(word_index) <= du_dato;
          end if;
        else
          for port_index in 0 to WRPORTS - 1 loop
            if rf_we(port_index) = '1' and rf_dst(port_index) = WORD_ADDRESS then
              rf(word_index) <= rf_dstv(port_index);
            end if;
          end loop;
        end if;
      end if;
    end process p_write_register;

  end generate gen_registers;

end rtl;
