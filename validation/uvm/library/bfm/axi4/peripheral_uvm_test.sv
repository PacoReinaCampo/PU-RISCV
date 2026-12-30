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
//              UVM verification for AXI4                                     //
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

// The passive observer never drives the bus or supplies data to the reference model.
interface pu_riscv_bfm_if (
  // Sample completed reads and the terminal event on the rising edge.
  input logic        clk_i,
  input logic        rst_ni,
  input logic        valid_i,
  input logic [63:0] address_i,
  input logic [63:0] expected_i,
  input logic [63:0] actual_i,
  input logic        done_i
);
endinterface

// Collect responses and check the four directed memory patterns.
package pu_riscv_bfm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  //////////////////////////////////////////////////////////////////////////////
  // Classes
  //////////////////////////////////////////////////////////////////////////////
  // Preserve all four states until the subscriber verifies each returned word.
  class readback extends uvm_sequence_item;
    `uvm_object_utils(readback)
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Keep the address and both payloads in the same transaction.
    logic [63:0] address;
    logic [63:0] expected;
    logic [63:0] actual;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    function new(string name = "readback");  // Instance name registered with UVM.
      super.new(name);
    endfunction
  endclass

  // Publish each accepted read as a separate analysis transaction.
  class readback_monitor extends uvm_monitor;
    `uvm_component_utils(readback_monitor)
    // Sample the physical interface and publish reads until completion.
    virtual pu_riscv_bfm_if vif;
    uvm_analysis_port #(readback) observed;
    bit complete;

    function new(input string name,  // Name used in the UVM hierarchy.
                 input uvm_component parent);  // Component that owns this instance.
      super.new(name, parent);
      observed = new("observed", this);
    endfunction

    // Prepare component dependencies before starting observation.
    function void build_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      super.build_phase(phase);
      if (!uvm_config_db#(virtual pu_riscv_bfm_if)::get(this, "", "vif", vif)) begin
        `uvm_fatal("CONFIG", "Missing BFM interface")
      end
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Every rising-edge valid sample must precede the terminal event.
    task run_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      // Create a fresh object for each accepted response.
      readback item;
      wait (vif.rst_ni === 1'b0);
      wait (vif.rst_ni === 1'b1);
      forever begin
        @(posedge vif.clk_i);
        if (vif.rst_ni !== 1'b1 || $isunknown(
            {vif.valid_i, vif.done_i}
          ) || (vif.valid_i && vif.done_i) || complete) begin
          `uvm_fatal("CONTROL", "Unexpected readback control state")
        end
        if (vif.valid_i) begin
          item          = readback::type_id::create("item");
          item.address  = vif.address_i;
          item.expected = vif.expected_i;
          item.actual   = vif.actual_i;
          observed.write(item);
        end
        complete = vif.done_i;
      end
    endtask
  endclass

  // Fixed hit bins work on simulators without covergroup support.
  class readback_scoreboard extends uvm_subscriber #(readback);
    `uvm_component_utils(readback_scoreboard)
    // Track the accepted count, inferred word width and per-address coverage.
    int unsigned checked;
    logic [63:0] stride;
    bit [3:0] hits;

    function new(input string name,  // Name used in the UVM hierarchy.
                 input uvm_component parent);  // Component that owns this instance.
      super.new(name, parent);
    endfunction

    // Check address order and data against the independent directed stimulus table.
    function void write(readback t);  // Observation delivered by the analysis port.
      // Truncate the reference word for four-byte transfers.
      logic [63:0] pattern;
      if ($isunknown({t.address, t.expected, t.actual})) begin
        `uvm_fatal("UNKNOWN", "Unknown readback address or payload")
      end
      if (checked == 0) begin
        stride = t.address;
        if (stride != 4 && stride != 8) begin
          `uvm_fatal("SIZE", "Expected a four- or eight-byte initial address")
        end
      end
      case (checked)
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
          `uvm_fatal("EXTRA", "Unexpected fifth response")
        end
      endcase
      if (stride == 4) begin
        pattern[63:32] = 0;
      end
      if (t.address != (checked + 1) * stride || t.expected != pattern || t.actual != pattern) begin
        `uvm_fatal("READBACK", $sformatf("word=%0d addr=%h expected=%h got=%h", checked, t.address, pattern, t.actual))
      end
      hits[checked] = 1'b1;
      checked++;
    endfunction

    // Check that the required activity occurred before shutdown.
    function void check_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      if (checked != 4 || hits != 4'hf) begin
        `uvm_error("COVERAGE", "All four readback locations must be checked")
      end
    endfunction
  endclass

  // Hold the test open until all readback callbacks have drained.
  class pu_riscv_bfm_test extends uvm_test;
    `uvm_component_utils(pu_riscv_bfm_test)
    // The monitor supplies the checker with ordered readbacks.
    readback_monitor monitor;
    readback_scoreboard scoreboard;

    function new(input string name,  // Name used in the UVM hierarchy.
                 input uvm_component parent);  // Component that owns this instance.
      super.new(name, parent);
    endfunction

    // Prepare component dependencies before starting observation.
    function void build_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      super.build_phase(phase);
      monitor    = readback_monitor::type_id::create("monitor", this);
      scoreboard = readback_scoreboard::type_id::create("scoreboard", this);
    endfunction

    // Send each readback to the independent subscriber.
    function void connect_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      monitor.observed.connect(scoreboard.analysis_export);
    endfunction

    // Wait through completion and all associated analysis callbacks.
    task run_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      phase.raise_objection(this);
      wait (monitor.complete);
      @(negedge monitor.vif.clk_i);
      phase.drop_objection(this);
    endtask

    // Report the final read count and coverage mask.
    function void report_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      // Suppress the pass marker when any component reports a failure.
      uvm_report_server reports;
      reports = uvm_report_server::get_server();
      if (monitor.complete && reports.get_severity_count(
          UVM_ERROR
        ) == 0 && reports.get_severity_count(
          UVM_FATAL
        ) == 0) begin
        $display("UVM BFM checked=%0d hits=%b", scoreboard.checked, scoreboard.hits);
        $display("* PASSED 1");
      end
    endfunction
  endclass
endpackage
