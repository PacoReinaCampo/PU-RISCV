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
//              RAM queue testbench                                           //
//              Task-based verification                                       //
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

// Check synchronous transfers after the nonblocking updates have settled.
module pu_riscv_ram_queue_testbench #(
  // Architectural width selected by the simulation launcher.
  parameter integer XLEN  = 32,
  // Number of bits stored in each word.
  parameter integer DBITS = XLEN
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // The write pointer reserves one slot for the full indication.
  localparam integer DEPTH = 8;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Active-low reset and rising-edge clock.
  logic               rst_ni;
  // All requests change during the low phase.
  logic               clk_i;
  // Count successful checks before reporting completion.
  integer             checks;
  // Synchronous queue flush.
  logic               clr_i;
  // Permit or freeze transfers.
  logic               ena_i;
  // Request one enqueue.
  logic               we_i;
  // Request one dequeue.
  logic               re_i;
  // Input payload for the next enqueue.
  logic   [DBITS-1:0] d_i;
  // Current head of the queue.
  wire    [DBITS-1:0] q_o;
  // No valid head is present.
  wire                empty_o;
  // No further writes may be accepted.
  wire                full_o;
  // Low watermark indication.
  wire                almost_empty_o;
  // High watermark indication.
  wire                almost_full_o;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Instantiate the queue with its native occupancy thresholds.
  pu_riscv_ram_queue #(
    .DEPTH(DEPTH),
    .DBITS(DBITS)
  ) u_queue (
    .rst_ni        (rst_ni),
    .clk_i         (clk_i),
    .clr_i         (clr_i),
    .ena_i         (ena_i),
    .we_i          (we_i),
    .re_i          (re_i),
    .d_i           (d_i),
    .q_o           (q_o),
    .empty_o       (empty_o),
    .full_o        (full_o),
    .almost_empty_o(almost_empty_o),
    .almost_full_o (almost_full_o)
  );

  `include "pu_riscv_ram_queue_tasks.svh"

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Stop a stalled scenario even if no transaction completes.
  initial begin : p_timeout
    #10000;
    $fatal(1, "Memory test timeout");
  end

  // Fill and drain in order, then clear a nonempty queue.
  initial begin : p_scenario
    // Use the sequence number as the enqueued data word.
    integer index;
    checks = 0;
    clk_i  = 0;
    rst_ni = 0;
    clr_i  = 0;
    ena_i  = 1;
    we_i   = 0;
    re_i   = 0;
    d_i    = '0;
    tick();
    check_queue(0, 0);
    if (almost_empty_o !== 1'b1 || almost_full_o !== 1'b0) begin
      $fatal(1, "Unexpected reset watermarks");
    end
    rst_ni = 1;
    we_i   = 1;
    for (index = 1; index < DEPTH; index = index + 1) begin
      d_i = index;
      tick();
      check_queue(index, 1);
    end
    if (almost_full_o !== 1'b1 || almost_empty_o !== 1'b0) begin
      $fatal(1, "Unexpected high watermarks");
    end

    // A full queue rejects an extra write without disturbing its contents.
    d_i = '1;
    tick();
    check_queue(DEPTH - 1, 1);

    // A disabled pop must leave the entire queue unchanged.
    we_i  = 0;
    re_i  = 1;
    ena_i = 0;
    tick();
    check_queue(DEPTH - 1, 1);
    ena_i = 1;
    for (index = 1; index < DEPTH; index = index + 1) begin
      // Each accepted pop advances the head and releases one slot.
      tick();
      check_queue(DEPTH - 1 - index, index + 1);
    end

    // Underflow must leave an empty FIFO. If a simultaneous push arrives,
    // the unavailable read cannot consume the new element.
    tick();
    check_queue(0, 0);
    we_i = 1;
    d_i  = 42;
    tick();
    check_queue(1, 42);
    d_i = 43;
    tick();
    check_queue(1, 43);
    clr_i = 1;
    tick();
    check_queue(0, 0);
    if (checks != 2 * DEPTH + 5) begin
      $fatal(1, "Incomplete queue test");
    end
    $display("TASKS pu_riscv_ram_queue checks=%0d", checks);
    $display("* PASSED 1");
    $finish;
  end
endmodule
