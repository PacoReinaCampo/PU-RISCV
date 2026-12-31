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
--              Core - Instruction Fetch                                      --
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
  use work.pu_riscv_vhdl_pkg.all;
  use work.vhdl_pkg.all;

-- Instruction parcel alignment, prediction and fetch exceptions.
entity pu_riscv_if is
  generic (
    -- Processor word size and interface dimensions.
    XLEN           : integer := 64;
    ILEN           : integer := 64;
    PARCEL_SIZE    : integer := 64;
    EXCEPTION_SIZE : integer := 16;

    -- Startup addresses and processor configuration.
    PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000";
    HAS_RVC : std_logic                     := '1';
    -- Include the original instruction in the upper half of the integrated packet.
    PACK_RAW          : boolean   := false;
    PREDICTOR_ENABLED : std_logic := '1'
  );
  port (
    -- Reset and clock connections.
    rstn : in    std_logic; -- Reset
    clk  : in    std_logic; -- Pipeline clock
    -- Decode backpressure.
    id_stall : in    std_logic;

    -- Next fetch address control.
    if_stall_nxt_pc      : in    std_logic;
    if_parcel            : in    std_logic_vector(PARCEL_SIZE - 1 downto 0);
    if_parcel_pc         : in    std_logic_vector(XLEN - 1 downto 0);
    if_parcel_valid      : in    std_logic_vector(PARCEL_SIZE / 16 - 1 downto 0);
    if_parcel_misaligned : in    std_logic;
    if_parcel_page_fault : in    std_logic;

    if_instr     : out   std_logic_vector(ILEN - 1 downto 0);           -- Instruction out
    if_bubble    : out   std_logic;                                     -- Insert bubble in the pipe (NOP instruction)
    if_exception : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0); -- Exceptions

    bp_bp_predict : in    std_logic_vector(1 downto 0); -- Branch Prediction bits
    if_bp_predict : out   std_logic_vector(1 downto 0); -- push down the pipe

    bu_flush : in    std_logic; -- flush pipe & load new program counter
    st_flush : in    std_logic;
    du_flush : in    std_logic; -- flush pipe after debug exit

    bu_nxt_pc : in    std_logic_vector(XLEN - 1 downto 0); -- Branch Unit Next Program Counter
    st_nxt_pc : in    std_logic_vector(XLEN - 1 downto 0); -- State Next Program Counter

    if_nxt_pc       : out   std_logic_vector(XLEN - 1 downto 0); -- next Program Counter
    if_stall        : out   std_logic;                           -- stall instruction fetch BIU (cache/bus-interface)
    if_flush        : out   std_logic;                           -- flush instruction fetch BIU (cache/bus-interface)
    if_pc           : out   std_logic_vector(XLEN - 1 downto 0);
    if_parcel_error : in    std_logic := '0'
  );
end pu_riscv_if;

-- Buffer incoming parcels and associate each decoded instruction with its fetch address.
architecture rtl of pu_riscv_if is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Keep the standalone IF interface at its original word granularity.
  constant WIDE_FETCH : boolean  := PACK_RAW and ILEN = 128 and PARCEL_SIZE = 64;
  constant LANES      : positive := 2 + 2 * boolean'pos(WIDE_FETCH);
  constant ALIGN_BITS : positive := 2 + boolean'pos(WIDE_FETCH);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- A wide beat can contain two complete integer ALU instructions.
  signal two_words : std_logic;

  -- Expected aligned response address, independent of speculative IF1 requests.
  signal expected_pc   : std_logic_vector(XLEN - 1 downto 0);
  signal parcel_accept : std_logic;

  -- The memory controller can return two separately protected words.
  signal split_beat : boolean;
  signal delivered  : natural range 2 to 4;

  -- Second expanded instruction is valid only for a complete, fault-free pair.
  signal adjacent_instr : std_logic_vector(31 downto 0);
  signal two_parcels    : std_logic;
  signal raw_instr      : std_logic_vector(31 downto 0);
  signal parcels        : std_logic_vector(111 downto 0);
  signal faults         : std_logic_vector(6 downto 0);
  signal misaligned     : std_logic_vector(6 downto 0);
  signal bus_errors     : std_logic_vector(6 downto 0);
  signal count          : natural range 0 to 7;
  signal used           : natural range 0 to 4;
  signal skip_lower     : natural range 0 to 3;
  signal pd_pc          : std_logic_vector(XLEN - 1 downto 0);
  signal branch_pc      : std_logic_vector(XLEN - 1 downto 0);
  signal target         : std_logic_vector(XLEN - 1 downto 0);
  signal immb           : std_logic_vector(XLEN - 1 downto 0);
  signal immj           : std_logic_vector(XLEN - 1 downto 0);
  signal pd_instr       : std_logic_vector(31 downto 0);
  signal branch_taken   : std_logic;
  signal flushes        : std_logic;

  -- Expose predecode fields for the mixed-language observation interface.
  signal active_parcel        : std_logic_vector(31 downto 0);
  signal parcel_sr_valid      : std_logic_vector(2 downto 0);
  signal is_32bit_instruction : std_logic;
  signal first_fault          : std_logic;
  signal short_op             : std_logic;
  signal pd_bubble            : std_logic;
  signal page_fault           : std_logic;
  signal address_fault        : std_logic;
  signal access_fault         : std_logic;
  signal opcode               : std_logic_vector(6 downto 2);
  signal next_address         : std_logic_vector(XLEN - 1 downto 0);
  signal clear_queue          : std_logic;
  signal stall_queue          : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Expand RV32C/RV64C for the execution pipeline. Reserved encodings remain illegal.
  -- Only control transfers use internal suffix 01 to retain their two-byte link or fall-through.
  function expand_c (
    -- The input parcel holds a compressed instruction.
    c : std_logic_vector(15 downto 0)
  ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Recover the register fields and sign-extended immediates of the expanded instruction.
    variable result   : std_logic_vector(31 downto 0);
    variable rd       : std_logic_vector(4 downto 0);
    variable rs       : std_logic_vector(4 downto 0);
    variable base     : std_logic_vector(4 downto 0);
    variable data_reg : std_logic_vector(4 downto 0);
    variable ci       : std_logic_vector(11 downto 0);
    variable cj       : std_logic_vector(11 downto 0);
    variable cb       : std_logic_vector(8 downto 0);
    variable selector : std_logic_vector(4 downto 0);
  begin
    result   := "11111111111111111111111111111111";
    rd       := c(11 downto 7);
    rs       := c(6 downto 2);
    base     := "01" & c(9 downto 7);
    data_reg := "01" & c(4 downto 2);
    ci       := (6 downto 0 => c(12)) & c(6 downto 2);
    cj       := c(12) & c(8) & c(10 downto 9) & c(6) & c(7) & c(2) & c(11) & c(5 downto 3) & '0';
    cb       := c(12) & c(6 downto 5) & c(2) & c(11 downto 10) & c(4 downto 3) & '0';
    selector := c(1 downto 0) & c(15 downto 13);
    case selector is
      when "00000" =>
        -- C.ADDI4SPN
        if c(12 downto 5) /= "00000000" then
          result := "00" & c(10 downto 7) & c(12 downto 11) & c(5) & c(6) & "00" & "00010" & "000" & data_reg & "0010011";
        end if;
      when "00001" =>
        -- C.FLD uses the doubleword offset on RV32 and RV64.
        result := "0000" & c(6 downto 5) & c(12 downto 10) & "000" & base & "011" & data_reg & "0000111";
      when "00010" =>
        -- C.LW
        result := "00000" & c(5) & c(12 downto 10) & c(6) & "00" & base & "010" & data_reg & "0000011";
      when "00011" =>
        -- C.LD
        if XLEN = 64 then
          result := "0000" & c(6 downto 5) & c(12 downto 10) & "000" & base & "011" & data_reg & "0000011";
        elsif XLEN = 32 then
          -- C.FLW selects the single-precision register file.
          result := "00000" & c(5) & c(12 downto 10) & c(6) & "00" & base & "010" & data_reg & "0000111";
        end if;
      when "00101" =>
        -- C.FSD uses the doubleword offset on RV32 and RV64.
        result := "0000" & c(6 downto 5) & c(12) & data_reg & base & "011" & c(11 downto 10) & "000" & "0100111";
      when "00110" =>
        -- C.SW
        result := "00000" & c(5) & c(12) & data_reg & base & "010" & c(11 downto 10) & c(6) & "00" & "0100011";
      when "00111" =>
        -- C.SD
        if XLEN = 64 then
          result := "0000" & c(6 downto 5) & c(12) & data_reg & base & "011" & c(11 downto 10) & "000" & "0100011";
        elsif XLEN = 32 then
          -- C.FSW selects the single-precision register file.
          result := "00000" & c(5) & c(12) & data_reg & base & "010" & c(11 downto 10) & c(6) & "00" & "0100111";
        end if;
      when "01000" =>
        -- C.ADDI and C.NOP
        result := ci & rd & "000" & rd & "0010011";
      when "01001" =>
        -- C.JAL
        if XLEN = 32 then
          result := cj(11) & cj(10 downto 1) & (8 downto 0 => c(12)) & "00001" & "1101101";
        end if;
        -- C.ADDIW
        if XLEN = 64 and rd /= "00000" then
          result := ci & rd & "000" & rd & "0011011";
        end if;
      when "01010" =>
        -- C.LI
        result := ci & "00000" & "000" & rd & "0010011";
      when "01011" =>
        -- C.ADDI16SP
        if rd = "00010" and ci /= "000000000000" then
          result := (2 downto 0 => c(12)) & c(4 downto 3) & c(5) & c(2) & c(6) & "0000" & rd & "000" & rd & "0010011";
        end if;
        -- C.LUI
        if rd /= "00010" and ci /= "000000000000" then
          result := (14 downto 0 => c(12)) & c(6 downto 2) & rd & "0110111";
        end if;
      when "01100" =>
        -- C.SRLI
        if c(11 downto 10) = "00" and c(12) = '0' then
          result := "000000" & c(12) & rs & base & "101" & base & "0010011";
        end if;
        -- C.SRLI RV64
        if c(11 downto 10) = "00" and c(12) = '1' and XLEN = 64 then
          result := "000000" & c(12) & rs & base & "101" & base & "0010011";
        end if;
        -- C.SRAI
        if c(11 downto 10) = "01" and c(12) = '0' then
          result := "010000" & c(12) & rs & base & "101" & base & "0010011";
        end if;
        -- C.SRAI RV64
        if c(11 downto 10) = "01" and c(12) = '1' and XLEN = 64 then
          result := "010000" & c(12) & rs & base & "101" & base & "0010011";
        end if;
        -- C.ANDI
        if c(11 downto 10) = "10" then
          result := ci & base & "111" & base & "0010011";
        end if;
        -- C.SUB
        if c(12 downto 10) = "011" and c(6 downto 5) = "00" then
          result := "0100000" & data_reg & base & "000" & base & "0110011";
        end if;
        -- C.XOR
        if c(12 downto 10) = "011" and c(6 downto 5) = "01" then
          result := "0000000" & data_reg & base & "100" & base & "0110011";
        end if;
        -- C.OR
        if c(12 downto 10) = "011" and c(6 downto 5) = "10" then
          result := "0000000" & data_reg & base & "110" & base & "0110011";
        end if;
        -- C.AND
        if c(12 downto 10) = "011" and c(6 downto 5) = "11" then
          result := "0000000" & data_reg & base & "111" & base & "0110011";
        end if;
        -- C.SUBW
        if c(12 downto 10) = "111" and c(6 downto 5) = "00" and XLEN = 64 then
          result := "0100000" & data_reg & base & "000" & base & "0111011";
        end if;
        -- C.ADDW
        if c(12 downto 10) = "111" and c(6 downto 5) = "01" and XLEN = 64 then
          result := "0000000" & data_reg & base & "000" & base & "0111011";
        end if;
      when "01101" =>
        -- C.J
        result := cj(11) & cj(10 downto 1) & (8 downto 0 => c(12)) & "00000" & "1101101";
      when "01110" =>
        -- C.BEQZ
        result := (3 downto 0 => c(12)) & cb(7 downto 5) & "00000" & base & "000" & cb(4 downto 1) & cb(8) & "1100001";
      when "01111" =>
        -- C.BNEZ
        result := (3 downto 0 => c(12)) & cb(7 downto 5) & "00000" & base & "001" & cb(4 downto 1) & cb(8) & "1100001";
      when "10000" =>
        -- C.SLLI
        if c(12) = '0' then
          result := "000000" & c(12) & rs & rd & "001" & rd & "0010011";
        end if;
        -- C.SLLI RV64
        if c(12) = '1' and XLEN = 64 then
          result := "000000" & c(12) & rs & rd & "001" & rd & "0010011";
        end if;
      when "10001" =>
        -- C.FLDSP uses the doubleword offset on RV32 and RV64.
        result := "000" & c(4 downto 2) & c(12) & c(6 downto 5) & "000" & "00010" & "011" & rd & "0000111";
      when "10010" =>
        -- C.LWSP
        if rd /= "00000" then
          result := "0000" & c(3 downto 2) & c(12) & c(6 downto 4) & "00" & "00010" & "010" & rd & "0000011";
        end if;
      when "10011" =>
        -- C.LDSP
        if XLEN = 64 and rd /= "00000" then
          result := "000" & c(4 downto 2) & c(12) & c(6 downto 5) & "000" & "00010" & "011" & rd & "0000011";
        elsif XLEN = 32 then
          -- C.FLWSP selects the single-precision register file.
          result := "0000" & c(3 downto 2) & c(12) & c(6 downto 4) & "00" & "00010" & "010" & rd & "0000111";
        end if;
      when "10100" =>
        -- C.JR and C.JALR
        if rs = "00000" and rd /= "00000" then
          result := "000000000000" & rd & "000" & "0000" & c(12) & "1100101";
        end if;
        -- C.MV
        if rs /= "00000" and c(12) = '0' then
          result := "0000000" & rs & "00000" & "000" & rd & "0110011";
        end if;
        -- C.ADD
        if rs /= "00000" and c(12) = '1' then
          result := "0000000" & rs & rd & "000" & rd & "0110011";
        end if;
        -- C.EBREAK
        if rs = "00000" and rd = "00000" and c(12) = '1' then
          result := "00000000000100000000000001110011";
        end if;
      when "10101" =>
        -- C.FSDSP uses the doubleword offset on RV32 and RV64.
        result := "000" & c(9 downto 7) & c(12) & rs & "00010" & "011" & c(11 downto 10) & "000" & "0100111";
      when "10110" =>
        -- C.SWSP
        result := "0000" & c(8 downto 7) & c(12) & rs & "00010" & "010" & c(11 downto 9) & "00" & "0100011";
      when "10111" =>
        -- C.SDSP
        if XLEN = 64 then
          result := "000" & c(9 downto 7) & c(12) & rs & "00010" & "011" & c(11 downto 10) & "000" & "0100011";
        elsif XLEN = 32 then
          -- C.FSWSP selects the single-precision register file.
          result := "0000" & c(8 downto 7) & c(12) & rs & "00010" & "010" & c(11 downto 9) & "00" & "0100111";
        end if;
      when others => null;
    end case;
    return result;
  end function expand_c;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  flushes       <= bu_flush or st_flush or du_flush;
  target        <= st_nxt_pc when st_flush = '1' else bu_nxt_pc when flushes = '1' else branch_pc;
  raw_instr     <= x"0000" & parcels(15 downto 0) when short_op = '1' else parcels(31 downto 0);
  split_beat    <= WIDE_FETCH and if_parcel_valid = "0011";
  delivered     <= 2 when split_beat else LANES;
  parcel_accept <= '1' when stall_queue = '0' and (split_beat or (and if_parcel_valid(LANES - 1 downto 0)) = '1') and
                     (not PACK_RAW or (if_parcel_pc(XLEN - 1 downto 2) = expected_pc(XLEN - 1 downto 2) and
                                      (not WIDE_FETCH or split_beat or expected_pc(2) = '0'))) else '0';

  -- Redirects discard outstanding responses from a different fetch stream.
  p_response_address : process (clk, rstn)
  begin
    if rstn = '0' then
      expected_pc <= PC_INIT(XLEN - 1 downto ALIGN_BITS) & (ALIGN_BITS - 1 downto 0 => '0');
    elsif rising_edge(clk) then
      if clear_queue = '1' then
        expected_pc <= target(XLEN - 1 downto ALIGN_BITS) & (ALIGN_BITS - 1 downto 0 => '0');
      elsif parcel_accept = '1' then
        expected_pc <= std_logic_vector(unsigned(expected_pc) + 2 * delivered);
      end if;
    end if;
  end process p_response_address;

  active_parcel        <= parcels(31 downto 0);
  parcel_sr_valid      <= "111" when count >= 3 else "011" when count = 2 else "001" when count = 1 else "000";
  is_32bit_instruction <= active_parcel(1) and active_parcel(0);
  -- A fault on the first halfword is complete even if its data is unknown.
  first_fault    <= faults(0) or misaligned(0) or bus_errors(0);
  short_op       <= first_fault or (HAS_RVC and not is_32bit_instruction);
  pd_bubble      <= not parcel_sr_valid(0) or (not parcel_sr_valid(1) and not short_op);
  adjacent_instr <= expand_c(parcels(31 downto 16));
  two_parcels    <= '1' when PACK_RAW and ILEN = 128 and short_op = '1' and count >= 2 and
                      faults(1 downto 0) = "00" and misaligned(1 downto 0) = "00" and bus_errors(1 downto 0) = "00" and
                      parcels(17 downto 16) /= "11" and (pd_instr(6 downto 0) = "0010011" or pd_instr(6 downto 0) = "0110011") and
                      (adjacent_instr(6 downto 0) = "0010011" or adjacent_instr(6 downto 0) = "0110011") else '0';
  -- A second complete, fault-free ALU word can enter the packet FIFO.
  two_words     <= '1' when WIDE_FETCH and count >= 4 and faults(3 downto 0) = "0000" and
                     misaligned(3 downto 0) = "0000" and bus_errors(3 downto 0) = "0000" and
                     (parcels(6 downto 0) = "0010011" or parcels(6 downto 0) = "0110011") and
                     (parcels(38 downto 32) = "0010011" or parcels(38 downto 32) = "0110011") else '0';
  used          <= 0 when pd_bubble = '1' else 4 when two_words = '1' else 1 when short_op = '1' and two_parcels = '0' else 2;
  page_fault    <= faults(0) or (not short_op and faults(1));
  address_fault <= misaligned(0) or (not short_op and misaligned(1));
  access_fault  <= bus_errors(0) or (not short_op and bus_errors(1));
  stall_queue   <= '1' when id_stall = '1' or (count > LANES and flushes = '0') else '0';
  clear_queue   <= flushes or (branch_taken and not id_stall);
  if_stall      <= stall_queue;
  if_flush      <= clear_queue;
  if_nxt_pc     <= next_address;

  -- Bus requests stay word aligned. A redirect to the upper halfword skips
  -- the lower half once, including at the end of a cache line or a page.
  p_fetch_queue : process (clk, rstn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Count the buffered halfwords left after this instruction.
    variable remaining : natural range 0 to 7;
  begin
    if rstn = '0' then
      next_address <= PC_INIT(XLEN - 1 downto ALIGN_BITS) & (ALIGN_BITS - 1 downto 0 => '0');
      pd_pc        <= PC_INIT(XLEN - 1 downto 0);
      skip_lower   <= to_integer(unsigned(PC_INIT(ALIGN_BITS - 1 downto 1)));
      count        <= 0;
      parcels      <= (others => '0');
      faults       <= (others => '0');
      misaligned   <= (others => '0');
      bus_errors   <= (others => '0');
    elsif rising_edge(clk) then
      if clear_queue = '1' then
        next_address <= target(XLEN - 1 downto ALIGN_BITS) & (ALIGN_BITS - 1 downto 0 => '0');
        pd_pc        <= target;
        skip_lower   <= to_integer(unsigned(target(ALIGN_BITS - 1 downto 1)));
        count        <= 0;
        parcels      <= (others => '0');
        faults       <= (others => '0');
        misaligned   <= (others => '0');
        bus_errors   <= (others => '0');
      else
        if if_stall_nxt_pc = '0' then
          next_address <= std_logic_vector(unsigned(next_address) + 2 * LANES);
        end if;
        if id_stall = '0' then
          remaining  := count - used;
          pd_pc      <= std_logic_vector(unsigned(pd_pc) + 2 * used);
          count      <= remaining;
          parcels    <= std_logic_vector(shift_right(unsigned(parcels), 16 * used));
          faults     <= std_logic_vector(shift_right(unsigned(faults), used));
          misaligned <= std_logic_vector(shift_right(unsigned(misaligned), used));
          bus_errors <= std_logic_vector(shift_right(unsigned(bus_errors), used));
          if parcel_accept = '1' then
            if skip_lower >= delivered then
              skip_lower <= skip_lower - delivered;
            else
              skip_lower <= 0;
              count      <= remaining + delivered - skip_lower;
            end if;
            for lane in 0 to LANES - 1 loop
              if lane + skip_lower < delivered then
                parcels(16 * (remaining + lane) + 15 downto 16 * (remaining + lane)) <=
                                                                                        if_parcel(16 * (skip_lower + lane) + 15 downto 16 * (skip_lower + lane));
                faults(remaining + lane)                                             <= if_parcel_page_fault;
                misaligned(remaining + lane)                                         <= if_parcel_misaligned;
                bus_errors(remaining + lane)                                         <= if_parcel_error;
              end if;
            end loop;
            if remaining = 0 and skip_lower = 0 then
              pd_pc <= if_parcel_pc;
            end if;
          end if;
        end if;
      end if;
    end if;
  end process p_fetch_queue;

  -- Encode the faulting parcel offset in ADDI x0,x0,offset. Writeback
  -- uses this sideband only on a fetch fault, keeping EPC at the start.
  pd_instr <= x"00000013" when pd_bubble = '1' or first_fault = '1' else
              x"00200013" when page_fault = '1' or address_fault = '1' or access_fault = '1' else
              expand_c(active_parcel(15 downto 0)) when short_op = '1' else
              x"FFFFFFFF" when is_32bit_instruction = '0' else active_parcel;

  -- Capture instruction, address and matching exceptions together.
  p_fetch_output : process (clk, rstn)
  begin
    if rstn = '0' then
      if_pc        <= PC_INIT(XLEN - 1 downto 0);
      if_instr     <= std_logic_vector(resize(unsigned(INSTR_NOP), ILEN));
      if_bubble    <= '1';
      if_exception <= (others => '0');
    elsif rising_edge(clk) then
      if flushes = '1' then
        if_pc        <= target;
        if_instr     <= std_logic_vector(resize(unsigned(INSTR_NOP), ILEN));
        if_bubble    <= '1';
        if_exception <= (others => '0');
      elsif id_stall = '0' then
        if_pc <= pd_pc;
        if two_words = '1' then
          if_instr <= std_logic_vector(resize(unsigned(std_logic_vector'(parcels(63 downto 32) & parcels(63 downto 32) & raw_instr & pd_instr)), ILEN));
        elsif two_parcels = '1' then
          if_instr <= std_logic_vector(resize(unsigned(std_logic_vector'(x"0000" & parcels(31 downto 16) & adjacent_instr & raw_instr & pd_instr)), ILEN));
        elsif PACK_RAW then
          if_instr <= std_logic_vector(resize(unsigned(std_logic_vector'(raw_instr & pd_instr)), ILEN));
        else
          if_instr <= std_logic_vector(resize(unsigned(pd_instr), ILEN));
        end if;
        if_bubble                                    <= pd_bubble;
        if_exception                                 <= (others => '0');
        if_exception(CAUSE_INSTRUCTION_PAGE_FAULT)   <= not pd_bubble and page_fault;
        if_exception(CAUSE_MISALIGNED_INSTRUCTION)   <= not pd_bubble and address_fault;
        if_exception(CAUSE_INSTRUCTION_ACCESS_FAULT) <= not pd_bubble and access_fault;
      end if;
    end if;
  end process p_fetch_output;

  immb <= ((XLEN - 1 downto 12 => pd_instr(31)) & pd_instr(7) & pd_instr(30 downto 25) & pd_instr(11 downto 8) & '0');
  immj <= ((XLEN - 1 downto 20 => pd_instr(31)) & pd_instr(19 downto 12) & pd_instr(20) & pd_instr(30 downto 25) & pd_instr(24 downto 21) & '0');

  opcode <= pd_instr(6 downto 2);

  -- Branch and Jump prediction
  p_predict_branch : process (bp_bp_predict(1), immb, immj, opcode, pd_bubble, pd_pc)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Predicted branch state.
    variable prediction : std_logic_vector(5 downto 0);
  begin
    prediction := pd_bubble & opcode;
    case (prediction) is
      when (OPC0_JAL) =>
        branch_taken <= '1';
        branch_pc    <= std_logic_vector(unsigned(pd_pc) + unsigned(immj));
      when (OPC0_BRANCH) =>
        -- if this CPU has a Branch Predict Unit, then use it's prediction
        -- otherwise assume backwards jumps taken, forward jumps not taken
        if (PREDICTOR_ENABLED = '1') then
          branch_taken <= bp_bp_predict(1);
        else
          branch_taken <= immb(31);
        end if;
        branch_pc <= std_logic_vector(unsigned(pd_pc) + unsigned(immb));
      when others =>
        branch_taken <= '0';
        branch_pc    <= (others => 'X');
    end case;
  end process p_predict_branch;

  -- On the rising edge of clk, pipeline prediction.
  p_pipeline_prediction : process (clk, rstn)
  begin
    if (rstn = '0') then
      if_bp_predict <= "00";
    elsif (rising_edge(clk)) then
      if (id_stall = '0') then
        if (PREDICTOR_ENABLED = '1') then
          if_bp_predict <= bp_bp_predict;
        else
          if_bp_predict <= (branch_taken & '0');
        end if;
      end if;
    end if;
  end process p_pipeline_prediction;

end architecture rtl;
