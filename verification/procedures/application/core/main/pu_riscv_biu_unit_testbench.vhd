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
--              pu_riscv_biu unit testbench                                   --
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
  use work.pu_riscv_biu_unit_procedures_pkg.all;
  use work.vhdl_pkg.std_logic_matrix_t;

-- Drive and sample the biu DUT directly at RV32 or RV64.
entity pu_riscv_biu_unit_testbench is
  generic (
    -- Select a physical DUT interface at elaboration.
    XLEN     : positive := 32;
    RTL_VHDL : boolean  := true
  );
end entity pu_riscv_biu_unit_testbench;

-- Keep the component oracle independent of the stimulus and observed pins.
architecture test of pu_riscv_biu_unit_testbench is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Freeze the directed scenario configuration.
  constant PLEN                  : integer                       := XLEN;
  constant PC_INIT               : std_logic_vector(63 downto 0) := x"0000000080000000";
  constant HAS_USER              : std_logic                     := '1';
  constant HAS_SUPER             : std_logic                     := '1';
  constant HAS_HYPER             : std_logic                     := '1';
  constant HAS_BPU               : std_logic                     := '1';
  constant HAS_FPU               : std_logic                     := '1';
  constant HAS_MMU               : std_logic                     := '1';
  constant HAS_RVM               : std_logic                     := '1';
  constant HAS_RVA               : std_logic                     := '1';
  constant HAS_RVC               : std_logic                     := '1';
  constant IS_RV32E              : std_logic                     := '0';
  constant MULT_LATENCY          : integer                       := 1;
  constant BREAKPOINTS           : integer                       := 8;
  constant PMA_CNT               : integer                       := 4;
  constant PMP_CNT               : integer                       := 16;
  constant BP_GLOBAL_BITS        : integer                       := 2;
  constant BP_LOCAL_BITS         : integer                       := 10;
  constant BP_LOCAL_BITS_LSB     : integer                       := 2;
  constant ICACHE_SIZE           : integer                       := 64;
  constant ICACHE_BLOCK_SIZE     : integer                       := 64;
  constant ICACHE_WAYS           : integer                       := 2;
  constant ICACHE_REPLACE_ALG    : integer                       := 0;
  constant ITCM_SIZE             : integer                       := 0;
  constant DCACHE_SIZE           : integer                       := 64;
  constant DCACHE_BLOCK_SIZE     : integer                       := 64;
  constant DCACHE_WAYS           : integer                       := 2;
  constant DCACHE_REPLACE_ALG    : integer                       := 0;
  constant DTCM_SIZE             : integer                       := 0;
  constant WRITEBUFFER_SIZE      : integer                       := 8;
  constant TECHNOLOGY            : string                        := "GENERIC";
  constant MNMIVEC_DEFAULT       : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 4);
  constant MTVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 64);
  constant HTVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 128);
  constant STVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 192);
  constant UTVEC_DEFAULT         : std_logic_vector(63 downto 0) := std_logic_vector(unsigned(PC_INIT) - 256);
  constant JEDEC_BANK            : integer                       := 10;
  constant JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0)  := x"6E";
  constant HARTID                : integer                       := 0;
  constant PARCEL_SIZE           : integer                       := 32;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Only the stimulus process drives input pins.
  signal hreset_n     : std_logic;
  signal hclk         : std_logic;
  signal pma_cfg_i    : std_logic_matrix_t(PMA_CNT - 1 downto 0)(13 downto 0);
  signal pma_adr_i    : std_logic_matrix_t(PMA_CNT - 1 downto 0)(XLEN - 1 downto 0);
  signal ibiu_stb_ack : std_logic;
  signal ibiu_d_ack   : std_logic;
  signal ibiu_adro    : std_logic_vector(PLEN - 1 downto 0);
  signal ibiu_q       : std_logic_vector(XLEN - 1 downto 0);
  signal ibiu_ack     : std_logic;
  signal ibiu_err     : std_logic;
  signal dbiu_stb_ack : std_logic;
  signal dbiu_d_ack   : std_logic;
  signal dbiu_adro    : std_logic_vector(PLEN - 1 downto 0);
  signal dbiu_q       : std_logic_vector(XLEN - 1 downto 0);
  signal dbiu_ack     : std_logic;
  signal dbiu_err     : std_logic;
  signal ext_nmi      : std_logic;
  signal ext_tint     : std_logic;
  signal ext_sint     : std_logic;
  signal ext_int      : std_logic_vector(3 downto 0);
  signal dbg_stall    : std_logic;
  signal dbg_strb     : std_logic;
  signal dbg_we       : std_logic;
  signal dbg_addr     : std_logic_vector(PLEN - 1 downto 0);
  signal dbg_dati     : std_logic_vector(XLEN - 1 downto 0);

  -- Sample only the component outputs.
  signal ibiu_stb  : std_logic;
  signal ibiu_adri : std_logic_vector(PLEN - 1 downto 0);
  signal ibiu_size : std_logic_vector(2 downto 0);
  signal ibiu_type : std_logic_vector(2 downto 0);
  signal ibiu_we   : std_logic;
  signal ibiu_lock : std_logic;
  signal ibiu_prot : std_logic_vector(2 downto 0);
  signal ibiu_d    : std_logic_vector(XLEN - 1 downto 0);
  signal dbiu_stb  : std_logic;
  signal dbiu_adri : std_logic_vector(PLEN - 1 downto 0);
  signal dbiu_size : std_logic_vector(2 downto 0);
  signal dbiu_type : std_logic_vector(2 downto 0);
  signal dbiu_we   : std_logic;
  signal dbiu_lock : std_logic;
  signal dbiu_prot : std_logic_vector(2 downto 0);
  signal dbiu_d    : std_logic_vector(XLEN - 1 downto 0);
  signal dbg_dato  : std_logic_vector(XLEN - 1 downto 0);
  signal dbg_ack   : std_logic;
  signal dbg_bp    : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Ordered reference responses for RV32, independent of the sampled pins.
  function expected_rv32 return expected_array_t is
  begin
    return (
      1 => x"0000000000000000",  -- dbiu_stb
      2 => x"0000000000000000",  -- ibiu_stb
      3 => x"0000000000000000",  -- ibiu_stb
      4 => x"0000000000000001",  -- ibiu_stb
      5 => x"0000000080000000",  -- ibiu_adri
      6 => x"0000000000000000",  -- ibiu_we
      7 => x"0000000000000000",  -- dbiu_stb
      8 => x"0000000000000002",  -- ibiu_size
      9 => x"0000000000000006",  -- ibiu_type
      10 => x"0000000000000000", -- ibiu_lock
      11 => x"0000000000000006", -- ibiu_prot
      12 => x"0000000000000000", -- dbg_ack
      13 => x"0000000000000000", -- dbg_bp
      14 => x"0000000000000000", -- dbg_dato
      15 => x"0000000000000000", -- ibiu_stb
      16 => x"0000000000000000", -- ibiu_d
      17 => x"0000000000000000", -- ibiu_stb
      18 => x"0000000000000000", -- dbiu_stb
      19 => x"0000000000000100", -- dbiu_adri
      20 => x"0000000000000001", -- dbiu_we
      21 => x"0000000000000002", -- dbiu_size
      22 => x"0000000000000000", -- dbiu_type
      23 => x"0000000000000003", -- dbiu_prot
      24 => x"0000000000000000", -- dbiu_lock
      25 => x"0000000000000000"  -- dbiu_d
    );
  end function expected_rv32;

  -- The wider configuration changes at least one architectural result.
  function expected_rv64 return expected_array_t is
  begin
    return (
      1 => x"0000000000000000",  -- dbiu_stb
      2 => x"0000000000000000",  -- ibiu_stb
      3 => x"0000000000000000",  -- ibiu_stb
      4 => x"0000000000000001",  -- ibiu_stb
      5 => x"0000000080000000",  -- ibiu_adri
      6 => x"0000000000000000",  -- ibiu_we
      7 => x"0000000000000000",  -- dbiu_stb
      8 => x"0000000000000003",  -- ibiu_size
      9 => x"0000000000000004",  -- ibiu_type
      10 => x"0000000000000000", -- ibiu_lock
      11 => x"0000000000000006", -- ibiu_prot
      12 => x"0000000000000000", -- dbg_ack
      13 => x"0000000000000000", -- dbg_bp
      14 => x"0000000000000000", -- dbg_dato
      15 => x"0000000000000000", -- ibiu_stb
      16 => x"0000000000000000", -- ibiu_d
      17 => x"0000000000000000", -- ibiu_stb
      18 => x"0000000000000000", -- dbiu_stb
      19 => x"0000000000000100", -- dbiu_adri
      20 => x"0000000000000001", -- dbiu_we
      21 => x"0000000000000002", -- dbiu_size
      22 => x"0000000000000000", -- dbiu_type
      23 => x"0000000000000003", -- dbiu_prot
      24 => x"0000000000000000", -- dbiu_lock
      25 => x"0000000000000000"  -- dbiu_d
    );
  end function expected_rv64;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  assert XLEN = 32 or XLEN = 64 report "Unsupported architectural width" severity failure;

  -- All controls and observed pins connect directly to this component.
  u_binding : entity work.pu_riscv_biu_unit_dut
    generic map (
      RTL_VHDL              => RTL_VHDL,
      XLEN                  => XLEN,
      PLEN                  => PLEN,
      PC_INIT               => PC_INIT,
      HAS_USER              => HAS_USER,
      HAS_SUPER             => HAS_SUPER,
      HAS_HYPER             => HAS_HYPER,
      HAS_BPU               => HAS_BPU,
      HAS_FPU               => HAS_FPU,
      HAS_MMU               => HAS_MMU,
      HAS_RVM               => HAS_RVM,
      HAS_RVA               => HAS_RVA,
      HAS_RVC               => HAS_RVC,
      IS_RV32E              => IS_RV32E,
      MULT_LATENCY          => MULT_LATENCY,
      BREAKPOINTS           => BREAKPOINTS,
      PMA_CNT               => PMA_CNT,
      PMP_CNT               => PMP_CNT,
      BP_GLOBAL_BITS        => BP_GLOBAL_BITS,
      BP_LOCAL_BITS         => BP_LOCAL_BITS,
      BP_LOCAL_BITS_LSB     => BP_LOCAL_BITS_LSB,
      ICACHE_SIZE           => ICACHE_SIZE,
      ICACHE_BLOCK_SIZE     => ICACHE_BLOCK_SIZE,
      ICACHE_WAYS           => ICACHE_WAYS,
      ICACHE_REPLACE_ALG    => ICACHE_REPLACE_ALG,
      ITCM_SIZE             => ITCM_SIZE,
      DCACHE_SIZE           => DCACHE_SIZE,
      DCACHE_BLOCK_SIZE     => DCACHE_BLOCK_SIZE,
      DCACHE_WAYS           => DCACHE_WAYS,
      DCACHE_REPLACE_ALG    => DCACHE_REPLACE_ALG,
      DTCM_SIZE             => DTCM_SIZE,
      WRITEBUFFER_SIZE      => WRITEBUFFER_SIZE,
      TECHNOLOGY            => TECHNOLOGY,
      MNMIVEC_DEFAULT       => MNMIVEC_DEFAULT,
      MTVEC_DEFAULT         => MTVEC_DEFAULT,
      HTVEC_DEFAULT         => HTVEC_DEFAULT,
      STVEC_DEFAULT         => STVEC_DEFAULT,
      UTVEC_DEFAULT         => UTVEC_DEFAULT,
      JEDEC_BANK            => JEDEC_BANK,
      JEDEC_MANUFACTURER_ID => JEDEC_MANUFACTURER_ID,
      HARTID                => HARTID,
      PARCEL_SIZE           => PARCEL_SIZE
    )
    port map (
      hreset_n     => hreset_n,
      hclk         => hclk,
      pma_cfg_i    => pma_cfg_i,
      pma_adr_i    => pma_adr_i,
      ibiu_stb_ack => ibiu_stb_ack,
      ibiu_d_ack   => ibiu_d_ack,
      ibiu_adro    => ibiu_adro,
      ibiu_q       => ibiu_q,
      ibiu_ack     => ibiu_ack,
      ibiu_err     => ibiu_err,
      dbiu_stb_ack => dbiu_stb_ack,
      dbiu_d_ack   => dbiu_d_ack,
      dbiu_adro    => dbiu_adro,
      dbiu_q       => dbiu_q,
      dbiu_ack     => dbiu_ack,
      dbiu_err     => dbiu_err,
      ext_nmi      => ext_nmi,
      ext_tint     => ext_tint,
      ext_sint     => ext_sint,
      ext_int      => ext_int,
      dbg_stall    => dbg_stall,
      dbg_strb     => dbg_strb,
      dbg_we       => dbg_we,
      dbg_addr     => dbg_addr,
      dbg_dati     => dbg_dati,
      ibiu_stb     => ibiu_stb,
      ibiu_adri    => ibiu_adri,
      ibiu_size    => ibiu_size,
      ibiu_type    => ibiu_type,
      ibiu_we      => ibiu_we,
      ibiu_lock    => ibiu_lock,
      ibiu_prot    => ibiu_prot,
      ibiu_d       => ibiu_d,
      dbiu_stb     => dbiu_stb,
      dbiu_adri    => dbiu_adri,
      dbiu_size    => dbiu_size,
      dbiu_type    => dbiu_type,
      dbiu_we      => dbiu_we,
      dbiu_lock    => dbiu_lock,
      dbiu_prot    => dbiu_prot,
      dbiu_d       => dbiu_d,
      dbg_dato     => dbg_dato,
      dbg_ack      => dbg_ack,
      dbg_bp       => dbg_bp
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
    variable observed : expected_array_t(1 to 25);
    variable count    : natural := 0;

    ----------------------------------------------------------------------------
    -- Procedures
    ----------------------------------------------------------------------------
    -- Drive edges explicitly. Sample one nanosecond after the falling edge.
    procedure tick is
    begin
      wait for 4 ns;
      hclk <= '1';
      wait for 5 ns;
      hclk <= '0';
      wait for 1 ns;
    end procedure tick;

    -- Apply directed transactions and capture responses after settling.
    procedure exercise is
      --------------------------------------------------------------------------
      -- Variables
      --------------------------------------------------------------------------
      -- The refill length depends on XLEN, the scalar pipeline depth does not.
      constant LINE_BEATS     : positive := ICACHE_BLOCK_SIZE / (XLEN / 8);
      constant PIPELINE_DEPTH : positive := 12;
      constant STORE_DEADLINE : positive := LINE_BEATS + PIPELINE_DEPTH;

      -- A single instruction may produce exactly one data transfer.
      variable store_seen   : boolean := false;
      variable data_pending : boolean := false;
    begin
      hreset_n     <= '0';
      hclk         <= '0';
      pma_cfg_i    <= (others => (others => '0'));
      pma_adr_i    <= (others => (others => '0'));
      ibiu_stb_ack <= '0';
      ibiu_d_ack   <= '0';
      ibiu_adro    <= (others => '0');
      ibiu_q       <= (others => '0');
      ibiu_ack     <= '0';
      ibiu_err     <= '0';
      dbiu_stb_ack <= '0';
      dbiu_d_ack   <= '0';
      dbiu_adro    <= (others => '0');
      dbiu_q       <= (others => '0');
      dbiu_ack     <= '0';
      dbiu_err     <= '0';
      ext_nmi      <= '0';
      ext_tint     <= '0';
      ext_sint     <= '0';
      ext_int      <= (others => '0');
      dbg_stall    <= '0';
      dbg_strb     <= '0';
      dbg_we       <= '0';
      dbg_addr     <= (others => '0');
      dbg_dati     <= (others => '0');
      tick;
      tick;
      hreset_n     <= '1';
      wait for 1 ns;

      -- Separate writable I/O below 4 KiB from executable main memory.
      pma_cfg_i(0) <= "10110000000001";
      pma_adr_i(0) <= std_logic_vector(to_unsigned(16#400#, XLEN));
      pma_cfg_i(1) <= "01111110000001";
      pma_adr_i(1) <= std_logic_vector(to_unsigned(16#24000000#, XLEN));
      monitor(dbiu_stb, observed, count);

      -- The boot request crosses the fetch and protection stages before issuing a read.
      tick;
      monitor(ibiu_stb, observed, count);
      tick;
      monitor(ibiu_stb, observed, count);
      tick;
      -- The registered AHB bridge launches the address one edge after the BIU request.
      if RTL_VHDL then
        ibiu_stb_ack <= '1';
        tick;
      end if;
      monitor(ibiu_stb, observed, count);
      monitor(ibiu_adri, observed, count);
      monitor(ibiu_we, observed, count);
      monitor(dbiu_stb, observed, count);
      monitor(ibiu_size, observed, count);
      monitor(ibiu_type, observed, count);
      monitor(ibiu_lock, observed, count);
      monitor(ibiu_prot, observed, count);
      monitor(dbg_ack, observed, count);
      monitor(dbg_bp, observed, count);
      monitor(dbg_dato, observed, count);

      -- Accept the request and withhold the response to check for duplicate reads.
      -- A delayed address grant must hold NONSEQ and every fetch attribute.
      ibiu_stb_ack <= '0';
      for delay_cycle in 1 to 3 loop
        tick;
        assert ibiu_stb = '1' and ibiu_adri = PC_INIT(PLEN - 1 downto 0) and ibiu_we = '0' and
               ibiu_lock = '0' and ibiu_prot = "110" and dbiu_stb = '0'
          report "Instruction request changed under backpressure" severity failure;
        assert (XLEN = 64 and ibiu_size = "011" and ibiu_type = "100") or
               (XLEN = 32 and ibiu_size = "010" and ibiu_type = "110")
          report "Instruction burst changed before acceptance" severity failure;
      end loop;
      ibiu_stb_ack <= '1';
      tick;
      monitor(ibiu_stb, observed, count);
      monitor(ibiu_d, observed, count);
      ibiu_stb_ack <= '0';
      tick;
      monitor(ibiu_stb, observed, count);
      monitor(dbiu_stb, observed, count);

      -- Feed SW x0,256(x0) at reset and NOPs for the rest of the cache line.
      ibiu_stb_ack <= '1';
      dbiu_stb_ack <= '1';
      ibiu_ack     <= '1';
      -- Observe another pipeline traversal for duplicates after the first deadline.
      for beat in 0 to STORE_DEADLINE + PIPELINE_DEPTH - 1 loop
        if beat < LINE_BEATS then
          ibiu_adro <= std_logic_vector(resize(unsigned(PC_INIT), PLEN) + beat * (XLEN / 8));
          if beat = 0 then
            ibiu_q <= std_logic_vector(resize(unsigned'(x"0000001310002023"), XLEN));
          else
            ibiu_q <= std_logic_vector(resize(unsigned'(x"0000001300000013"), XLEN));
          end if;
        else
          -- End the line exactly once. Keep checking for a late or duplicate store.
          ibiu_ack     <= '0';
          ibiu_stb_ack <= '0';
        end if;
        tick;
        -- AHB write data follows its address. Native BIU presents both together.
        assert not is_x(dbiu_stb) report "Unknown data request" severity failure;
        if dbiu_stb = '1' then
          assert not store_seen report "Duplicate SW transaction" severity failure;
          store_seen := true;
          report "SW request cycle " & natural'image(beat + 1);
          monitor(dbiu_adri, observed, count);
          monitor(dbiu_we, observed, count);
          monitor(dbiu_size, observed, count);
          monitor(dbiu_type, observed, count);
          monitor(dbiu_prot, observed, count);
          monitor(dbiu_lock, observed, count);
        end if;
        if data_pending or (not RTL_VHDL and dbiu_stb = '1') then
          monitor(dbiu_d, observed, count);
        end if;
        data_pending := RTL_VHDL and dbiu_stb = '1';
        if not RTL_VHDL then
          -- Accept the native data beat and complete it on the following cycle.
          dbiu_d_ack <= dbiu_stb;
          dbiu_ack   <= dbiu_d_ack;
          if dbiu_stb = '1' then
            dbiu_adro <= dbiu_adri;
          end if;
        end if;
        if beat = STORE_DEADLINE - 1 then
          assert store_seen and not data_pending report "Missing SW transaction" severity failure;
          assert dbiu_stb = '0' and dbiu_d_ack = '0' and dbiu_ack = '0'
            report "Unfinished SW transaction" severity failure;
        end if;
      end loop;
    end procedure exercise;

  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  begin
    exercise;
    if XLEN = 32 then
      check_sequence(expected_rv32, observed, count);
    else
      check_sequence(expected_rv64, observed, count);
    end if;
    report "PROCEDURES biu checks=" & natural'image(count);
    report "* PASSED 1";
    std.env.finish;
    wait;
  end process p_verify;

end architecture test;
