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
//              RAM queue                                                     //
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

module pu_riscv_ram_queue #(
  // Queue capacity and occupancy thresholds.
  parameter DEPTH                  = 8,
  parameter DBITS                  = 64,
  parameter ALMOST_FULL_THRESHOLD  = 4,
  parameter ALMOST_EMPTY_THRESHOLD = 0
) (
  input wire rst_ni,  // asynchronous, active low reset
  input wire clk_i,   // rising edge triggered clock

  input wire clr_i,  // clear all queue entries (synchronous reset)
  input wire ena_i,  // clock enable

  // Queue Write
  input wire             we_i,  // Queue write enable
  input wire [DBITS-1:0] d_i,   // Queue write data

  // Queue Read
  input  wire             re_i,  // Queue read enable
  output reg  [DBITS-1:0] q_o,   // Queue read data

  // Status signals
  output reg empty_o,         // Queue is empty
  output reg full_o,          // Queue is full
  output reg almost_empty_o,  // Programmable almost empty
  output reg almost_full_o    // Programmable almost full
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Reserve one slot as required by the existing queue interface.
  localparam integer CAPACITY = DEPTH - 1;
  localparam integer COUNT_BITS = $clog2(DEPTH);
  // Clamp the high-water threshold to the reachable occupancy range.
  localparam integer MIN_MARK = ALMOST_FULL_THRESHOLD < 1 ? 1 : ALMOST_FULL_THRESHOLD;
  localparam integer HIGH_MARK = ALMOST_FULL_THRESHOLD > CAPACITY ? CAPACITY : MIN_MARK;
  localparam integer LOW_MARK = ALMOST_EMPTY_THRESHOLD < 0 ? 0 : ALMOST_EMPTY_THRESHOLD;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // The head is always at slot zero. Size the count for the last usable slot.
  logic [     DBITS-1:0] queue_data[0:CAPACITY-1];
  logic [COUNT_BITS-1:0] occupancy;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Reject underflow before considering the push. At full capacity a
  // simultaneous pop frees exactly one slot for the replacement.
  always @(posedge clk_i or negedge rst_ni) begin : p_queue
    if (!rst_ni) begin
      occupancy <= '0;
      for (integer slot = 0; slot < CAPACITY; slot++) begin
        queue_data[slot] <= '0;
      end
    end else if (clr_i) begin
      occupancy <= '0;
      for (integer slot = 0; slot < CAPACITY; slot++) begin
        queue_data[slot] <= '0;
      end
    end else if (ena_i) begin
      if (re_i && !empty_o) begin
        for (integer slot = 0; slot < CAPACITY - 1; slot++) begin
          queue_data[slot] <= queue_data[slot+1];
        end
        queue_data[CAPACITY-1] <= '0;
        if (we_i) begin
          queue_data[occupancy-1'b1] <= d_i;
        end else begin
          occupancy <= occupancy - 1'b1;
        end
      end else if (we_i && !full_o) begin
        queue_data[occupancy] <= d_i;
        occupancy             <= occupancy + 1'b1;
      end
    end
  end

  // Watermarks are functions of the stored count, independent of direction.
  assign empty_o        = occupancy == '0;
  assign full_o         = occupancy == COUNT_BITS'(CAPACITY);
  assign almost_empty_o = 32'(occupancy) <= LOW_MARK;
  assign almost_full_o  = occupancy >= COUNT_BITS'(HIGH_MARK);
  assign q_o            = queue_data[0];

`ifdef rl_ram_queue_WARNINGS
  // Report attempted reads from an empty queue or writes to a full queue.
  always @(posedge clk_i) begin : p_queue_warnings
    if (empty_o && !we_i && re_i) begin
      $display("rl_ram_queue (%m): underflow @%0t", $time);
    end
    if (full_o && we_i && !re_i) begin
      $display("rl_ram_queue (%m): overflow @%0t", $time);
    end
  end
`endif
endmodule
