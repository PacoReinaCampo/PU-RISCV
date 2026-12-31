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
//              Scoreboard                                                    //
//              Class-based verification for AHB4                             //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2022-2025 by the author(s)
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

// Validate retirement ordering and the uncompressed RV32/RV64 pipeline contract.
class peripheral_scoreboard;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Each accepted writeback has one ordered comparison.
  int unsigned checked;
  int unsigned last_cycle;
  // Only a primary retirement opens the same-cycle second slot.
  bit second_allowed;
  // Count memory operations from the observed opcode, independently of bus handshakes.
  int unsigned loads;
  int unsigned stores;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Clear counters for the next execution epoch.
  function void clear();
    checked        = 0;
    last_cycle     = 0;
    second_allowed = 1'b0;
    loads          = 0;
    stores         = 0;
  endfunction

  // Check instruction encoding, alignment and retirement order.
  function void compare(input int unsigned ordinal,  // Expected writeback sequence number.
                        input int unsigned tick,  // Cycle since reset.
                        input logic [63:0] pc,  // Retirement address.
                        input logic [31:0] instruction,  // Retired instruction encoding.
                        input bit secondary);  // The transaction belongs to the younger slot.
    if (ordinal != checked + 1 || (secondary ? (!second_allowed || tick != last_cycle) : tick <= last_cycle)) begin
      $fatal(1, "* FAILED: unordered retirement %0d at cycle %0d", ordinal, tick);
    end
    if ((^pc) === 1'bx || pc[0] != 1'b0) begin
      $fatal(1, "* FAILED: invalid retirement PC %h at cycle %0d", pc, tick);
    end
    if ((^instruction) === 1'bx || (instruction[1:0] != 2'b11 && instruction[6:0] != 7'h6d &&
                                    instruction[6:0] != 7'h65 && instruction[6:0] != 7'h61)) begin
      $fatal(1, "* FAILED: invalid instruction %h at PC %h", instruction, pc);
    end
    if (instruction[6:0] == 7'b0000011 || instruction[6:0] == 7'b0000111) begin
      loads = loads + 1;
    end
    if (instruction[6:0] == 7'b0100011 || instruction[6:0] == 7'b0100111) begin
      stores = stores + 1;
    end
    checked        = checked + 1;
    last_cycle     = tick;
    second_allowed = !secondary;
  endfunction

  // Verify that every observed instruction was checked.
  function void drain(input int unsigned accepted);  // Number of accepted writebacks.
    if (checked == 0 || checked != accepted) begin
      $fatal(1, "* FAILED: observed %0d, checked %0d", accepted, checked);
    end
    $display("CLASSES retired=%0d loads=%0d stores=%0d", checked, loads, stores);
  endfunction
endclass
