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
--              Core - Data Cache (Write Through)                             --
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

-- Maintain the data cache tags, fill buffers and write-through path to the BIU.

entity pu_riscv_dcache_core is
  generic (
    -- Processor word width in bits.
    XLEN : integer := 64;
    PLEN : integer := 64;

    -- Data cache capacity in KiB.
    DCACHE_SIZE        : integer := 64;
    DCACHE_BLOCK_SIZE  : integer := 64;
    DCACHE_WAYS        : integer := 2;
    DCACHE_REPLACE_ALG : integer := 0;

    -- Memory implementation selected by the platform.
    TECHNOLOGY : string := "GENERIC"
  );
  port (
    -- Active-low reset and rising-edge clock.
    rst_ni : in    std_logic;
    clk_i  : in    std_logic;

    -- CPU side
    mem_vreq_i : in    std_logic;
    mem_preq_i : in    std_logic;
    mem_vadr_i : in    std_logic_vector(XLEN - 1 downto 0);
    mem_padr_i : in    std_logic_vector(PLEN - 1 downto 0);
    mem_size_i : in    std_logic_vector(2 downto 0);
    mem_lock_i : in    std_logic;
    mem_prot_i : in    std_logic_vector(2 downto 0);
    mem_d_i    : in    std_logic_vector(XLEN - 1 downto 0);
    mem_we_i   : in    std_logic;
    mem_q_o    : out   std_logic_vector(XLEN - 1 downto 0);
    mem_ack_o  : out   std_logic;
    mem_err_o  : out   std_logic;
    flush_i    : in    std_logic;
    flushrdy_o : out   std_logic;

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
end entity pu_riscv_dcache_core;

-- Coordinate tag and data RAM accesses with the burst controller.

architecture rtl of pu_riscv_dcache_core is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Respond on the critical beat but keep the following request isolated
  -- from the line being installed until the last response has arrived.
  constant SETS      : positive := DCACHE_SIZE * 1024 / DCACHE_BLOCK_SIZE / DCACHE_WAYS;
  constant WORDS     : positive := DCACHE_BLOCK_SIZE * 8 / XLEN;
  constant LANE_BITS : natural  := integer(log2(real(XLEN / 8)));
  constant LINE_BITS : natural  := integer(log2(real(DCACHE_BLOCK_SIZE)));
  constant SET_BITS  : natural  := integer(log2(real(SETS)));

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Compare the high address bits and return one complete processor word.

  subtype tag_t is std_logic_vector(PLEN - 1 downto LINE_BITS + SET_BITS);

  -- Each beat supplies one complete processor word.

  subtype word_t is std_logic_vector(XLEN - 1 downto 0);

  -- Flatten (way, set, word) so synthesis sees a single memory address.

  type tags_t is array (0 to DCACHE_WAYS * SETS - 1) of tag_t;

  -- Index payload and replacement state separately from valid bits.

  type way_data_t is array (0 to DCACHE_WAYS - 1) of word_t;

  -- Each lane has one write port and an asynchronous read.

  type lane_memory_t is array (0 to SETS * WORDS - 1) of std_logic_vector(7 downto 0);

  -- A refill becomes visible only after its final beat.

  type valid_t is array (0 to DCACHE_WAYS - 1) of std_logic_vector(0 to SETS - 1);

  -- Select the next way independently for each set.

  type replacement_t is array (0 to SETS - 1) of integer range 0 to DCACHE_WAYS - 1;

  -- Track bus command acceptance and data completion separately.

  type state_t is (STATE_IDLE, STATE_REQUEST, STATE_RECEIVE);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Physically indexed set-associative cache and round-robin replacement.
  signal tags     : tags_t;
  signal valid    : valid_t;
  signal way_data : way_data_t;

  -- The set index is independent of the hit way.
  signal read_index  : natural range 0 to SETS * WORDS - 1;
  signal write_index : natural range 0 to SETS * WORDS - 1;
  signal write_en    : std_logic_vector(XLEN / 8 - 1 downto 0);
  signal write_data  : word_t;
  signal victim      : replacement_t;

  -- Capture payload one cycle before PMA qualifies the address.
  signal saved_size      : std_logic_vector(2 downto 0);
  signal saved_prot      : std_logic_vector(2 downto 0);
  signal saved_data      : word_t;
  signal saved_we        : std_logic;
  signal saved_lock      : std_logic;
  signal pending         : std_logic;
  signal pending_address : std_logic_vector(PLEN - 1 downto 0);
  signal address         : std_logic_vector(PLEN - 1 downto 0);
  signal set_index       : natural range 0 to SETS - 1;
  signal word_index      : natural range 0 to WORDS - 1;

  -- The bus command is stable across grant and response delays.
  signal state            : state_t;
  signal transfer_address : std_logic_vector(PLEN - 1 downto 0);
  signal transfer_data    : word_t;
  signal first_beat       : word_t;
  signal transfer_size    : std_logic_vector(2 downto 0);
  signal transfer_prot    : std_logic_vector(2 downto 0);
  signal transfer_lock    : std_logic;
  signal transfer_write   : std_logic;
  signal flush_pending    : std_logic;
  signal transfer_way     : integer range -1 to DCACHE_WAYS - 1;
  signal beat_count       : natural range 0 to WORDS - 1;
  signal hit_way          : integer range -1 to DCACHE_WAYS - 1;
  signal transfer_set     : natural range 0 to SETS - 1;
  signal lookup           : boolean;
  signal read_hit         : boolean;
  signal critical         : boolean;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  address    <= pending_address when pending = '1' else mem_padr_i;
  set_index  <= to_integer(unsigned(address(LINE_BITS + SET_BITS - 1 downto LINE_BITS))) when lookup else 0;
  word_index <= to_integer(unsigned(address(LINE_BITS - 1 downto LANE_BITS))) when lookup else 0;
  lookup     <= state = STATE_IDLE and (pending = '1' or mem_preq_i = '1');
  critical   <= transfer_address(PLEN - 1 downto LANE_BITS) = biu_adro_i(PLEN - 1 downto LANE_BITS);
  read_hit   <= lookup and saved_we = '0' and hit_way >= 0;

  -- Check a hit in parallel with all data ways. Invalid data needs no reset.
  read_index <= set_index * WORDS + word_index;
  write_data <= transfer_data when transfer_write = '1' else biu_q_i;

  -- Multiplex refills and stores ahead of a single write port per lane.
  p_lane_control : process (all)
    -- Byte offsets and lengths select the acknowledged write-through lanes.
    variable lane_start : natural range 0 to XLEN / 8 - 1;
    variable lane_count : natural range 1 to 8;
  begin
    write_index <= 0;
    write_en    <= (others => '0');
    if rst_ni = '1' and state = STATE_RECEIVE and biu_ack_i = '1' and biu_err_i = '0' and transfer_way >= 0 then
      if transfer_write = '1' then
        write_index <= transfer_set * WORDS + to_integer(unsigned(transfer_address(LINE_BITS - 1 downto LANE_BITS)));
        lane_start  := to_integer(unsigned(transfer_address(LANE_BITS - 1 downto 0)));
        case transfer_size is
          when BYTE => lane_count := 1;
          when HWORD => lane_count := 2;
          when WORD => lane_count := 4;
          when others => lane_count := 8;
        end case;
        for lane in 0 to XLEN / 8 - 1 loop
          if lane >= lane_start and lane < lane_start + lane_count then
            write_en(lane) <= '1';
          end if;
        end loop;
      else
        write_index <= transfer_set * WORDS + to_integer(unsigned(biu_adro_i(LINE_BITS - 1 downto LANE_BITS)));
        write_en    <= (others => '1');
      end if;
    end if;
  end process p_lane_control;

  -- Avoid selecting the memory address through the tag comparison.
  gen_data_way : for bank in 0 to DCACHE_WAYS - 1 generate
    -- Byte enables preserve untouched bytes on partial stores.
    gen_data_lane : for lane in 0 to XLEN / 8 - 1 generate
      -- A distributed data array retains the original hit latency.
      signal bytes : lane_memory_t;

    begin
      -- Bus errors and stores that missed the cache leave the array unchanged.
      p_write_lane : process (clk_i)
      begin
        if rising_edge(clk_i) then
          if transfer_way = bank and write_en(lane) = '1' then
            bytes(write_index) <= write_data(lane * 8 + 7 downto lane * 8);
          end if;
        end if;
      end process p_write_lane;

      way_data(bank)(lane * 8 + 7 downto lane * 8) <= bytes(read_index);
    end generate gen_data_lane;

  end generate gen_data_way;

  -- Match the complete physical tag. A partially received line is never valid.
  p_lookup : process (all)
  begin
    hit_way <= -1;
    for way in 0 to DCACHE_WAYS - 1 loop
      if valid(way)(set_index) = '1' and tags(way * SETS + set_index) = address(tag_t'range) then
        hit_way <= way;
      end if;
    end loop;
  end process p_lookup;

  biu_stb_o  <= '1' when state = STATE_REQUEST else '0';
  biu_adri_o <= transfer_address when transfer_write = '1' else
                transfer_address(PLEN - 1 downto LANE_BITS) & (LANE_BITS - 1 downto 0 => '0');
  biu_size_o <= transfer_size when transfer_write = '1' else DWORD when XLEN = 64 else WORD;
  biu_type_o <= SINGLE when transfer_write = '1' else WRAP16 when WORDS = 16 else WRAP8 when WORDS = 8 else WRAP4;
  biu_lock_o <= transfer_lock;
  biu_prot_o <= transfer_prot or PROT_CACHEABLE;
  biu_we_o   <= transfer_write;
  biu_d_o    <= transfer_data when transfer_write = '1' else first_beat;
  mem_q_o    <= way_data(hit_way) when read_hit and hit_way >= 0 else biu_q_i;
  mem_ack_o  <= '1' when read_hit or (state = STATE_RECEIVE and biu_ack_i = '1' and biu_err_i = '0' and (transfer_write = '1' or critical)) else '0';
  mem_err_o  <= biu_err_i when state /= STATE_IDLE else '0';
  flushrdy_o <= not (flush_i or flush_pending);

  -- Write through to memory, updating hit bytes only after a successful store.
  -- This keeps page tables and self-modifying code visible to other ports.
  p_cache : process (clk_i, rst_ni)
  begin
    if rst_ni = '0' then
      state          <= STATE_IDLE;
      pending        <= '0';
      flush_pending  <= '0';
      transfer_write <= '0';
      transfer_lock  <= '0';
      transfer_prot  <= (others => '0');
      first_beat     <= (others => '0');
      valid          <= (others => (others => '0'));
      victim         <= (others => 0);
    elsif rising_edge(clk_i) then
      if mem_vreq_i = '1' then
        saved_size <= mem_size_i;
        saved_prot <= mem_prot_i;
        saved_lock <= mem_lock_i;
        saved_we   <= mem_we_i;
        saved_data <= mem_d_i;
      end if;
      if mem_preq_i = '1' and state /= STATE_IDLE then
        pending         <= '1';
        pending_address <= mem_padr_i;
      end if;
      if flush_i = '1' then
        flush_pending <= '1';
      end if;
      case state is
        when STATE_IDLE =>
          if flush_i = '1' or flush_pending = '1' then
            valid         <= (others => (others => '0'));
            flush_pending <= '0';
          end if;
          if lookup then
            pending <= '0';
            if not read_hit then
              transfer_address <= address;
              transfer_set     <= set_index;
              transfer_data    <= saved_data;
              transfer_lock    <= saved_lock;
              transfer_size    <= saved_size;
              transfer_prot    <= saved_prot;
              transfer_write   <= saved_we;
              beat_count       <= 0;
              state            <= STATE_REQUEST;
              if saved_we = '1' then
                transfer_way <= hit_way;
              else
                transfer_way                        <= victim(set_index);
                valid(victim(set_index))(set_index) <= '0';
              end if;
            end if;
          end if;
        when STATE_REQUEST =>
          if biu_err_i = '1' then
            state <= STATE_IDLE;
          elsif biu_stb_ack_i = '1' then
            state <= STATE_RECEIVE;
          end if;
        when STATE_RECEIVE =>
          if biu_err_i = '1' then
            state <= STATE_IDLE;
          elsif biu_ack_i = '1' then
            if transfer_write = '1' then
              state <= STATE_IDLE;
            else
              if beat_count = 0 then
                first_beat <= biu_q_i;
              end if;
              if beat_count = WORDS - 1 then
                tags(transfer_way * SETS + transfer_set) <= transfer_address(tag_t'range);
                valid(transfer_way)(transfer_set)        <= '1';
                victim(transfer_set)                     <= (transfer_way + 1) mod DCACHE_WAYS;
                state                                    <= STATE_IDLE;
              else
                beat_count <= beat_count + 1;
              end if;
            end if;
          end if;
      end case;
    end if;
  end process p_cache;

end architecture rtl;
