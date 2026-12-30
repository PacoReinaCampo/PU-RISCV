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
//              Memory classes                                                //
//              Class-based verification                                      //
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

// Keep the driven sequence independent of the sampled four-state outputs.
package pu_riscv_ram_1r1w_generic_classes_pkg;

  //////////////////////////////////////////////////////////////////////////////
  // Classes
  //////////////////////////////////////////////////////////////////////////////
  // The adapter uses one transaction at a time, with no pending writes on exit.
  class memory_transaction;

    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // One-based sequence ID.
    int unsigned ordinal;
    // Controls, byte mask and a zero-extended payload in wire order.
    logic [78:0] command;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Record a fully specified request before the driver touches the pins.
    function void capture(input int unsigned position,  // One-based cycle in the deterministic replay.
                          input logic [78:0] value);  // Packed memory request and control flags.
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      if (position == 0 || ^value === 1'bx) begin
        $fatal(1, "Invalid memory transaction");
      end
      ordinal = position;
      command = value;
    endfunction
  endclass

  // Issue a deterministic directed stream so both widths see the same requests.
  class memory_generator;
    // Total number of requests produced since construction.
    int unsigned issued;

    // Start from the reset transaction.
    function new();
      issued = 0;
    endfunction

    // Pack reset, clear, enable, write, read, two address selectors, mask and data.
    function logic [78:0] next_ram();
      issued = issued + 1;
      case (issued)
        1: begin
          next_ram = '0;
        end
        2: begin
          next_ram = {7'b1011100, 8'hFF, 64'hA5A5A5A5A5A5A5A5};
        end
        3: begin
          next_ram = {7'b1011110, 8'hFF, 64'h3C3C3C3C3C3C3C3C};
        end
        4, 6, 11: begin
          next_ram = {7'b1010111, 8'h00, 64'd0};
        end
        5: begin
          next_ram = {7'b1011111, 8'hFF, 64'hA5A5A5A5A5A5A5A5};
        end
        7: begin
          next_ram = {7'b1011101, 8'h01, 64'h3C3C3C3C3C3C3C3C};
        end
        8, 10: begin
          next_ram = {7'b1010100, 8'h00, 64'd0};
        end
        9: begin
          next_ram = {7'b1011101, 8'h00, 64'd0};
        end
        default: begin
          $fatal(1, "Excess RAM request");
        end
      endcase
    endfunction

    // Fill seven slots, inhibit a read, drain the FIFO, refill and flush.
    function logic [78:0] next_fifo();
      issued = issued + 1;
      case (issued)
        1: begin
          next_fifo = '0;
        end
        2, 3, 4, 5, 6, 7, 8: begin
          next_fifo = {7'b1011000, 8'h00, 32'd0, issued - 32'd1};
        end
        9: begin
          next_fifo = {7'b1000100, 8'h00, 64'd0};
        end
        10, 11, 12, 13, 14, 15, 16: begin
          next_fifo = {7'b1010100, 8'h00, 64'd0};
        end
        17: begin
          next_fifo = {7'b1011000, 8'h00, 64'd42};
        end
        18: begin
          next_fifo = {7'b1111000, 8'h00, 64'd42};
        end
        default: begin
          $fatal(1, "Excess FIFO request");
        end
      endcase
    endfunction
  endclass

  // Translate the transaction into a stable vector for the explicit pin adapter.
  class memory_driver;
    // Number of completed request handoffs.
    int unsigned driven;
    // Wire values held until the sampled response has drained.
    logic [78:0] pins;

    // No outstanding request at simulation start.
    function new();
      driven = 0;
    endfunction

    // A previous response must be sampled before issuing another command.
    function void send(input int unsigned position,  // One-based cycle in the deterministic replay.
                       input logic [78:0] command,  // Encoded request for this cycle.
                       input int unsigned sampled);  // Number of completed response samples.
      if (driven != sampled || position != driven + 1) begin
        $fatal(1, "Memory driver ordering error");
      end
      driven = position;
      pins   = command;
    endfunction
  endclass

  // Observe only DUT pins after the clocked updates settle.
  class memory_monitor;
    // Sample count, independent of generator state.
    int unsigned observed;
    // Four-state response data and queue indicators.
    logic [63:0] data;
    logic [3:0] flags;

    // Begin with no samples.
    function new();
      observed = 0;
    endfunction

    // Preserve unknown bits so the scoreboard can reject invalid responses.
    function void sample (input logic [63:0] word,  // Data sampled at the memory output.
                          input logic [3:0] status);  // Occupancy and watermark observations.
      observed = observed + 1;
      data     = word;
      flags    = status;
    endfunction
  endclass

  // Predict registered RAM responses and FIFO status without reading requests.
  class memory_scoreboard;
    // Total samples, including reset and RAM initialization.
    int unsigned received;
    // Number of responses with defined reference data or flags.
    int unsigned checked;
    // Bit mask for the active architectural data width.
    logic [63:0] active_mask;

    // Discard only the unused upper half of a 32-bit reference.
    function new(input int width);  // Active memory word width in bits.
      received    = 0;
      checked     = 0;
      active_mask = width == 32 ? 64'h00000000FFFFFFFF : 64'hFFFFFFFFFFFFFFFF;
    endfunction

    // The dual-port wrapper bypasses a same-address write. Generic RAM returns old data.
    function void compare_ram(input int unsigned position,  // One-based cycle in the deterministic replay.
                              input logic [63:0] actual,  // Sampled payload with four-state logic.
                              input bit dual,  // Separate read and write addresses are available.
                              input bit bypass);  // The wrapper forwards the colliding write.
      // The reference follows address zero and the highest address separately.
      logic [63:0] expected;
      if (position != received + 1) begin
        $fatal(1, "Unexpected RAM response order");
      end
      received = position;
      if (position >= 4 || (dual && position == 3)) begin
        case (position)
          3, 6, 7, 11: begin
            expected = 64'hA5A5A5A5A5A5A5A5;
          end
          4: begin
            expected = 64'h3C3C3C3C3C3C3C3C;
          end
          5: begin
            expected = bypass ? 64'hA5A5A5A5A5A5A5A5 : 64'h3C3C3C3C3C3C3C3C;
          end
          8, 10: begin
            expected = 64'hA5A5A5A5A5A5A53C;
          end
          9: begin
            expected = dual ? 64'hA5A5A5A5A5A5A5A5 : 64'hA5A5A5A5A5A5A53C;
          end
          default: begin
            $fatal(1, "Unexpected RAM response");
          end
        endcase
        if (actual !== (expected & active_mask)) begin
          $fatal(1, "RAM step %0d expected %h observed %h", position, expected & active_mask, actual);
        end
        checked = checked + 1;
      end
    endfunction

    // Predict the oldest word and the empty, full and watermark outputs.
    function void compare_fifo(input int unsigned position,  // One-based cycle in the deterministic replay.
                               input logic [63:0] actual,  // Sampled payload with four-state logic.
                               input logic [3:0] status);  // Occupancy and watermark observations.
      // Predicted payload and valid occupancy at the sampled edge.
      logic [63:0] expected;
      int          count;
      if (position != received + 1) begin
        $fatal(1, "Unexpected FIFO response order");
      end
      received = position;
      expected = 1;
      if (position <= 8) begin
        count = position - 1;
      end else if (position <= 16) begin
        count    = 16 - position;
        expected = position - 8;
      end else begin
        count    = position == 17 ? 1 : 0;
        expected = 42;
      end
      if (status[3:2] !== {count == 0, count == 7} || ^status === 1'bx) begin
        $fatal(1, "FIFO step %0d expected occupancy %0d observed flags %b", position, count, status);
      end
      if ((count == 0 && status[1:0] !== 2'b10) || (count == 7 && status[1:0] !== 2'b01)) begin
        $fatal(1, "FIFO watermark mismatch at step %0d", position);
      end
      if (count > 0 && actual !== expected) begin
        $fatal(1, "FIFO step %0d expected %h observed %h", position, expected, actual);
      end
      checked = checked + 1;
    endfunction
  endclass

  // Own the finite verification plan and require all synchronous stages to drain.
  class memory_environment;
    // Number of generated clock cycles.
    int unsigned cycles;
    // Number of required defined observations.
    int unsigned goal;

    // Account for reset and the first writes before the RAM contains known data.
    function new(input int width,  // Active memory word width in bits.
                 input bit fifo,  // Select the queue sequence.
                 input bit dual);  // Separate read and write addresses are available.
      if (width != 32 && width != 64) begin
        $fatal(1, "Unsupported memory word size");
      end
      cycles = fifo ? 18 : 11;
      goal   = fifo ? 18 : (dual ? 9 : 8);
    endfunction

    // Reject missing, duplicated or incomplete observations.
    function void drain(input int unsigned issued,  // Total requests generated.
                        input int unsigned driven,  // Total transfers driven.
                        input int unsigned received,  // Total samples collected.
                        input int unsigned checked);  // Defined responses compared.
      if (issued != cycles || driven != cycles || received != cycles || checked != goal) begin
        $fatal(1, "Incomplete memory transfer stream");
      end
      $display("CLASSES memory cycles=%0d checks=%0d", cycles, checked);
    endfunction
  endclass
endpackage
