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
//              Module observer                                               //
//              Task-based verification for AHB4                              //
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

// Stop the simulation on host completion or watchdog expiry.
// Check wrapper debug handshakes and processor writeback before accepting tohost.
module pu_riscv_observer (
  // Observe processor writeback and completion on the rising edge.
  input wire        clk_i,
  input wire        rst_ni,
  input wire        valid_i,
  input wire [63:0] pc_i,
  input wire [31:0] instr_i,
  input wire        debug_ack_i,
  input wire        done_i,
  input wire [31:0] status_i
);

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Maintain separate counts for the CPU and wrapper interfaces.
  integer        retired;
  integer        acknowledged;
  // Latch status on the completion edge so the report uses the same sample.
  bit            completion_pending;
  logic   [31:0] completion_status;

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Require both debug activity and retirement before accepting success.
  task automatic check_completion;
    if (completion_status !== 1 || retired == 0 || acknowledged == 0) begin
      $fatal(1, "Module completion failed status=%h retired=%0d debug=%0d", completion_status, retired, acknowledged);
    end
    $display("MODULE retired=%0d debug=%0d", retired, acknowledged);
    $display("* PASSED 1");
    $finish;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Reset the activity counters asynchronously and check each rising-edge event.
  always @(posedge clk_i or negedge rst_ni) begin : p_wrapper_activity
    if (!rst_ni) begin
      retired            <= 0;
      acknowledged       <= 0;
      completion_pending <= 1'b0;
      completion_status  <= '0;
    end else begin
      if ((^{debug_ack_i, valid_i, done_i}) === 1'bx) begin
        $fatal(1, "* FAILED: unknown module observation");
      end
      if (debug_ack_i) begin
        acknowledged <= acknowledged + 1;
      end
      if (valid_i) begin
        if ((^{pc_i, instr_i}) === 1'bx || pc_i[0]) begin
          $fatal(1, "Invalid module retirement");
        end
        retired <= retired + 1;
      end
      completion_pending <= done_i;
      if (done_i) begin
        completion_status <= status_i;
      end
    end
  end

  // Observe the settled counters from the terminal edge without another clock.
  always @(posedge completion_pending) begin : p_report_completion
    check_completion();
  end
endmodule
