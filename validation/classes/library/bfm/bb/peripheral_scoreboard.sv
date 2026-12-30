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
//              Class-based verification for BackBone                         //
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

// Reconstruct each response independently of the procedural bus driver.
class bfm_readback;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Retain the address of the transfer checked by the scoreboard.
  logic [63:0] address;
  logic [63:0] expected;  // Reference value for the next comparison.
  logic [63:0] actual;  // Response captured from the interface under test.

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Preserve all four-state bits for the comparison.
  function void capture(input logic [63:0] location,  // Expected byte address.
                        input logic [63:0] prediction,  // Expected bus payload.
                        input logic [63:0] payload);
    address  = location;
    expected = prediction;
    actual   = payload;
  endfunction
endclass

// Generate the directed reference sequence from the read ordinal.
class bfm_generator;
  // Derive the expected data independently from the observed response.
  function logic [63:0] pattern(input int unsigned index);  // Select the address-dependent pattern.
    case (index)
      0: begin
        pattern = 64'h0123_4567_dead_beef;
      end
      1: begin
        pattern = 64'h89ab_cdef_1234_5678;
      end
      2: begin
        pattern = 64'hcafe_3401_abcd_ef00;
      end
      3: begin
        pattern = 64'h55aa_9944_aa55_66bb;
      end
      default: begin
        pattern = 'x;
      end
    endcase
  endfunction
endclass

// Dispatch the expected word to the checker at the selected bus width.
class bfm_reference_driver;
  // Keep byte stride, predicted location and bus-width payload.
  logic [63:0] stride;
  logic [63:0] location;
  logic [63:0] payload;

  // Infer a legal stride on the first beat and keep it for later reads.
  function void issue(input int unsigned index,  // Read ordinal.
                      input logic [63:0] first_address,  // Infer the byte stride from read zero.
                      input logic [63:0] pattern);
    if (index == 0) begin
      if (first_address !== 64'd4 && first_address !== 64'd8) begin
        $fatal(1, "* FAILED: invalid first read address %h", first_address);
      end
      stride = first_address;
    end
    location = (index + 1) * stride;
    payload  = (stride == 4) ? {32'b0, pattern[31:0]} : pattern;
  endfunction
endclass

// Count observed transfers separately from successful comparisons.
class bfm_monitor;
  // Count every observed valid read.
  int unsigned samples;

  // Reset the counters for a fresh observation sequence.
  function void clear();
    samples = 0;
  endfunction

  // Reject unknown or conflicting control pins.
  function void sample (
  // Completion must never coincide with a read observation.
                        input logic valid,  // A read response is available.
                        input logic done);
    if ((^{valid, done}) === 1'bx || (valid && done)) begin
      $fatal(1, "* FAILED: invalid BFM control");
    end
    if (valid) begin
      samples = samples + 1;
    end
  endfunction
endclass

// Compare all four ordered locations and both sources of predicted data.
class bfm_scoreboard;
  // Retain both a count and a bitmap of accepted reads.
  int unsigned checked;
  bit [3:0] hits;

  // Reset the counters for a fresh observation sequence.
  function void clear();
    checked = 0;
    hits    = '0;
  endfunction

  // Check the expected address and data before marking the beat.
  function void compare(input logic [63:0] location,  // Expected byte address.
                        input logic [63:0] pattern,  // Reference data for this read.
                        input logic [63:0] address,  // Observed byte address.
                        input logic [63:0] expected,  // Payload predicted by the bus driver.
                        input logic [63:0] actual);
    if (checked >= 4 || (^{address, expected, actual}) === 1'bx || address !== location || expected !== pattern ||
        actual !== pattern) begin
      $fatal(1, "* FAILED: read %0d address %h returned %h, expected %h at %h", checked, address, actual, pattern,
             location);
    end
    hits    = hits | (4'b0001 << checked);
    checked = checked + 1;
  endfunction

  // Every address must have exactly one successful comparison.
  function void drain(input int unsigned samples);  // Number of transactions expected by the monitor.
    if (checked != 4 || samples != checked || hits != 4'hf) begin
      $fatal(1, "* FAILED: observed %0d checked %0d required 4", samples, checked);
    end
    $display("CLASSES BFM reads=%0d hits=%b", checked, hits);
  endfunction
endclass
