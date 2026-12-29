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
--              pu_riscv_lsu Verilog binding                                  --
--              OSVVM                                                         --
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

-- Bind the VERILOG implementation and verify the build selection.
architecture verilog_target of pu_riscv_lsu_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_lsu is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN           : integer;
        ILEN           : integer;
        EXCEPTION_SIZE : integer
      );
      port (
        -- The selected DUT and the stimulus process share these reset, clock and data pins.
        rstn            : in  std_logic;
        clk             : in  std_logic;
        ex_stall        : in  std_logic;
        lsu_stall       : out std_logic;
        id_bubble       : in  std_logic;
        id_instr        : in  std_logic_vector(ILEN-1 downto 0);
        lsu_bubble      : out std_logic;
        lsu_r           : out std_logic_vector(XLEN-1 downto 0);
        id_exception    : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        ex_exception    : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        mem_exception   : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        wb_exception    : in  std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        lsu_exception   : out std_logic_vector(EXCEPTION_SIZE-1 downto 0);
        opa             : in  std_logic_vector(XLEN-1 downto 0);
        opb             : in  std_logic_vector(XLEN-1 downto 0);
        st_xlen         : in  std_logic_vector(1 downto 0);
        dmem_adr        : out std_logic_vector(XLEN-1 downto 0);
        dmem_d          : out std_logic_vector(XLEN-1 downto 0);
        dmem_req        : out std_logic;
        dmem_we         : out std_logic;
        dmem_size       : out std_logic_vector(2 downto 0);
        dmem_ack        : in  std_logic;
        dmem_q          : in  std_logic_vector(XLEN-1 downto 0);
        dmem_misaligned : in  std_logic;
        dmem_page_fault : in  std_logic;
        -- Bind the same memory and floating-point sidebands on both RTL targets.
        dmem_err      : in  std_logic;
        fp_store_data : in  std_logic_vector(63 downto 0);
        fp_load_data  : out std_logic_vector(63 downto 0)
      );
    end component pu_riscv_lsu;
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_lsu
      generic map (
        XLEN           => XLEN,
        ILEN           => ILEN,
        EXCEPTION_SIZE => EXCEPTION_SIZE
      )
      port map (
        rstn            => rstn,
        clk             => clk,
        ex_stall        => ex_stall,
        lsu_stall       => lsu_stall,
        id_bubble       => id_bubble,
        id_instr        => id_instr,
        lsu_bubble      => lsu_bubble,
        lsu_r           => lsu_r,
        id_exception    => id_exception,
        ex_exception    => ex_exception,
        mem_exception   => mem_exception,
        wb_exception    => wb_exception,
        lsu_exception   => lsu_exception,
        opa             => op_a,
        opb             => op_b,
        st_xlen         => st_xlen,
        dmem_adr        => dmem_adr,
        dmem_d          => dmem_d,
        dmem_req        => dmem_req,
        dmem_we         => dmem_we,
        dmem_size       => dmem_size,
        dmem_ack        => dmem_ack,
        dmem_q          => dmem_q,
        dmem_misaligned => dmem_misaligned,
        dmem_page_fault => dmem_page_fault,
        -- Isolated unit vectors do not drive a second pipeline stage.
        dmem_err      => '0',
        fp_store_data => x"0000000000000000",
        fp_load_data  => open
      );
end architecture verilog_target;
