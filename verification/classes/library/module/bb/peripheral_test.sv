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
//              Test                                                          //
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

////////////////////////////////////////////////////////////////////////////////
// Variables
////////////////////////////////////////////////////////////////////////////////
// Keep the handles in module scope for simulators without nested class dispatch.
// Each observer owns its class handles for the entire execution.
peripheral_agent       agent;
peripheral_transaction transaction;
peripheral_generator   generator;
peripheral_driver      driver;
peripheral_monitor     monitor;
peripheral_scoreboard  scoreboard;
peripheral_environment environment;

////////////////////////////////////////////////////////////////////////////////
// Body
////////////////////////////////////////////////////////////////////////////////
// Allocate all checker components before sampling reset.
initial begin : p_create_components
  agent       = new();
  transaction = new();
  generator   = new();
  driver      = new();
  monitor     = new();
  scoreboard  = new();
  environment = new();
  if (environment == null) begin
    $fatal(1, "* FAILED: missing class environment");
  end
  environment.configure(
    agent != null && transaction != null && generator != null && driver != null && monitor != null &&
      scoreboard != null);
end

// The producer and checker run in one clock event. A simultaneous final commit drains first.
always @(posedge clk_i) begin : p_check_retirement
`ifdef PU_RISCV_CLASSES_EXTENDED
  // Check the selected level before the processor environment can finish.
  if (rst_ni === 1'b0 || agent.active) begin
    sample_level();
  end
`endif
  if (rst_ni === 1'b0) begin
    agent.start_epoch();
    driver.arm(generator.expected_status());
    monitor.clear();
    scoreboard.clear();
  end else if (agent.active) begin
    if (rst_ni !== 1'b1) begin
      $fatal(1, "* FAILED: unknown reset after initialization");
    end
    agent.advance();
    // Advance the clock once, then consume both transactions in program order.
    if (valid2_i && !valid_i) begin
      $fatal(1, "* FAILED: younger class event without preceding retirement");
    end
    monitor.sample(valid_i, done_i && !valid2_i);
    if (valid_i) begin
      transaction.capture(monitor.accepted, agent.cycle, pc_i, instr_i);
      scoreboard.compare(transaction.ordinal, transaction.cycle, transaction.pc, transaction.instruction, 1'b0);
    end
    monitor.sample(valid2_i, done_i);
    if (valid2_i) begin
      transaction.capture(monitor.accepted, agent.cycle, pc2_i, instr2_i);
      scoreboard.compare(transaction.ordinal, transaction.cycle, transaction.pc, transaction.instruction, 1'b1);
    end
    if (done_i) begin
      driver.complete(status_i);
      scoreboard.drain(monitor.accepted);
      // Let both bus monitors finish writing the final rising-edge samples.
      @(negedge clk_i);
      environment.finish_run(driver.pending);
    end
  end
end
