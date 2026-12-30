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
--              Core - Load Store Unit                                        --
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
  use work.peripheral_biu_vhdl_pkg.all;
  use work.vhdl_pkg.all;

-- Load and store requests, byte masks and address exceptions.
entity pu_riscv_lsu is
  generic (
    -- Processor word size and interface dimensions.
    XLEN           : integer := 64;
    ILEN           : integer := 64;
    EXCEPTION_SIZE : integer := 16
  );
  port (
    -- Reset and clock connections.
    rstn : in    std_logic;
    clk  : in    std_logic;

    -- Execution stage backpressure.
    ex_stall  : in    std_logic;
    lsu_stall : out   std_logic;

    -- Decode validity and instruction data.
    id_bubble : in    std_logic;
    id_instr  : in    std_logic_vector(ILEN - 1 downto 0);

    -- Load and store pipeline status.
    lsu_bubble : out   std_logic;
    lsu_r      : out   std_logic_vector(XLEN - 1 downto 0);

    -- Decode stage exceptions.
    id_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    ex_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    mem_exception : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    wb_exception  : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    lsu_exception : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

    -- Execution operand values.
    opa : in    std_logic_vector(XLEN - 1 downto 0);
    opb : in    std_logic_vector(XLEN - 1 downto 0);

    -- From State
    st_xlen : in    std_logic_vector(1 downto 0);

    -- To Memory
    dmem_adr  : out   std_logic_vector(XLEN - 1 downto 0);
    dmem_d    : out   std_logic_vector(XLEN - 1 downto 0);
    dmem_req  : out   std_logic;
    dmem_we   : out   std_logic;
    dmem_size : out   std_logic_vector(2 downto 0);

    -- From Memory (for AMO)
    dmem_ack        : in    std_logic;
    dmem_q          : in    std_logic_vector(XLEN - 1 downto 0);
    dmem_misaligned : in    std_logic;
    dmem_page_fault : in    std_logic;
    dmem_err        : in    std_logic := '0';

    -- Floating-point register payloads are independent of integer register width.
    fp_store_data : in    std_logic_vector(63 downto 0) := (others => '0');
    fp_load_data  : out   std_logic_vector(63 downto 0)
  );
end pu_riscv_lsu;

-- Derive transfer size, byte position and store data from the memory instruction.
architecture rtl of pu_riscv_lsu is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- The bus width determines the lane selection and beat count per 64-byte block.
  constant LANE_BITS   : positive                     := 2 + XLEN / 64;
  constant BLOCK_BEATS : positive                     := 64 / (XLEN / 8);
  constant LR_OP       : std_logic_vector(4 downto 0) := "00010";
  constant SC_OP       : std_logic_vector(4 downto 0) := "00011";

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- State machine encodings.

  type state_t is (STATE_IDLE, STATE_READ_ATOMIC, STATE_WRITE_ATOMIC, STATE_TRANSFER);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Instruction fields used for operation selection.
  signal opcode : std_logic_vector(6 downto 2);
  signal func3  : std_logic_vector(2 downto 0);
  signal func7  : std_logic_vector(6 downto 0);
  signal xlen32 : std_logic;

  -- Operand generation
  signal imms : std_logic_vector(XLEN - 1 downto 0);

  -- FSM
  -- Current execution state.
  signal state : state_t;

  -- Transfer address and byte selection.
  signal adr  : std_logic_vector(XLEN - 1 downto 0);
  signal d    : std_logic_vector(XLEN - 1 downto 0);
  signal size : std_logic_vector(2 downto 0);

  -- Load and store pipeline control.
  -- A single hart owns this port. Keep the reservation until an intervening
  -- store, trap or atomic instruction invalidates it.
  signal atomic_op           : std_logic_vector(4 downto 0);
  signal operation           : std_logic_vector(4 downto 0);
  signal atomic_operand      : std_logic_vector(XLEN - 1 downto 0);
  signal reservation_address : std_logic_vector(XLEN - 1 downto 0);
  signal reservation_size    : std_logic_vector(2 downto 0);
  signal reservation_valid   : std_logic;
  signal original            : std_logic_vector(XLEN - 1 downto 0);
  signal modified            : std_logic_vector(XLEN - 1 downto 0);
  signal misaligned          : boolean;
  signal sc_valid            : boolean;

  -- Serial transfers retain their payload and remaining beat count across stalls.
  signal beats_left      : natural range 0 to BLOCK_BEATS - 1;
  signal paired_word     : std_logic_vector(31 downto 0);
  signal paired_transfer : boolean;
  signal fp_offset       : std_logic_vector(XLEN - 1 downto 0);
  signal fp_address      : std_logic_vector(XLEN - 1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Word transfers use only the selected half of the RV64 data bus.
  function store_lanes (
    -- The access width and word address determine the destination byte lanes.
    data      : std_logic_vector;
    width     : std_logic_vector;
    high_word : std_logic
  ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Position the unshifted write data in the selected half of the bus.
    variable result : unsigned(XLEN - 1 downto 0);
  begin
    result := unsigned(data);
    if width = WORD then
      result := resize(unsigned(data(31 downto 0)), XLEN);
      if XLEN = 64 and high_word = '1' then
        result := shift_left(result, 32);
      end if;
    end if;
    return std_logic_vector(result);
  end function store_lanes;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Instruction
  func7  <= id_instr(31 downto 25);
  func3  <= id_instr(14 downto 12);
  opcode <= id_instr(6 downto 2);

  xlen32 <= to_stdlogic(st_xlen = RV32I);

  operation  <= id_instr(31 downto 27);
  misaligned <= opa(1 downto 0) /= "00" or (func3 = DWORD and opa(2) = '1');
  sc_valid   <= reservation_valid = '1' and reservation_address = opa and reservation_size = func3;

  -- Sign extending both word operands preserves their unsigned ordering too.
  p_atomic_read : process (all)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Select a word before extending an atomic operand.
    variable aligned : unsigned(XLEN - 1 downto 0);
  begin
    aligned := unsigned(dmem_q);
    if XLEN = 64 and dmem_adr(2) = '1' then
      aligned := shift_right(aligned, 32);
    end if;
    if dmem_size = WORD then
      original <= std_logic_vector(resize(signed(aligned(31 downto 0)), XLEN));
    else
      original <= dmem_q;
    end if;
  end process p_atomic_read;

  -- Select the arithmetic operation on the addressed word or doubleword.
  p_atomic_function : process (all)
  begin
    case atomic_op is
      when "00000" => modified <= std_logic_vector(unsigned(original) + unsigned(atomic_operand));
      when "00001" => modified <= atomic_operand;
      when "00100" => modified <= original xor atomic_operand;
      when "01000" => modified <= original or atomic_operand;
      when "01100" => modified <= original and atomic_operand;
      when "10000" => modified <= original when signed(original) < signed(atomic_operand) else atomic_operand;
      when "10100" => modified <= original when signed(original) > signed(atomic_operand) else atomic_operand;
      when "11000" => modified <= original when unsigned(original) < unsigned(atomic_operand) else atomic_operand;
      when "11100" => modified <= original when unsigned(original) > unsigned(atomic_operand) else atomic_operand;
      when others => modified <= original;
    end case;
  end process p_atomic_function;

  -- Decode Immediates
  imms <= ((XLEN - 1 downto 11 => id_instr(31)) & id_instr(30 downto 25) & id_instr(11 downto 8) & id_instr(7));

  -- Floating-point addresses use the integer base and an I or S displacement.
  fp_offset  <= imms when opcode = OPC_STORE_FP else std_logic_vector(resize(signed(id_instr(31 downto 20)), XLEN));
  fp_address <= std_logic_vector(unsigned(opa) + unsigned(fp_offset));

  -- Keep EX occupied through all memory responses, serializing both acquire
  -- and release variants. A failed SC neither writes nor retains a reservation.
  p_memory_handshake : process (clk, rstn)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Byte offsets in aligned transfers and the shifted read payload.
    variable lane_shift : natural range 0 to XLEN - 8;
    variable fp_read    : unsigned(XLEN - 1 downto 0);
  begin
    if rstn = '0' then
      state             <= STATE_IDLE;
      lsu_stall         <= '0';
      lsu_bubble        <= '1';
      lsu_exception     <= (others => '0');
      dmem_req          <= '0';
      dmem_we           <= '0';
      reservation_valid <= '0';
      lsu_r             <= (others => '0');
      fp_load_data      <= (others => '0');
      paired_transfer   <= false;
      paired_word       <= (others => '0');
      beats_left        <= 0;
    elsif rising_edge(clk) then
      dmem_req <= '0';
      if reduce_or(wb_exception) = '1' then
        reservation_valid <= '0';
      end if;
      case state is
        when STATE_IDLE =>
          if ex_stall = '0' then
            lsu_exception <= (others => '0');
            lsu_bubble    <= '1';
            lsu_r         <= (others => '0');
            if id_bubble = '0' and reduce_or(id_exception or ex_exception or mem_exception or wb_exception) = '0' then
              case opcode is
                when OPC_LOAD | OPC_STORE =>
                  dmem_req  <= '1';
                  dmem_we   <= to_stdlogic(opcode = OPC_STORE);
                  dmem_adr  <= adr;
                  dmem_size <= size;
                  -- The data controller splits unaligned main-memory stores.
                  -- Preserve all source bytes even when they cross a bus word.
                  if (size = HWORD and adr(0) = '1') or (size = WORD and adr(1 downto 0) /= "00") or
                     (size = DWORD and adr(2 downto 0) /= "000") then
                    dmem_d <= opb;
                  else
                    dmem_d <= d;
                  end if;
                  lsu_bubble <= '0';
                  if opcode = OPC_STORE then
                    reservation_valid <= '0';
                  end if;
                when OPC_LOAD_FP | OPC_STORE_FP =>
                  -- RV32 uses two consecutive words for one aligned doubleword.
                  dmem_adr        <= fp_address;
                  dmem_we         <= to_stdlogic(opcode = OPC_STORE_FP);
                  paired_word     <= fp_store_data(63 downto 32);
                  paired_transfer <= XLEN = 32 and func3 = DWORD;
                  if XLEN = 32 and func3 = DWORD then
                    dmem_size  <= WORD;
                    beats_left <= 1;
                  else
                    dmem_size  <= func3;
                    beats_left <= 0;
                  end if;
                  lane_shift := 8 * to_integer(unsigned(fp_address(LANE_BITS - 1 downto 0)));
                  if func3 = HWORD and fp_address(0) = '0' then
                    dmem_d <= std_logic_vector(shift_left(resize(unsigned(fp_store_data(15 downto 0)), XLEN), lane_shift));
                  elsif func3 = WORD and fp_address(1 downto 0) = "00" then
                    dmem_d <= std_logic_vector(shift_left(resize(unsigned(fp_store_data(31 downto 0)), XLEN), lane_shift));
                  else
                    dmem_d <= fp_store_data(XLEN - 1 downto 0);
                  end if;
                  if opcode = OPC_STORE_FP then
                    reservation_valid <= '0';
                  end if;
                  if XLEN = 32 and func3 = DWORD and fp_address(2 downto 0) /= "000" then
                    if opcode = OPC_LOAD_FP then
                      lsu_exception(CAUSE_MISALIGNED_LOAD) <= '1';
                    else
                      lsu_exception(CAUSE_MISALIGNED_STORE) <= '1';
                    end if;
                  elsif func3 = HWORD or func3 = WORD or func3 = DWORD then
                    state     <= STATE_TRANSFER;
                    dmem_req  <= '1';
                    lsu_stall <= '1';
                  end if;
                when OPC_MISC_MEM =>
                  -- CBO.ZERO serializes an aligned 64-byte block on the normal store path.
                  if id_instr(31 downto 20) = x"004" and id_instr(14 downto 0) = "010000000001111" then
                    state             <= STATE_TRANSFER;
                    beats_left        <= BLOCK_BEATS - 1;
                    paired_transfer   <= false;
                    reservation_valid <= '0';
                    dmem_adr          <= opa(XLEN - 1 downto 6) & "000000";
                    dmem_d            <= (others => '0');
                    dmem_size         <= DWORD when XLEN = 64 else WORD;
                    dmem_we           <= '1';
                    dmem_req          <= '1';
                    lsu_stall         <= '1';
                  end if;
                when OPC_AMO =>
                  atomic_op <= operation;
                  if func3 = WORD then
                    atomic_operand <= std_logic_vector(resize(signed(opb(31 downto 0)), XLEN));
                  else
                    atomic_operand <= opb;
                  end if;
                  reservation_valid <= '0';
                  dmem_adr          <= opa;
                  dmem_size         <= func3;
                  dmem_we           <= to_stdlogic(operation = SC_OP);
                  dmem_d            <= store_lanes(opb, func3, opa(2));
                  if misaligned then
                    if operation = LR_OP then
                      lsu_exception(CAUSE_MISALIGNED_LOAD) <= '1';
                    else
                      lsu_exception(CAUSE_MISALIGNED_STORE) <= '1';
                    end if;
                  elsif operation = SC_OP and not sc_valid then
                    lsu_r      <= std_logic_vector(to_unsigned(1, XLEN));
                    lsu_bubble <= '0';
                  else
                    if operation = SC_OP then
                      state <= STATE_WRITE_ATOMIC;
                    else
                      state <= STATE_READ_ATOMIC;
                    end if;
                    dmem_req  <= '1';
                    lsu_stall <= '1';
                  end if;
                when others =>
                  null;
              end case;
            end if;
          end if;
        when STATE_READ_ATOMIC | STATE_WRITE_ATOMIC | STATE_TRANSFER =>
          if dmem_page_fault = '1' or dmem_misaligned = '1' or dmem_err = '1' then
            if (state = STATE_TRANSFER and dmem_we = '0') or (state /= STATE_TRANSFER and atomic_op = LR_OP) then
              if dmem_page_fault = '1' then
                lsu_exception(CAUSE_LOAD_PAGE_FAULT) <= '1';
              elsif dmem_misaligned = '1' then
                lsu_exception(CAUSE_MISALIGNED_LOAD) <= '1';
              else
                lsu_exception(CAUSE_LOAD_ACCESS_FAULT) <= '1';
              end if;
            else
              if dmem_page_fault = '1' then
                lsu_exception(CAUSE_STORE_PAGE_FAULT) <= '1';
              elsif dmem_misaligned = '1' then
                lsu_exception(CAUSE_MISALIGNED_STORE) <= '1';
              else
                lsu_exception(CAUSE_STORE_ACCESS_FAULT) <= '1';
              end if;
            end if;
            state     <= STATE_IDLE;
            lsu_stall <= '0';
          elsif dmem_ack = '1' and state = STATE_TRANSFER then
            if beats_left /= 0 then
              -- Preserve the first read privately until both words have succeeded.
              if dmem_we = '0' then
                paired_word <= dmem_q(31 downto 0);
              end if;
              dmem_adr   <= std_logic_vector(unsigned(dmem_adr) + XLEN / 8);
              dmem_d     <= std_logic_vector(resize(unsigned(paired_word), XLEN)) when paired_transfer else (others => '0');
              beats_left <= beats_left - 1;
              dmem_req   <= '1';
            else
              if dmem_we = '0' then
                -- The memory controller assembles misaligned accesses in the low lanes.
                lane_shift := 8 * to_integer(unsigned(dmem_adr(LANE_BITS - 1 downto 0)));
                if (dmem_size = HWORD and dmem_adr(0) = '1') or (dmem_size = WORD and dmem_adr(1 downto 0) /= "00") then
                  lane_shift := 0;
                end if;
                fp_read := shift_right(unsigned(dmem_q), lane_shift);
                -- Loads transfer raw bits and NaN-box narrow formats.
                if paired_transfer then
                  fp_load_data <= dmem_q(31 downto 0) & paired_word;
                elsif dmem_size = HWORD then
                  fp_load_data <= x"ffffffffffff" & std_logic_vector(fp_read(15 downto 0));
                elsif dmem_size = WORD then
                  fp_load_data <= x"ffffffff" & std_logic_vector(fp_read(31 downto 0));
                else
                  fp_load_data <= std_logic_vector(resize(unsigned(dmem_q), 64));
                end if;
              end if;
              state      <= STATE_IDLE;
              lsu_stall  <= '0';
              lsu_bubble <= '0';
            end if;
          elsif dmem_ack = '1' then
            if state = STATE_READ_ATOMIC then
              lsu_r <= original;
            end if;
            if state = STATE_READ_ATOMIC and atomic_op /= LR_OP then
              state    <= STATE_WRITE_ATOMIC;
              dmem_req <= '1';
              dmem_we  <= '1';
              dmem_d   <= store_lanes(modified, dmem_size, dmem_adr(2));
            else
              if atomic_op = LR_OP then
                reservation_address <= dmem_adr;
                reservation_size    <= dmem_size;
                reservation_valid   <= '1';
              end if;
              state      <= STATE_IDLE;
              lsu_stall  <= '0';
              lsu_bubble <= '0';
            end if;
          end if;
      end case;
    end if;
  end process p_memory_handshake;

  -- memory address
  p_compute_address : process (func3, func7, imms, opa, opb, opcode, xlen32)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Effective address operands.
    variable memory_address : std_logic_vector(15 downto 0);
  begin
    memory_address := xlen32 & func7 & func3 & opcode;
    if instruction_matches(memory_address, LB) then
      adr <= std_logic_vector(unsigned(opa) + unsigned(opb));
    elsif instruction_matches(memory_address, LH) then
      adr <= std_logic_vector(unsigned(opa) + unsigned(opb));
    elsif instruction_matches(memory_address, LW) then
      adr <= std_logic_vector(unsigned(opa) + unsigned(opb));
    elsif instruction_matches(memory_address, LD) then
      -- RV64
      adr <= std_logic_vector(unsigned(opa) + unsigned(opb));
    elsif instruction_matches(memory_address, LBU) then
      adr <= std_logic_vector(unsigned(opa) + unsigned(opb));
    elsif instruction_matches(memory_address, LHU) then
      adr <= std_logic_vector(unsigned(opa) + unsigned(opb));
    elsif instruction_matches(memory_address, LWU) then
      -- RV64
      adr <= std_logic_vector(unsigned(opa) + unsigned(opb));
    elsif instruction_matches(memory_address, SB) then
      adr <= std_logic_vector(unsigned(opa) + unsigned(imms));
    elsif instruction_matches(memory_address, SH) then
      adr <= std_logic_vector(unsigned(opa) + unsigned(imms));
    elsif instruction_matches(memory_address, SW) then
      adr <= std_logic_vector(unsigned(opa) + unsigned(imms));
    elsif instruction_matches(memory_address, SD) then
      -- RV64
      adr <= std_logic_vector(unsigned(opa) + unsigned(imms));
    else
      -- 'hx;
      adr <= std_logic_vector(unsigned(opa) + unsigned(opb));
    end if;
  end process p_compute_address;

  -- memory byte enable
  gen_store_width : if gen_rv64 : (XLEN = 64) generate  -- RV64
    -- Determine byte mask RV64.
    p_byte_mask_rv64 : process (func3, func7, opcode)
      -- Byte mask for the active transfer.
      variable memory_byte_enable : std_logic_vector(15 downto 0);
    begin
      memory_byte_enable := 'X' & func7 & func3 & opcode;
      if instruction_matches(memory_byte_enable, LB) then
        size <= BYTE;
      elsif instruction_matches(memory_byte_enable, LH) then
        size <= HWORD;
      elsif instruction_matches(memory_byte_enable, LW) then
        size <= WORD;
      elsif instruction_matches(memory_byte_enable, LD) then
        size <= DWORD;
      elsif instruction_matches(memory_byte_enable, LBU) then
        size <= BYTE;
      elsif instruction_matches(memory_byte_enable, LHU) then
        size <= HWORD;
      elsif instruction_matches(memory_byte_enable, LWU) then
        size <= WORD;
      elsif instruction_matches(memory_byte_enable, SB) then
        size <= BYTE;
      elsif instruction_matches(memory_byte_enable, SH) then
        size <= HWORD;
      elsif instruction_matches(memory_byte_enable, SW) then
        size <= WORD;
      elsif instruction_matches(memory_byte_enable, SD) then
        size <= DWORD;
      else
        size <= UNDEF_SIZE;
      end if;
    end process p_byte_mask_rv64;

    -- memory write data
    p_write_data_rv64 : process (adr, func3, func7, opb, opcode)
      -- Store data alignment.
      variable memory_write_data : std_logic_vector(15 downto 0);
    begin
      memory_write_data := 'X' & func7 & func3 & opcode;
      -- A changing address must not select byte lane zero by default.
      if instruction_matches(memory_write_data, SD) then
        d <= opb;
      elsif is_x(adr(2 downto 0)) then
        d <= (others => 'X');
      elsif instruction_matches(memory_write_data, SB) then
        d <= std_logic_vector(((XLEN - 1 downto 8 => '0') & unsigned(opb(7 downto 0))) sll (8 * to_integer(unsigned(adr(2 downto 0)))));
      elsif instruction_matches(memory_write_data, SH) then
        d <= std_logic_vector(((XLEN - 1 downto 16 => '0') & unsigned(opb(15 downto 0))) sll (8 * to_integer(unsigned(adr(2 downto 0)))));
      elsif instruction_matches(memory_write_data, SW) then
        d <= std_logic_vector(((XLEN - 1 downto 32 => '0') & unsigned(opb(31 downto 0))) sll (8 * to_integer(unsigned(adr(2 downto 0)))));
      else
        d <= (others => 'X');
      end if;
    end process p_write_data_rv64;

  -- Select the four byte lanes of each RV32 word.
  elsif gen_rv32 : (XLEN = 32) generate            -- RV32
    -- Determine byte mask RV32.
    p_byte_mask_rv32 : process (func3, func7, opcode)
      -- Store data alignment.
      variable memory_write_data : std_logic_vector(15 downto 0);
    begin
      memory_write_data := 'X' & func7 & func3 & opcode;
      if instruction_matches(memory_write_data, LB) then
        size <= BYTE;
      elsif instruction_matches(memory_write_data, LH) then
        size <= HWORD;
      elsif instruction_matches(memory_write_data, LW) then
        size <= WORD;
      elsif instruction_matches(memory_write_data, LBU) then
        size <= BYTE;
      elsif instruction_matches(memory_write_data, LHU) then
        size <= HWORD;
      elsif instruction_matches(memory_write_data, SB) then
        size <= BYTE;
      elsif instruction_matches(memory_write_data, SH) then
        size <= HWORD;
      elsif instruction_matches(memory_write_data, SW) then
        size <= WORD;
      else
        size <= UNDEF_SIZE;
      end if;
    end process p_byte_mask_rv32;

    -- memory write data
    p_write_data_rv32 : process (adr, func3, func7, opb, opcode)
      -- Store data alignment.
      variable memory_write_data : std_logic_vector(15 downto 0);
    begin
      memory_write_data := 'X' & func7 & func3 & opcode;
      -- A changing address must not select byte lane zero by default.
      if instruction_matches(memory_write_data, SW) then
        d <= opb;
      elsif is_x(adr(1 downto 0)) then
        d <= (others => 'X');
      elsif instruction_matches(memory_write_data, SB) then
        d <= std_logic_vector(resize(unsigned(opb(7 downto 0)), XLEN) sll (8 * to_integer(unsigned(adr(1 downto 0)))));
      elsif instruction_matches(memory_write_data, SH) then
        d <= std_logic_vector(resize(unsigned(opb(15 downto 0)), XLEN) sll (8 * to_integer(unsigned(adr(1 downto 0)))));
      else
        d <= (others => 'X');
      end if;
    end process p_write_data_rv32;

  end generate gen_store_width;

end rtl;
