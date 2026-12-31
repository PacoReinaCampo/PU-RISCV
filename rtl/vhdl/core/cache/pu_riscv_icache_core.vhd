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
--              Core - Instruction Cache (Write Back)                         --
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
  use ieee.math_real.all;
  use work.peripheral_biu_vhdl_pkg.all;
  use work.vhdl_pkg.all;

-- Instruction cache tags, data arrays and burst refill control.
entity pu_riscv_icache_core is
  generic (
    -- Processor word size and interface dimensions.
    XLEN : integer := 64;
    PLEN : integer := 64;

    -- Fetch parcel width and instruction buffering.
    PARCEL_SIZE : integer := 64;

    -- Instruction cache capacity and geometry.
    ICACHE_SIZE        : integer := 64;
    ICACHE_BLOCK_SIZE  : integer := 64;
    ICACHE_WAYS        : integer := 2;
    ICACHE_REPLACE_ALG : integer := 0;

    -- Implementation technology selection.
    TECHNOLOGY : string := "GENERIC"
  );
  port (
    -- Reset and clock connections.
    rst_ni : in    std_logic;
    clk_i  : in    std_logic;
    clr_i  : in    std_logic; -- clear any pending request

    -- CPU side
    mem_vreq_i : in    std_logic;
    mem_preq_i : in    std_logic;
    mem_vadr_i : in    std_logic_vector(XLEN - 1 downto 0);
    mem_padr_i : in    std_logic_vector(PLEN - 1 downto 0);
    mem_size_i : in    std_logic_vector(2 downto 0);
    mem_lock_i : in    std_logic;
    mem_prot_i : in    std_logic_vector(2 downto 0);
    mem_q_o    : out   std_logic_vector(PARCEL_SIZE - 1 downto 0);
    mem_ack_o  : out   std_logic;
    mem_err_o  : out   std_logic;
    flush_i    : in    std_logic;
    flushrdy_i : in    std_logic;

    -- To BIU
    biu_stb_o     : out   std_logic;                           -- access request
    biu_stb_ack_i : in    std_logic;                           -- access acknowledge
    biu_d_ack_i   : in    std_logic;                           -- BIU needs new data (biu_d_o)
    biu_adri_o    : out   std_logic_vector(PLEN - 1 downto 0); -- access start address
    biu_adro_i    : in    std_logic_vector(PLEN - 1 downto 0);
    biu_size_o    : out   std_logic_vector(2 downto 0);        -- transfer size
    biu_type_o    : out   std_logic_vector(2 downto 0);        -- burst type
    biu_lock_o    : out   std_logic;                           -- locked transfer
    biu_prot_o    : out   std_logic_vector(2 downto 0);        -- protection bits
    biu_we_o      : out   std_logic;                           -- write enable
    biu_d_o       : out   std_logic_vector(XLEN - 1 downto 0); -- write data
    biu_q_i       : in    std_logic_vector(XLEN - 1 downto 0); -- read data
    biu_ack_i     : in    std_logic;                           -- transfer acknowledge
    biu_err_i     : in    std_logic                            -- transfer error
  );
end pu_riscv_icache_core;

-- Compare tags in parallel and refill instruction data through the bus interface.
architecture rtl of pu_riscv_icache_core is
  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component pu_riscv_ram_1rw
    generic (
      -- Address and data widths.
      ABITS      : integer := 10;
      DBITS      : integer := 32;
      TECHNOLOGY : string  := "GENERIC"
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
  end component;

  ------------------------------------------------------------------------------
  -- Cache
  ------------------------------------------------------------------------------

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  constant PAGE_SIZE    : integer := 4 * 1024;                                                                -- 4KB pages
  constant MAX_IDX_BITS : integer := integer(log2(real(PAGE_SIZE))) - integer(log2(real(ICACHE_BLOCK_SIZE))); -- Maximum IDX_BITS

  constant SETS         : integer := (ICACHE_SIZE * 1024) / ICACHE_BLOCK_SIZE / ICACHE_WAYS; -- Number of sets TO-DO:SETS=1 doesn't work
  constant BLK_OFF_BITS : integer := integer(log2(real(ICACHE_BLOCK_SIZE)));                 -- Number of BlockOffset bits
  constant IDX_BITS     : integer := integer(log2(real(SETS)));                              -- Number of Index-bits
  constant TAG_BITS     : integer := PLEN - IDX_BITS - BLK_OFF_BITS;                         -- Number of TAG-bits
  constant BLK_BITS     : integer := 8 * ICACHE_BLOCK_SIZE;                                  -- Total number of bits in a Block
  constant BURST_SIZE   : integer := BLK_BITS / XLEN;                                        -- Number of transfers to load 1 Block
  constant BURST_BITS   : integer := integer(log2(real(BURST_SIZE)));
  constant BURST_OFF    : integer := XLEN / 8;
  constant BURST_LSB    : integer := integer(log2(real(BURST_OFF)));

  -- BLOCK decoding
  constant DAT_OFF_BITS    : integer := integer(log2(real(BLK_BITS / XLEN))); -- Offset in block
  constant PARCEL_OFF_BITS : integer := integer(log2(real(XLEN / 16)));       -- Addressable halfwords per beat

  -- Transfer tracking states.
  constant ARMED        : std_logic_vector(2 downto 0) := "000";
  constant FLUSH        : std_logic_vector(2 downto 0) := "001";
  constant WAIT4BIUCMD0 : std_logic_vector(2 downto 0) := "010";
  constant RECOVER      : std_logic_vector(2 downto 0) := "100";

  -- State machine encodings.
  constant IDLE     : std_logic_vector(1 downto 0) := "00";
  constant WAIT4BIU : std_logic_vector(1 downto 0) := "01";
  constant BURST    : std_logic_vector(1 downto 0) := "10";

  -- No-operation instruction encoding.
  constant NOP       : std_logic_vector(1 downto 0) := "00";
  constant WRITE_WAY : std_logic_vector(1 downto 0) := "01";
  constant READ_WAY  : std_logic_vector(1 downto 0) := "10";

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Compute active byte lanes from transfer size and address.
  function size2be (
    -- Transfer size and byte address.
    size : std_logic_vector(2 downto 0);
    adr  : std_logic_vector(XLEN - 1 downto 0)
  ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Low address bits for byte lane selection.
    variable adr_lsbs       : std_logic_vector(integer(log2(real(XLEN / 8))) - 1 downto 0);
    variable size2be_return : std_logic_vector(XLEN / 8 - 1 downto 0);
  begin
    adr_lsbs := adr(integer(log2(real(XLEN / 8))) - 1 downto 0);
    case (size) is
      when BYTE =>
        size2be_return := std_logic_vector(to_unsigned(1, XLEN / 8) sll to_integer(unsigned(adr_lsbs)));
      when HWORD =>
        size2be_return := std_logic_vector(to_unsigned(3, XLEN / 8) sll to_integer(unsigned(adr_lsbs)));
      when WORD =>
        size2be_return := std_logic_vector(to_unsigned(15, XLEN / 8) sll to_integer(unsigned(adr_lsbs)));
      when DWORD =>
        size2be_return := std_logic_vector(to_unsigned(255, XLEN / 8) sll to_integer(unsigned(adr_lsbs)));
      when others =>
        null;
    end case;
    return size2be_return;
  end size2be;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Memory Interface State Machine Section
  signal mem_vreq_dly : std_logic;
  signal mem_preq_dly : std_logic;
  signal mem_vadr_dly : std_logic_vector(XLEN - 1 downto 0);
  signal mem_padr_dly : std_logic_vector(PLEN - 1 downto 0);
  signal mem_be       : std_logic_vector(XLEN / 8 - 1 downto 0);
  signal mem_be_dly   : std_logic_vector(XLEN / 8 - 1 downto 0);

  -- Cache tag lookup and update fields.
  signal core_tag      : std_logic_vector(TAG_BITS - 1 downto 0);
  signal core_tag_hold : std_logic_vector(TAG_BITS - 1 downto 0);

  signal hold_flush : std_logic; -- stretch flush_i until FSM is ready to serve

  signal memfsm_state : std_logic_vector(2 downto 0);

  -- Cache Section
  signal tag_idx      : std_logic_vector(IDX_BITS - 1 downto 0);
  signal tag_idx_dly  : std_logic_vector(IDX_BITS - 1 downto 0); -- delayed version for writing valid/dirty
  signal tag_idx_hold : std_logic_vector(IDX_BITS - 1 downto 0); -- stretched version for writing TAG during fill
  signal vadr_idx     : std_logic_vector(IDX_BITS - 1 downto 0); -- index bits extracted from vadr_i
  signal vadr_dly_idx : std_logic_vector(IDX_BITS - 1 downto 0); -- index bits extracted from vadr_dly
  signal padr_idx     : std_logic_vector(IDX_BITS - 1 downto 0);
  signal padr_dly_idx : std_logic_vector(IDX_BITS - 1 downto 0);

  -- Tag memory write controls.
  signal tag_we : std_logic_vector(ICACHE_WAYS - 1 downto 0);

  -- Incoming tag and validity bits.
  signal tag_in_valid : std_logic_vector(ICACHE_WAYS - 1 downto 0);
  signal tag_in_tag   : std_logic_matrix_t(ICACHE_WAYS - 1 downto 0)(TAG_BITS - 1 downto 0);

  -- Values returned by the tag arrays.
  signal tag_out_valid : std_logic_vector(ICACHE_WAYS - 1 downto 0);
  signal tag_out_tag   : std_logic_matrix_t(ICACHE_WAYS - 1 downto 0)(TAG_BITS - 1 downto 0);

  -- Bypass for a recently written tag.
  signal tag_byp_idx : std_logic_matrix_t(ICACHE_WAYS - 1 downto 0)(IDX_BITS - 1 downto 0);
  signal tag_byp_tag : std_logic_matrix_t(ICACHE_WAYS - 1 downto 0)(TAG_BITS - 1 downto 0);
  signal tag_valid   : std_logic_matrix_t(ICACHE_WAYS - 1 downto 0)(SETS - 1 downto 0);

  -- Cache data array addressing.
  signal dat_idx     : std_logic_vector(IDX_BITS - 1 downto 0);
  signal dat_idx_dly : std_logic_vector(IDX_BITS - 1 downto 0);
  signal dat_we      : std_logic_vector(ICACHE_WAYS - 1 downto 0);
  signal dat_be      : std_logic_vector(BLK_BITS / 8 - 1 downto 0);
  signal dat_in      : std_logic_vector(BLK_BITS - 1 downto 0);
  signal dat_out     : std_logic_matrix_t(ICACHE_WAYS - 1 downto 0)(BLK_BITS - 1 downto 0);

  -- Data selected from the cache ways.
  signal way_q_mux   : std_logic_matrix_t(ICACHE_WAYS - 1 downto 0)(BLK_BITS - 1 downto 0);
  signal way_hit     : std_logic_vector(ICACHE_WAYS - 1 downto 0);
  signal way_compare : std_logic_matrix_t(ICACHE_WAYS - 1 downto 0)(TAG_BITS - 1 downto 0);

  -- Position within the data array.
  signal dat_offset    : std_logic_vector(DAT_OFF_BITS - 1 downto 0);
  signal parcel_offset : std_logic_vector(PARCEL_OFF_BITS - 1 downto 0);

  -- Cache lookup result.
  signal cache_hit : std_logic;

  -- A line hit can supply adjacent RV32 words in a single clock.
  signal cache_q : std_logic_vector(63 downto 0);

  -- Replacement way selection.
  signal way_random           : std_logic_vector(19 downto 0) := (others => '0');
  signal fill_way_select      : std_logic_vector(ICACHE_WAYS - 1 downto 0);
  signal fill_way_select_hold : std_logic_vector(ICACHE_WAYS - 1 downto 0);

  -- Delayed bus and cache address comparison.
  signal biu_adro_eq_cache_adr_dly : std_logic;
  signal flushing                  : std_logic;
  signal filling                   : std_logic;

  -- Bus Interface State Machine Section
  signal biufsm_state : std_logic_vector(1 downto 0);

  -- Bus command and response state.
  signal biucmd : std_logic_vector(1 downto 0);

  -- Bus transaction acknowledgement.
  signal biufsm_ack           : std_logic;
  signal biufsm_err           : std_logic;
  signal biufsm_ack_write_way : std_logic; -- BIU FSM should generate biufsm_ack on WRITE_WAY
  signal biu_buffer           : std_logic_vector(BLK_BITS - 1 downto 0);
  signal biu_buffer_valid     : std_logic_vector(BURST_SIZE - 1 downto 0);
  signal in_biubuffer         : std_logic;

  -- Stored bus request fields.
  signal biu_adri_hold : std_logic_vector(PLEN - 1 downto 0);
  signal biu_d_hold    : std_logic_vector(XLEN - 1 downto 0);

  -- Cache to bus transfer controls.
  signal cache_biu : std_logic_vector(BLK_BITS - 1 downto 0);

  -- Burst progress tracking.
  signal burst_cnt : std_logic_vector(BURST_BITS - 1 downto 0);

  -- CPU side
  signal mem_ack : std_logic;

  -- To BIU
  signal biu_adri : std_logic_vector(PLEN - 1 downto 0); -- access start address
  signal biu_d    : std_logic_vector(XLEN - 1 downto 0); -- write data

  -- Adapt active-high cache writes to the active-low VHDL single-port RAM.
  signal tag_we_n : std_logic_vector(tag_we'range);
  signal dat_we_n : std_logic_vector(dat_we'range);
  signal dat_be_n : std_logic_vector(dat_be'range);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  tag_we_n <= not tag_we;
  dat_we_n <= not dat_we;
  dat_be_n <= not dat_be;

  ------------------------------------------------------------------------------
  -- Memory Interface State Machine
  ------------------------------------------------------------------------------
  -- generate cache_* signals
  mem_be <= size2be(mem_size_i, mem_vadr_i) when mem_vreq_i = '1' else (others => '0');

  -- generate delayed mem_* signals
  p_delay_virtual_request : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      mem_vreq_dly <= '0';
    elsif (rising_edge(clk_i)) then
      if (clr_i = '1') then
        mem_vreq_dly <= '0';
      else
        mem_vreq_dly <= mem_vreq_i or (mem_vreq_dly and not mem_ack);
      end if;
    end if;
  end process p_delay_virtual_request;

  -- On the rising edge of clk_i, delay physical request.
  p_delay_physical_request : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      mem_preq_dly <= '0';
    elsif (rising_edge(clk_i)) then
      if (clr_i = '1') then
        mem_preq_dly <= '0';
      else
        mem_preq_dly <= (mem_preq_i or mem_preq_dly) and not mem_ack;
      end if;
    end if;
  end process p_delay_physical_request;

  -- register memory signals
  p_delay_virtual_address : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      if (mem_vreq_i = '1') then
        mem_vadr_dly <= mem_vadr_i;
        mem_be_dly   <= mem_be;
      end if;
    end if;
  end process p_delay_virtual_address;

  -- On the rising edge of clk_i, delay physical address.
  p_delay_physical_address : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      if (mem_preq_i = '1') then
        mem_padr_dly <= mem_padr_i;
      end if;
    end if;
  end process p_delay_physical_address;

  -- extract index bits from virtual address(es)
  vadr_idx     <= mem_vadr_i(BLK_OFF_BITS + IDX_BITS - 1 downto BLK_OFF_BITS) when mem_vreq_i = '1' else (others => '0');
  vadr_dly_idx <= mem_vadr_dly(BLK_OFF_BITS + IDX_BITS - 1 downto BLK_OFF_BITS);
  padr_idx     <= mem_padr_i(BLK_OFF_BITS + IDX_BITS - 1 downto BLK_OFF_BITS);
  padr_dly_idx <= mem_padr_dly(BLK_OFF_BITS + IDX_BITS - 1 downto BLK_OFF_BITS);

  -- extract core_tag from physical address
  core_tag <= mem_padr_i(PLEN - 1 downto PLEN - TAG_BITS);

  -- hold core_tag during filling. Prevents new mem_req (during fill) to mess up the 'tag' value
  p_hold_core_tag : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      if (filling = '0') then
        core_tag_hold <= core_tag;
      end if;
    end if;
  end process p_hold_core_tag;

  -- hold flush until ready to service it
  p_hold_flush : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      hold_flush <= '0';
    elsif (rising_edge(clk_i)) then
      hold_flush <= not flushing and (flush_i or hold_flush);
    end if;
  end process p_hold_flush;

  -- State Machine
  p_memory_control : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      memfsm_state <= ARMED;
      flushing     <= '0';
      filling      <= '0';
      biucmd       <= NOP;
    elsif (rising_edge(clk_i)) then
      case ((memfsm_state)) is
        when ARMED =>
          if (flush_i = '1' or hold_flush = '1') then
            memfsm_state <= FLUSH;
            flushing     <= '1';
          elsif (mem_vreq_dly = '1' and cache_hit = '0' and (mem_preq_i or mem_preq_dly) = '1') then -- it takes 1 cycle to read TAG
            -- Load way
            memfsm_state <= WAIT4BIUCMD0;
            biucmd       <= READ_WAY;
            filling      <= '1';
          else
            biucmd <= NOP;
          end if;
        when FLUSH =>
          if (flushrdy_i = '1') then
            memfsm_state <= RECOVER; -- allow to read new tag_idx
            flushing     <= '0';
          end if;
        when WAIT4BIUCMD0 =>
          -- Read the pending set before acknowledging a hit after a refill.
          if biufsm_err = '1' or biufsm_ack = '1' then
            memfsm_state <= RECOVER;
            biucmd       <= NOP;
            filling      <= '0';
          end if;
        when RECOVER =>
          -- Allow DATA memory read after writing/filling
          memfsm_state <= ARMED;
          biucmd       <= NOP;
          filling      <= '0';
        when others =>
          null;
      end case;
    end if;
  end process p_memory_control;

  -- address check, used in a few places
  biu_adro_eq_cache_adr_dly <= to_stdlogic(biu_adro_i(PLEN - 1 downto BURST_LSB) = mem_padr_i(PLEN - 1 downto BURST_LSB));

  -- signal downstream that data is ready
  p_acknowledge_memory : process (hold_flush, flush_i, memfsm_state, biu_ack_i, biu_adro_eq_cache_adr_dly, cache_hit, mem_preq_dly, mem_preq_i, mem_vreq_dly)
  begin
    case (memfsm_state) is
      when ARMED =>
        mem_ack <= not flush_i and not hold_flush and mem_vreq_dly and (mem_preq_i or mem_preq_dly) and cache_hit;
      when WAIT4BIUCMD0 =>
        mem_ack <= not flush_i and not hold_flush and mem_vreq_dly and (mem_preq_i or mem_preq_dly) and biu_ack_i and biu_adro_eq_cache_adr_dly;
      when others =>
        mem_ack <= '0';
    end case;
  end process p_acknowledge_memory;

  mem_ack_o <= mem_ack;

  -- signal downstream the BIU reported an error
  mem_err_o <= biu_err_i;

  -- Assign mem_q
  -- Select the addressed lanes on the memory beat or the wider cache hit.
  parcel_offset <= mem_vadr_dly(PARCEL_OFF_BITS downto 1);

  -- Align the refill beat or cached word to the requested instruction halfword.
  p_read_memory : process (memfsm_state, biu_q_i, cache_q, parcel_offset)
  begin
    -- Do not decode an unknown halfword offset before the first fetch.
    if is_x(parcel_offset) then
      mem_q_o <= (others => 'X');
    elsif memfsm_state = WAIT4BIUCMD0 then
      mem_q_o <= std_logic_vector(resize(shift_right(unsigned(biu_q_i), to_integer(unsigned(parcel_offset)) * 16), PARCEL_SIZE));
    else
      mem_q_o <= std_logic_vector(resize(shift_right(unsigned(cache_q), to_integer(unsigned(parcel_offset)) * 16), PARCEL_SIZE));
    end if;
  end process p_read_memory;

  ------------------------------------------------------------------------------
  -- End Memory Interface State Machine
  ------------------------------------------------------------------------------
  ------------------------------------------------------------------------------
  -- TAG and Data memory
  ------------------------------------------------------------------------------
  -- TAG
  -- Replicate tag ways across the selected range.
  gen_tag_ways : for way in 0 to ICACHE_WAYS - 1 generate
    -- TAG is stored in RAM
    -- The VHDL single-port RAM accepts active-low write and lane enables.
    u_tag_ram : pu_riscv_ram_1rw
      generic map (
        ABITS      => IDX_BITS,
        DBITS      => TAG_BITS,
        TECHNOLOGY => TECHNOLOGY
      )
      port map (
        rst_ni => rst_ni,
        clk_i  => clk_i,
        addr_i => tag_idx,
        we_i   => tag_we_n(way),
        be_i   => (others => '0'),
        din_i  => tag_in_tag(way),
        dout_o => tag_out_tag(way)
      );

    -- tag-register for bypass (RAW hazard)
    p_bypass_tag : process (clk_i)
    begin
      if (rising_edge(clk_i)) then
        if (tag_we(way) = '1') then
          tag_byp_tag(way) <= tag_in_tag(way);
          tag_byp_idx(way) <= tag_idx;
        end if;
      end if;
    end process p_bypass_tag;

    -- Valid is stored in DFF
    p_validate_tag : process (clk_i, rst_ni)
    begin
      if (rst_ni = '0') then
        tag_valid(way) <= (others => '0');
      elsif (rising_edge(clk_i)) then
        if flush_i = '1' or hold_flush = '1' or flushing = '1' then
          -- A burst started before FENCE.I must not refill an invalidated line.
          tag_valid(way) <= (others => '0');
        elsif (tag_we(way) = '1') then
          tag_valid(way)(to_integer(unsigned(tag_idx))) <= tag_in_valid(way);
        end if;
      end if;
    end process p_validate_tag;

    -- A tag lookup cannot hit until its registered index is known.
    tag_out_valid(way) <= '0' when is_x(tag_idx_dly) else tag_valid(way)(to_integer(unsigned(tag_idx_dly)));

    -- compare way-tag to TAG
    way_hit(way) <= tag_out_valid(way) and to_stdlogic(core_tag = way_compare(way));

    way_compare(way) <= tag_byp_tag(way)
                        when (tag_idx_dly = tag_byp_idx(way)) else tag_out_tag(way);
  end generate gen_tag_ways;

  -- Generate 'hit'
  cache_hit <= reduce_or(way_hit); -- & mem_vreq_dly;

  -- DATA
  -- Replicate data ways across the selected range.
  gen_data_ways : for way in 0 to ICACHE_WAYS - 1 generate
    -- Connect the data ram interface.
    -- Invert both active-high cache write controls at the RAM boundary.
    u_data_ram : pu_riscv_ram_1rw
      generic map (
        ABITS      => IDX_BITS,
        DBITS      => BLK_BITS,
        TECHNOLOGY => TECHNOLOGY
      )
      port map (
        rst_ni => rst_ni,
        clk_i  => clk_i,
        addr_i => dat_idx,
        we_i   => dat_we_n(way),
        be_i   => dat_be_n,
        din_i  => dat_in,
        dout_o => dat_out(way)
      );

    -- assign way_q; Build MUX (AND/OR) structure
    gen_first_way : if (way = 0) generate
      way_q_mux(way) <= dat_out(way) and (BLK_BITS - 1 downto 0 => way_hit(way));
    end generate gen_first_way;

    -- Select the other ways implementation.
    gen_other_ways : if (way /= 0) generate
      way_q_mux(way) <= (dat_out(way) and (BLK_BITS - 1 downto 0 => way_hit(way))) or way_q_mux(way - 1);
    end generate gen_other_ways;

  end generate gen_data_ways;

  -- get requested data (XLEN-size) from way_q_mux(BLK_BITS-size)
  -- Forward only beats already received for the requested cache line.
  in_biubuffer <= '0' when is_x(dat_offset) else
                  biu_buffer_valid(to_integer(unsigned(dat_offset)))
                  when (mem_preq_dly = '1' and biu_adri_hold(PLEN - 1 downto BLK_OFF_BITS) = mem_padr_dly(PLEN - 1 downto BLK_OFF_BITS)) or
                    (mem_preq_dly = '0' and mem_preq_i = '1' and biu_adri_hold(PLEN - 1 downto BLK_OFF_BITS) = mem_padr_i(PLEN - 1 downto BLK_OFF_BITS))
                    else '0';

  cache_biu <= biu_buffer
               when in_biubuffer = '1' else way_q_mux(ICACHE_WAYS - 1);
  -- Keep undefined data visible without silently selecting word zero.
  cache_q <= (others => 'X') when is_x(dat_offset) else
             std_logic_vector(resize(shift_right(unsigned(cache_biu), to_integer(unsigned(dat_offset)) * XLEN), cache_q'length));

  ------------------------------------------------------------------------------
  -- END TAG and Data memory
  ------------------------------------------------------------------------------
  ------------------------------------------------------------------------------
  -- TAG and Data memory control signals
  ------------------------------------------------------------------------------
  -- Random generator for RANDOM replacement algorithm
  p_choose_replacement : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      way_random <= (others => '0');
    elsif (rising_edge(clk_i)) then
      if (filling = '0') then
        way_random <= way_random(18 downto 0) & (way_random(19) xnor way_random(16));
      end if;
    end if;
  end process p_choose_replacement;

  -- select which way to fill
  fill_way_select <= std_logic_vector(to_unsigned(1, ICACHE_WAYS))
                     when (ICACHE_WAYS = 1) else std_logic_vector(
                                                                   shift_left(to_unsigned(1, ICACHE_WAYS), to_integer(unsigned(way_random)) mod ICACHE_WAYS));

  -- Remember the replacement way until both arrays accept the refill.
  p_hold_way : process (clk_i)
  begin
    if rising_edge(clk_i) then
      if memfsm_state = ARMED then
        fill_way_select_hold <= fill_way_select;
      end if;
    end if;
  end process p_hold_way;

  -- TAG Index
  p_select_tag_index : process (mem_vreq_dly, memfsm_state, tag_idx_hold, vadr_dly_idx, vadr_idx)
  begin
    case (memfsm_state) is
      -- TAG write
      when WAIT4BIUCMD0 =>
        tag_idx <= tag_idx_hold;
      -- TAG read
      when FLUSH =>
        tag_idx <= (others => '0');
      when RECOVER =>
        -- pending access
        -- new access
        if (mem_vreq_dly = '1') then
          tag_idx <= vadr_dly_idx;
        else
          tag_idx <= vadr_idx;
        end if;
      when others =>
        -- current access
        tag_idx <= vadr_idx;
    end case;
  end process p_select_tag_index;

  -- registered version, for tag_valid
  p_delay_tag_index : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      tag_idx_dly <= tag_idx;
    end if;
  end process p_delay_tag_index;

  -- hold tag-idx; prevent new mem_vreq_i from messing up tag during filling
  p_hold_tag_index : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      case (memfsm_state) is
        when ARMED =>
          if (mem_vreq_dly = '1' and cache_hit = '0') then
            tag_idx_hold <= vadr_dly_idx;
          end if;
        when RECOVER =>
          -- pending access
          -- current access
          if (mem_vreq_dly = '1') then
            tag_idx_hold <= vadr_dly_idx;
          else
            tag_idx_hold <= vadr_idx;
          end if;
        when others =>
          null;
      end case;
    end if;
  end process p_hold_tag_index;

  -- TAG Write Enable
  -- Update tag during flushing    (clear valid bits)
  gen_tag_enable : for way in 0 to ICACHE_WAYS - 1 generate
    -- Determine write tag.
    p_write_tag : process (memfsm_state, filling, fill_way_select_hold, biufsm_ack)
    begin
      case (memfsm_state) is
        when others =>
          tag_we(way) <= filling and fill_way_select_hold(way) and biufsm_ack;
      end case;
    end process p_write_tag;

  end generate gen_tag_enable;

  -- TAG Write Data
  gen_tag_value : for way in 0 to ICACHE_WAYS - 1 generate
    -- clear valid tag during flushing and cache-coherency checks
    tag_in_valid(way) <= not flushing and not biufsm_err;

    tag_in_tag(way) <= core_tag_hold;
  end generate gen_tag_value;

  -- Shift amount for data
  dat_offset <= mem_vadr_dly(BLK_OFF_BITS - 1 downto BURST_LSB);

  -- DAT Byte Enable
  dat_be <= (others => '1');

  -- DAT Index
  p_select_data_index : process (mem_vreq_dly, memfsm_state, tag_idx_hold, vadr_dly_idx, vadr_idx)
  begin
    case ((memfsm_state)) is
      when ARMED =>
        -- read access
        dat_idx <= vadr_idx;
      when RECOVER =>
        -- read pending cycle
        -- read new access
        if (mem_vreq_dly = '1') then
          dat_idx <= vadr_dly_idx;
        else
          dat_idx <= vadr_idx;
        end if;
      when others =>
        dat_idx <= tag_idx_hold;
    end case;
  end process p_select_data_index;

  -- delayed dat_idx
  p_delay_data_index : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      dat_idx_dly <= dat_idx;
    end if;
  end process p_delay_data_index;

  -- DAT Write Enable
  gen_data_enable : for way in 0 to ICACHE_WAYS - 1 generate
    -- Determine write data.
    p_write_data : process (biufsm_ack, fill_way_select_hold, memfsm_state)
    begin
      case ((memfsm_state)) is
        when WAIT4BIUCMD0 =>
          -- write BIU data
          dat_we(way) <= fill_way_select_hold(way) and biufsm_ack;
        when others =>
          dat_we(way) <= '0';
      end case;
    end process p_write_data;

  end generate gen_data_enable;

  -- DAT Write Data
  p_select_data_input : process (biu_adro_i, biu_buffer, biu_q_i, biufsm_ack)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Starting bit of the acknowledged beat within the cache line.
    variable bit_offset : natural;
  begin
    dat_in <= biu_buffer;
    if biufsm_ack = '1' then
      bit_offset                                      := to_integer(unsigned(biu_adro_i(BLK_OFF_BITS - 1 downto BURST_LSB))) * XLEN;
      dat_in(bit_offset + XLEN - 1 downto bit_offset) <= biu_q_i;
    end if;
  end process p_select_data_input;

  ------------------------------------------------------------------------------
  -- TAG and Data memory control signals
  ------------------------------------------------------------------------------
  ------------------------------------------------------------------------------
  -- Bus Interface State Machine
  ------------------------------------------------------------------------------
  biu_lock_o <= '0';
  biu_prot_o <= (mem_prot_i or PROT_CACHEABLE);

  -- On the rising edge of clk_i, update bus control.
  p_bus_control : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      biufsm_state <= IDLE;
    elsif (rising_edge(clk_i)) then
      case ((biufsm_state)) is
        when IDLE =>
          case ((biucmd)) is
            when NOP =>
              -- do nothing
              null;
            when READ_WAY =>
              -- read a way from main memory
              if (biu_stb_ack_i = '1') then
                biufsm_state <= BURST;
              else -- BIU is not ready to start a new transfer
                biufsm_state <= WAIT4BIU;
              end if;
            when WRITE_WAY =>
              -- write way back to main memory
              if (biu_stb_ack_i = '1') then
                biufsm_state <= BURST;
              else -- BIU is not ready to start a new transfer
                biufsm_state <= WAIT4BIU;
              end if;
            when others =>
              null;
          end case;
        when WAIT4BIU =>
          if (biu_stb_ack_i = '1') then
            -- BIU acknowledged burst transfer
            biufsm_state <= BURST;
          end if;
        when BURST =>
          if (biu_err_i = '1' or (reduce_nor(burst_cnt) and biu_ack_i) = '1') then
            -- write complete
            biufsm_state <= IDLE; -- TO-DO: detect if another BURST request is pending, skip IDLE
          end if;
        when others =>
          null;
      end case;
    end if;
  end process p_bus_control;

  -- write data
  p_buffer_bus_response : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      case ((biufsm_state)) is
        when IDLE =>
          biu_buffer       <= (others => '0');
          biu_buffer_valid <= (others => '0');
        when BURST =>
          -- latch incoming data when transfer-acknowledged
          if (biu_ack_i = '1') then
            biu_buffer(to_integer(unsigned(biu_adro_i(BLK_OFF_BITS - 1 downto BURST_LSB))) * XLEN + XLEN - 1 downto to_integer(unsigned(biu_adro_i(BLK_OFF_BITS - 1 downto BURST_LSB))) * XLEN) <= biu_q_i;
            biu_buffer_valid(to_integer(unsigned(biu_adro_i(BLK_OFF_BITS - 1 downto BURST_LSB))))                                                                                               <= '1';
          end if;
        when others =>
          null;
      end case;
    end if;
  end process p_buffer_bus_response;

  -- acknowledge burst to memfsm
  p_acknowledge_bus : process (biufsm_state, burst_cnt, biu_err_i, biu_ack_i)
  begin
    case (biufsm_state) is
      when BURST =>
        biufsm_ack <= (reduce_nor(burst_cnt) and biu_ack_i) or biu_err_i;
      when others =>
        biufsm_ack <= '0';
    end case;
  end process p_acknowledge_bus;

  -- On the rising edge of clk_i, count burst.
  p_count_burst : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      case (biufsm_state) is
        when IDLE =>
          case (biucmd) is
            when READ_WAY =>
              burst_cnt <= (others => '1');
            when WRITE_WAY =>
              burst_cnt <= (others => '1');
            when others =>
              null;
          end case;
        when BURST =>
          if (biu_ack_i = '1') then
            burst_cnt <= std_logic_vector(unsigned(burst_cnt) - to_unsigned(1, BURST_BITS));
          end if;
        when others =>
          null;
      end case;
    end if;
  end process p_count_burst;

  biufsm_err <= biu_err_i;

  -- output BIU signals asynchronously for speed reasons. BIU will synchronize ...
  biu_d    <= (others => '0');
  biu_we_o <= '0';

  biu_d_o <= biu_d;

  -- Determine bus request.
  p_bus_request : process (biu_adri_hold, biucmd, biufsm_state, mem_padr_dly)
  begin
    case ((biufsm_state)) is
      when IDLE =>
        case ((biucmd)) is
          when NOP =>
            biu_stb_o <= '0';
            biu_adri  <= (others => 'X');
          when READ_WAY =>
            biu_stb_o <= '1';
            biu_adri  <= (mem_padr_dly(PLEN - 1 downto BURST_LSB) & (BURST_LSB - 1 downto 0 => '0'));
          when others =>
            null;
        end case;
      when WAIT4BIU =>
        -- stretch biu_*_o signals until BIU acknowledges strobe
        biu_stb_o <= '1';
        biu_adri  <= biu_adri_hold;
      when BURST =>
        biu_stb_o <= '0';
        biu_adri  <= (others => 'X'); -- don't care
      when others =>
        biu_stb_o <= '0';
        biu_adri  <= (others => 'X'); -- don't care
    end case;
  end process p_bus_request;

  -- store biu_we/adri/d used when stretching biu_stb
  p_hold_bus_request : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      if (biufsm_state = IDLE) then
        biu_adri_hold <= biu_adri;
        biu_d_hold    <= biu_d;
      end if;
    end if;
  end process p_hold_bus_request;

  biu_adri_o <= biu_adri;

  -- transfer size
  biu_size_o <= DWORD
                when XLEN = 64 else WORD;

  -- burst length
  gen_burst_length : if gen_burst_16 : (BURST_SIZE = 16) generate
    biu_type_o <= WRAP16;
  elsif gen_burst_8 : (BURST_SIZE = 8) generate
    biu_type_o <= WRAP8;
  elsif gen_other_burst : (BURST_SIZE /= 16 and BURST_SIZE /= 8) generate
    biu_type_o <= WRAP4;
  end generate gen_burst_length;

end rtl;
