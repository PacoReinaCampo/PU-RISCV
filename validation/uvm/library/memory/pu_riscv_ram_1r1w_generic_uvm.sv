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
//              Memory UVM                                                    //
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

// Pin adapter for a single RAM or FIFO. Samples are taken after the clock edge.
interface pu_riscv_ram_1r1w_generic_if;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // The driver alone advances the clock after applying each request.
  bit                 clk;
  // Low during the first transfer.
  bit                 rst_n;
  // Synchronous queue flush.
  bit                 clear;
  // Gate the queue when disabled.
  bit                 enable;
  // Write a RAM word or push a queue entry.
  bit                 push;
  // Pop the oldest queued entry.
  bit                 pop;
  // Single-port RAMs use the same address for both operations.
  bit          [ 9:0] read_addr;
  // Independent address for a dual-port write.
  bit          [ 9:0] write_addr;
  // One strobe for each byte of a 64-bit word.
  bit          [ 7:0] strobes;
  // Payload driven on the active lanes.
  bit          [63:0] payload;
  // Zero-extended response retains unknown DUT bits.
  wire         [63:0] response;
  // Queue flags in empty, full, almost-empty and almost-full order.
  wire         [ 3:0] flags;
  // Expected number of rising edges in the selected sequence.
  int unsigned        target_count;
  // Queue and RAM selection.
  bit                 is_fifo;
  // Read and write ports can address different locations.
  bit                 is_dual;
  // The dual-port wrapper bypasses writes on address collisions.
  bit                 forward_data;
  // The architectural width determines the compared data bits.
  bit          [63:0] word_mask;
  // Name of the selected memory for the final report.
  string              memory_name;
endinterface

// Test one selected DUT with the native UVM library of the simulator.
package pu_riscv_ram_1r1w_generic_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  //////////////////////////////////////////////////////////////////////////////
  // Classes
  //////////////////////////////////////////////////////////////////////////////
  // A single item describes the inputs sampled on one rising edge.
  class memory_command extends uvm_sequence_item;
    `uvm_object_utils(memory_command)

    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Reset and transfer control fields.
    bit rst_n;
    bit clear;
    bit enable;
    bit push;
    bit pop;
    // Port addresses and payload.
    bit [9:0] read_addr;
    bit [9:0] write_addr;
    bit [7:0] strobes;
    bit [63:0] payload;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    function new(input string name = "memory_command");  // Name used by the UVM factory.
      super.new(name);
    endfunction
  endclass

  // Keep the observed four-state response apart from the generated stimulus.
  class memory_sample extends memory_command;
    `uvm_object_utils(memory_sample)

    // Sequential identifier generated by the passive monitor.
    int unsigned sample_id;
    // Response and occupancy flags after the registered outputs settle.
    logic [63:0] response;
    logic [3:0] flags;

    function new(input string name = "memory_sample");  // Name used by the UVM factory.
      super.new(name);
    endfunction
  endclass

  // Drive boundaries, byte lanes, collisions and FIFO transitions.
  class memory_sequence extends uvm_sequence #(memory_command);
    `uvm_object_utils(memory_sequence)

    // Choose independent FIFO or RAM scenarios.
    bit is_fifo;
    // Choose split or shared RAM addresses.
    bit is_dual;

    function new(input string name = "memory_sequence");  // Name used by the UVM factory.
      super.new(name);
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Send exactly one transfer and wait for its completion.
    task send_cycle(input bit rst_n,  // Active-low reset request.
                    input bit clear,  // Flush the queue synchronously.
                    input bit enable,  // Allow a data transfer.
                    input bit push,  // Write or enqueue this word.
                    input bit pop,  // Remove the FIFO head.
                    input bit [9:0] read_addr,  // Memory location to sample.
                    input bit [9:0] write_addr,  // Memory location to update.
                    input bit [7:0] strobes,  // Enabled byte lanes.
                    input bit [63:0] payload);  // Word to write or enqueue.
      // Allocate a fresh item so that outstanding observations cannot alias it.
      memory_command request;
      request = memory_command::type_id::create("request");
      start_item(request);
      request.rst_n      = rst_n;
      request.clear      = clear;
      request.enable     = enable;
      request.push       = push;
      request.pop        = pop;
      request.read_addr  = read_addr;
      request.write_addr = write_addr;
      request.strobes    = strobes;
      request.payload    = payload;
      finish_item(request);
    endtask

    // Fill, freeze and drain the FIFO or exercise both RAM address extremes.
    task body();
      // Reset both the driver and reference model.
      send_cycle(0, 0, 1, 0, 0, 0, 0, 0, 0);
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      if (is_fifo) begin
        for (int i = 1; i < 8; i++) begin
          // Enqueue a distinct value in each usable slot.
          send_cycle(1, 0, 1, 1, 0, 0, 0, 0, i);
        end
        send_cycle(1, 0, 0, 0, 1, 0, 0, 0, 0);
        repeat (7) begin
          // Drain entries in arrival order.
          send_cycle(1, 0, 1, 0, 1, 0, 0, 0, 0);
        end
        send_cycle(1, 0, 1, 1, 0, 0, 0, 0, 42);
        send_cycle(1, 1, 1, 1, 0, 0, 0, 0, 99);
      end else begin
        send_cycle(1, 0, 1, 1, 0, 0, 0, '1, {8{8'hA5}});
        send_cycle(1, 0, 1, 1, 0, is_dual ? 0 : 1023, 1023, '1, {8{8'h3C}});
        send_cycle(1, 0, 1, 0, 0, 1023, 1023, 0, 0);
        send_cycle(1, 0, 1, 1, 0, 1023, 1023, '1, {8{8'hA5}});
        send_cycle(1, 0, 1, 0, 0, 1023, 1023, 0, 0);
        send_cycle(1, 0, 1, 1, 0, 0, 0, 1, {8{8'h3C}});
        send_cycle(1, 0, 1, 0, 0, 0, 0, 0, 0);
        send_cycle(1, 0, 1, 1, 0, 0, 0, 0, 0);
        send_cycle(1, 0, 1, 0, 0, 0, 0, 0, 0);
        send_cycle(1, 0, 1, 0, 0, 1023, 1023, 0, 0);
      end
    endtask
  endclass

  // The driver owns the memory inputs throughout a clock period.
  class memory_driver extends uvm_driver #(memory_command);
    `uvm_component_utils(memory_driver)

    // Interface supplied by the active agent.
    virtual pu_riscv_ram_1r1w_generic_if vif;

    function new(input string name,  // Name used by the UVM factory.
                 input uvm_component parent);  // Parent in the component hierarchy.
      super.new(name, parent);
    endfunction

    // Acknowledge only after the monitor has sampled the response.
    task run_phase(uvm_phase phase);  // Scheduled UVM phase.
      // One transfer is outstanding at any time.
      memory_command request;
      forever begin
        seq_item_port.get_next_item(request);
        vif.rst_n      = request.rst_n;
        vif.clear      = request.clear;
        vif.enable     = request.enable;
        vif.push       = request.push;
        vif.pop        = request.pop;
        vif.read_addr  = request.read_addr;
        vif.write_addr = request.write_addr;
        vif.strobes    = request.strobes;
        vif.payload    = request.payload;
        #5;
        vif.clk = 1;
        #5;
        vif.clk = 0;
        seq_item_port.item_done();
      end
    endtask
  endclass

  // The passive monitor observes pins and never reads the sequence item.
  class memory_monitor extends uvm_monitor;
    `uvm_component_utils(memory_monitor)

    // Local DUT connection and output port.
    virtual pu_riscv_ram_1r1w_generic_if vif;
    uvm_analysis_port #(memory_sample) samples;
    // Count observed rising edges.
    int unsigned observed;

    function new(input string name,  // Name used by the UVM factory.
                 input uvm_component parent);  // Parent in the component hierarchy.
      super.new(name, parent);
      samples = new("samples", this);
    endfunction

    // Capture inputs on the edge and responses after nonblocking assignments.
    task run_phase(uvm_phase phase);  // Scheduled UVM phase.
      // Publish a fresh snapshot on each clock.
      memory_sample item;
      forever begin
        @(posedge vif.clk);
        item = memory_sample::type_id::create("item");
        observed++;
        item.sample_id  = observed;
        item.rst_n      = vif.rst_n;
        item.clear      = vif.clear;
        item.enable     = vif.enable;
        item.push       = vif.push;
        item.pop        = vif.pop;
        item.read_addr  = vif.read_addr;
        item.write_addr = vif.write_addr;
        item.strobes    = vif.strobes;
        item.payload    = vif.payload;
        #1;
        item.response = vif.response;
        item.flags    = vif.flags;
        samples.write(item);
      end
    endtask
  endclass

  // Derive expected outputs from sampled requests without consulting DUT state.
  class memory_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(memory_scoreboard)

    // One consumer receives all observations synchronously.
    uvm_analysis_imp #(memory_sample, memory_scoreboard) sink;
    // Track accepted edges and checked data responses independently.
    int unsigned checked;
    int unsigned target_count;
    int unsigned words;
    // Local memory contract.
    bit is_fifo;
    bit forward_data;
    bit [63:0] word_mask;
    // RAM reference words are compared after a full initialization.
    bit [63:0] reference[0:1023];
    bit written[0:1023];
    // FIFO model stores accepted payloads in arrival order.
    bit [63:0] pending[$];

    function new(input string name,  // Name used by the UVM factory.
                 input uvm_component parent);  // Parent in the component hierarchy.
      super.new(name, parent);
      sink = new("sink", this);
    endfunction

    // Reject unknowns and mismatches before counting the response.
    function void check_data(input memory_sample item,  // Observation from the memory monitor.
                             input bit [63:0] expected);  // Reference payload after masking.
      if (item.response !== (expected & word_mask)) begin
        `uvm_fatal("VALUE", $sformatf("Edge %0d observed %h expected %h", item.sample_id, item.response,
                                      expected & word_mask))
      end
      words++;
    endfunction

    // Check flag transitions, suppressed pops, FIFO order and flush priority.
    function void check_fifo(input memory_sample item);  // Observation from the memory monitor.
      if (!item.rst_n || item.clear) begin
        pending.delete();
      end else if (item.enable) begin
        if (item.pop) begin
          if (!pending.size()) begin
            `uvm_fatal("UNDERFLOW", "Read request on empty model")
          end
          void'(pending.pop_front());
        end
        if (item.push) begin
          pending.push_back(item.payload);
        end
      end
      // Occupancy determines the boundary flags.
      if (item.flags[3:2] !== {pending.size() == 0, pending.size() == 7}) begin
        `uvm_fatal("FLAGS", "Empty or full flag disagrees with queue occupancy")
      end
      if ((!item.rst_n || item.clear) && item.flags[1:0] !== 2'b10) begin
        `uvm_fatal("CLEAR", "Unexpected reset watermarks")
      end
      if (pending.size() == 7 && item.flags[1:0] !== 2'b01) begin
        `uvm_fatal("FULL", "Unexpected full watermarks")
      end
      if (pending.size() > 0) begin
        check_data(item, pending[0]);
      end
    endfunction

    // Only the dual-port wrapper forwards data on same-address writes.
    function void check_ram(input memory_sample item);  // Observation from the memory monitor.
      bit collision;
      collision = item.push && forward_data && item.write_addr == item.read_addr;
      if (!collision && written[item.read_addr]) begin
        check_data(item, reference[item.read_addr]);
      end
      if (item.push) begin
        for (int i = 0; i < 8; i++) begin
          if (item.strobes[i]) begin
            reference[item.write_addr][8*i+:8] = item.payload[8*i+:8];
          end
        end
        written[item.write_addr] = 1;
        if (collision) begin
          check_data(item, reference[item.read_addr]);
        end
      end
    endfunction

    // Consume every registered transaction exactly once and in issue order.
    function void write(input memory_sample item);  // Observation from the memory monitor.
      if (item.sample_id != checked + 1 || checked >= target_count) begin
        `uvm_fatal("ORDER", $sformatf("Sample %0d after %0d", item.sample_id, checked))
      end
      if (is_fifo) begin
        check_fifo(item);
      end else if (item.rst_n) begin
        check_ram(item);
      end
      checked++;
    endfunction

    // Require full drain and actual response coverage before reporting success.
    function void check_phase(uvm_phase phase);  // Scheduled UVM phase.
      super.check_phase(phase);
      if (target_count == 0 || checked != target_count || words == 0 || pending.size() != 0) begin
        `uvm_error("DRAIN", $sformatf("Checked %0d of %0d samples, %0d words", checked, target_count, words))
      end
    endfunction
  endclass

  // A passive agent subscribes to the same interface without starting a run.
  class memory_agent extends uvm_agent;
    `uvm_component_utils(memory_agent)

    // The harness publishes exactly one interface at this component path.
    virtual pu_riscv_ram_1r1w_generic_if vif;
    // Both agent modes collect observations.
    memory_monitor monitor;
    // Only the active mode owns a sequencer and driver.
    uvm_sequencer #(memory_command) sequencer;
    memory_driver driver;

    function new(input string name,  // Component name in the factory.
                 input uvm_component parent);  // Owning environment.
      super.new(name, parent);
    endfunction

    // Construct the sequencer, driver and monitor and supply the virtual interface.
    function void build_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      super.build_phase(phase);
      if (!uvm_config_db#(virtual pu_riscv_ram_1r1w_generic_if)::get(this, "", "memory_vif", vif)) begin
        `uvm_fatal("CONFIG", "Missing component interface")
      end
      monitor     = memory_monitor::type_id::create("monitor", this);
      monitor.vif = vif;
      if (get_is_active() == UVM_ACTIVE) begin
        sequencer  = uvm_sequencer#(memory_command)::type_id::create("sequencer", this);
        driver     = memory_driver::type_id::create("driver", this);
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
  class memory_environment extends uvm_env;
    `uvm_component_utils(memory_environment)

    // One active agent and one scoreboard serve the selected component.
    memory_agent agent;
    memory_scoreboard scoreboard;

    function new(input string name,  // Component name in the factory.
                 input uvm_component parent);  // Owning test.
      super.new(name, parent);
    endfunction

    // Create the active agent and its independent scoreboard.
    function void build_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      super.build_phase(phase);
      agent      = memory_agent::type_id::create("agent", this);
      scoreboard = memory_scoreboard::type_id::create("scoreboard", this);
    endfunction

    // Subscribe the scoreboard to monitor observations.
    function void connect_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      super.connect_phase(phase);
      scoreboard.target_count = agent.vif.target_count;
      scoreboard.is_fifo      = agent.vif.is_fifo;
      scoreboard.forward_data = agent.vif.forward_data;
      scoreboard.word_mask    = agent.vif.word_mask;
      agent.monitor.samples.connect(scoreboard.sink);
    endfunction
  endclass

  // Bound the run with a phase objection and check the final UVM report counts.
  class pu_riscv_ram_1r1w_generic_test extends uvm_test;
    `uvm_component_utils(pu_riscv_ram_1r1w_generic_test)

    // Unit-specific signal binding is provided by the elaborated harness.
    memory_environment environment;

    function new(input string name,  // Component name in the factory.
                 input uvm_component parent);  // UVM test parent.
      super.new(name, parent);
    endfunction

    // Create a fresh environment for this test.
    function void build_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      super.build_phase(phase);
      environment = memory_environment::type_id::create("environment", this);
    endfunction

    // Hold the objection until the directed sequence drains.
    task run_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      // Completion of this sequence implies that the driver drained its request.
      memory_sequence scenario;
      phase.raise_objection(this);
      if (environment.agent.get_is_active() != UVM_ACTIVE) begin
        `uvm_fatal("AGENT", "Directed tests require an active agent")
      end
      scenario         = memory_sequence::type_id::create("scenario");
      scenario.is_fifo = environment.agent.vif.is_fifo;
      scenario.is_dual = environment.agent.vif.is_dual;
      scenario.start(environment.agent.sequencer);
      phase.drop_objection(this);
    endtask

    // Publish success only when the report server records no failures.
    function void report_phase(uvm_phase phase);  // Current phase supplied by the UVM scheduler.
      // Any UVM failure suppresses the build system's success marker.
      uvm_report_server reports;
      super.report_phase(phase);
      reports = uvm_report_server::get_server();
      if (environment.scoreboard.checked > 0 && environment.scoreboard.checked == environment.scoreboard.target_count &&
          reports.get_severity_count(
          UVM_ERROR
        ) == 0 && reports.get_severity_count(
          UVM_FATAL
        ) == 0) begin
        $display("UVM MEMORY %s checks=%0d", environment.agent.vif.memory_name, environment.scoreboard.checked);
        $display("* PASSED 1");
      end
    endfunction
  endclass
endpackage
