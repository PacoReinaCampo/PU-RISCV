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
//              Testbench                                                     //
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

// Combine the shared processor checks with the core contract.
`include "peripheral_package.sv"
`include "peripheral_scoreboard.sv"

// Sample level-specific activity before the common checker consumes completion.
module pu_riscv_observer #(
  // Optional precision sequence selected by the program driver.
  parameter integer P1_CHECK = 0
) (
  // Sample retirement and host completion on the rising edge.
  input wire        clk_i,
  input wire        rst_ni,
  input wire        valid_i,
  input wire [63:0] pc_i,
  input wire [31:0] instr_i,
  // The younger slot is sampled on the same rising edge as the older slot.
  input wire        valid2_i,
  input wire [63:0] pc2_i,
  input wire [31:0] instr2_i,
  input wire        done_i,
  input wire [31:0] status_i
);

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Own one scoreboard for all reset epochs of the current simulation.
  core_scoreboard level_board;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Allocate the level-specific checker before the first active cycle.
  initial begin : p_create_level_board
    level_board = new();
    if (level_board == null) begin
      $fatal(1, "* FAILED: missing core scoreboard");
    end
  end

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Synchronous dispatch avoids races with the common final status check.
  function automatic void sample_level();
    if (rst_ni === 1'b0) begin
      level_board.clear();
    end else begin
      if (valid_i) begin
        level_board.compare(pc_i, instr_i);
        if (P1_CHECK != 0) begin
          level_board.observe_precision(P1_CHECK, pc_i);
        end
        if (valid2_i) begin
          level_board.compare(pc2_i, instr2_i);
          if (P1_CHECK != 0) begin
            level_board.observe_precision(P1_CHECK, pc2_i);
          end
        end
      end
      if (done_i) begin
        level_board.drain();
        if (P1_CHECK != 0) begin
          level_board.drain_precision();
        end
      end
    end
  endfunction

  `define PU_RISCV_CLASSES_EXTENDED
  `include "peripheral_test.sv"
  `undef PU_RISCV_CLASSES_EXTENDED
endmodule
