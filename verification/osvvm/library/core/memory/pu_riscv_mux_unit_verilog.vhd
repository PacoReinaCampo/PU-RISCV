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
--              pu_riscv_mux Verilog binding                                  --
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
use work.vhdl_pkg.std_logic_matrix;

-- Bind the VERILOG implementation and verify the build selection.
architecture verilog_target of pu_riscv_mux_unit_dut is
    ----------------------------------------------------------------------------
    -- Components
    ----------------------------------------------------------------------------
    component pu_riscv_mux is
      generic (
        -- Match the word width and implementation parameters to the selected DUT.
        XLEN  : integer;
        PLEN  : integer;
        PORTS : integer
      );
      port (
        -- Clock, reset and component signals used by the directed scenario.
        rst_ni        : in  std_logic;
        clk_i         : in  std_logic;
        biu_req_i     : in  std_logic_vector(PORTS-1 downto 0);
        biu_req_ack_o : out std_logic_vector(PORTS-1 downto 0);
        biu_d_ack_o   : out std_logic_vector(PORTS-1 downto 0);
        biu_adri_i    : in  std_logic_vector(PORTS * PLEN - 1 downto 0);
        biu_adro_o    : out std_logic_vector(PORTS * PLEN - 1 downto 0);
        biu_size_i    : in  std_logic_vector(PORTS * 3 - 1 downto 0);
        biu_type_i    : in  std_logic_vector(PORTS * 3 - 1 downto 0);
        biu_lock_i    : in  std_logic_vector(PORTS-1 downto 0);
        biu_prot_i    : in  std_logic_vector(PORTS * 3 - 1 downto 0);
        biu_we_i      : in  std_logic_vector(PORTS-1 downto 0);
        biu_d_i       : in  std_logic_vector(PORTS * XLEN - 1 downto 0);
        biu_q_o       : out std_logic_vector(PORTS * XLEN - 1 downto 0);
        biu_ack_o     : out std_logic_vector(PORTS-1 downto 0);
        biu_err_o     : out std_logic_vector(PORTS-1 downto 0);
        biu_req_o     : out std_logic;
        biu_req_ack_i : in  std_logic;
        biu_d_ack_i   : in  std_logic;
        biu_adri_o    : out std_logic_vector(PLEN-1 downto 0);
        biu_adro_i    : in  std_logic_vector(PLEN-1 downto 0);
        biu_size_o    : out std_logic_vector(2 downto 0);
        biu_type_o    : out std_logic_vector(2 downto 0);
        biu_lock_o    : out std_logic;
        biu_prot_o    : out std_logic_vector(2 downto 0);
        biu_we_o      : out std_logic;
        biu_d_o       : out std_logic_vector(XLEN-1 downto 0);
        biu_q_i       : in  std_logic_vector(XLEN-1 downto 0);
        biu_ack_i     : in  std_logic;
        biu_err_i     : in  std_logic
      );
    end component pu_riscv_mux;

    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- The interface adapter preserves the component pin order.
    signal packed_biu_adri_i : std_logic_vector(PORTS * PLEN - 1 downto 0);
    signal packed_biu_size_i : std_logic_vector(PORTS * 3 - 1 downto 0);
    signal packed_biu_type_i : std_logic_vector(PORTS * 3 - 1 downto 0);
    signal packed_biu_prot_i : std_logic_vector(PORTS * 3 - 1 downto 0);
    signal packed_biu_d_i    : std_logic_vector(PORTS * XLEN - 1 downto 0);
    -- Observe every return lane, including the port without the grant.
    signal biu_adro_response : std_logic_vector(PORTS * PLEN - 1 downto 0);
    -- Observe every return lane, including the port without the grant.
    signal biu_q_response : std_logic_vector(PORTS * XLEN - 1 downto 0);
begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    -- Check the broadcast data on every return lane.
    gen_biu_q_return : for lane in 0 to PORTS - 1 generate
      -- Compare only acknowledged transfers after reset.
      p_check_biu_q : process (clk_i)
      begin
        if rising_edge(clk_i) and rst_ni = '1' and biu_ack_i = '1' then
          assert not is_x(biu_q_i) and biu_q_response((lane + 1) * XLEN - 1 downto lane * XLEN) = biu_q_i
            report "Incorrect biu_q response on lane " & integer'image(lane) severity failure;
        end if;
      end process p_check_biu_q;
    end generate gen_biu_q_return;
    -- Check the broadcast address on every return lane.
    gen_biu_adro_return : for lane in 0 to PORTS - 1 generate
      -- Compare only acknowledged transfers after reset.
      p_check_biu_adro : process (clk_i)
      begin
        if rising_edge(clk_i) and rst_ni = '1' and biu_ack_i = '1' then
          assert not is_x(biu_adro_i) and biu_adro_response((lane + 1) * PLEN - 1 downto lane * PLEN) = biu_adro_i
            report "Incorrect biu_adro response on lane " & integer'image(lane) severity failure;
        end if;
      end process p_check_biu_adro;
    end generate gen_biu_adro_return;
    assert not RTL_VHDL report "Wrong RTL selected" severity failure;
    -- Preserve the least significant lane at array index zero.
    gen_biu_adri_i : for lane in biu_adri_i'range generate
      packed_biu_adri_i((lane + 1) * PLEN - 1 downto lane * PLEN) <= biu_adri_i(lane);
    end generate gen_biu_adri_i;

    -- Preserve the least significant lane at array index zero.
    gen_biu_size_i : for lane in biu_size_i'range generate
      packed_biu_size_i((lane + 1) * 3 - 1 downto lane * 3) <= biu_size_i(lane);
    end generate gen_biu_size_i;

    -- Preserve the least significant lane at array index zero.
    gen_biu_type_i : for lane in biu_type_i'range generate
      packed_biu_type_i((lane + 1) * 3 - 1 downto lane * 3) <= biu_type_i(lane);
    end generate gen_biu_type_i;

    -- Preserve the least significant lane at array index zero.
    gen_biu_prot_i : for lane in biu_prot_i'range generate
      packed_biu_prot_i((lane + 1) * 3 - 1 downto lane * 3) <= biu_prot_i(lane);
    end generate gen_biu_prot_i;

    -- Preserve the least significant lane at array index zero.
    gen_biu_d_i : for lane in biu_d_i'range generate
      packed_biu_d_i((lane + 1) * XLEN - 1 downto lane * XLEN) <= biu_d_i(lane);
    end generate gen_biu_d_i;

    -- Connect the selected RTL implementation to the test interface.
    u_dut : pu_riscv_mux
      generic map (
        XLEN  => XLEN,
        PLEN  => PLEN,
        PORTS => PORTS
      )
      port map (
        rst_ni        => rst_ni,
        clk_i         => clk_i,
        biu_req_i     => biu_req_i,
        biu_req_ack_o => biu_req_ack_o,
        biu_d_ack_o   => biu_d_ack_o,
        biu_adri_i    => packed_biu_adri_i,
        biu_adro_o    => biu_adro_response,
        biu_size_i    => packed_biu_size_i,
        biu_type_i    => packed_biu_type_i,
        biu_lock_i    => biu_lock_i,
        biu_prot_i    => packed_biu_prot_i,
        biu_we_i      => biu_we_i,
        biu_d_i       => packed_biu_d_i,
        biu_q_o       => biu_q_response,
        biu_ack_o     => biu_ack_o,
        biu_err_o     => biu_err_o,
        biu_req_o     => biu_req_o,
        biu_req_ack_i => biu_req_ack_i,
        biu_d_ack_i   => biu_d_ack_i,
        biu_adri_o    => biu_adri_o,
        biu_adro_i    => biu_adro_i,
        biu_size_o    => biu_size_o,
        biu_type_o    => biu_type_o,
        biu_lock_o    => biu_lock_o,
        biu_prot_o    => biu_prot_o,
        biu_we_o      => biu_we_o,
        biu_d_o       => biu_d_o,
        biu_q_i       => biu_q_i,
        biu_ack_i     => biu_ack_i,
        biu_err_i     => biu_err_i
      );
end architecture verilog_target;
