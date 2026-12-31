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
//              MMU unit testbench                                            //
//              Class-based verification                                      //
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

// Exercise the mmu component in isolation using the classes methodology.
module pu_riscv_mmu_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Match the native port widths and feature configuration.
  localparam PLEN = XLEN;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic            rst_ni;
  logic            clk_i;
  logic            clr_i;
  logic            vreq_i;
  logic [XLEN-1:0] vadr_i;
  logic [     2:0] vsize_i;
  logic            vlock_i;
  logic [     2:0] vprot_i;
  logic            vwe_i;
  logic [XLEN-1:0] vd_i;
  logic [XLEN-1:0] pq_i;
  logic            pack_i;

  // Observe only the DUT response pins.
  wire            preq_o;
  wire [PLEN-1:0] padr_o;
  wire [     2:0] psize_o;
  wire            plock_o;
  wire [     2:0] pprot_o;
  wire            pwe_o;
  wire [XLEN-1:0] pd_o;
  wire            page_fault_o;

  // Instruction translation has its own request and return channels.
  logic              walk_clear;
  logic              walk_fence;
  logic              walk_request;
  logic              walk_denied;
  logic              walk_grant;
  logic              walk_done;
  logic              walk_error;
  logic [  XLEN-1:0] walk_entry;
  logic [2*XLEN+4:0] walk_input;
  // Observe the translated payload, physical addresses and mutually exclusive statuses.
  wire  [2*XLEN+4:0] walk_output;
  wire  [  PLEN-1:0] walk_address;
  wire  [  PLEN-1:0] walk_pointer;
  wire               walk_valid;
  wire               walk_read;
  wire               walk_fault;
  wire               walk_access_error;
  wire  [       3:0] walk_status;

  assign walk_status = {walk_read, walk_valid, walk_fault, walk_access_error};

  import pu_riscv_mmu_unit_classes_pkg::*;

  // Compose class handles at the pin adapter for Icarus compatibility.
  unit_environment environment;
  unit_generator   generator;
  unit_driver      driver;
  unit_monitor     monitor;
  unit_scoreboard  scoreboard;
  unit_transaction prediction;
  unit_transaction observation;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_page_walk #(
    .XLEN       (XLEN),
    .PLEN       (PLEN),
    .INSTRUCTION(1)
  ) u_instruction_walk (
    .rst_ni        (rst_ni),
    .clk_i         (clk_i),
    .clear_i       (walk_clear),
    .fence_i       (walk_fence),
    .context_i     ({1'b1, {(XLEN - 9) {1'b0}}, 13'h040}),
    .privilege_i   (2'b01),
    .request_i     (walk_request),
    .payload_i     (walk_input),
    .payload_o     (walk_output),
    .address_o     (walk_address),
    .valid_o       (walk_valid),
    .fault_o       (walk_fault),
    .access_error_o(walk_access_error),
    .denied_i      (walk_denied),
    .read_o        (walk_read),
    .pointer_o     (walk_pointer),
    .grant_i       (walk_grant),
    .done_i        (walk_done),
    .error_i       (walk_error),
    .entry_i       (walk_entry)
  );

  // Exercise request forwarding independently of the page walker.
  pu_riscv_mmu #(
    .XLEN(XLEN),
    .PLEN(PLEN)
  ) u_dut (
    .rst_ni      (rst_ni),
    .clk_i       (clk_i),
    .clr_i       (clr_i),
    .vreq_i      (vreq_i),
    .vadr_i      (vadr_i),
    .vsize_i     (vsize_i),
    .vlock_i     (vlock_i),
    .vprot_i     (vprot_i),
    .vwe_i       (vwe_i),
    .vd_i        (vd_i),
    .preq_o      (preq_o),
    .padr_o      (padr_o),
    .psize_o     (psize_o),
    .plock_o     (plock_o),
    .pprot_o     (pprot_o),
    .pwe_o       (pwe_o),
    .pd_o        (pd_o),
    .pq_i        (pq_i),
    .pack_i      (pack_i),
    .page_fault_o(page_fault_o)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Settle responses away from the rising edge, including combinational units.
  task automatic tick;
    #4;
    clk_i = 1;
    #5;
    clk_i = 0;
    #1;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Detect a stalled sequence independently of the scoreboard.
  initial begin : p_timeout
    #100000;
    $fatal(1, "mmu unit timeout");
  end

  // Separate expected values from the sampled four-state DUT outputs.
  task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                             input logic [63:0] expected);  // Predicted value for this response.
    driver.advance(scoreboard.checked);
    prediction.capture(generator.next_step(), expected);
    monitor.sample(actual);
    observation.capture(monitor.observed, monitor.sampled);
    scoreboard.compare(prediction.ordinal, prediction.value, observation.ordinal, observation.value);
  endtask

  `include "pu_riscv_mmu_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 70, 78);
    if (environment == null) begin
      $fatal(1, "* FAILED: mmu environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: mmu construction");
    end
    driver.start(XLEN);
    walk_clear   = 1'b0;
    walk_fence   = 1'b0;
    walk_request = 1'b0;
    walk_grant   = 1'b0;
    walk_denied  = 1'b0;
    walk_error   = 1'b0;
    walk_done    = 1'b0;
    walk_input   = '0;
    walk_entry   = '0;
    rst_ni       = '0;
    clk_i        = '0;
    clr_i        = '0;
    vreq_i       = '0;
    vadr_i       = '0;
    vsize_i      = '0;
    vlock_i      = '0;
    vprot_i      = '0;
    vwe_i        = '0;
    vd_i         = '0;
    pq_i         = '0;
    pack_i       = '0;
    tick();
    tick();
    rst_ni = 1;
    #1;

    run_component_scenario();
    driver.stop(environment.goal);
    environment.drain(generator.issued, monitor.observed, scoreboard.checked, scoreboard.zeros, scoreboard.nonzeros);
    $display("CLASSES mmu RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
