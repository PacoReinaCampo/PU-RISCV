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
--              Bus functional model - Testbench                              --
--              VHDL procedures / BackBone                                    --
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
  use work.pu_riscv_bfm_pkg.all;
  use work.pu_riscv_bfm_procedures_pkg.all;

-- Read back four distinct locations through the real BIU adapter.
entity pu_riscv_bfm_bb is
  generic (
    -- Match the processor word and address widths.
    XLEN : positive := 32;
    PLEN : positive := XLEN;
    -- Apply this many wait cycles to the target after request acceptance.
    MEM_LATENCY : natural := 1
  );
end entity pu_riscv_bfm_bb;

-- A component declaration permits binding either the VHDL or SystemVerilog adapter.
architecture test of pu_riscv_bfm_bb is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the same public interface to either language in the selected RTL library.
  component pu_riscv_biu2bb is
    generic (
      -- Match the word width and implementation parameters to the selected DUT.
      XLEN : integer := 64;
      PLEN : integer := 64
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk    : in    std_logic;
      hresetn : in    std_logic;
      -- BackBone request.
      req_valid : out   std_logic;
      req_ready : in    std_logic;
      req_write : out   std_logic;
      req_addr  : out   std_logic_vector(PLEN - 1 downto 0);
      req_wdata : out   std_logic_vector(XLEN - 1 downto 0);
      req_strb  : out   std_logic_vector(XLEN / 8 - 1 downto 0);
      -- BackBone response.
      rsp_valid     : in    std_logic;
      rsp_ready     : out   std_logic;
      rsp_rdata     : in    std_logic_vector(XLEN - 1 downto 0);
      rsp_error     : in    std_logic;
      biu_stb_i     : in    std_logic;
      biu_stb_ack_o : out   std_logic;
      biu_d_ack_o   : out   std_logic;
      biu_adri_i    : in    std_logic_vector(PLEN - 1 downto 0);
      biu_adro_o    : out   std_logic_vector(PLEN - 1 downto 0);
      biu_size_i    : in    std_logic_vector(2 downto 0);
      biu_type_i    : in    std_logic_vector(2 downto 0);
      biu_prot_i    : in    std_logic_vector(2 downto 0);
      biu_lock_i    : in    std_logic;
      biu_we_i      : in    std_logic;
      biu_d_i       : in    std_logic_vector(XLEN - 1 downto 0);
      biu_q_o       : out   std_logic_vector(XLEN - 1 downto 0);
      biu_ack_o     : out   std_logic;
      biu_err_o     : out   std_logic
    );
  end component pu_riscv_biu2bb;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Ten-nanosecond clock with falling-edge stimulus.
  signal hclk : std_logic := '0';

  -- Adapter pins connect a single BIU port to its native protocol responder.
  signal hresetn       : std_logic;
  signal req_valid     : std_logic;
  signal req_ready     : std_logic;
  signal req_write     : std_logic;
  signal req_addr      : std_logic_vector(PLEN - 1 downto 0);
  signal req_wdata     : std_logic_vector(XLEN - 1 downto 0);
  signal req_strb      : std_logic_vector(XLEN / 8 - 1 downto 0);
  signal rsp_valid     : std_logic;
  signal rsp_ready     : std_logic;
  signal rsp_rdata     : std_logic_vector(XLEN - 1 downto 0);
  signal rsp_error     : std_logic;
  signal biu_stb_i     : std_logic;
  signal biu_stb_ack_o : std_logic;
  signal biu_d_ack_o   : std_logic;
  signal biu_adri_i    : std_logic_vector(PLEN - 1 downto 0);
  signal biu_adro_o    : std_logic_vector(PLEN - 1 downto 0);
  signal biu_size_i    : std_logic_vector(2 downto 0);
  signal biu_type_i    : std_logic_vector(2 downto 0);
  signal biu_prot_i    : std_logic_vector(2 downto 0);
  signal biu_lock_i    : std_logic;
  signal biu_we_i      : std_logic;
  signal biu_d_i       : std_logic_vector(XLEN - 1 downto 0);
  signal biu_q_o       : std_logic_vector(XLEN - 1 downto 0);
  signal biu_ack_o     : std_logic;
  signal biu_err_o     : std_logic;

  -- Keep the responder and adapter handshakes consistent during wait cycles.
  signal available        : std_logic;
  signal delay_left       : natural range 0 to MEM_LATENCY := 0;
  signal cycle            : natural                        := 0;
  signal target_req_valid : std_logic;
  signal target_req_ready : std_logic;

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  -- Bind the responder from either the VHDL or the SystemVerilog RTL library.
  component peripheral_bfm_slave_bb is
    generic (
      -- Storage geometry and interface configuration.
      XLEN         : positive := 64;
      PLEN         : positive := 64;
      MEMORY_DEPTH : positive := 256
    );
    port (
      -- Rising bus clock and asynchronous active-low reset.
      hclk     : in    std_logic;
      hreset_n : in    std_logic;
      -- BackBone request.
      req_valid : in    std_logic;
      req_ready : out   std_logic;
      req_write : in    std_logic;
      req_addr  : in    std_logic_vector(PLEN - 1 downto 0);
      req_wdata : in    std_logic_vector(XLEN - 1 downto 0);
      req_strb  : in    std_logic_vector(XLEN / 8 - 1 downto 0);
      -- BackBone response.
      rsp_valid : out   std_logic;
      rsp_ready : in    std_logic;
      rsp_rdata : out   std_logic_vector(XLEN - 1 downto 0);
      rsp_error : out   std_logic
    );
  end component;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Require an architectural word width and a matching address width.
  a_width : assert (XLEN = 32 or XLEN = 64) and PLEN = XLEN
    report "Unsupported BIU widths" severity failure;
  hclk             <= not hclk after 5 ns;
  biu_size_i       <= "011" when XLEN = 64 else "010";
  biu_type_i       <= "000";
  biu_prot_i       <= "000";
  biu_lock_i       <= '0';
  available        <= '1' when delay_left = 0 else '0';
  target_req_valid <= req_valid and available;
  req_ready        <= target_req_ready and available;

  -- Observe accepted requests before imposing a bounded target delay.
  p_delay : process (hclk)
  begin
    if rising_edge(hclk) then
      if hresetn = '0' then
        cycle      <= 0;
        delay_left <= 0;
      else
        cycle <= cycle + 1;
        if biu_stb_ack_o = '1' then
          delay_left <= MEM_LATENCY;
        elsif delay_left /= 0 then
          delay_left <= delay_left - 1;
        end if;
      end if;
    end if;
  end process p_delay;

  -- No response may stall the test indefinitely.
  p_watchdog : process
  begin
    wait for (128 + 8 * MEM_LATENCY) * 10 ns;
    assert false report "BIU readback timeout" severity failure;
    wait;
  end process p_watchdog;

  -- Each pin is mapped explicitly so a changed interface fails elaboration.
  u_adapter : pu_riscv_biu2bb
    generic map (
      XLEN => XLEN,
      PLEN => PLEN
    )
    port map (
      hresetn       => hresetn,
      hclk          => hclk,
      req_valid     => req_valid,
      req_addr      => req_addr,
      rsp_rdata     => rsp_rdata,
      req_wdata     => req_wdata,
      req_write     => req_write,
      rsp_ready     => rsp_ready,
      req_strb      => req_strb,
      rsp_valid     => rsp_valid,
      req_ready     => req_ready,
      rsp_error     => rsp_error,
      biu_stb_i     => biu_stb_i,
      biu_stb_ack_o => biu_stb_ack_o,
      biu_d_ack_o   => biu_d_ack_o,
      biu_adri_i    => biu_adri_i,
      biu_adro_o    => biu_adro_o,
      biu_size_i    => biu_size_i,
      biu_type_i    => biu_type_i,
      biu_prot_i    => biu_prot_i,
      biu_lock_i    => biu_lock_i,
      biu_we_i      => biu_we_i,
      biu_d_i       => biu_d_i,
      biu_q_o       => biu_q_o,
      biu_ack_o     => biu_ack_o,
      biu_err_o     => biu_err_o
    );

  -- Actual storage is an independent VHDL responder from the RTL hierarchy.
  u_responder : peripheral_bfm_slave_bb
    generic map (
      XLEN => XLEN,
      PLEN => PLEN
    )
    port map (
      hclk      => hclk,
      hreset_n  => hresetn,
      req_valid => target_req_valid,
      rsp_ready => rsp_ready,
      req_addr  => req_addr,
      rsp_valid => rsp_valid,
      req_write => req_write,
      req_strb  => req_strb,
      req_wdata => req_wdata,
      rsp_rdata => rsp_rdata,
      req_ready => target_req_ready,
      rsp_error => rsp_error
    );

  -- Separate the request, acceptance and completion phases of every transfer.
  p_scenarios : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate independent observations and exact completion counts.
    variable results : responses_t;
    variable writes  : natural := 0;
    variable reads   : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Reject duplicate, stale and unknown completion events between transfers.
    procedure check_idle is
    begin
      assert biu_ack_o = '0' and biu_err_o = '0' and biu_stb_ack_o = '0'
        report "Unexpected response between BIU requests" severity failure;
    end procedure check_idle;

    -- Keep address and write data stable through split address and data phases.
    procedure transfer (
      -- Transfer direction and the reference pattern index.
      constant ACTION : in direction_t;
      constant SLOT   : in slot_t
    ) is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- Use variables to evaluate argument-dependent fields on every invocation.
      variable address  : std_logic_vector(PLEN - 1 downto 0);
      variable expected : word_t;
      variable observed : word_t;
    begin
      address    := std_logic_vector(to_unsigned((SLOT + 1) * (XLEN / 8), PLEN));
      wait until falling_edge(hclk);
      biu_adri_i <= address;
      if ACTION = STORE_WORD then
        biu_d_i  <= PATTERNS(SLOT)(XLEN - 1 downto 0);
        biu_we_i <= '1';
      else
        biu_d_i  <= (others => '0');
        biu_we_i <= '0';
      end if;
      biu_stb_i <= '1';
      loop
        wait until rising_edge(hclk);
        assert biu_err_o = '0' and biu_ack_o = '0' and not is_x(biu_stb_ack_o)
          report "Illegal response before BIU acceptance" severity failure;
        exit when biu_stb_ack_o = '1';
      end loop;
      wait until falling_edge(hclk);
      biu_stb_i <= '0';
      loop
        wait until rising_edge(hclk);
        assert biu_err_o = '0' and biu_stb_ack_o = '0' and not is_x(biu_ack_o)
          report "Duplicate BIU acceptance or error response" severity failure;
        exit when biu_ack_o = '1';
      end loop;
      assert biu_adro_o = address report "BIU response address mismatch" severity failure;
      if ACTION = STORE_WORD then
        writes := writes + 1;
      else
        assert not is_x(biu_q_o) report "Unknown BIU readback" severity failure;
        expected                    := (others => '0');
        observed                    := (others => '0');
        expected(XLEN - 1 downto 0) := PATTERNS(SLOT)(XLEN - 1 downto 0);
        observed(XLEN - 1 downto 0) := biu_q_o;
        results(SLOT)               := (cycle, std_logic_vector(resize(unsigned(biu_adro_o), 64)), expected, observed);
        reads                       := reads + 1;
      end if;
      wait until rising_edge(hclk);
      check_idle;
    end procedure transfer;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    hresetn    <= '0';
    biu_stb_i  <= '0';
    biu_we_i   <= '0';
    biu_adri_i <= (others => '0');
    biu_d_i    <= (others => '0');
    wait until falling_edge(hclk);
    wait until falling_edge(hclk);
    hresetn    <= '1';
    wait until rising_edge(hclk);
    check_idle;

    -- Complete all writes before reading so address aliasing is observable.
    for slot in slot_t loop
      transfer(STORE_WORD, slot);
    end loop;
    for slot in slot_t loop
      transfer(FETCH_WORD, slot);
    end loop;
    assert writes = PATTERNS'length and reads = PATTERNS'length
      report "Incomplete BIU transaction stream" severity failure;
    check_bfm(results);
    report "BFM writes=4 reads=4 latency=" & natural'image(MEM_LATENCY) &
           " cycles=" & natural'image(cycle);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_scenarios;

end architecture test;
