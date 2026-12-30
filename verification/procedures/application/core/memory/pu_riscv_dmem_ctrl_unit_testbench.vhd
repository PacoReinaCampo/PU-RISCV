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
--              pu_riscv_dmem_ctrl unit testbench                             --
--              VHDL procedures                                               --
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
  use work.pu_riscv_dmem_ctrl_unit_procedures_pkg.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Drive and sample the dmem_ctrl DUT directly at RV32 or RV64.
entity pu_riscv_dmem_ctrl_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_dmem_ctrl_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_dmem_ctrl_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant PLEN               : integer   := XLEN;
  constant HAS_RVC            : std_logic := '1';
  constant PMA_CNT            : integer   := 4;
  constant PMP_CNT            : integer   := 16;
  constant DCACHE_SIZE        : integer   := 64;
  constant DCACHE_BLOCK_SIZE  : integer   := 64;
  constant DCACHE_WAYS        : integer   := 2;
  constant DCACHE_REPLACE_ALG : integer   := 2;
  constant DTCM_SIZE          : integer   := 0;
  constant TECHNOLOGY         : string    := "GENERIC";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal rst_ni        : std_logic;
  signal clk_i         : std_logic;
  signal pma_cfg_i     : std_logic_matrix_t(PMA_CNT - 1 downto 0)(13 downto 0);
  signal pma_adr_i     : std_logic_matrix_t(PMA_CNT - 1 downto 0)(XLEN - 1 downto 0);
  signal mem_req_i     : std_logic;
  signal mem_adr_i     : std_logic_vector(XLEN - 1 downto 0);
  signal mem_size_i    : std_logic_vector(2 downto 0);
  signal mem_lock_i    : std_logic;
  signal mem_we_i      : std_logic;
  signal mem_d_i       : std_logic_vector(XLEN - 1 downto 0);
  signal cache_flush_i : std_logic;
  signal st_pmpcfg_i   : std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
  signal st_pmpaddr_i  : std_logic_matrix_t(PMP_CNT - 1 downto 0)(XLEN - 1 downto 0);
  signal st_prv_i      : std_logic_vector(1 downto 0);
  signal biu_stb_ack_i : std_logic;
  signal biu_d_ack_i   : std_logic;
  signal biu_adro_i    : std_logic_vector(PLEN - 1 downto 0);
  signal biu_q_i       : std_logic_vector(XLEN - 1 downto 0);
  signal biu_ack_i     : std_logic;
  signal vm_context_i  : std_logic_vector(XLEN + 4 downto 0);
  signal biu_err_i     : std_logic;

  -- Sample only the component outputs.
  signal mem_q_o          : std_logic_vector(XLEN - 1 downto 0);
  signal mem_ack_o        : std_logic;
  signal mem_err_o        : std_logic;
  signal mem_misaligned_o : std_logic;
  signal mem_page_fault_o : std_logic;
  signal dcflush_rdy_o    : std_logic;
  signal biu_stb_o        : std_logic;
  signal biu_adri_o       : std_logic_vector(PLEN - 1 downto 0);
  signal biu_size_o       : std_logic_vector(2 downto 0);
  signal biu_type_o       : std_logic_vector(2 downto 0);
  signal biu_we_o         : std_logic;
  signal biu_lock_o       : std_logic;
  signal biu_prot_o       : std_logic_vector(2 downto 0);
  signal biu_d_o          : std_logic_vector(XLEN - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",                               -- biu_stb_o
      2 => x"0000000000000180",                               -- biu_adri_o
      3 => x"0000000000000002",                               -- biu_size_o
      4 => x"0000000000000000",                               -- biu_we_o
      5 => x"0000000000000000",                               -- mem_ack_o
      6 => x"0000000000000000",                               -- biu_d_o
      7 => x"0000000000000000",                               -- biu_lock_o
      8 => x"0000000000000003",                               -- biu_prot_o
      9 => x"0000000000000000",                               -- biu_type_o
      10 => x"0000000000000001",                              -- dcflush_rdy_o
      11 => x"0000000000000001",                              -- mem_ack_o
      12 => x"0000000089ABCDEF",                              -- mem_q_o
      13 => x"0000000000000000",                              -- mem_err_o
      14 => x"0000000000000001",                              -- mem_misaligned_o
      15 => x"0000000000000000",                              -- biu_stb_o
      16 => x"0000000000000001",                              -- mem_err_o
      17 => x"0000000000000000",                              -- mem_page_fault_o
      18 => x"0000000000000000",                              -- biu_stb_o
      19 => x"0000000000000001",                              -- biu_stb_o
      20 => x"0000000000002000",                              -- biu_adri_o
      21 => std_logic_vector(to_unsigned(XLEN / 32 + 1, 64)), -- biu_size_o
      22 => x"0000000000000000",                              -- biu_we_o
      23 => x"0000000000000003",                              -- biu_prot_o
      24 => x"0000000000000001",                              -- mem_page_fault_o
      25 => x"0000000000000000",                              -- mem_err_o
      26 => x"0000000000000000",                              -- mem_ack_o
      27 => x"0000000000000000",                              -- biu_stb_o
      28 => x"0000000000000000",                              -- mem_page_fault_o
      29 => x"0000000000000000",                              -- biu_stb_o
      30 => x"0000000000000000",                              -- mem_page_fault_o
      31 => x"0000000000000001",                              -- mem_err_o
      32 => x"0000000000000000",                              -- mem_ack_o
      33 => x"0000000000000000"                               -- biu_stb_o
    );
  end function expected_rv32;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_dmem_ctrl_unit_dut
    generic map (
      RTL_VHDL           => RTL_VHDL,
      XLEN               => XLEN,
      PLEN               => PLEN,
      HAS_RVC            => HAS_RVC,
      PMA_CNT            => PMA_CNT,
      PMP_CNT            => PMP_CNT,
      DCACHE_SIZE        => DCACHE_SIZE,
      DCACHE_BLOCK_SIZE  => DCACHE_BLOCK_SIZE,
      DCACHE_WAYS        => DCACHE_WAYS,
      DCACHE_REPLACE_ALG => DCACHE_REPLACE_ALG,
      DTCM_SIZE          => DTCM_SIZE,
      TECHNOLOGY         => TECHNOLOGY
    )
    port map (
      rst_ni           => rst_ni,
      clk_i            => clk_i,
      pma_cfg_i        => pma_cfg_i,
      pma_adr_i        => pma_adr_i,
      mem_req_i        => mem_req_i,
      mem_adr_i        => mem_adr_i,
      mem_size_i       => mem_size_i,
      mem_lock_i       => mem_lock_i,
      mem_we_i         => mem_we_i,
      mem_d_i          => mem_d_i,
      cache_flush_i    => cache_flush_i,
      st_pmpcfg_i      => st_pmpcfg_i,
      st_pmpaddr_i     => st_pmpaddr_i,
      st_prv_i         => st_prv_i,
      biu_stb_ack_i    => biu_stb_ack_i,
      biu_d_ack_i      => biu_d_ack_i,
      biu_adro_i       => biu_adro_i,
      biu_q_i          => biu_q_i,
      biu_ack_i        => biu_ack_i,
      vm_context_i     => vm_context_i,
      biu_err_i        => biu_err_i,
      mem_q_o          => mem_q_o,
      mem_ack_o        => mem_ack_o,
      mem_err_o        => mem_err_o,
      mem_misaligned_o => mem_misaligned_o,
      mem_page_fault_o => mem_page_fault_o,
      dcflush_rdy_o    => dcflush_rdy_o,
      biu_stb_o        => biu_stb_o,
      biu_adri_o       => biu_adri_o,
      biu_size_o       => biu_size_o,
      biu_type_o       => biu_type_o,
      biu_we_o         => biu_we_o,
      biu_lock_o       => biu_lock_o,
      biu_prot_o       => biu_prot_o,
      biu_d_o          => biu_d_o
    );

  -- A missing completion cannot leave the simulator running indefinitely.
  p_timeout : process
  begin
    wait for 100 us;
    assert false report "Component verification timeout" severity failure;
    wait;
  end process p_timeout;

  -- Own the stimulus, completed samples and expected sequence selection.
  p_verify : process
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- The monitor must supply exactly one value for every oracle entry.
    variable observed : expected_array_t(1 to 33);
    variable count    : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Drive edges explicitly. Sample one nanosecond after the falling edge.
    procedure tick is
    begin
      wait for 4 ns;
      clk_i <= '1';
      wait for 5 ns;
      clk_i <= '0';
      wait for 1 ns;
    end procedure tick;

    -- Apply directed transactions and capture responses after settling.
    procedure exercise is
    begin
      rst_ni        <= '0';
      clk_i         <= '0';
      pma_cfg_i     <= (others => (others => '0'));
      pma_adr_i     <= (others => (others => '0'));
      mem_req_i     <= '0';
      mem_adr_i     <= (others => '0');
      mem_size_i    <= (others => '0');
      mem_lock_i    <= '0';
      mem_we_i      <= '0';
      mem_d_i       <= (others => '0');
      cache_flush_i <= '0';
      st_pmpcfg_i   <= (others => (others => '0'));
      st_pmpaddr_i  <= (others => (others => '0'));
      st_prv_i      <= (others => '0');
      biu_stb_ack_i <= '0';
      biu_d_ack_i   <= '0';
      biu_adro_i    <= (others => '0');
      biu_q_i       <= (others => '0');
      biu_ack_i     <= '0';
      biu_err_i     <= '0';
      vm_context_i  <= (others => '0');
      tick;
      tick;
      rst_ni        <= '1';
      wait for 1 ns;

      -- Configure writable, uncached I/O below the 4 KiB TOR bound.
      st_prv_i      <= std_logic_vector(to_unsigned(3, 2));
      pma_cfg_i(0)  <= std_logic_vector(to_unsigned(16#2C01#, 14));
      pma_adr_i(0)  <= std_logic_vector(to_unsigned(16#400#, XLEN));
      mem_size_i    <= std_logic_vector(to_unsigned(2, 3));
      mem_adr_i     <= std_logic_vector(to_unsigned(16#180#, XLEN));
      mem_req_i     <= '1';
      tick;
      mem_req_i     <= '0';
      wait for 1 ns;
      monitor(biu_stb_o, observed, count);
      monitor(biu_adri_o, observed, count);
      monitor(biu_size_o, observed, count);
      monitor(biu_we_o, observed, count);
      monitor(mem_ack_o, observed, count);
      monitor(biu_d_o, observed, count);
      monitor(biu_lock_o, observed, count);
      monitor(biu_prot_o, observed, count);
      monitor(biu_type_o, observed, count);
      monitor(dcflush_rdy_o, observed, count);
      biu_stb_ack_i <= '1';
      tick;
      biu_stb_ack_i <= '0';
      biu_ack_i     <= '1';
      biu_q_i       <= std_logic_vector(resize(unsigned'(x"0000000089ABCDEF"), XLEN));
      wait for 1 ns;
      monitor(mem_ack_o, observed, count);
      monitor(mem_q_o, observed, count);
      monitor(mem_err_o, observed, count);
      tick;
      biu_ack_i     <= '0';

      -- A misaligned word is rejected before a second BIU request.
      mem_adr_i <= std_logic_vector(to_unsigned(16#181#, XLEN));
      mem_req_i <= '1';
      tick;
      monitor(mem_misaligned_o, observed, count);
      monitor(biu_stb_o, observed, count);
      mem_req_i <= '0';
      tick;

      -- An address outside all PMA regions reports an access fault.
      mem_adr_i <= std_logic_vector(to_unsigned(16#1000#, XLEN));
      mem_req_i <= '1';
      tick;
      monitor(mem_err_o, observed, count);
      monitor(mem_page_fault_o, observed, count);
      monitor(biu_stb_o, observed, count);
      mem_req_i <= '0';
      tick;

      -- Enable Sv32 or Sv39 with root page 2 and a readable 32 KiB TOR region.
      pma_cfg_i(0)    <= std_logic_vector(to_unsigned(16#1E01#, 14));
      pma_adr_i(0)    <= std_logic_vector(to_unsigned(16#2000#, XLEN));
      st_pmpcfg_i(0)  <= std_logic_vector(to_unsigned(16#F#, 8));
      st_pmpaddr_i(0) <= std_logic_vector(to_unsigned(16#2000#, XLEN));

      -- MPRV with MPP=S must translate a data request made in machine mode.
      st_prv_i      <= std_logic_vector(to_unsigned(16#3#, 2));
      vm_context_i  <= std_logic_vector(shift_left(to_unsigned(1, XLEN + 5), XLEN + 4) or to_unsigned(16#54#, XLEN + 5));
      mem_adr_i     <= std_logic_vector(to_unsigned(16#180#, XLEN));
      mem_req_i     <= '1';
      tick;
      mem_req_i     <= '0';
      wait for 1 ns;
      monitor(biu_stb_o, observed, count);
      monitor(biu_adri_o, observed, count);
      monitor(biu_size_o, observed, count);
      monitor(biu_we_o, observed, count);
      monitor(biu_prot_o, observed, count);
      biu_stb_ack_i <= '1';
      tick;
      biu_stb_ack_i <= '0';

      -- An invalid root PTE produces a page fault without a final bus access.
      biu_q_i   <= (others => '0');
      biu_ack_i <= '1';
      tick;
      biu_ack_i <= '0';
      wait for 1 ns;
      monitor(mem_page_fault_o, observed, count);
      monitor(mem_err_o, observed, count);
      monitor(mem_ack_o, observed, count);
      monitor(biu_stb_o, observed, count);
      tick;
      monitor(mem_page_fault_o, observed, count);

      -- Move the root above both protection limits. The walker must not issue a read.
      vm_context_i <= std_logic_vector(shift_left(to_unsigned(1, XLEN + 5), XLEN + 4) or to_unsigned(16#214#, XLEN + 5));
      mem_req_i    <= '1';
      tick;
      mem_req_i    <= '0';
      wait for 1 ns;
      monitor(biu_stb_o, observed, count);
      tick;
      monitor(mem_page_fault_o, observed, count);
      monitor(mem_err_o, observed, count);
      monitor(mem_ack_o, observed, count);
      monitor(biu_stb_o, observed, count);
    end procedure exercise;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    exercise;
    if XLEN = 32 then
      check_sequence(expected_rv32, observed, count);
    else
      check_sequence(expected_rv32, observed, count);
    end if;
    report "PROCEDURES dmem_ctrl checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
