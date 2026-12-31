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
--              Program execution package                                     --
--              OSVVM / AXI4                                                  --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2020-2021 by the author(s)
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
--   Individual attribution not specified in the original source.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.textio.all;

-- Checked Intel HEX input and sparse, byte-addressed program memory.
package pu_riscv_program_pkg is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Boot address and maximum size of the simulated memory region.
  constant RESET_PC     : unsigned(31 downto 0) := x"80000000";
  constant MEMORY_BYTES : positive              := 16 * 1024 * 1024;

  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Allocate program storage on demand in pages of 4096 bytes.

  subtype octet_t is std_logic_vector(7 downto 0);

  -- Group contiguous bytes into a page and allocate only active pages.

  type page_t is array (0 to 4095) of octet_t;

  -- Each nullable entry locates a page of initialized storage.

  type page_ptr_t is access page_t;

  -- Index all potential pages in the configured address range.

  type memory_t is array (0 to MEMORY_BYTES / page_t'length - 1) of page_ptr_t;

  -- Capture the architectural event before any driver-side filtering.

  type retirement_t is record
    -- Retain the PC, retirement sequence and register side effects.
    pc              : std_logic_vector(63 downto 0);
    instruction     : std_logic_vector(31 downto 0);
    raw_instruction : std_logic_vector(31 downto 0);
    valid           : std_logic;
    order_id        : std_logic_vector(63 downto 0);
    exception       : std_logic;
    redirect        : std_logic;
    target          : std_logic_vector(63 downto 0);
    write_enable    : std_logic;
    destination     : std_logic_vector(4 downto 0);
    result          : std_logic_vector(63 downto 0);
    satp            : std_logic_vector(63 downto 0);
    privilege       : std_logic_vector(1 downto 0);
  end record retirement_t;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Each test elaborates a single core and a single observation driver.
  signal retirement : retirement_t;

  -- Both records describe the same clock edge in architectural order.
  signal second_retirement : retirement_t;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Validate all records before releasing the processor reset.
  procedure load_image (
    -- Sparse memory state owned by the program driver.
    variable ram : inout memory_t;
    -- Intel HEX image loaded before the first instruction fetch.
    constant FILENAME : in string
  );
  -- Read an aligned word, returning zero for unallocated bytes.
  procedure read_word (
    -- Sparse memory state owned by the program driver.
    variable ram : inout memory_t;
    -- Byte address within the simulated program memory.
    constant ADDRESS : in std_logic_vector;
    -- Return the word read at the requested address.
    variable value : out std_logic_vector
  );
  -- Update only the byte lanes selected by the store mask.
  procedure write_word (
    -- Sparse memory state owned by the program driver.
    variable ram : inout memory_t;
    -- Byte address within the simulated program memory.
    constant ADDRESS : in std_logic_vector;
    constant VALUE   : in std_logic_vector;
    constant MASK    : in std_logic_vector
  );

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Convert the access width and byte offset to active write lanes.
  function byte_mask (
    -- Select the byte lanes using the bus address and transfer size.
    address : std_logic_vector;
    size    : std_logic_vector
  ) return std_logic_vector;
end package pu_riscv_program_pkg;

package body pu_riscv_program_pkg is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Check the full unsigned address before narrowing to an array index.
  function offset (
    -- Absolute byte address on the program bus.
    address : std_logic_vector
  ) return natural is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Keep the full address width until the bounds check completes.
    variable delta_addr : unsigned(address'range);
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    assert not is_x(address) report "Unknown program address" severity failure;
    delta_addr := unsigned(address) - RESET_PC;
    assert delta_addr < MEMORY_BYTES report "Address outside simulation RAM " & to_hstring(address) severity failure;
    return to_integer(delta_addr);
  end function offset;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Allocate only touched pages. Reads of unwritten bytes return zero.
  procedure put (
    -- Sparse memory state owned by the program driver.
    variable ram : inout memory_t;
    -- Byte offset and payload within the sparse memory image.
    constant POS  : in natural;
    constant DATA : in octet_t
  ) is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Select a backing page from the byte offset.
    variable idx : natural;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    idx := POS / page_t'length;
    if ram(idx) = null then
      ram(idx) := new page_t'(others => (others => '0'));
    end if;
    ram(idx)(POS mod page_t'length) := DATA;
  end procedure put;

  -- Validate each Intel HEX record before writing its bytes.
  procedure load_image (
    -- Sparse memory state owned by the program driver.
    variable ram : inout memory_t;
    -- Intel HEX image loaded before the first instruction fetch.
    constant FILENAME : in string
  ) is
    ----------------------------------------------------------------------------
    -- Files
    ----------------------------------------------------------------------------
    file input_file : text open read_mode is FILENAME;

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Decode the current record and track image bounds and completeness.
    variable row      : line;
    variable marker   : character;
    variable count    : octet_t;
    variable address  : std_logic_vector(15 downto 0);
    variable kind     : octet_t;
    variable payload  : page_t;
    variable checksum : octet_t;
    variable total    : unsigned(7 downto 0);
    variable base     : unsigned(31 downto 0) := (others => '0');
    variable pos      : natural;
    variable loaded   : natural               := 0;
    variable complete : boolean               := false;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    while not endfile(input_file) loop
      readline(input_file, row);
      read(row, marker);
      assert marker = ':' and not complete report "Invalid Intel HEX record" severity failure;
      hread(row, count);
      hread(row, address);
      hread(row, kind);
      total := unsigned(count) + unsigned(address(15 downto 8)) + unsigned(address(7 downto 0)) + unsigned(kind);
      for i in 0 to to_integer(unsigned(count)) - 1 loop
        hread(row, payload(i));
        total := total + unsigned(payload(i));
      end loop;
      hread(row, checksum);
      assert total + unsigned(checksum) = 0 report "Intel HEX checksum error" severity failure;
      case kind is
        when x"00" =>
          pos := offset(std_logic_vector(base + unsigned(address)));
          for i in 0 to to_integer(unsigned(count)) - 1 loop
            put(ram, pos + i, payload(i));
            loaded := loaded + 1;
          end loop;
        when x"01" =>
          assert count = x"00" report "Bad Intel HEX end" severity failure;
          complete := true;
        when x"02" | x"04" =>
          assert count = x"02" report "Bad extended address" severity failure;
          base := shift_left(resize(unsigned(payload(0)), 32), 8) + unsigned(payload(1));
          if kind = x"02" then
            base := shift_left(base, 4);
          else
            base := shift_left(base, 16);
          end if;
        when x"03" | x"05" =>
          assert count = x"04" report "Bad Intel HEX start address" severity failure;
        when others =>
          assert false report "Unknown Intel HEX record" severity failure;
      end case;
    end loop;
    assert complete and loaded > 0 report "Empty or incomplete Intel HEX image" severity failure;
    report "Loaded " & natural'image(loaded) & " program bytes";
  end procedure load_image;

  -- Read an aligned word, returning zero for unallocated bytes.
  procedure read_word (
    -- Sparse memory state owned by the program driver.
    variable ram : inout memory_t;
    -- Byte address within the simulated program memory.
    constant ADDRESS : in std_logic_vector;
    -- Return the word read at the requested address.
    variable value : out std_logic_vector
  ) is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Align the initial byte position to the transfer width.
    variable first : natural;
    variable width : positive;
    variable pos   : natural;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    width := value'length / 8;
    first := offset(ADDRESS) / width * width;
    value := (value'range => '0');
    for j in 0 to width - 1 loop
      pos := first + j;
      if ram(pos / page_t'length) /= null then
        value(8 * j + 7 downto 8 * j) := ram(pos / page_t'length)(pos mod page_t'length);
      end if;
    end loop;
  end procedure read_word;

  -- Update only the byte lanes selected by the store mask.
  procedure write_word (
    -- Sparse memory state owned by the program driver.
    variable ram : inout memory_t;
    -- Byte address within the simulated program memory.
    constant ADDRESS : in std_logic_vector;
    constant VALUE   : in std_logic_vector;
    constant MASK    : in std_logic_vector
  ) is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Locate the first byte of the aligned word.
    variable first : natural;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    first := offset(ADDRESS) / MASK'length * MASK'length;
    assert not is_x(MASK) and unsigned(MASK) /= 0 report "Invalid store mask" severity failure;
    for j in 0 to MASK'length - 1 loop
      if MASK(j) = '1' then
        assert not is_x(VALUE(8 * j + 7 downto 8 * j)) report "Unknown active store data" severity failure;
        put(ram, first + j, VALUE(8 * j + 7 downto 8 * j));
      end if;
    end loop;
  end procedure write_word;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Decode one naturally aligned little-endian transfer.
  function byte_mask (
    -- Select the byte lanes using the bus address and transfer size.
    address : std_logic_vector;
    size    : std_logic_vector
  ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Enable only the byte lanes included in this access.
    variable mask  : std_logic_vector(address'length / 8 - 1 downto 0) := (others => '0');
    variable first : natural;
    variable width : positive;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    first                                := offset(address) mod mask'length;
    width                                := 2 ** to_integer(unsigned(size));
    assert not is_x(size) and first + width <= mask'length and first mod width = 0
      report "Invalid or unaligned transfer" severity failure;
    mask(first + width - 1 downto first) := (others => '1');
    return mask;
  end function byte_mask;

end package body pu_riscv_program_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Flat pins keep the bench independent of the selected DUT language.
entity pu_riscv_program_dut is
  generic (
    -- Match the word width and implementation parameters to the selected DUT.
    XLEN             : positive             := 32;
    MULT_LATENCY     : natural              := 1;
    HAS_FPU          : natural range 0 to 1 := 1;
    HAS_MMU          : natural range 0 to 1 := 1;
    ICACHE_SIZE      : natural              := 4;
    DCACHE_SIZE      : natural              := 4;
    WRITEBUFFER_SIZE : natural              := 0;
    WRAPPER          : boolean              := false
  );
  port (
    -- Clock, reset and bus transactions for the selected processor interface.
    hresetn            : in    std_logic;
    hclk               : in    std_logic;
    pma_cfg_i          : in    std_logic_vector(4 * 14 - 1 downto 0);
    pma_adr_i          : in    std_logic_vector(4 * XLEN - 1 downto 0);
    axi4_ins_aw_id     : out   std_logic_vector(10 - 1 downto 0);
    axi4_ins_aw_addr   : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_ins_aw_len    : out   std_logic_vector(8 - 1 downto 0);
    axi4_ins_aw_size   : out   std_logic_vector(3 - 1 downto 0);
    axi4_ins_aw_burst  : out   std_logic_vector(2 - 1 downto 0);
    axi4_ins_aw_lock   : out   std_logic;
    axi4_ins_aw_cache  : out   std_logic_vector(4 - 1 downto 0);
    axi4_ins_aw_prot   : out   std_logic_vector(3 - 1 downto 0);
    axi4_ins_aw_qos    : out   std_logic_vector(4 - 1 downto 0);
    axi4_ins_aw_region : out   std_logic_vector(4 - 1 downto 0);
    axi4_ins_aw_user   : out   std_logic_vector(10 - 1 downto 0);
    axi4_ins_aw_valid  : out   std_logic;
    axi4_ins_aw_ready  : in    std_logic;
    axi4_ins_ar_id     : out   std_logic_vector(10 - 1 downto 0);
    axi4_ins_ar_addr   : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_ins_ar_len    : out   std_logic_vector(8 - 1 downto 0);
    axi4_ins_ar_size   : out   std_logic_vector(3 - 1 downto 0);
    axi4_ins_ar_burst  : out   std_logic_vector(2 - 1 downto 0);
    axi4_ins_ar_lock   : out   std_logic;
    axi4_ins_ar_cache  : out   std_logic_vector(4 - 1 downto 0);
    axi4_ins_ar_prot   : out   std_logic_vector(3 - 1 downto 0);
    axi4_ins_ar_qos    : out   std_logic_vector(4 - 1 downto 0);
    axi4_ins_ar_region : out   std_logic_vector(4 - 1 downto 0);
    axi4_ins_ar_user   : out   std_logic_vector(10 - 1 downto 0);
    axi4_ins_ar_valid  : out   std_logic;
    axi4_ins_ar_ready  : in    std_logic;
    axi4_ins_w_data    : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_ins_w_strb    : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    axi4_ins_w_last    : out   std_logic;
    axi4_ins_w_user    : out   std_logic_vector(10 - 1 downto 0);
    axi4_ins_w_valid   : out   std_logic;
    axi4_ins_w_ready   : in    std_logic;
    axi4_ins_r_id      : in    std_logic_vector(10 - 1 downto 0);
    axi4_ins_r_data    : in    std_logic_vector(XLEN - 1 downto 0);
    axi4_ins_r_resp    : in    std_logic_vector(2 - 1 downto 0);
    axi4_ins_r_last    : in    std_logic;
    axi4_ins_r_user    : in    std_logic_vector(10 - 1 downto 0);
    axi4_ins_r_valid   : in    std_logic;
    axi4_ins_r_ready   : out   std_logic;
    axi4_ins_b_id      : in    std_logic_vector(10 - 1 downto 0);
    axi4_ins_b_resp    : in    std_logic_vector(2 - 1 downto 0);
    axi4_ins_b_user    : in    std_logic_vector(10 - 1 downto 0);
    axi4_ins_b_valid   : in    std_logic;
    axi4_ins_b_ready   : out   std_logic;
    axi4_dat_aw_id     : out   std_logic_vector(10 - 1 downto 0);
    axi4_dat_aw_addr   : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_dat_aw_len    : out   std_logic_vector(8 - 1 downto 0);
    axi4_dat_aw_size   : out   std_logic_vector(3 - 1 downto 0);
    axi4_dat_aw_burst  : out   std_logic_vector(2 - 1 downto 0);
    axi4_dat_aw_lock   : out   std_logic;
    axi4_dat_aw_cache  : out   std_logic_vector(4 - 1 downto 0);
    axi4_dat_aw_prot   : out   std_logic_vector(3 - 1 downto 0);
    axi4_dat_aw_qos    : out   std_logic_vector(4 - 1 downto 0);
    axi4_dat_aw_region : out   std_logic_vector(4 - 1 downto 0);
    axi4_dat_aw_user   : out   std_logic_vector(10 - 1 downto 0);
    axi4_dat_aw_valid  : out   std_logic;
    axi4_dat_aw_ready  : in    std_logic;
    axi4_dat_ar_id     : out   std_logic_vector(10 - 1 downto 0);
    axi4_dat_ar_addr   : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_dat_ar_len    : out   std_logic_vector(8 - 1 downto 0);
    axi4_dat_ar_size   : out   std_logic_vector(3 - 1 downto 0);
    axi4_dat_ar_burst  : out   std_logic_vector(2 - 1 downto 0);
    axi4_dat_ar_lock   : out   std_logic;
    axi4_dat_ar_cache  : out   std_logic_vector(4 - 1 downto 0);
    axi4_dat_ar_prot   : out   std_logic_vector(3 - 1 downto 0);
    axi4_dat_ar_qos    : out   std_logic_vector(4 - 1 downto 0);
    axi4_dat_ar_region : out   std_logic_vector(4 - 1 downto 0);
    axi4_dat_ar_user   : out   std_logic_vector(10 - 1 downto 0);
    axi4_dat_ar_valid  : out   std_logic;
    axi4_dat_ar_ready  : in    std_logic;
    axi4_dat_w_data    : out   std_logic_vector(XLEN - 1 downto 0);
    axi4_dat_w_strb    : out   std_logic_vector(XLEN / 8 - 1 downto 0);
    axi4_dat_w_last    : out   std_logic;
    axi4_dat_w_user    : out   std_logic_vector(10 - 1 downto 0);
    axi4_dat_w_valid   : out   std_logic;
    axi4_dat_w_ready   : in    std_logic;
    axi4_dat_r_id      : in    std_logic_vector(10 - 1 downto 0);
    axi4_dat_r_data    : in    std_logic_vector(XLEN - 1 downto 0);
    axi4_dat_r_resp    : in    std_logic_vector(2 - 1 downto 0);
    axi4_dat_r_last    : in    std_logic;
    axi4_dat_r_user    : in    std_logic_vector(10 - 1 downto 0);
    axi4_dat_r_valid   : in    std_logic;
    axi4_dat_r_ready   : out   std_logic;
    axi4_dat_b_id      : in    std_logic_vector(10 - 1 downto 0);
    axi4_dat_b_resp    : in    std_logic_vector(2 - 1 downto 0);
    axi4_dat_b_user    : in    std_logic_vector(10 - 1 downto 0);
    axi4_dat_b_valid   : in    std_logic;
    axi4_dat_b_ready   : out   std_logic;
    dbg_stall          : in    std_logic;
    dbg_strb           : in    std_logic;
    dbg_we             : in    std_logic;
    dbg_addr           : in    std_logic_vector(XLEN - 1 downto 0);
    dbg_dati           : in    std_logic_vector(XLEN - 1 downto 0);
    dbg_dato           : out   std_logic_vector(XLEN - 1 downto 0);
    dbg_ack            : out   std_logic
  );
end entity pu_riscv_program_dut;

library ieee;
  use ieee.std_logic_1164.all;
  use work.pu_riscv_program_pkg.all;

-- The launcher connects this passive observation point in the simulation copy.
entity pu_riscv_writeback_probe is
  port (
    -- Capture all fields together before the processor updates its state.
    clk_i       : in    std_logic;
    ex_stall_i  : in    std_logic;
    satp_i      : in    std_logic_vector(63 downto 0);
    prv_i       : in    std_logic_vector(1 downto 0);
    pc_i        : in    std_logic_vector(63 downto 0);
    instr_i     : in    std_logic_vector(31 downto 0);
    valid_i     : in    std_logic;
    order_i     : in    std_logic_vector(63 downto 0);
    stall_i     : in    std_logic;
    exception_i : in    std_logic;
    redirect_i  : in    std_logic;
    target_i    : in    std_logic_vector(63 downto 0);
    we_i        : in    std_logic;
    rd_i        : in    std_logic_vector(4 downto 0);
    data_i      : in    std_logic_vector(63 downto 0);
    raw_i       : in    std_logic_vector(31 downto 0);
    -- A valid second retirement never carries an exception or a redirect.
    second_pc_i    : in    std_logic_vector(63 downto 0);
    second_instr_i : in    std_logic_vector(31 downto 0);
    second_raw_i   : in    std_logic_vector(31 downto 0);
    second_valid_i : in    std_logic;
    second_order_i : in    std_logic_vector(63 downto 0);
    second_we_i    : in    std_logic;
    second_rd_i    : in    std_logic_vector(4 downto 0);
    second_data_i  : in    std_logic_vector(63 downto 0)
  );
end entity pu_riscv_writeback_probe;

-- Preserve unknowns until the scoreboard checks the commit event.
architecture passive of pu_riscv_writeback_probe is
  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Follow the privilege and translation root from decode to commit.
  signal ex_context  : std_logic_vector(65 downto 0);
  signal mem_context : std_logic_vector(65 downto 0);
  signal wb_context  : std_logic_vector(65 downto 0);

  -- Retirement follows the accepted WB observation by one clock.
  signal commit_context : std_logic_vector(65 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- Use stalls solely for translation context. The core qualifies each commit.
  p_track_context : process (clk_i)
  begin
    if rising_edge(clk_i) then
      commit_context <= wb_context;
      if ex_stall_i = '0' then
        ex_context <= prv_i & satp_i;
      end if;
      if stall_i = '0' then
        mem_context <= ex_context;
        wb_context  <= mem_context;
      end if;
    end if;
  end process p_track_context;

  retirement <= (pc_i, instr_i, raw_i, valid_i, order_i, exception_i, redirect_i, target_i, we_i, rd_i, data_i,
                  commit_context(63 downto 0), commit_context(65 downto 64));

  -- The second integer operation shares the first operation's translation context.
  second_retirement <= (second_pc_i, second_instr_i, second_raw_i, second_valid_i, second_order_i,
                         '0', '0', (others => '0'), second_we_i, second_rd_i, second_data_i,
                         commit_context(63 downto 0), commit_context(65 downto 64));
end architecture passive;
