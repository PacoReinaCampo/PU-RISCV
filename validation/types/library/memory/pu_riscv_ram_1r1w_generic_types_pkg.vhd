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
--              pu riscv memory types pkg                                     --
--              VHDL types                                                    --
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

-- Keep replay, reference state, and response contracts independent of the pins.
package pu_riscv_ram_1r1w_generic_types_pkg is
  ------------------------------------------------------------------------------
  -- Types
  ------------------------------------------------------------------------------
  -- The same stimulus supports both processor widths.

  subtype word_t is std_logic_vector(63 downto 0);

  -- Bound all requests to the modeled locations.

  subtype address_t is natural range 0 to 7;

  -- Memory actions required for coverage.

  type operation_t is (STORE_WORD, FETCH_WORD, MERGE_BYTES, INHIBIT_WRITE);

  -- One memory request with lane selection and payload.

  type request_t is record
    -- Requested memory action.
    operation : operation_t;
    -- Location in the eight-word model.
    address : address_t;
    -- One mask bit for each data byte.
    mask : std_logic_vector(7 downto 0);
    -- Write data before applying the lane mask.
    data : word_t;
  end record;

  -- RAM transactions in execution order.

  type requests_t is array (positive range <>) of request_t;

  -- Coverage counts for the RAM operations.

  type hits_t is array (operation_t) of natural;

  -- One reference word per modeled location.

  type words_t is array (address_t) of word_t;

  -- Reference storage and completion accounting.

  type ram_state_t is record
    -- Most recently committed data at each address.
    contents : words_t;
    -- Mark locations with known contents.
    initialized : std_logic_vector(7 downto 0);
    -- Operation counts accumulated during replay.
    hits : hits_t;
    -- Number of defined responses already checked.
    checked : natural;
  end record;

  -- The predictor exports immutable expectations before sampling the output.

  type response_t is record
    -- Index of the corresponding transaction.
    ordinal : positive;
    -- Data returned by the memory.
    payload : word_t;
  end record;

  -- The reference FIFO uses a three-element ring and never shifts its storage.

  type action_t is (NO_CHANGE, BLOCKED_PUSH, ENQUEUE, DEQUEUE, REPLACE_HEAD, FLUSH);

  -- Queue stimulus in execution order.

  type actions_t is array (positive range <>) of action_t;

  -- Coverage counts for the queue operations.

  type events_t is array (action_t) of natural;

  -- Independent circular backing store for the queue model.

  type ring_t is array (0 to 2) of word_t;

  -- Circular queue model with event counters.

  type fifo_state_t is record
    -- Circular buffer holding the expected words.
    storage : ring_t;
    -- Index of the oldest queued word.
    first : natural range 0 to 2;
    -- Number of valid queue entries.
    count : natural range 0 to 3;
    -- Operation counts accumulated during replay.
    hits : events_t;
  end record;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- The sequence tables are defined after the package types are complete.
  constant RAM_REPLAY  : requests_t;
  constant FIFO_REPLAY : actions_t;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Combine the enabled bytes with the existing contents.
  function merge_word (
    -- Contents retained by disabled byte lanes.
    constant PREVIOUS : word_t;
    -- Operation and byte enables for this transfer.
    constant ITEM : request_t
  ) return word_t;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Validate the transaction identity and returned payload.
  procedure compare_response (
    -- Reference response from the model.
    constant PREDICTED : in response_t;
    -- Response sampled from the memory pins.
    constant OBSERVED : in response_t;
    -- Number of significant bits in this word.
    constant WIDTH : in positive
  );

end package pu_riscv_ram_1r1w_generic_types_pkg;

package body pu_riscv_ram_1r1w_generic_types_pkg is
  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Two boundaries, changing lane masks, a blocked write, and a full collision.
  function ram_sequence return requests_t is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    return (
      (STORE_WORD, 0, x"FF", x"102030408090A0B0"),
      (STORE_WORD, 7, x"FF", x"557799BB22446688"),
      (FETCH_WORD, 0, x"00", x"0000000000000000"),
      (MERGE_BYTES, 0, x"55", x"FFDDBB9977553311"),
      (FETCH_WORD, 0, x"00", x"0000000000000000"),
      (MERGE_BYTES, 0, x"AA", x"0123456789ABCDEF"),
      (INHIBIT_WRITE, 0, x"00", x"FFFFFFFFFFFFFFFF"),
      (FETCH_WORD, 0, x"00", x"0000000000000000"),
      (STORE_WORD, 7, x"FF", x"CAFEBABEABABABAB"),
      (FETCH_WORD, 7, x"00", x"0000000000000000"),
      (FETCH_WORD, 0, x"00", x"0000000000000000")
    );
  end function ram_sequence;

  -- Exercise inhibited transfer, replacement at full capacity, wrap and flush.
  function fifo_sequence return actions_t is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    return (
      NO_CHANGE, BLOCKED_PUSH, ENQUEUE, ENQUEUE, ENQUEUE, REPLACE_HEAD, DEQUEUE,
      NO_CHANGE, DEQUEUE, DEQUEUE, ENQUEUE, FLUSH, ENQUEUE, DEQUEUE
    );
  end function fifo_sequence;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Preserve the one-based transaction ranges of the reference vectors.
  constant RAM_REPLAY  : requests_t := ram_sequence;
  constant FIFO_REPLAY : actions_t  := fifo_sequence;

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Byte-level composition is independent of the implementation's write logic.
  function merge_word (
    -- Contents retained by disabled byte lanes.
    constant PREVIOUS : word_t;
    -- Operation and byte enables for this transfer.
    constant ITEM : request_t
  ) return word_t is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Start with the unmodified word and update selected lanes.
    variable result_word : word_t := PREVIOUS;
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    for lane in ITEM.mask'range loop
      if ITEM.mask(lane) = '1' then
        result_word(8 * lane + 7 downto 8 * lane) := ITEM.data(8 * lane + 7 downto 8 * lane);
      end if;
    end loop;
    return result_word;
  end function merge_word;

  ------------------------------------------------------------------------------
  -- Procedures
  ------------------------------------------------------------------------------
  -- Exact logic equality also rejects all nonbinary samples.
  procedure compare_response (
    -- Reference response from the model.
    constant PREDICTED : in response_t;
    -- Response sampled from the memory pins.
    constant OBSERVED : in response_t;
    -- Number of significant bits in this word.
    constant WIDTH : in positive
  ) is
  begin
    ----------------------------------------------------------------------------
    -- Body
    ----------------------------------------------------------------------------
    -- Match transaction indices before comparing their data.
    a_identity : assert PREDICTED.ordinal = OBSERVED.ordinal
      report "Out-of-order memory response" severity failure;
    -- Compare only the lanes present at this width.
    a_payload : assert OBSERVED.payload(WIDTH - 1 downto 0) = PREDICTED.payload(WIDTH - 1 downto 0)
      report "Mismatch at response " & positive'image(PREDICTED.ordinal) &
             " expected " & to_hstring(PREDICTED.payload(WIDTH - 1 downto 0)) &
             " observed " & to_hstring(OBSERVED.payload(WIDTH - 1 downto 0)) severity failure;
  end procedure compare_response;

end package body pu_riscv_ram_1r1w_generic_types_pkg;
