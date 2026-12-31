////////////////////////////////////////////////////////////////////////////////
//                                            __ _      _     _               //
//                                           / _(_)    | |   | |              //
//                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              //
//               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              //
//              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              //
//               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              //
//                  | |                                                       //
//                  |_|                                                       //
//                                                                            //
//                                                                            //
//              MPSoC-RISCV CPU                                               //
//              PMP check                                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2017-2018 by the author(s)
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
//
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

import pu_riscv_verilog_pkg::*;
import peripheral_biu_verilog_pkg::*;

// Check the access range against the physical memory protection entries.
module pu_riscv_pmpchk #(
  // Processor word size and associated interface widths.
  parameter XLEN    = 64,
  parameter PLEN    = 64,
  parameter PMP_CNT = 16
) (
  // From State
  input [PMP_CNT-1:0][     7:0] st_pmpcfg_i,
  input [PMP_CNT-1:0][XLEN-1:0] st_pmpaddr_i,

  // Current privilege and permission controls.
  input [1:0] st_prv_i,

  // Memory Access
  input                 instruction_i,  // This is an instruction access
  input                 req_i,          // Memory access requested
  input      [PLEN-1:0] adr_i,          // Physical Memory address (i.e. after translation)
  input wire [     2:0] size_i,         // Transfer size
  input                 we_i,           // Read/Write enable

  // Access exception indicators.
  output exception_o
);

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////

  // Inclusive word bounds and per-entry decisions.
  wire [   PLEN-1:0] last_byte;
  wire [PMP_CNT-1:0] pmp_match;
  wire [PMP_CNT-1:0] pmp_fault;
  wire               machine_mode;
  // Elaborate one parallel comparator per PMP entry.
  genvar i;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////

  // Decode the transfer size into a byte count.
  function automatic integer size2bytes;
    // Three-bit bus transfer size.
    input [2:0] size;

    case (size)
      BYTE: begin
        size2bytes = 1;
      end
      HWORD: begin
        size2bytes = 2;
      end
      WORD: begin
        size2bytes = 4;
      end
      DWORD: begin
        size2bytes = 8;
      end
      QWORD: begin
        size2bytes = 16;
      end
      default: begin
        size2bytes = 0 - 1;
      end
    endcase
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  assign last_byte    = adr_i + (PLEN'(size2bytes(size_i)) - 1'b1);
  assign machine_mode = st_prv_i == PRV_M;

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  generate
    // Compare each region and evaluate its permissions in parallel.
    for (i = 0; i < PMP_CNT; i = i + 1) begin : gen_pmp_bounds
      //////////////////////////////////////////////////////////////////////////
      // Signals
      //////////////////////////////////////////////////////////////////////////
      // Word addresses omit the two byte-select bits of a physical address.
      wire [PLEN-1:2] base_word;
      wire [PLEN-1:2] next_word;
      wire [PLEN-1:2] previous_word;
      wire [PLEN-1:2] lower_word;
      wire [PLEN-1:2] upper_word;
      // The entry configuration selects the address mode and permitted operations.
      wire [     7:0] config_byte;
      wire            tor_region;
      wire            napot_region;
      // An overlapping entry must cover the entire transfer and allow the access.
      wire            full_match;
      wire            denied;
      wire            selected;

      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      assign config_byte  = st_pmpcfg_i[i];
      assign tor_region   = config_byte[4:3] == TOR;
      assign napot_region = config_byte[4:3] == NAPOT;
      assign base_word    = st_pmpaddr_i[i][PLEN-3:0];
      assign next_word    = base_word + 1'b1;
      // The first TOR region starts at address zero.
      if (i == 0) begin : gen_first
        assign previous_word = '0;
      end else begin : gen_previous  // Later TOR regions use the preceding PMP address as their lower bound.
        assign previous_word = st_pmpaddr_i[i-1][PLEN-3:0];
      end

      // Increment toggles the trailing ones and the first zero. AND clears
      // exactly those bits and OR sets them, including full-space NAPOT.
      assign lower_word = tor_region ? previous_word : napot_region ? (base_word & next_word) : base_word;
      assign upper_word = napot_region ? (base_word | next_word) : base_word;
      // TOR has an exclusive upper bound. An empty TOR never participates.
      assign pmp_match[i] = config_byte[4:3] != OFF && last_byte[PLEN-1:2] >= lower_word &&
        (tor_region ? (previous_word < base_word && adr_i[PLEN-1:2] < base_word) : adr_i[PLEN-1:2] <= upper_word);
      assign full_match = adr_i[PLEN-1:2] >= lower_word &&
        (tor_region ? last_byte[PLEN-1:2] < base_word : last_byte[PLEN-1:2] <= upper_word);
      assign
        denied = (!machine_mode || config_byte[7]) && ((!config_byte[0] && !we_i && !instruction_i) ||
                                                       (!config_byte[1] && we_i) || (!config_byte[2] && instruction_i));

      // The first overlap wins even when the access is only partially covered.
      if (i == 0) begin : gen_first_match
        assign selected = pmp_match[i];
      end else begin : gen_priority  // An earlier overlap suppresses the current decision.
        assign selected = pmp_match[i] && !(|pmp_match[i-1:0]);
      end
      assign pmp_fault[i] = selected && (!full_match || denied);
    end
  endgenerate

  // With PMP implemented, an unmatched access is permitted only in M mode.
  assign exception_o = req_i && ((|pmp_fault) || (PMP_CNT > 0 && !machine_mode && !(|pmp_match)));
endmodule
