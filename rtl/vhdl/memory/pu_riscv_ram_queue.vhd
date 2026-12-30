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
--              Core - Fall-through Queue                                     --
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

-- Queue storage and occupancy flag generation.
entity pu_riscv_ram_queue is
  generic (
    -- Storage depth and queue dimensions.
    DEPTH                  : integer := 8;
    DBITS                  : integer := 64;
    ALMOST_FULL_THRESHOLD  : integer := 4;
    ALMOST_EMPTY_THRESHOLD : integer := 0
  );
  port (
    rst_ni : in    std_logic; -- asynchronous, active low reset
    clk_i  : in    std_logic; -- rising edge triggered clock

    clr_i : in    std_logic; -- clear all queue entries (synchronous reset)
    ena_i : in    std_logic; -- clock enable

    -- Queue Write
    we_i : in    std_logic;                            -- Queue write enable
    d_i  : in    std_logic_vector(DBITS - 1 downto 0); -- Queue write data

    -- Queue Read
    re_i : in    std_logic;                            -- Queue read enable
    q_o  : out   std_logic_vector(DBITS - 1 downto 0); -- Queue read data

    -- Status signals
    empty_o        : out   std_logic; -- Queue is empty
    full_o         : out   std_logic; -- Queue is full
    almost_empty_o : out   std_logic; -- Programmable almost empty
    almost_full_o  : out   std_logic  -- Programmable almost full
  );
end pu_riscv_ram_queue;

-- Update the stored entries and flags from the read and write enables.
architecture rtl of pu_riscv_ram_queue is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- One slot remains reserved, as in the processor's Verilog queue.
  constant CAPACITY : positive := DEPTH - 1;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- The head is always stored at index zero.
  signal queue_data : std_logic_matrix_t(0 to CAPACITY - 1)(DBITS - 1 downto 0);

  -- An integer count avoids pointer wraparound for non-power-of-two depths.
  signal occupancy : natural range 0 to CAPACITY;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Bound the high watermark to the usable storage depth.
  function full_limit return positive is
  begin
    if ALMOST_FULL_THRESHOLD > CAPACITY then
      return CAPACITY;
    elsif ALMOST_FULL_THRESHOLD < 1 then
      return 1;
    end if;
    return ALMOST_FULL_THRESHOLD;
  end function full_limit;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Apply shifts and writes together so a replacement at full capacity is legal.
  p_queue : process (clk_i, rst_ni)
  begin
    if rst_ni = '0' then
      occupancy  <= 0;
      queue_data <= (others => (others => '0'));
    elsif rising_edge(clk_i) then
      if clr_i = '1' then
        occupancy  <= 0;
        queue_data <= (others => (others => '0'));
      elsif ena_i = '1' then
        if re_i = '1' and occupancy > 0 then
          for index in 0 to CAPACITY - 2 loop
            queue_data(index) <= queue_data(index + 1);
          end loop;
          queue_data(CAPACITY - 1) <= (others => '0');
          if we_i = '1' then
            queue_data(occupancy - 1) <= d_i;
          else
            occupancy <= occupancy - 1;
          end if;
        elsif we_i = '1' and occupancy < CAPACITY then
          queue_data(occupancy) <= d_i;
          occupancy             <= occupancy + 1;
        end if;
      end if;
    end if;
  end process p_queue;

  -- Derive the exact boundary flags from the same registered occupancy.
  drive_empty : empty_o <= to_stdlogic(occupancy = 0);
  drive_full : full_o   <= to_stdlogic(occupancy = CAPACITY);
  -- A rejected pop at empty does not suppress a simultaneous enqueue.
  drive_almost_empty : almost_empty_o <= to_stdlogic(occupancy = 0 or occupancy <= ALMOST_EMPTY_THRESHOLD);
  drive_almost_full : almost_full_o   <= to_stdlogic(occupancy >= full_limit);
  drive_head : q_o                    <= queue_data(0);
end architecture rtl;
