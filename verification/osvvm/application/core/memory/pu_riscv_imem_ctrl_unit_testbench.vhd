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
--              pu_riscv_imem_ctrl unit testbench                             --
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
  use work.pu_riscv_imem_ctrl_unit_osvvm_pkg.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Drive and sample the imem_ctrl DUT directly at RV32 or RV64.
entity pu_riscv_imem_ctrl_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_imem_ctrl_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_imem_ctrl_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant PLEN               : integer   := XLEN;
  constant PARCEL_SIZE        : integer   := 64;
  constant HAS_RVC            : std_logic := '1';
  constant PMA_CNT            : integer   := 4;
  constant PMP_CNT            : integer   := 16;
  constant ICACHE_BLOCK_SIZE  : integer   := 64;
  constant ICACHE_WAYS        : integer   := 2;
  constant ICACHE_REPLACE_ALG : integer   := 2;
  constant ITCM_SIZE          : integer   := 0;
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
  function expected_rv32 (
    -- The upper-word handshake holds the next beat while crossing the cache register.
    constant CACHE_SIZE : in natural
  ) return expected_array_t is
  begin
    return (
      1 => x"0000000000000001",                                             -- stall_nxt_pc_o
      2 => x"0000000000000000",                                             -- parcel_valid_o
      3 => x"0000000000000000",                                             -- stall_nxt_pc_o
      4 => x"0000000000000001",                                             -- biu_stb_o
      5 => x"0000000000000100",                                             -- biu_adri_o
      6 => x"0000000000000000",                                             -- biu_we_o
      7 => x"0000000000000002",                                             -- biu_size_o
      8 => x"0000000000000000",                                             -- biu_d_o
      9 => x"0000000000000000",                                             -- biu_lock_o
      10 => x"0000000000000002",                                            -- biu_prot_o
      11 => x"0000000000000000",                                            -- biu_type_o
      12 => x"0000000000000003",                                            -- parcel_valid_o(1 downto 0)
      13 => x"0000000000000100",                                            -- parcel_pc_o
      14 => x"0000000000000013",                                            -- parcel_o(31 downto 0)
      15 => x"0000000000000000",                                            -- err_o
      16 => x"0000000000000000",                                            -- misaligned_o
      17 => x"0000000000000000",                                            -- page_fault_o
      18 => x"0000000000000003",                                            -- parcel_valid_o(1 downto 0)
      19 => x"0000000000000100",                                            -- parcel_pc_o
      20 => x"0000000000000001",                                            -- stall_nxt_pc_o
      21 => std_logic_vector(to_unsigned(boolean'pos(CACHE_SIZE > 0), 64)), -- stall_nxt_pc_o
      22 => x"0000000000000001",                                            -- biu_stb_o
      23 => x"0000000000000104",                                            -- biu_adri_o
      24 => x"0000000000000002",                                            -- biu_size_o
      25 => x"0000000000000000",                                            -- biu_we_o
      26 => x"0000000000000002",                                            -- biu_prot_o
      27 => x"0000000000000003",                                            -- parcel_valid_o
      28 => x"0000000000000104",                                            -- parcel_pc_o
      29 => x"0000000000000093",                                            -- parcel_o(31 downto 0)
      30 => x"0000000000000000",                                            -- err_o
      31 => x"0000000000000000",                                            -- misaligned_o
      32 => x"0000000000000000",                                            -- page_fault_o
      33 => x"0000000000000000",                                            -- parcel_valid_o
      34 => x"0000000000000001",                                            -- biu_stb_o
      35 => x"0000000000002000",                                            -- biu_adri_o
      36 => std_logic_vector(to_unsigned(XLEN / 32 + 1, 64)),               -- biu_size_o
      37 => x"0000000000000000",                                            -- biu_we_o
      38 => x"0000000000000003",                                            -- biu_prot_o
      39 => x"0000000000000001",                                            -- page_fault_o
      40 => x"0000000000000000",                                            -- err_o
      41 => x"0000000000000003",                                            -- parcel_valid_o(1 downto 0)
      42 => x"0000000000000180",                                            -- parcel_pc_o
      43 => x"0000000000000000",                                            -- biu_stb_o
      44 => x"0000000000000000",                                            -- parcel_valid_o
      45 => x"0000000000000000",                                            -- biu_stb_o
      46 => x"0000000000000000",                                            -- page_fault_o
      47 => x"0000000000000001",                                            -- err_o
      48 => x"0000000000000003",                                            -- parcel_valid_o(1 downto 0)
      49 => x"0000000000000180",                                            -- parcel_pc_o
      50 => x"0000000000000000"                                             -- biu_stb_o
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
    constant ICACHE_SIZE : natural := profile_index * 64;

    -- Only the stimulus process drives input pins.
    signal rst_ni        : std_logic;
    signal clk_i         : std_logic;
    signal pma_cfg_i     : std_logic_matrix_t(PMA_CNT - 1 downto 0)(13 downto 0);
    signal pma_adr_i     : std_logic_matrix_t(PMA_CNT - 1 downto 0)(XLEN - 1 downto 0);
    signal nxt_pc_i      : std_logic_vector(XLEN - 1 downto 0);
    signal stall_i       : std_logic;
    signal flush_i       : std_logic;
    signal cache_flush_i : std_logic;
    signal dcflush_rdy_i : std_logic;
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
    signal stall_nxt_pc_o : std_logic;
    signal parcel_pc_o    : std_logic_vector(XLEN - 1 downto 0);
    signal parcel_o       : std_logic_vector(PARCEL_SIZE - 1 downto 0);
    signal parcel_valid_o : std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
    signal err_o          : std_logic;
    signal misaligned_o   : std_logic;
    signal page_fault_o   : std_logic;
    signal biu_stb_o      : std_logic;
    signal biu_adri_o     : std_logic_vector(PLEN - 1 downto 0);
    signal biu_size_o     : std_logic_vector(2 downto 0);
    signal biu_type_o     : std_logic_vector(2 downto 0);
    signal biu_we_o       : std_logic;
    signal biu_lock_o     : std_logic;
    signal biu_prot_o     : std_logic_vector(2 downto 0);
    signal biu_d_o        : std_logic_vector(XLEN - 1 downto 0);

  begin
    -- All controls and observed pins connect directly to this component.
    u_binding : entity work.pu_riscv_imem_ctrl_unit_dut
      generic map (
        RTL_VHDL           => RTL_VHDL,
        XLEN               => XLEN,
        PLEN               => PLEN,
        PARCEL_SIZE        => PARCEL_SIZE,
        HAS_RVC            => HAS_RVC,
        PMA_CNT            => PMA_CNT,
        PMP_CNT            => PMP_CNT,
        ICACHE_SIZE        => ICACHE_SIZE,
        ICACHE_BLOCK_SIZE  => ICACHE_BLOCK_SIZE,
        ICACHE_WAYS        => ICACHE_WAYS,
        ICACHE_REPLACE_ALG => ICACHE_REPLACE_ALG,
        ITCM_SIZE          => ITCM_SIZE,
        TECHNOLOGY         => TECHNOLOGY
      )
      port map (
        rst_ni         => rst_ni,
        clk_i          => clk_i,
        pma_cfg_i      => pma_cfg_i,
        pma_adr_i      => pma_adr_i,
        nxt_pc_i       => nxt_pc_i,
        stall_i        => stall_i,
        flush_i        => flush_i,
        cache_flush_i  => cache_flush_i,
        dcflush_rdy_i  => dcflush_rdy_i,
        st_pmpcfg_i    => st_pmpcfg_i,
        st_pmpaddr_i   => st_pmpaddr_i,
        st_prv_i       => st_prv_i,
        biu_stb_ack_i  => biu_stb_ack_i,
        biu_d_ack_i    => biu_d_ack_i,
        biu_adro_i     => biu_adro_i,
        biu_q_i        => biu_q_i,
        biu_ack_i      => biu_ack_i,
        vm_context_i   => vm_context_i,
        biu_err_i      => biu_err_i,
        stall_nxt_pc_o => stall_nxt_pc_o,
        parcel_pc_o    => parcel_pc_o,
        parcel_o       => parcel_o,
        parcel_valid_o => parcel_valid_o,
        err_o          => err_o,
        misaligned_o   => misaligned_o,
        page_fault_o   => page_fault_o,
        biu_stb_o      => biu_stb_o,
        biu_adri_o     => biu_adri_o,
        biu_size_o     => biu_size_o,
        biu_type_o     => biu_type_o,
        biu_we_o       => biu_we_o,
        biu_lock_o     => biu_lock_o,
        biu_prot_o     => biu_prot_o,
        biu_d_o        => biu_d_o
      );

    -- Own the stimulus, completed samples and expected sequence selection.
    p_verify : process
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- The monitor must supply exactly one value for every oracle entry.
      variable observed : expected_array_t(1 to 50);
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

      -- Every RV64 physical access crosses one registered permission
      -- boundary. A page table request also registers its probe address.
      procedure check_permission_delay (
        -- Number of permission cycles before the first legal response.
        constant CYCLES : in positive;
        -- Only cached RV32 bypasses the input register after translation.
        constant INITIAL_REQUEST : in boolean := true
      ) is
      begin
        if XLEN = 32 and ICACHE_SIZE > 0 and INITIAL_REQUEST then
          assert biu_stb_o = '0' and parcel_valid_o = "0000"
            report "Fetch escaped before the cache request register" severity failure;
          tick;
        elsif XLEN = 64 then
          for stage in 1 to CYCLES loop
            assert biu_stb_o = '0' and parcel_valid_o = std_logic_vector(to_unsigned(0, parcel_valid_o'length))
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
                 parcel_valid_o = std_logic_vector(to_unsigned(0, parcel_valid_o'length))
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
        nxt_pc_i      <= (others => '0');
        stall_i       <= '0';
        flush_i       <= '0';
        cache_flush_i <= '0';
        dcflush_rdy_i <= '0';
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

        -- Configure executable uncached memory. No fetch may start during a data flush.
        st_prv_i      <= std_logic_vector(to_unsigned(3, 2));
        pma_cfg_i(0)  <= std_logic_vector(to_unsigned(16#1E01#, 14));
        pma_adr_i(0)  <= std_logic_vector(to_unsigned(16#400#, XLEN));
        nxt_pc_i      <= std_logic_vector(to_unsigned(16#100#, XLEN));
        wait for 1 ns;
        monitor(stall_nxt_pc_o, observed, count);
        monitor(parcel_valid_o, observed, count);
        dcflush_rdy_i <= '1';
        wait for 1 ns;
        monitor(stall_nxt_pc_o, observed, count);
        tick;
        dcflush_rdy_i <= '0';
        wait for 1 ns;
        check_permission_delay(1);
        monitor(biu_stb_o, observed, count);
        monitor(biu_adri_o, observed, count);
        monitor(biu_we_o, observed, count);
        monitor(biu_size_o, observed, count);
        monitor(biu_d_o, observed, count);
        monitor(biu_lock_o, observed, count);
        monitor(biu_prot_o, observed, count);
        monitor(biu_type_o, observed, count);
        stall_read(16#100#, 2, "010");
        biu_stb_ack_i <= '1';
        tick;
        biu_stb_ack_i <= '0';
        biu_q_i       <= std_logic_vector(to_unsigned(19, XLEN));
        biu_ack_i     <= '1';
        tick;
        biu_ack_i     <= '0';
        wait for 1 ns;
        monitor(parcel_valid_o(1 downto 0), observed, count);
        monitor(parcel_pc_o, observed, count);
        monitor(parcel_o(31 downto 0), observed, count);
        monitor(err_o, observed, count);
        monitor(misaligned_o, observed, count);
        monitor(page_fault_o, observed, count);

        -- A stalled consumer retains the first instruction and its original PC.
        stall_i <= '1';
        tick;
        monitor(parcel_valid_o(1 downto 0), observed, count);
        monitor(parcel_pc_o, observed, count);
        -- Accept the queued upper word while IF1 already presents the next beat.
        stall_i       <= '0';
        nxt_pc_i      <= std_logic_vector(to_unsigned(16#108#, XLEN));
        dcflush_rdy_i <= '1';
        wait for 1 ns;
        monitor(stall_nxt_pc_o, observed, count);
        tick;
        monitor(stall_nxt_pc_o, observed, count);
        dcflush_rdy_i <= '0';
        wait for 1 ns;
        check_permission_delay(1);
        monitor(biu_stb_o, observed, count);
        monitor(biu_adri_o, observed, count);
        monitor(biu_size_o, observed, count);
        monitor(biu_we_o, observed, count);
        monitor(biu_prot_o, observed, count);
        biu_stb_ack_i <= '1';
        tick;
        biu_stb_ack_i <= '0';
        -- Address bit two selects the upper bus lane only when XLEN is 64.
        biu_q_i   <= std_logic_vector(shift_left(to_unsigned(16#93#, XLEN), XLEN - 32));
        biu_ack_i <= '1';
        tick;
        biu_ack_i <= '0';
        wait for 1 ns;
        monitor(parcel_valid_o, observed, count);
        monitor(parcel_pc_o, observed, count);
        monitor(parcel_o(31 downto 0), observed, count);
        monitor(err_o, observed, count);
        monitor(misaligned_o, observed, count);
        monitor(page_fault_o, observed, count);
        stall_i   <= '1';
        flush_i   <= '1';
        tick;
        monitor(parcel_valid_o, observed, count);
        stall_i   <= '0';
        flush_i   <= '0';

        -- Enable Sv32 or Sv39 with root page 2 and a readable 32 KiB TOR region.
        pma_cfg_i(0)    <= std_logic_vector(to_unsigned(16#1E01#, 14));
        pma_adr_i(0)    <= std_logic_vector(to_unsigned(16#2000#, XLEN));
        st_pmpcfg_i(0)  <= std_logic_vector(to_unsigned(16#F#, 8));
        st_pmpaddr_i(0) <= std_logic_vector(to_unsigned(16#2000#, XLEN));

        -- A supervisor fetch must issue a PTE read, not an instruction read.
        st_prv_i     <= std_logic_vector(to_unsigned(16#1#, 2));
        vm_context_i <= std_logic_vector(shift_left(to_unsigned(1, XLEN + 5), XLEN + 4) or
                                         to_unsigned(16#40#, XLEN + 5));
        -- Cancel the initial PC or its PTE permission probe before bus issue.
        if ICACHE_SIZE > 0 or XLEN = 64 then
          -- Exercise both cancellation points on a cached RV64 page walk.
          for cancel_stage in 0 to boolean'pos(XLEN = 64 and ICACHE_SIZE > 0) loop
            nxt_pc_i      <= std_logic_vector(to_unsigned(16#1000#, XLEN));
            dcflush_rdy_i <= '1';
            tick;
            dcflush_rdy_i <= '0';
            if ICACHE_SIZE = 0 or cancel_stage = 1 then
              check_permission_delay(1);
            else
              assert biu_stb_o = '0' and parcel_valid_o = "0000"
                report "Early response to a fetch before flush" severity failure;
            end if;
            flush_i <= '1';
            tick;
            flush_i <= '0';
            for idle_cycle in 1 to 3 loop
              assert biu_stb_o = '0' and parcel_valid_o = "0000"
                report "Cancelled PTE probe produced a transaction" severity failure;
              tick;
            end loop;
          end loop;
        end if;

        -- Translate VA 0x40000180 to PA 0x180. The root index is 256 in
        -- Sv32 or 1 in Sv39. The PTE transaction must not retire as CPU data.
        nxt_pc_i      <= std_logic_vector(to_unsigned(16#40000180#, XLEN));
        dcflush_rdy_i <= '1';
        tick;
        dcflush_rdy_i <= '0';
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
        biu_q_i       <= std_logic_vector(to_unsigned(16#49#, XLEN));
        biu_ack_i     <= '1';
        tick;
        biu_ack_i     <= '0';
        wait for 1 ns;
        assert biu_stb_o = '0' and parcel_valid_o = "0000"
          report "PTE response escaped as a CPU completion" severity failure;
        tick;
        check_permission_delay(1, false);
        assert biu_stb_o = '1' report "Missing translated read" severity failure;
        stall_read(16#180#, 2, "010");
        biu_stb_ack_i <= '1';
        tick;
        biu_stb_ack_i <= '0';
        biu_q_i       <= std_logic_vector(to_unsigned(16#213#, XLEN));
        biu_ack_i     <= '1';
        tick;
        biu_ack_i     <= '0';
        wait for 1 ns;
        assert parcel_valid_o = "0011" and parcel_pc_o = std_logic_vector(to_unsigned(16#40000180#, XLEN)) and
               parcel_o(31 downto 0) = X"00000213" and page_fault_o = '0' and err_o = '0'
          report "Translated fetch lost its virtual PC or data" severity failure;
        flush_i       <= '1';
        tick;
        flush_i       <= '0';

        nxt_pc_i      <= std_logic_vector(to_unsigned(16#180#, XLEN));
        dcflush_rdy_i <= '1';
        tick;
        dcflush_rdy_i <= '0';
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
        tick;
        monitor(page_fault_o, observed, count);
        monitor(err_o, observed, count);
        monitor(parcel_valid_o(1 downto 0), observed, count);
        monitor(parcel_pc_o, observed, count);
        monitor(biu_stb_o, observed, count);
        tick;
        monitor(parcel_valid_o, observed, count);

        -- Discard the pending upper word at 0x184 before retrying 0x180.
        flush_i <= '1';
        tick;
        flush_i <= '0';

        -- Move the root above both protection limits. The walker must not issue a read.
        vm_context_i  <= std_logic_vector(shift_left(to_unsigned(1, XLEN + 5), XLEN + 4) or
                                          to_unsigned(16#200#, XLEN + 5));
        dcflush_rdy_i <= '1';
        tick;
        dcflush_rdy_i <= '0';
        wait for 1 ns;
        check_permission_delay(2);
        monitor(biu_stb_o, observed, count);
        tick;
        tick;
        monitor(page_fault_o, observed, count);
        monitor(err_o, observed, count);
        monitor(parcel_valid_o(1 downto 0), observed, count);
        monitor(parcel_pc_o, observed, count);
        monitor(biu_stb_o, observed, count);
      end procedure exercise;

    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    begin
      exercise;
      if XLEN = 32 then
        check_sequence(expected_rv32(ICACHE_SIZE), observed, count, integer'image(ICACHE_SIZE));
      else
        check_sequence(expected_rv32(ICACHE_SIZE), observed, count, integer'image(ICACHE_SIZE));
      end if;
      report "OSVVM imem_ctrl cache=" & integer'image(ICACHE_SIZE) & " checks=" & natural'image(count);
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
