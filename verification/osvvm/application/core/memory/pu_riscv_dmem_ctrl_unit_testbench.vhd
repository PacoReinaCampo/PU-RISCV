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
  use work.pu_riscv_dmem_ctrl_unit_osvvm_pkg.all;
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
  constant DCACHE_BLOCK_SIZE  : integer   := 64;
  constant DCACHE_WAYS        : integer   := 2;
  constant DCACHE_REPLACE_ALG : integer   := 2;
  constant DTCM_SIZE          : integer   := 0;
  constant TECHNOLOGY         : string    := "GENERIC";

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Both profiles must drain before the test can pass.
  signal completed : std_logic_vector(1 downto 0) := "00";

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

  -- Keep the cached reference and the uncached timing profile independent.
  gen_profile : for profile_index in 0 to 1 generate
    -- Cache capacity in KiB.
    constant DCACHE_SIZE : natural := profile_index * 64;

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

  begin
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

    -- Own the stimulus, completed samples and expected sequence selection.
    p_verify : process
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- The monitor must supply exactly one value for every oracle entry.
      variable observed : expected_array_t(1 to 33);
      variable count    : natural := 0;

      --------------------------------------------------------------------------
      -- Procedures
      --------------------------------------------------------------------------
      -- Drive edges explicitly. Sample one nanosecond after the falling edge.
      procedure tick is
      begin
        wait for 4 ns;
        clk_i <= '1';
        wait for 5 ns;
        clk_i <= '0';
        wait for 1 ns;
      end procedure tick;

      -- An uncached RV64 physical access crosses one registered permission
      -- boundary. A page table request also registers its probe address.
      procedure check_permission_delay (
        -- Number of permission cycles before the first legal response.
        constant CYCLES : in positive
      ) is
      begin
        if XLEN = 64 and DCACHE_SIZE = 0 then
          for stage in 1 to CYCLES loop
            assert biu_stb_o = '0' and mem_ack_o = '0' and mem_err_o = '0' and
                   mem_misaligned_o = '0' and mem_page_fault_o = '0'
              report "Bus or CPU response before permission decision" severity failure;
            tick;
          end loop;
        end if;
      end procedure check_permission_delay;

      -- Exercise the address wait state without accepting an early response.
      procedure stall_read (
        -- Read address, transfer size and privilege attributes held until grant.
        constant ADDRESS    : in natural;
        constant SIZE_CODE  : in natural;
        constant ATTRIBUTES : in std_logic_vector(2 downto 0)
      ) is
      begin
        for delay_cycle in 1 to 3 loop
          tick;
          assert biu_stb_o = '1' and biu_adri_o = std_logic_vector(to_unsigned(ADDRESS, PLEN)) and
                 biu_we_o = '0' and biu_size_o = std_logic_vector(to_unsigned(SIZE_CODE, 3)) and
                 biu_prot_o = ATTRIBUTES and biu_lock_o = '0' and biu_type_o = "000" and
                 mem_ack_o = '0' and mem_err_o = '0' and mem_misaligned_o = '0' and mem_page_fault_o = '0'
            report "Read changed or completed before BIU grant" severity failure;
        end loop;
      end procedure stall_read;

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
        check_permission_delay(1);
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
        mem_adr_i     <= (others => '1');
        stall_read(16#180#, 2, "011");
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
        mem_req_i <= '0';
        check_permission_delay(1);
        monitor(mem_misaligned_o, observed, count);
        monitor(biu_stb_o, observed, count);
        tick;

        -- An address outside all PMA regions reports an access fault.
        mem_adr_i <= std_logic_vector(to_unsigned(16#1000#, XLEN));
        mem_req_i <= '1';
        tick;
        mem_req_i <= '0';
        check_permission_delay(1);
        monitor(mem_err_o, observed, count);
        monitor(mem_page_fault_o, observed, count);
        monitor(biu_stb_o, observed, count);
        tick;

        -- Enable Sv32 or Sv39 with root page 2 and a readable 32 KiB TOR region.
        pma_cfg_i(0)    <= std_logic_vector(to_unsigned(16#1E01#, 14));
        pma_adr_i(0)    <= std_logic_vector(to_unsigned(16#2000#, XLEN));
        st_pmpcfg_i(0)  <= std_logic_vector(to_unsigned(16#F#, 8));
        st_pmpaddr_i(0) <= std_logic_vector(to_unsigned(16#2000#, XLEN));

        -- MPRV with MPP=S must translate a data request made in machine mode.
        st_prv_i     <= std_logic_vector(to_unsigned(16#3#, 2));
        vm_context_i <= std_logic_vector(shift_left(to_unsigned(1, XLEN + 5), XLEN + 4) or
                                         to_unsigned(16#54#, XLEN + 5));
        -- Translate VA 0x40000180 to PA 0x180. The root index is 256 in
        -- Sv32 or 1 in Sv39. The PTE transaction must not retire as CPU data.
        mem_adr_i <= std_logic_vector(to_unsigned(16#40000180#, XLEN));
        mem_req_i <= '1';
        tick;
        mem_req_i <= '0';
        wait for 1 ns;
        check_permission_delay(2);
        assert biu_stb_o = '1' report "Missing root read" severity failure;
        if XLEN = 32 then
          stall_read(16#2400#, 2, "011");
        else
          stall_read(16#2008#, 3, "011");
        end if;
        biu_stb_ack_i <= '1';
        tick;
        biu_stb_ack_i <= '0';
        biu_q_i       <= std_logic_vector(to_unsigned(16#43#, XLEN));
        biu_ack_i     <= '1';
        tick;
        biu_ack_i     <= '0';
        wait for 1 ns;
        assert biu_stb_o = '0' and mem_ack_o = '0' and mem_err_o = '0' and mem_page_fault_o = '0'
          report "PTE response escaped as a CPU completion" severity failure;
        tick;
        check_permission_delay(1);
        assert biu_stb_o = '1' report "Missing translated read" severity failure;
        stall_read(16#180#, 2, "011");
        biu_stb_ack_i <= '1';
        tick;
        biu_stb_ack_i <= '0';
        biu_q_i       <= std_logic_vector(to_unsigned(16#213#, XLEN));
        biu_ack_i     <= '1';
        wait for 1 ns;
        assert mem_ack_o = '1' and mem_q_o = std_logic_vector(to_unsigned(16#213#, XLEN)) and
               mem_err_o = '0' and mem_page_fault_o = '0' and mem_misaligned_o = '0'
          report "Translated load lost its response" severity failure;
        tick;
        biu_ack_i     <= '0';
        tick;
        assert biu_stb_o = '0' and mem_ack_o = '0' report "Duplicate translated load" severity failure;

        mem_adr_i     <= std_logic_vector(to_unsigned(16#180#, XLEN));
        mem_req_i     <= '1';
        tick;
        mem_req_i     <= '0';
        wait for 1 ns;
        check_permission_delay(2);
        monitor(biu_stb_o, observed, count);
        monitor(biu_adri_o, observed, count);
        monitor(biu_size_o, observed, count);
        monitor(biu_we_o, observed, count);
        monitor(biu_prot_o, observed, count);
        stall_read(16#2000#, XLEN / 32 + 1, "011");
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
        vm_context_i <= std_logic_vector(shift_left(to_unsigned(1, XLEN + 5), XLEN + 4) or
                                         to_unsigned(16#214#, XLEN + 5));
        mem_req_i    <= '1';
        tick;
        mem_req_i    <= '0';
        wait for 1 ns;
        check_permission_delay(2);
        monitor(biu_stb_o, observed, count);
        tick;
        monitor(mem_page_fault_o, observed, count);
        monitor(mem_err_o, observed, count);
        monitor(mem_ack_o, observed, count);
        monitor(biu_stb_o, observed, count);
      end procedure exercise;

    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    begin
      exercise;
      if XLEN = 32 then
        check_sequence(expected_rv32, observed, count, integer'image(DCACHE_SIZE));
      else
        check_sequence(expected_rv32, observed, count, integer'image(DCACHE_SIZE));
      end if;
      report "OSVVM dmem_ctrl cache=" & integer'image(DCACHE_SIZE) & " checks=" & natural'image(count);
      completed(profile_index) <= '1';
      wait;
    end process p_verify;

  end generate gen_profile;

  -- Both independent stimulus processes must reach the end of their checkers.
  p_finish : process
  begin
    wait until completed = "11" for 100 us;
    assert completed = "11" report "Component verification timeout" severity failure;
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_finish;

end architecture test;
