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
--              Core - Physical Memory Protection Checker                     --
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

-- Physical memory protection region and permission checks.
entity pu_riscv_pmpchk is
  generic (
    -- Processor word size and interface dimensions.
    XLEN    : integer := 64;
    PLEN    : integer := 64;
    PMP_CNT : integer := 16
  );
  port (
    -- From State
    st_pmpcfg_i  : in    std_logic_matrix_t(PMP_CNT - 1 downto 0)(7 downto 0);
    st_pmpaddr_i : in    std_logic_matrix_t(PMP_CNT - 1 downto 0)(PLEN - 1 downto 0);
    st_prv_i     : in    std_logic_vector(1 downto 0);

    -- Memory Access
    instruction_i : in    std_logic;                           -- This is an instruction access
    req_i         : in    std_logic;                           -- Memory access requested
    adr_i         : in    std_logic_vector(PLEN - 1 downto 0); -- Physical Memory address (i.e. after translation)
    size_i        : in    std_logic_vector(2 downto 0);        -- Transfer size
    we_i          : in    std_logic;                           -- Read/Write enable

    -- Output
    -- Access exception indication.
    exception_o : out   std_logic
  );
end pu_riscv_pmpchk;

-- Derive each protection region from its address and matching mode.
architecture rtl of pu_riscv_pmpchk is

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Inclusive word bounds and per-entry decisions.
  signal last_byte    : std_logic_vector(PLEN - 1 downto 0);
  signal pmp_match    : std_logic_vector(PMP_CNT - 1 downto 0);
  signal pmp_fault    : std_logic_vector(PMP_CNT - 1 downto 0);
  signal machine_mode : std_logic;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Decode the transfer size into a byte count.
  function size2bytes (
    -- Three-bit bus transfer size.
    size : std_logic_vector(2 downto 0)
  ) return integer is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the result of size2bytes.
    variable size2bytes_return : integer;
  begin
    case (size) is
      when BYTE =>
        size2bytes_return := 1;
      when HWORD =>
        size2bytes_return := 2;
      when WORD =>
        size2bytes_return := 4;
      when DWORD =>
        size2bytes_return := 8;
      when QWORD =>
        size2bytes_return := 16;
      when others =>
        size2bytes_return := 1; -- Treat an idle or unknown size as a single byte.
    end case;
    return size2bytes_return;
  end size2bytes;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  last_byte    <= std_logic_vector(unsigned(adr_i) + (size2bytes(size_i) - 1));
  machine_mode <= to_stdlogic(st_prv_i = PRV_M);

  ------------------------------------------------------------------------------
  -- Generate
  ------------------------------------------------------------------------------
  -- Compare each region and evaluate its permissions in parallel.
  gen_regions : for i in 0 to PMP_CNT - 1 generate
    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    -- Word addresses omit the two byte-select bits of a physical address.
    signal base_word     : std_logic_vector(PLEN - 1 downto 2);
    signal next_word     : std_logic_vector(PLEN - 1 downto 2);
    signal previous_word : std_logic_vector(PLEN - 1 downto 2);
    signal lower_word    : std_logic_vector(PLEN - 1 downto 2);
    signal upper_word    : std_logic_vector(PLEN - 1 downto 2);

    -- The entry configuration selects the address mode and permitted operations.
    signal config_byte  : std_logic_vector(7 downto 0);
    signal tor_region   : boolean;
    signal napot_region : boolean;

    -- An overlapping entry must cover the entire transfer and allow the access.
    signal full_match : std_logic;
    signal denied     : std_logic;
    signal selected   : std_logic;

  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    config_byte  <= st_pmpcfg_i(i);
    tor_region   <= config_byte(4 downto 3) = TOR;
    napot_region <= config_byte(4 downto 3) = NAPOT;
    base_word    <= st_pmpaddr_i(i)(PLEN - 3 downto 0);
    next_word    <= std_logic_vector(unsigned(base_word) + 1);
    -- The first TOR region starts at address zero.
    gen_first : if i = 0 generate
      previous_word <= (others => '0');
    end generate gen_first;

    -- Later TOR regions use the preceding PMP address as their lower bound.
    gen_previous : if i > 0 generate
      previous_word <= st_pmpaddr_i(i - 1)(PLEN - 3 downto 0);
    end generate gen_previous;

    -- Increment toggles the trailing ones and the first zero. AND clears
    -- exactly those bits and OR sets them, including full-space NAPOT.
    lower_word <= previous_word when tor_region else (base_word and next_word) when napot_region else base_word;
    upper_word <= (base_word or next_word) when napot_region else base_word;

    -- TOR has an exclusive upper bound. An empty TOR never participates.
    pmp_match(i) <= to_stdlogic(config_byte(4 downto 3) /= OFF and last_byte(PLEN - 1 downto 2) >= lower_word and
                                ((tor_region and previous_word < base_word and adr_i(PLEN - 1 downto 2) < base_word) or
                                  (not tor_region and adr_i(PLEN - 1 downto 2) <= upper_word)));
    full_match   <= to_stdlogic(adr_i(PLEN - 1 downto 2) >= lower_word and
                                ((tor_region and last_byte(PLEN - 1 downto 2) < base_word) or
                                  (not tor_region and last_byte(PLEN - 1 downto 2) <= upper_word)));
    denied       <= (not machine_mode or config_byte(7)) and
                    ((not config_byte(0) and not we_i and not instruction_i) or (not config_byte(1) and we_i) or
                     (not config_byte(2) and instruction_i));

    -- The first overlap wins even when the access is only partially covered.
    gen_first_match : if i = 0 generate
      selected <= pmp_match(i);
    end generate gen_first_match;

    -- An earlier overlap suppresses the current decision.
    gen_priority : if i > 0 generate
      selected <= pmp_match(i) and not (or pmp_match(i - 1 downto 0));
    end generate gen_priority;

    pmp_fault(i) <= selected and (not full_match or denied);
  end generate gen_regions;

  -- With PMP implemented, an unmatched access is permitted only in M mode.
  exception_o <= req_i and ((or pmp_fault) or (to_stdlogic(PMP_CNT > 0) and not machine_mode and not (or pmp_match)));
end rtl;
