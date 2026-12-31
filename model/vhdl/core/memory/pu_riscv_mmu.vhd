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
--              Core - Memory Management Unit                                 --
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

-- Memory request forwarding and address translation interface.
entity pu_riscv_mmu is
  generic (
    -- Processor word size and interface dimensions.
    XLEN : integer := 64;
    PLEN : integer := 64
  );
  port (
    -- Reset and clock connections.
    rst_ni : in    std_logic;
    clk_i  : in    std_logic;
    clr_i  : in    std_logic; -- clear pending request

    -- CPU side
    vreq_i  : in    std_logic;                           -- Request from CPU
    vadr_i  : in    std_logic_vector(PLEN - 1 downto 0); -- Translated physical address from the page walker
    vsize_i : in    std_logic_vector(2 downto 0);
    vlock_i : in    std_logic;
    vprot_i : in    std_logic_vector(2 downto 0);
    vwe_i   : in    std_logic;
    vd_i    : in    std_logic_vector(XLEN - 1 downto 0);

    -- Memory system side
    preq_o  : out   std_logic;
    padr_o  : out   std_logic_vector(PLEN - 1 downto 0); -- Physical Memory Address
    psize_o : out   std_logic_vector(2 downto 0);
    plock_o : out   std_logic;
    pprot_o : out   std_logic_vector(2 downto 0);
    pwe_o   : out   std_logic;
    pd_o    : out   std_logic_vector(XLEN - 1 downto 0);
    pq_i    : in    std_logic_vector(XLEN - 1 downto 0);
    pack_i  : in    std_logic;

    -- Translation fault indication.
    page_fault_o : out   std_logic
  );
end pu_riscv_mmu;

-- Forward request attributes alongside the physical address.
architecture rtl of pu_riscv_mmu is
begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  -- On the rising edge of clk_i, update translate address.
  p_translate_address : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      if (vreq_i = '1') then
        padr_o <= vadr_i;
      end if;
    end if;
  end process p_translate_address;

  -- Clear discards the pending request even when a new virtual address is valid.
  p_forward_request : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      if (clr_i = '1') then
        preq_o <= '0';
      else
        preq_o <= vreq_i;
      end if;
    end if;
  end process p_forward_request;

  -- On the rising edge of clk_i, forward control.
  p_forward_control : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      psize_o <= vsize_i;
      plock_o <= vlock_i;
      pprot_o <= vprot_i;
      pwe_o   <= vwe_i;
    end if;
  end process p_forward_control;

  -- MMU does not write data
  p_forward_data : process (clk_i)
  begin
    if (rising_edge(clk_i)) then
      pd_o <= vd_i;
    end if;
  end process p_forward_data;

  -- Faults terminate at the page walker before reaching the physical stage.
  page_fault_o <= '0';
end rtl;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Sv32 and Sv39 share a single outstanding BIU read. The translation cache
-- includes SATP, privilege, operation and permissions in its lookup key.
entity pu_riscv_page_walk is
  generic (
    -- Select the word and physical address widths and the instruction or data path.
    XLEN        : positive := 64;
    PLEN        : positive := 64;
    INSTRUCTION : natural  := 0
  );
  port (
    -- Synchronous walk controls and active-low reset.
    clk_i   : in    std_logic;
    rst_ni  : in    std_logic;
    clear_i : in    std_logic;
    fence_i : in    std_logic;
    -- Capture the translation context and effective privilege with the request.
    context_i   : in    std_logic_vector(XLEN + 4 downto 0);
    privilege_i : in    std_logic_vector(1 downto 0);
    request_i   : in    std_logic;
    payload_i   : in    std_logic_vector(2 * XLEN + 4 downto 0);
    -- Return the saved transaction with its translation or fault classification.
    valid_o        : out   std_logic;
    payload_o      : out   std_logic_vector(2 * XLEN + 4 downto 0);
    address_o      : out   std_logic_vector(PLEN - 1 downto 0);
    fault_o        : out   std_logic;
    access_error_o : out   std_logic;
    -- Check the page table address before issuing a read on the bus.
    denied_i  : in    std_logic;
    read_o    : out   std_logic;
    pointer_o : out   std_logic_vector(PLEN - 1 downto 0);
    grant_i   : in    std_logic;
    done_i    : in    std_logic;
    error_i   : in    std_logic;
    entry_i   : in    std_logic_vector(XLEN - 1 downto 0)
  );
end entity pu_riscv_page_walk;

-- Track the current page table level and replay a successfully translated request.
architecture rtl of pu_riscv_page_walk is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- Distinguish a pending bus grant from an outstanding page table read.

  type walk_phase_t is (STATE_IDLE, STATE_ISSUE, STATE_WAIT_DATA, STATE_REPLAY, STATE_FAULT, STATE_ACCESS_ERROR);

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Select Sv32 or Sv39 entry geometry from XLEN.
  constant VPN_BITS    : positive              := 11 - XLEN / 32;
  constant ROOT_LEVEL  : positive              := XLEN / 32;
  constant PPN_BITS    : positive              := 22 * ROOT_LEVEL;
  constant ENTRY_SHIFT : positive              := 1 + ROOT_LEVEL;
  constant INDEX_MASK  : unsigned(63 downto 0) := to_unsigned(2 ** VPN_BITS - 1, 64);

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Preserve the walk level, request and previous mapping across BIU stalls.
  signal phase        : walk_phase_t;
  signal depth        : natural range 0 to ROOT_LEVEL;
  signal base         : unsigned(63 downto 0);
  signal saved        : std_logic_vector(payload_i'range);
  signal tag          : std_logic_vector(context_i'range);
  signal mode_q       : std_logic_vector(1 downto 0);
  signal frame        : std_logic_vector(PLEN - 1 downto 12);
  signal cached       : std_logic;
  signal cancelled    : std_logic;
  signal satp         : std_logic_vector(XLEN - 1 downto 0);
  signal va           : std_logic_vector(XLEN - 1 downto 0);
  signal prior_va     : std_logic_vector(XLEN - 1 downto 0);
  signal effective    : std_logic_vector(1 downto 0);
  signal root         : unsigned(63 downto 0);
  signal next_base    : unsigned(63 downto 0);
  signal offset_mask  : unsigned(63 downto 0);
  signal leaf         : unsigned(63 downto 0);
  signal pointer      : unsigned(63 downto 0);
  signal extended_va  : unsigned(63 downto 0);
  signal extended_pte : unsigned(63 downto 0);
  signal active       : boolean;
  signal hit          : boolean;
  signal permitted    : boolean;
  signal user_ok      : boolean;
  signal invalid      : boolean;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  satp         <= context_i(XLEN + 4 downto 5);
  va           <= payload_i(2 * XLEN + 4 downto XLEN + 5);
  prior_va     <= saved(2 * XLEN + 4 downto XLEN + 5);
  effective    <= context_i(3 downto 2) when INSTRUCTION = 0 and context_i(4) = '1' else privilege_i;
  extended_va  <= resize(unsigned(va), 64);
  extended_pte <= resize(unsigned(entry_i), 64);
  root         <= shift_left(resize(unsigned(satp(PPN_BITS - 1 downto 0)), 64), 12);
  next_base    <= shift_left(resize(unsigned(entry_i(PPN_BITS + 9 downto 10)), 64), 12);
  offset_mask  <= shift_left(to_unsigned(1, 64), 12 + VPN_BITS * depth) - 1;
  leaf         <= next_base or (resize(unsigned(prior_va), 64) and offset_mask);
  pointer      <= base or shift_left(shift_right(resize(unsigned(prior_va), 64), 12 + VPN_BITS * depth) and INDEX_MASK, ENTRY_SHIFT);
  active       <= satp(XLEN - 1) = '1' and effective /= "11";
  hit          <= cached = '1' and fence_i = '0' and tag = context_i and mode_q = effective and
                  saved(XLEN) = payload_i(XLEN) and prior_va(XLEN - 1 downto 12) = va(XLEN - 1 downto 12);
  -- The page table entry is defined only for a completed, error-free read.
  invalid        <= entry_i(0) = '0' or (entry_i(1) = '0' and entry_i(2) = '1') or
                    extended_pte(63 downto 54) /= 0 or shift_right(next_base, PLEN) /= 0
                    when phase = STATE_WAIT_DATA and done_i = '1' and error_i = '0' else false;
  permitted      <= entry_i(3) = '1' when INSTRUCTION = 1 else
                    entry_i(2) = '1' and entry_i(7) = '1' when saved(XLEN) = '1' else
                    entry_i(1) = '1' or (tag(0) = '1' and entry_i(3) = '1');
  user_ok        <= entry_i(4) = '1' when mode_q = "00" else entry_i(4) = '0' or (INSTRUCTION = 0 and tag(1) = '1');
  valid_o        <= '1' when clear_i = '0' and ((request_i = '1' and (not active or hit)) or phase = STATE_REPLAY) else '0';
  payload_o      <= saved when phase = STATE_REPLAY or phase = STATE_FAULT or phase = STATE_ACCESS_ERROR else payload_i;
  address_o      <= frame & prior_va(11 downto 0) when phase = STATE_REPLAY else
                    frame & va(11 downto 0) when active else std_logic_vector(resize(unsigned(va), PLEN));
  access_error_o <= '1' when phase = STATE_ACCESS_ERROR else '0';
  fault_o        <= '1' when phase = STATE_FAULT and clear_i = '0' else '0';
  pointer_o      <= std_logic_vector(pointer(PLEN - 1 downto 0));
  read_o         <= '1' when phase = STATE_ISSUE and clear_i = '0' and cancelled = '0' else '0';

  -- Clear discards the current lookup. Any granted transfer must still drain.
  p_page_walk : process (clk_i, rst_ni)
  begin
    if rst_ni = '0' then
      phase     <= STATE_IDLE;
      cached    <= '0';
      cancelled <= '0';
      base      <= (others => '0');
      depth     <= 0;
      frame     <= (others => '0');
      saved     <= (others => '0');
      tag       <= (others => '0');
      mode_q    <= (others => '0');
    elsif rising_edge(clk_i) then
      if fence_i = '1' then cached <= '0'; end if;
      if clear_i = '1' then
        phase <= STATE_IDLE;
        if (cancelled = '1' or phase = STATE_WAIT_DATA or (phase = STATE_ISSUE and grant_i = '1')) and done_i = '0' and error_i = '0' then
          cancelled <= '1';
        else
          cancelled <= '0';
        end if;
      else
        if done_i = '1' or error_i = '1' then cancelled <= '0'; end if;
        case phase is
          when STATE_IDLE =>
            if request_i = '1' and active and not hit then
              saved  <= payload_i;
              tag    <= context_i;
              mode_q <= effective;
              base   <= root;
              cached <= '0';
              depth  <= ROOT_LEVEL;
              if (XLEN = 64 and (extended_va(63 downto 39) /= (63 downto 39 => extended_va(38)) or satp(XLEN - 1 downto XLEN - 4) /= X"8")) or shift_right(root, PLEN) /= 0 then
                phase <= STATE_FAULT;
              else
                phase <= STATE_ISSUE;
              end if;
            end if;
          when STATE_ISSUE =>
            if denied_i = '1' then
              phase <= STATE_ACCESS_ERROR;
            elsif grant_i = '1' and cancelled = '0' then
              phase <= STATE_WAIT_DATA;
            end if;
          when STATE_WAIT_DATA =>
            if done_i = '1' or error_i = '1' then
              if error_i = '1' then
                phase <= STATE_ACCESS_ERROR;
              elsif invalid then
                phase <= STATE_FAULT;
              elsif entry_i(1) = '1' or entry_i(3) = '1' then
                -- Software must set accessed and dirty bits before retrying.
                if not permitted or not user_ok or entry_i(6) = '0' or (next_base and offset_mask) /= 0 then
                  phase <= STATE_FAULT;
                else
                  frame  <= std_logic_vector(leaf(PLEN - 1 downto 12));
                  cached <= not fence_i when INSTRUCTION = 1 else '0';
                  phase  <= STATE_REPLAY;
                end if;
              elsif depth = 0 or entry_i(7) = '1' or entry_i(6) = '1' or entry_i(4) = '1' then
                phase <= STATE_FAULT;
              else
                base  <= next_base;
                depth <= depth - 1;
                phase <= STATE_ISSUE;
              end if;
            end if;
          when others => phase <= STATE_IDLE;
        end case;
      end if;
    end if;
  end process p_page_walk;

end architecture rtl;
