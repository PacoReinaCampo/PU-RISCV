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
--              Core - Data Memory Access (Write Back)                        --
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

-- Load result alignment, exception and writeback control.
entity pu_riscv_writeback is
  generic (
    -- Processor word size and interface dimensions.
    XLEN : integer := 64;
    ILEN : integer := 64;

    -- Exception vector width.
    EXCEPTION_SIZE : integer := 16;

    -- Startup addresses and processor configuration.
    PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000"
  );
  port (
    -- Reset and clock connections.
    rst_ni : in    std_logic; -- Reset
    clk_i  : in    std_logic; -- Pipeline clock

    wb_stall_o : out   std_logic; -- Stall on memory-wait

    mem_pc_i : in    std_logic_vector(XLEN - 1 downto 0);
    wb_pc_o  : out   std_logic_vector(XLEN - 1 downto 0);

    -- Memory stage instruction.
    mem_instr_i  : in    std_logic_vector(ILEN - 1 downto 0);
    mem_bubble_i : in    std_logic;
    wb_instr_o   : out   std_logic_vector(ILEN - 1 downto 0);
    wb_bubble_o  : out   std_logic;

    -- Memory exception vector.
    mem_exception_i : in    std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    wb_exception_o  : out   std_logic_vector(EXCEPTION_SIZE - 1 downto 0);
    wb_badaddr_o    : out   std_logic_vector(XLEN - 1 downto 0);

    -- Memory result and writeback data.
    mem_r_i      : in    std_logic_vector(XLEN - 1 downto 0);
    mem_memadr_i : in    std_logic_vector(XLEN - 1 downto 0);

    -- From Memory System
    dmem_ack_i        : in    std_logic;
    dmem_err_i        : in    std_logic;
    dmem_q_i          : in    std_logic_vector(XLEN - 1 downto 0);
    dmem_misaligned_i : in    std_logic;
    dmem_page_fault_i : in    std_logic;

    -- To Register File
    wb_dst_o : out   std_logic_vector(4 downto 0);
    wb_r_o   : out   std_logic_vector(XLEN - 1 downto 0);
    wb_we_o  : out   std_logic
  );
end pu_riscv_writeback;

-- Choose between execution results and aligned memory data for register updates.
architecture rtl of pu_riscv_writeback is
  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Instruction fields used for operation selection.
  signal opcode : std_logic_vector(6 downto 2);
  signal func3  : std_logic_vector(2 downto 0);
  signal dst    : std_logic_vector(4 downto 0);

  -- Selected exception state.
  signal exception : std_logic_vector(EXCEPTION_SIZE - 1 downto 0);

  -- Memory result before register writeback.
  signal m_data : std_logic_vector(XLEN - 1 downto 0);

  -- Writeback stall and completion.
  signal wb_stall : std_logic;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Program Counter
  p_pipeline_pc : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      wb_pc_o <= PC_INIT(XLEN - 1 downto 0);
    elsif rising_edge(clk_i) then
      if (wb_stall = '0') then
        wb_pc_o <= mem_pc_i;
      end if;
    end if;
  end process p_pipeline_pc;

  -- On the rising edge of clk_i, pipeline instruction.
  p_pipeline_instruction : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      wb_instr_o <= INSTR_NOP;
    elsif rising_edge(clk_i) then
      if (wb_stall = '0') then
        wb_instr_o <= mem_instr_i;
      end if;
    end if;
  end process p_pipeline_instruction;

  func3  <= mem_instr_i(14 downto 12);
  opcode <= mem_instr_i(6 downto 2);
  dst    <= mem_instr_i(11 downto 7);

  -- Select exception.
  p_select_exception : process (dmem_err_i, dmem_misaligned_i, dmem_page_fault_i, mem_bubble_i, mem_exception_i, opcode)
  begin
    exception <= mem_exception_i;

    if (opcode = OPC_LOAD and mem_bubble_i = '0') then
      exception(CAUSE_MISALIGNED_LOAD) <= dmem_misaligned_i;
    end if;

    if (opcode = OPC_STORE and mem_bubble_i = '0') then
      exception(CAUSE_MISALIGNED_STORE) <= dmem_misaligned_i;
    end if;

    if (opcode = OPC_LOAD and mem_bubble_i = '0') then
      exception(CAUSE_LOAD_ACCESS_FAULT) <= dmem_err_i;
    end if;

    if (opcode = OPC_STORE and mem_bubble_i = '0') then
      exception(CAUSE_STORE_ACCESS_FAULT) <= dmem_err_i;
    end if;

    if (opcode = OPC_LOAD and mem_bubble_i = '0') then
      exception(CAUSE_LOAD_PAGE_FAULT) <= dmem_page_fault_i;
    end if;

    if (opcode = OPC_STORE and mem_bubble_i = '0') then
      exception(CAUSE_STORE_PAGE_FAULT) <= dmem_page_fault_i;
    end if;
  end process p_select_exception;

  -- On the rising edge of clk_i, pipeline exception.
  p_pipeline_exception : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      wb_exception_o <= (others => '0');
    elsif rising_edge(clk_i) then
      if (wb_stall = '0') then
        wb_exception_o <= exception;
      end if;
    end if;
  end process p_pipeline_exception;

  -- On the rising edge of clk_i, capture bad address.
  p_capture_bad_address : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      wb_badaddr_o <= (others => '0');
    elsif rising_edge(clk_i) then
      if (exception(CAUSE_MISALIGNED_LOAD) = '1' or
          exception(CAUSE_MISALIGNED_STORE) = '1' or
          exception(CAUSE_LOAD_ACCESS_FAULT) = '1' or
          exception(CAUSE_STORE_ACCESS_FAULT) = '1' or
          exception(CAUSE_LOAD_PAGE_FAULT) = '1' or
          exception(CAUSE_STORE_PAGE_FAULT) = '1') then
        wb_badaddr_o <= mem_memadr_i;
      elsif (exception(CAUSE_INSTRUCTION_PAGE_FAULT) = '1' or
             exception(CAUSE_INSTRUCTION_ACCESS_FAULT) = '1') and mem_instr_i(31 downto 0) = x"00200013" then
        -- IF marks the second parcel with ADDI x0,x0,2 on split fetch faults.
        wb_badaddr_o <= std_logic_vector(unsigned(mem_pc_i) + 2);
      else
        wb_badaddr_o <= mem_pc_i;
      end if;
    end if;
  end process p_capture_bad_address;

  -- From Memory
  p_memory_stall : process (dmem_ack_i, dmem_err_i, dmem_misaligned_i, dmem_page_fault_i, mem_bubble_i, mem_exception_i, opcode)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Pending load state.
    variable from_memory : std_logic_vector(6 downto 0);
  begin
    from_memory := mem_bubble_i & reduce_or(mem_exception_i) & opcode;
    case (from_memory) is
      when (OPC00_LOAD) =>
        wb_stall <= not (dmem_ack_i or dmem_err_i or dmem_misaligned_i or dmem_page_fault_i);
      when (OPC00_STORE) =>
        wb_stall <= not (dmem_ack_i or dmem_err_i or dmem_misaligned_i or dmem_page_fault_i);
      when others =>
        wb_stall <= '0';
    end case;
  end process p_memory_stall;

  wb_stall_o <= wb_stall;

  -- Align the whole response first so every byte lane is addressable.
  p_load_result : process (all)
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Select the addressed byte lane before sign or zero extension.
    variable aligned : unsigned(XLEN - 1 downto 0);
    variable lane    : natural;
  begin
    lane := 0;
    if opcode = OPC_LOAD and mem_bubble_i = '0' then
      -- The byte sequencer returns unaligned values in the low lanes.
      lane := to_integer(unsigned(mem_memadr_i(2 downto 0))) mod (XLEN / 8);
      if (func3(1 downto 0) = "01" and mem_memadr_i(0) = '1') or
         (func3(1 downto 0) = "10" and mem_memadr_i(1 downto 0) /= "00") or
         func3 = "011" then
        lane := 0;
      end if;
    end if;
    aligned := shift_right(unsigned(dmem_q_i), 8 * lane);
    case func3 is
      when "000" =>
        m_data <= std_logic_vector(resize(signed(aligned(7 downto 0)), XLEN));
      when "001" =>
        m_data <= std_logic_vector(resize(signed(aligned(15 downto 0)), XLEN));
      when "010" =>
        m_data <= std_logic_vector(resize(signed(aligned(31 downto 0)), XLEN));
      when "011" =>
        m_data <= std_logic_vector(aligned);
      when "100" =>
        m_data <= std_logic_vector(resize(aligned(7 downto 0), XLEN));
      when "101" =>
        m_data <= std_logic_vector(resize(aligned(15 downto 0), XLEN));
      when "110" =>
        m_data <= std_logic_vector(resize(aligned(31 downto 0), XLEN));
      when others =>
        m_data <= (others => 'X');
    end case;
  end process p_load_result;

  -- Register File Write Back

  -- Destination register
  p_select_destination : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      if (wb_stall = '0') then
        wb_dst_o <= dst;
      end if;
    end if;
  end process p_select_destination;

  -- Result
  -- On the rising edge of clk_i, select result.
  p_select_result : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      if (wb_stall = '0') then
        case ((opcode)) is
          when OPC_LOAD =>
            wb_r_o <= m_data;
          when others =>
            wb_r_o <= mem_r_i;
        end case;
      end if;
    end if;
  end process p_select_result;

  -- Register File Write
  p_write_enable : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      wb_we_o <= '0';
    elsif rising_edge(clk_i) then
      if (reduce_or(exception) = '1') then
        wb_we_o <= '0';
      else
        case ((opcode)) is
          when OPC_MISC_MEM =>
            wb_we_o <= '0';
          when OPC_LOAD =>
            wb_we_o <= not mem_bubble_i and reduce_or(dst) and not wb_stall;
          when OPC_STORE =>
            wb_we_o <= '0';
          when OPC_OP_FP =>
            if mem_instr_i(31 downto 27) = "10100" or mem_instr_i(31 downto 27) = "11000" or mem_instr_i(31 downto 27) = "11100" then
              wb_we_o <= not mem_bubble_i and reduce_or(dst);
            else
              wb_we_o <= '0';
            end if;
          when OPC_LOAD_FP | OPC_MADD | OPC_MSUB | OPC_NMSUB | OPC_NMADD | OPC_STORE_FP =>
            wb_we_o <= '0';
          when OPC_BRANCH =>
            wb_we_o <= '0';
          -- OPC_SYSTEM : wb_we_o <= 'b0;
          when others =>
            wb_we_o <= not mem_bubble_i and reduce_or(dst);
        end case;
      end if;
    end if;
  end process p_write_enable;

  -- Write Back Bubble
  p_pipeline_bubble : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      wb_bubble_o <= '1';
    elsif rising_edge(clk_i) then
      if (wb_stall = '0') then
        wb_bubble_o <= mem_bubble_i;
      end if;
    end if;
  end process p_pipeline_bubble;

end rtl;
