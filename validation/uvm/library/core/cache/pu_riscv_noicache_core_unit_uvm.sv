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
//              Uncached instruction core unit UVM                            //
//              UVM verification                                              //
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

// The adapter drives DUT pins. UVM controls its lifetime and samples each result.
interface pu_riscv_noicache_core_unit_if;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // A directed sequence owns one complete reset and stimulus window.
  bit start_run;
  bit run_complete;

  // Commit an observation by advancing sample_id after both fields are stable.
  int unsigned        sample_id;
  logic        [63:0] observed;
  logic        [63:0] prediction;

  // The number of expected samples is independent of the monitor.
  int unsigned target_count;
  string       unit_name;
endinterface

// Execute the same component contract with the ModelSim and XSim UVM libraries.
package pu_riscv_noicache_core_unit_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  //////////////////////////////////////////////////////////////////////////////
  // Classes
  //////////////////////////////////////////////////////////////////////////////
  // The command requests a single directed run of the selected unit.
  class unit_command extends uvm_sequence_item;
    `uvm_object_utils(unit_command)

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    function new(input string name = "unit_command");  // Name passed to the UVM object constructor.
      super.new(name);
    endfunction
  endclass

  // Preserve all four logic states until scoreboard comparison.
  class unit_sample extends uvm_sequence_item;
    `uvm_object_utils(unit_sample)

    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Monotonic sample number in the current stimulus window.
    int unsigned sample_id;
    // DUT response and independent expectation for that sample.
    logic [63:0] observed;
    logic [63:0] prediction;

    function new(input string name = "unit_sample");  // Name passed to the UVM object constructor.
      super.new(name);
    endfunction
  endclass

  // Keep the command outstanding while the pin-level adapter executes.
  class unit_sequence extends uvm_sequence #(unit_command);
    `uvm_object_utils(unit_sequence)

    function new(input string name = "unit_sequence");  // Name passed to the UVM object constructor.
      super.new(name);
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Issue a single start request and wait for driver completion.
    task body();
      // One command per elaborated DUT.
      unit_command request;
      request = unit_command::type_id::create("request");
      start_item(request);
      finish_item(request);
    endtask
  endclass

  // Acknowledge the command only after the final committed sample.
  class unit_driver extends uvm_driver #(unit_command);
    `uvm_component_utils(unit_driver)

    // The testbench owns the DUT-specific signals and clock.
    virtual pu_riscv_noicache_core_unit_if vif;

    function new(input string name,  // Component name in the factory.
                 input uvm_component parent);  // Owning agent.
      super.new(name, parent);
    endfunction

    // Release the pin adapter and acknowledge completion.
    task run_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      // The sequencer supplies one complete stimulus request.
      unit_command request;
      seq_item_port.get_next_item(request);
      vif.start_run = 1'b1;
      wait (vif.run_complete);
      vif.start_run = 1'b0;
      seq_item_port.item_done();
    endtask
  endclass

  // The passive monitor never changes the adapter or DUT.
  class unit_monitor extends uvm_monitor;
    `uvm_component_utils(unit_monitor)

    // Observe sample commits and publish immutable snapshots.
    virtual pu_riscv_noicache_core_unit_if vif;
    uvm_analysis_port #(unit_sample) samples;

    function new(input string name,  // Component name in the factory.
                 input uvm_component parent);  // Owning agent.
      super.new(name, parent);
      samples = new("samples", this);
    endfunction

    // Publish one transaction for each change of the sample identifier.
    task run_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      // Allocate a fresh transaction on every sample commit.
      unit_sample item;
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      forever begin
        @(vif.sample_id);
        if (!vif.start_run || vif.run_complete) begin
          `uvm_fatal("WINDOW", "Observation outside the directed request")
        end
        item            = unit_sample::type_id::create("item");
        item.sample_id  = vif.sample_id;
        item.observed   = vif.observed;
        item.prediction = vif.prediction;
        samples.write(item);
      end
    endtask
  endclass

  // Check accepted observations in program order and reject unknowns.
  class unit_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(unit_scoreboard)

    // One consumer receives all observations synchronously.
    uvm_analysis_imp #(unit_sample, unit_scoreboard) sink;
    // Count only accepted observations, independently of the adapter.
    int unsigned checked;
    int unsigned target_count;

    function new(input string name,  // Component name in the factory.
                 input uvm_component parent);  // Owning environment.
      super.new(name, parent);
      sink = new("sink", this);
    endfunction

    // Check the observation number and predicted word before accepting it.
    function void write(unit_sample item);  // Observation committed by the monitor.
      if (item.sample_id != checked + 1 || checked >= target_count) begin
        `uvm_fatal("ORDER", $sformatf("Sample %0d after %0d", item.sample_id, checked))
      end
      if ($isunknown({item.observed, item.prediction}) || item.observed !== item.prediction) begin
        `uvm_fatal("VALUE", $sformatf("Sample %0d observed %h expected %h", item.sample_id, item.observed,
                                      item.prediction))
      end
      checked++;
    endfunction

    // A truncated sequence must fail even if all earlier observations matched.
    function void check_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      super.check_phase(phase);
      if (target_count == 0 || checked != target_count) begin
        `uvm_error("DRAIN", $sformatf("Checked %0d of %0d samples", checked, target_count))
      end
    endfunction
  endclass

  // A passive agent subscribes to the same interface without starting a run.
  class unit_agent extends uvm_agent;
    `uvm_component_utils(unit_agent)

    // The harness publishes exactly one interface at this component path.
    virtual pu_riscv_noicache_core_unit_if vif;
    // Both agent modes collect observations.
    unit_monitor monitor;
    // Only the active mode owns a sequencer and driver.
    uvm_sequencer #(unit_command) sequencer;
    unit_driver driver;

    function new(input string name,  // Component name in the factory.
                 input uvm_component parent);  // Owning environment.
      super.new(name, parent);
    endfunction

    // Construct the sequencer, driver and monitor and supply the virtual interface.
    function void build_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      super.build_phase(phase);
      if (!uvm_config_db#(virtual pu_riscv_noicache_core_unit_if)::get(this, "", "unit_vif", vif)) begin
        `uvm_fatal("CONFIG", "Missing component interface")
      end
      monitor     = unit_monitor::type_id::create("monitor", this);
      monitor.vif = vif;
      if (get_is_active() == UVM_ACTIVE) begin
        sequencer  = uvm_sequencer#(unit_command)::type_id::create("sequencer", this);
        driver     = unit_driver::type_id::create("driver", this);
        driver.vif = vif;
      end
    endfunction

    // Connect the driver to the request stream.
    function void connect_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      super.connect_phase(phase);
      if (get_is_active() == UVM_ACTIVE) begin
        driver.seq_item_port.connect(sequencer.seq_item_export);
      end
    endfunction
  endclass

  // Bind the monitor to the independent scoreboard after construction.
  class unit_environment extends uvm_env;
    `uvm_component_utils(unit_environment)

    // One active agent and one scoreboard serve the selected component.
    unit_agent agent;
    unit_scoreboard scoreboard;

    function new(input string name,  // Component name in the factory.
                 input uvm_component parent);  // Owning test.
      super.new(name, parent);
    endfunction

    // Create the active agent and its independent scoreboard.
    function void build_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      super.build_phase(phase);
      agent      = unit_agent::type_id::create("agent", this);
      scoreboard = unit_scoreboard::type_id::create("scoreboard", this);
    endfunction

    // Subscribe the scoreboard to monitor observations.
    function void connect_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      super.connect_phase(phase);
      scoreboard.target_count = agent.vif.target_count;
      agent.monitor.samples.connect(scoreboard.sink);
    endfunction
  endclass

  // Bound the run with a phase objection and check the final UVM report counts.
  class pu_riscv_noicache_core_unit_test extends uvm_test;
    `uvm_component_utils(pu_riscv_noicache_core_unit_test)

    // Unit-specific signal binding is provided by the elaborated harness.
    unit_environment environment;

    function new(input string name,  // Component name in the factory.
                 input uvm_component parent);  // UVM test parent.
      super.new(name, parent);
    endfunction

    // Create a fresh environment for this test.
    function void build_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      super.build_phase(phase);
      environment = unit_environment::type_id::create("environment", this);
    endfunction

    // Hold the objection until the directed sequence drains.
    task run_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      // Completion of this sequence implies that the driver drained its request.
      unit_sequence scenario;
      phase.raise_objection(this);
      if (environment.agent.get_is_active() != UVM_ACTIVE) begin
        `uvm_fatal("AGENT", "Directed tests require an active agent")
      end
      scenario = unit_sequence::type_id::create("scenario");
      scenario.start(environment.agent.sequencer);
      phase.drop_objection(this);
    endtask

    // Publish success only when the report server records no failures.
    function void report_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      // Any UVM failure suppresses the build system's success marker.
      uvm_report_server reports;
      super.report_phase(phase);
      reports = uvm_report_server::get_server();
      if (environment.agent.vif.run_complete && environment.scoreboard.checked > 0 &&
          environment.scoreboard.checked == environment.scoreboard.target_count && reports.get_severity_count(
          UVM_ERROR
        ) == 0 && reports.get_severity_count(
          UVM_FATAL
        ) == 0) begin
        $display("UVM UNIT %s checks=%0d", environment.agent.vif.unit_name, environment.scoreboard.checked);
        $display("* PASSED 1");
      end
    endfunction
  endclass
endpackage
