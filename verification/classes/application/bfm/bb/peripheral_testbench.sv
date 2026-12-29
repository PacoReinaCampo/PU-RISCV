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

// The bus-specific harness owns protocol timing, data generation and reset.
`include "peripheral_agent.sv"
`include "peripheral_environment.sv"
`include "peripheral_scoreboard.sv"

// Sample one completed read at each qualified clock edge.
module pu_riscv_bfm_observer (
  // Sample completed reads and the terminal event on the rising edge.
  input wire        clk_i,
  input wire        rst_ni,
  input wire        valid_i,
  input wire [63:0] address_i,
  input wire [63:0] expected_i,
  input wire [63:0] actual_i,
  input wire        done_i
);

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Reuse the execution watchdog and shutdown checks from the processor bench.
  peripheral_agent       agent;
  peripheral_environment environment;
  bfm_readback           item;
  bfm_monitor            monitor;
  bfm_generator          generator;
  bfm_reference_driver   driver;
  bfm_scoreboard         scoreboard;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Each test owns the objects until the last checked read.
  initial begin : p_create_components
    agent       = new();
    environment = new();
    item        = new();
    monitor     = new();
    generator   = new();
    driver      = new();
    scoreboard  = new();
    if (environment == null) begin
      $fatal(1, "* FAILED: missing BFM environment");
    end
    environment.configure(
      agent != null && scoreboard != null && item != null && monitor != null && generator != null && driver != null);
  end

  // Completion must follow the final response in a separate cycle.
  always @(posedge clk_i) begin : p_sample_read
    if (rst_ni === 1'b0) begin
      agent.start_epoch();
      monitor.clear();
      scoreboard.clear();
    end else if (agent.active) begin
      agent.advance();
      if (rst_ni !== 1'b1) begin
        $fatal(1, "* FAILED: invalid reset, read or completion control");
      end
      monitor.sample(valid_i, done_i);
      if (valid_i) begin
        // Compare each returned word at the requested address.
        item.capture(address_i, expected_i, actual_i);
        driver.issue(scoreboard.checked, item.address, generator.pattern(scoreboard.checked));
        scoreboard.compare(driver.location, driver.payload, item.address, item.expected, item.actual);
      end
      if (done_i) begin
        scoreboard.drain(monitor.samples);
        // Drain the final rising-edge capture before closing the trace file.
        @(negedge clk_i);
        environment.finish_run(1'b0);
      end
    end
  end
endmodule
