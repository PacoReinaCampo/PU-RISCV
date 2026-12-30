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
//              PU-RISCV CPU                                                  //
//              Sv32 and Sv39 page table walk checks                          //
//              UVM verification                                              //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps
`include "uvm_macros.svh"

// The monitor sees only the physical pins and the free-running clock.
interface pu_riscv_page_walk_pins #(
  // Size the driven and observed vectors independently.
  parameter int DRIVE_BITS  = 1,
  parameter int SAMPLE_BITS = 1
) (
  input logic clk  // Reference clock for drive and sample timing.
);  // Sample DUT outputs at the rising edge.
  // Keep the driven and observed vectors separate.
  logic [ DRIVE_BITS-1:0] drive;
  wire  [SAMPLE_BITS-1:0] observed;  // Pin values captured independently of the predicted response.
endinterface

// Run the directed protocol replay through a private, component-local UVM environment.
module pu_riscv_page_walk_unit_testbench #(
  // Set the processor word width in bits.
  parameter integer XLEN = 32
);
  import uvm_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Byte address of the root page table entry for this address width.
  localparam [31:0] ROOT_PTE = XLEN == 32 ? 32'h1410 : 32'h1008;
  // Physical address expected from the root translation.
  localparam [31:0] ROOT_TRANSLATION = XLEN == 32 ? 32'h80234567 : 32'h81234567;
  // Expected completion code for a successful address translation.
  localparam [2:0] TRANSLATED = 3'b100;
  localparam [2:0] PAGE_FAULT = 3'b010;  // Expected response for a page translation fault.
  localparam [2:0] ACCESS_ERROR = 3'b001;
  localparam int REQUIRED = 24;  // Expected number of completed requests before draining the scoreboard.

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Input and output bundles use disjoint storage to preserve monitor independence.
  typedef struct packed {
    // Pack the signal values for one monitored clock cycle.
    logic rstn;
    logic clear;
    logic fence;
    logic [XLEN+4:0] vm_context;
    logic [1:0] privilege;
    logic [1:0] request;
    logic [2*XLEN+4:0] payload;
    logic denied;
    logic grant;
    logic done;
    logic bus_error;
    logic [XLEN-1:0] pte;
  } drive_t;

  typedef struct packed {
    // Pack the signal values for one monitored clock cycle.
    logic [1:0] valid;
    logic [1:0] fault;
    logic [1:0] access_error;
    logic [1:0] read_request;
    logic [1:0][XLEN-1:0] pointer;
    logic [1:0][XLEN-1:0] physical;
    logic [1:0][2*XLEN+4:0] returned;
  } sample_t;

  // Expose the local pin interface through the UVM configuration database.
  typedef virtual pu_riscv_page_walk_pins #($bits(drive_t), $bits(sample_t)) pins_t;

  //////////////////////////////////////////////////////////////////////////////
  // Classes
  //////////////////////////////////////////////////////////////////////////////
  // The driver receives only pin stimulus, never reference values.
  class pu_riscv_page_walk_item extends uvm_sequence_item;
    `uvm_object_utils(pu_riscv_page_walk_item)
    // Carry only the physical drive vector.
    drive_t stimulus;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Construct the UVM object using its factory name.
    function new(string name = "item");  // Instance name registered with UVM.
      super.new(name);
    endfunction
  endclass

  // Predictions and monitor snapshots are separate objects in cycle order.
  class pu_riscv_page_walk_record extends uvm_object;
    `uvm_object_utils(pu_riscv_page_walk_record)
    // Keep the inputs, expected output mask and cycle index together.
    drive_t inputs;
    sample_t values;
    sample_t mask;
    int unsigned cycle_id;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Construct the UVM object using its factory name.
    function new(string name = "record");  // Instance name registered with UVM.
      super.new(name);
    endfunction
  endclass

  // Translate directed cases into cycle transactions and independently masked pin checks.
  class pu_riscv_page_walk_sequence extends uvm_sequence #(pu_riscv_page_walk_item);
    `uvm_object_utils(pu_riscv_page_walk_sequence)
    // Publish a reference for each generated cycle.
    uvm_tlm_analysis_fifo #(pu_riscv_page_walk_record) predictions;
    // Update individual pins and pack only complete cycles to avoid partial
    // writes to packed class properties changing adjacent pins in XSim.
    logic stimulus_rstn;
    logic stimulus_clear;
    logic stimulus_fence;
    logic [XLEN+4:0] stimulus_vm_context;
    logic [1:0] stimulus_privilege;
    logic [1:0] stimulus_request;
    logic [2*XLEN+4:0] stimulus_payload;
    logic stimulus_denied;
    logic stimulus_grant;
    logic stimulus_done;
    logic stimulus_bus_error;
    logic [XLEN-1:0] stimulus_pte;

    logic [1:0] reference_data_valid;  // Expected pin values for the current replay cycle.
    logic [1:0] reference_data_fault;
    logic [1:0] reference_data_access_error;
    logic [1:0] reference_data_read_request;
    logic [1:0][XLEN-1:0] reference_data_pointer;
    logic [1:0][XLEN-1:0] reference_data_physical;
    logic [1:0][2*XLEN+4:0] reference_data_returned;

    logic [1:0] compare_mask_valid;  // Mask only fields that are meaningful for this response.
    logic [1:0] compare_mask_fault;
    logic [1:0] compare_mask_access_error;
    logic [1:0] compare_mask_read_request;
    logic [1:0][XLEN-1:0] compare_mask_pointer;
    logic [1:0][XLEN-1:0] compare_mask_physical;
    logic [1:0][2*XLEN+4:0] compare_mask_returned;
    int unsigned issued;  // Track the number of requests issued by the sequence.
    logic fetch;
    logic [2*XLEN+4:0] original;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Construct the UVM object using its factory name.
    function new(string name = "directed");  // Instance name registered with UVM.
      super.new(name);
    endfunction

    // Clear the next expectation without disturbing held input values.
    function void clear_prediction();
      {reference_data_valid, reference_data_fault, reference_data_access_error, reference_data_read_request,
       reference_data_pointer, reference_data_physical, reference_data_returned} = '0;
      {compare_mask_valid, compare_mask_fault, compare_mask_access_error, compare_mask_read_request,
       compare_mask_pointer, compare_mask_physical, compare_mask_returned} = '0;
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Publish the expected response before the driver can launch its input vector.
    task tick();
      pu_riscv_page_walk_item   stimulus_item;
      pu_riscv_page_walk_record prediction;
      stimulus_item = pu_riscv_page_walk_item::type_id::create("stimulus_item");
      prediction    = pu_riscv_page_walk_record::type_id::create("prediction");
      start_item(stimulus_item);
      issued++;
      prediction.cycle_id = issued;
      prediction.inputs = {
        stimulus_rstn,
        stimulus_clear,
        stimulus_fence,
        stimulus_vm_context,
        stimulus_privilege,
        stimulus_request,
        stimulus_payload,
        stimulus_denied,
        stimulus_grant,
        stimulus_done,
        stimulus_bus_error,
        stimulus_pte
      };
      prediction.values = {
        reference_data_valid,
        reference_data_fault,
        reference_data_access_error,
        reference_data_read_request,
        reference_data_pointer,
        reference_data_physical,
        reference_data_returned
      };
      prediction.mask = {
        compare_mask_valid,
        compare_mask_fault,
        compare_mask_access_error,
        compare_mask_read_request,
        compare_mask_pointer,
        compare_mask_physical,
        compare_mask_returned
      };
      predictions.write(prediction);
      stimulus_item.stimulus = prediction.inputs;
      finish_item(stimulus_item);
      clear_prediction();
    endtask

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Check both channels, even when only one path is selected.
    function void expect_idle();
      compare_mask_valid        = '1;
      compare_mask_fault        = '1;
      compare_mask_access_error = '1;
      compare_mask_read_request = '1;
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Invalidate any previous translation before issuing an independent case.
    task start_walk(input logic instruction_path,  // Instruction path selector.
                    input logic [1:0] mode,  // Effective access privilege.
                    input logic [4:0] controls,  // Page permission overrides.
                    input logic store  // Store operation.
                      );
      stimulus_fence = 1;
      expect_idle();
      tick();
      stimulus_fence      = 0;
      fetch               = instruction_path;
      stimulus_privilege  = mode;
      stimulus_vm_context = {1'b1, {(XLEN - 2) {1'b0}}, 1'b1, controls};
      original            = {XLEN'(32'h41234567), 4'b1010, store, XLEN'(32'h12345678)};
      stimulus_payload    = original;
      stimulus_request    = fetch ? 2'b10 : 2'b01;
    endtask

    // Discard the original input to verify the retained request data.
    task accept_walk();
      expect_idle();
      tick();
      stimulus_request = 0;
      stimulus_payload = 0;
    endtask

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Require a PTE request at the address computed from the fixed virtual page.
    function void check_read(input logic [31:0] expected);  // Reference value for the sampled read.
      expect_idle();
      reference_data_read_request   = fetch ? 2'b10 : 2'b01;
      reference_data_pointer[fetch] = XLEN'(expected);
      compare_mask_pointer[fetch]   = '1;
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Apply grant and response stalls independently.
    task respond(input logic [31:0] expected,  // Expected PTE address.
                 input logic [31:0] entry,  // Returned PTE contents.
                 input logic failed  // Memory error indicator.
                   );
      check_read(expected);
      tick();
      check_read(expected);
      stimulus_grant = 1;
      tick();
      stimulus_grant = 0;
      expect_idle();
      tick();
      expect_idle();
      stimulus_pte       = XLEN'(entry);
      stimulus_done      = !failed;
      stimulus_bus_error = failed;
      tick();
      stimulus_done      = 0;
      stimulus_bus_error = 0;
      stimulus_pte       = 0;
    endtask

    // Match the original payload, status and translated address and reject duplicates.
    task expect_result(input logic [2:0] outcome,  // Expected completion flags.
                       input logic [31:0] expected  // Translated physical address.
                         );
      expect_idle();
      {reference_data_valid[fetch], reference_data_fault[fetch], reference_data_access_error[fetch]} = outcome;
      reference_data_returned[fetch]                                                                 = original;
      compare_mask_returned[fetch]                                                                   = '1;
      if (outcome == TRANSLATED) begin
        reference_data_physical[fetch] = XLEN'(expected);
        compare_mask_physical[fetch]   = '1;
      end
      tick();
      stimulus_request = 0;
      expect_idle();
      tick();
    endtask

    // All vectors are deterministic. Do not initialize predictor state from DUT outputs.
    virtual task body();
      {stimulus_rstn, stimulus_clear, stimulus_fence, stimulus_vm_context, stimulus_privilege, stimulus_request,
       stimulus_payload, stimulus_denied, stimulus_grant, stimulus_done, stimulus_bus_error, stimulus_pte} = '0;
      clear_prediction();
      tick();
      stimulus_rstn = 1;

      // Traverse all levels to a 4 KiB leaf.
      start_walk(0, 1, 0, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h801, 0);
      if (XLEN == 32) begin
        respond(32'h28d0, 32'h08d15843, 0);
      end else begin
        respond(32'h2048, 32'hc01, 0);
        respond(32'h31a0, 32'h08d15843, 0);
      end
      expect_result(TRANSLATED, 32'h23456567);

      // Check an intermediate Sv39 superpage or the matching Sv32 root leaf.
      start_walk(0, 1, 0, 0);
      accept_walk();
      if (XLEN == 64) begin
        respond(ROOT_PTE, 32'h801, 0);
        respond(32'h2048, 32'h20000043, 0);
        expect_result(TRANSLATED, 32'h80034567);
      end else begin
        respond(ROOT_PTE, 32'h20000043, 0);
        expect_result(TRANSLATED, ROOT_TRANSLATION);
      end

      // Aligned superpage.
      start_walk(0, 1, 5'b00000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000043, 0);
      expect_result(TRANSLATED, ROOT_TRANSLATION);

      // Misaligned superpage.
      start_walk(0, 1, 5'b00000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000443, 0);
      expect_result(PAGE_FAULT, 0);

      // Accessed bit clear.
      start_walk(0, 1, 5'b00000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000003, 0);
      expect_result(PAGE_FAULT, 0);

      // Write with dirty bit clear.
      start_walk(0, 1, 5'b00000, 1);
      accept_walk();
      respond(ROOT_PTE, 32'h20000047, 0);
      expect_result(PAGE_FAULT, 0);

      // Write with A and D set.
      start_walk(0, 1, 5'b00000, 1);
      accept_walk();
      respond(ROOT_PTE, 32'h200000c7, 0);
      expect_result(TRANSLATED, ROOT_TRANSLATION);

      // Read of execute-only page without MXR.
      start_walk(0, 1, 5'b00000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000049, 0);
      expect_result(PAGE_FAULT, 0);

      // Read of execute-only page with MXR.
      start_walk(0, 1, 5'b00001, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000049, 0);
      expect_result(TRANSLATED, ROOT_TRANSLATION);

      // Supervisor reading user memory with SUM clear.
      start_walk(0, 1, 5'b00000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000053, 0);
      expect_result(PAGE_FAULT, 0);

      // Supervisor reading user memory with SUM set.
      start_walk(0, 1, 5'b00010, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000053, 0);
      expect_result(TRANSLATED, ROOT_TRANSLATION);

      // Supervisor cannot execute user memory even with SUM.
      start_walk(1, 1, 5'b00010, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000059, 0);
      expect_result(PAGE_FAULT, 0);

      // User cannot read supervisor memory.
      start_walk(0, 0, 5'b00000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000043, 0);
      expect_result(PAGE_FAULT, 0);

      // User instruction fetch.
      start_walk(1, 0, 5'b00000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000059, 0);
      expect_result(TRANSLATED, ROOT_TRANSLATION);

      // Read permission alone does not permit instruction fetch.
      start_walk(1, 1, 5'b00000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000043, 0);
      expect_result(PAGE_FAULT, 0);

      // MPRV with MPP=S translates M-mode loads.
      start_walk(0, 3, 5'b10100, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000043, 0);
      expect_result(TRANSLATED, ROOT_TRANSLATION);

      // MPRV with MPP=U enforces U permission.
      start_walk(0, 3, 5'b10000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000043, 0);
      expect_result(PAGE_FAULT, 0);

      // MPRV never affects instruction fetch.
      start_walk(1, 3, 5'b10000, 0);
      expect_result(TRANSLATED, 32'h41234567);

      // M-mode ignores translation without MPRV.
      start_walk(0, 3, 5'b00000, 0);
      expect_result(TRANSLATED, 32'h41234567);

      // Reserved write-only PTE.
      start_walk(0, 1, 5'b00000, 1);
      accept_walk();
      respond(ROOT_PTE, 32'h200000c5, 0);
      expect_result(PAGE_FAULT, 0);

      // Invalid PTE.
      start_walk(0, 1, 5'b00000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h20000000, 0);
      expect_result(PAGE_FAULT, 0);

      // PMP or PMA denied the root PTE read.
      start_walk(0, 1, 5'b00000, 0);
      accept_walk();
      check_read(ROOT_PTE);
      stimulus_denied = 1;
      tick();
      stimulus_denied = 0;
      expect_result(ACCESS_ERROR, 0);

      // Instruction PTE read denied by protection checks.
      start_walk(1, 1, 5'b00000, 0);
      accept_walk();
      check_read(ROOT_PTE);
      stimulus_denied = 1;
      tick();
      stimulus_denied = 0;
      expect_result(ACCESS_ERROR, 0);

      // Bus fault after PTE grant.
      start_walk(0, 1, 5'b00000, 0);
      accept_walk();
      respond(ROOT_PTE, 32'h00000000, 1);
      expect_result(ACCESS_ERROR, 0);
    endtask
  endclass

  // Apply new inputs only while the clock is low and acknowledge after the sample edge.
  class pu_riscv_page_walk_driver extends uvm_driver #(pu_riscv_page_walk_item);
    `uvm_component_utils(pu_riscv_page_walk_driver)
    // Drive the virtual interface obtained during build.
    pins_t vif;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Construct the UVM object using its factory name.
    function new(input string name,  // Factory instance name.
                 input uvm_component parent  // Hierarchy owner.
                   );
      super.new(name, parent);
    endfunction

    // Resolve component bindings during the UVM build phase.
    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(pins_t)::get(this, "", "pins", vif)) begin
        `uvm_fatal("CONFIG", "Missing driver interface")
      end
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Execute the component throughout the UVM run phase.
    virtual task run_phase(uvm_phase phase);
      pu_riscv_page_walk_item transfer;
      forever begin
        seq_item_port.get_next_item(transfer);
        vif.drive = transfer.stimulus;
        @(negedge vif.clk);
        seq_item_port.item_done();
      end
    endtask
  endclass

  // Sample every active edge, including reset, idle, wait cycles and response drain.
  class pu_riscv_page_walk_monitor extends uvm_monitor;
    `uvm_component_utils(pu_riscv_page_walk_monitor)
    // Publish sampled pin data through the analysis port.
    uvm_analysis_port #(pu_riscv_page_walk_record) observations;
    pins_t vif;
    int unsigned observed_cycles;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Construct the UVM object using its factory name.
    function new(input string name,  // Factory instance name.
                 input uvm_component parent  // Hierarchy owner.
                   );
      super.new(name, parent);
      observations = new("observations", this);
    endfunction

    // Resolve component bindings during the UVM build phase.
    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      if (!uvm_config_db#(pins_t)::get(this, "", "pins", vif)) begin
        `uvm_fatal("CONFIG", "Missing monitor interface")
      end
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Execute the component throughout the UVM run phase.
    virtual task run_phase(uvm_phase phase);
      pu_riscv_page_walk_record snapshot;
      forever begin
        @(posedge vif.clk);

        snapshot = pu_riscv_page_walk_record::type_id::create("snapshot");
        observed_cycles++;
        snapshot.cycle_id = observed_cycles;
        snapshot.inputs   = vif.drive;
        snapshot.values   = vif.observed;
        observations.write(snapshot);
      end
    endtask
  endclass

  // Consume each prediction once. A missing, extra or reordered cycle cannot pass.
  class pu_riscv_page_walk_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(pu_riscv_page_walk_scoreboard)
    // Compare observed cycles against the predicted transaction stream.
    uvm_analysis_imp #(pu_riscv_page_walk_record, pu_riscv_page_walk_scoreboard) observed;
    uvm_tlm_analysis_fifo #(pu_riscv_page_walk_record) predictions;
    int unsigned checked_cycles;
    int unsigned completed;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Construct the UVM object using its factory name.
    function new(input string name,  // Factory instance name.
                 input uvm_component parent  // Hierarchy owner.
                   );
      super.new(name, parent);
      observed    = new("observed", this);
      predictions = new("predictions", this);
    endfunction

    // Consume the next expected cycle and compare the selected outputs.
    virtual function void write(pu_riscv_page_walk_record snap);
      pu_riscv_page_walk_record prediction;
      if (!predictions.try_get(prediction)) begin
        `uvm_fatal("EXTRA", "Unexpected pin sample")
        return;
      end
      checked_cycles++;
      if (prediction.cycle_id != snap.cycle_id || snap.inputs !== prediction.inputs || $isunknown(snap.inputs)) begin
        `uvm_fatal("REPLAY", $sformatf("Input mismatch on cycle %0d", snap.cycle_id))
      end
      // A response, a page fault or an access error completes one walk.
      if (|{snap.values.valid, snap.values.fault, snap.values.access_error}) begin
        completed++;
      end
      if ((snap.values & prediction.mask) !== (prediction.values & prediction.mask)) begin
        `uvm_fatal("PINS", $sformatf("Cycle %0d observed=%h expected=%h mask=%h", snap.cycle_id, snap.values,
                                     prediction.values, prediction.mask))
      end
    endfunction
  endclass

  // A passive agent contains no sequencer or pin driver.
  class pu_riscv_page_walk_agent extends uvm_agent;
    `uvm_component_utils(pu_riscv_page_walk_agent)
    // Keep the driver and sequencer optional in passive mode.
    pu_riscv_page_walk_driver driver;
    pu_riscv_page_walk_monitor observer;
    uvm_sequencer #(pu_riscv_page_walk_item) sequencer;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Construct the UVM object using its factory name.
    function new(input string name,  // Factory instance name.
                 input uvm_component parent  // Hierarchy owner.
                   );
      super.new(name, parent);
    endfunction

    // Resolve component bindings during the UVM build phase.
    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      observer = pu_riscv_page_walk_monitor::type_id::create("observer", this);
      if (get_is_active() == UVM_ACTIVE) begin
        driver    = pu_riscv_page_walk_driver::type_id::create("driver", this);
        sequencer = uvm_sequencer#(pu_riscv_page_walk_item)::type_id::create("sequencer", this);
      end
    endfunction

    // Connect the transaction paths after building the child components.
    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      if (get_is_active() == UVM_ACTIVE) begin
        driver.seq_item_port.connect(sequencer.seq_item_export);
      end
    endfunction
  endclass

  // Route the monitor's analysis stream directly into the scoreboard.
  class pu_riscv_page_walk_env extends uvm_env;
    `uvm_component_utils(pu_riscv_page_walk_env)
    // Connect the local agent to its scoreboard.
    pu_riscv_page_walk_agent agent;
    pu_riscv_page_walk_scoreboard scoreboard;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Construct the UVM object using its factory name.
    function new(input string name,  // Factory instance name.
                 input uvm_component parent  // Hierarchy owner.
                   );
      super.new(name, parent);
    endfunction

    // Resolve component bindings during the UVM build phase.
    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      agent      = pu_riscv_page_walk_agent::type_id::create("agent", this);
      scoreboard = pu_riscv_page_walk_scoreboard::type_id::create("scoreboard", this);
    endfunction

    // Connect the transaction paths after building the child components.
    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      agent.observer.observations.connect(scoreboard.observed);
    endfunction
  endclass

  // Hold the objection until all accepted observations have been compared.
  class pu_riscv_page_walk_test extends uvm_test;
    `uvm_component_utils(pu_riscv_page_walk_test)
    // Own the component environment for this test.
    pu_riscv_page_walk_env env;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Construct the UVM object using its factory name.
    function new(input string name,  // Factory instance name.
                 input uvm_component parent  // Hierarchy owner.
                   );
      super.new(name, parent);
    endfunction

    // Resolve component bindings during the UVM build phase.
    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      env = pu_riscv_page_walk_env::type_id::create("env", this);
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Execute the component throughout the UVM run phase.
    virtual task run_phase(uvm_phase phase);
      pu_riscv_page_walk_sequence directed;
      phase.raise_objection(this);
      directed             = pu_riscv_page_walk_sequence::type_id::create("directed");
      directed.predictions = env.scoreboard.predictions;

      directed.start(env.agent.sequencer);
      if (!env.scoreboard.predictions.is_empty() || env.scoreboard.checked_cycles != directed.issued ||
          env.scoreboard.completed != REQUIRED || directed.issued == 0) begin
        `uvm_fatal("DRAIN", $sformatf("Checked %0d of %0d cycles, completed %0d of %0d cases",
                                      env.scoreboard.checked_cycles, directed.issued, env.scoreboard.completed,
                                      REQUIRED))
      end
      phase.drop_objection(this);
    endtask

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Report the final comparison count after traffic has stopped.
    virtual function void report_phase(uvm_phase phase);
      uvm_report_server reports;
      super.report_phase(phase);
      reports = uvm_report_server::get_server();
      if (reports.get_severity_count(
          UVM_ERROR
        ) == 0 && reports.get_severity_count(
          UVM_FATAL
        ) == 0 && env.scoreboard.completed == REQUIRED) begin
        $display("UVM pu_riscv_page_walk XLEN=%0d checks=%0d", XLEN, env.scoreboard.completed);
        $display("* PASSED 1");
      end
    endfunction
  endclass

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Clock both the pin interface and the monitored device.
  logic         clk = 1'b0;
  wire drive_t  inputs;
  wire sample_t outputs;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Match each interface vector to the packed transaction width.
  pu_riscv_page_walk_pins #(
    .DRIVE_BITS ($bits(drive_t)),
    .SAMPLE_BITS($bits(sample_t))
  ) u_pins (
    .clk(clk)
  );
  assign inputs          = u_pins.drive;
  assign u_pins.observed = outputs;

  // Instantiate the data and instruction paths independently.
  // Issue one request at a time to the independent instruction and data walkers.
  for (genvar path = 0; path < 2; path = path + 1) begin : gen_walker
    // Select the request channel using the generate index.
    pu_riscv_page_walk #(
      .XLEN       (XLEN),
      .PLEN       (XLEN),
      .INSTRUCTION(path)
    ) u_dut (
      .clk_i         (clk),
      .rst_ni        (inputs.rstn),
      .clear_i       (inputs.clear),
      .fence_i       (inputs.fence),
      .context_i     (inputs.vm_context),
      .privilege_i   (inputs.privilege),
      .request_i     (inputs.request[path]),
      .payload_i     (inputs.payload),
      .valid_o       (outputs.valid[path]),
      .payload_o     (outputs.returned[path]),
      .address_o     (outputs.physical[path]),
      .fault_o       (outputs.fault[path]),
      .access_error_o(outputs.access_error[path]),
      .denied_i      (inputs.denied),
      .read_o        (outputs.read_request[path]),
      .pointer_o     (outputs.pointer[path]),
      .grant_i       (inputs.grant),
      .done_i        (inputs.done),
      .error_i       (inputs.bus_error),
      .entry_i       (inputs.pte)
    );
  end

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // The independent clock continues even if a driver or sequence blocks.
  always begin : p_clock
    #5 clk = ~clk;
  end

  // Start one registered test with a typed binding for its agent.
  initial begin : p_run
    if (XLEN != 32 && XLEN != 64) begin
      $fatal(1, "Unsupported XLEN");
    end
    uvm_config_db#(pins_t)::set(null, "uvm_test_top.env.agent.*", "pins", u_pins);
    run_test("pu_riscv_page_walk_test");
  end

  // Detect incomplete handshakes independently of the UVM objection count.
  initial begin : p_watchdog
    #100000;
    `uvm_fatal("TIMEOUT", "Protocol replay timed out")
  end
endmodule
