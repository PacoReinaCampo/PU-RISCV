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
//              Single and half precision operand checks                      //
//              UVM verification                                              //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors


////////////////////////////////////////////////////////////////////////////////
// Classes
////////////////////////////////////////////////////////////////////////////////
// The driver receives only pin stimulus, never reference values.
class pu_riscv_pfpu32_item extends uvm_sequence_item;
  `uvm_object_utils(pu_riscv_pfpu32_item)
  // Carry only the physical drive vector.
  drive_t stimulus;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(string name = "item");  // Instance name registered with UVM.
    super.new(name);
  endfunction
endclass

// Predictions and monitor snapshots are separate objects in cycle order.
class pu_riscv_pfpu32_record extends uvm_object;
  `uvm_object_utils(pu_riscv_pfpu32_record)
  // Keep the inputs, expected output mask and cycle index together.
  drive_t inputs;
  sample_t values;
  sample_t mask;
  int unsigned cycle_id;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(string name = "record");  // Instance name registered with UVM.
    super.new(name);
  endfunction
endclass

// Translate directed cases into cycle transactions and independently masked pin checks.
class pu_riscv_pfpu32_sequence extends uvm_sequence #(pu_riscv_pfpu32_item);
  `uvm_object_utils(pu_riscv_pfpu32_sequence)
  // Publish a reference for each generated cycle.
  uvm_tlm_analysis_fifo #(pu_riscv_pfpu32_record) predictions;
  // Update individual pins and pack only complete cycles to avoid partial
  // writes to packed class properties changing adjacent pins in XSim.
  logic [63:0] stimulus_a;
  logic [63:0] stimulus_b;
  logic [63:0] stimulus_c;
  logic [1:0] stimulus_source_fmt;
  logic [1:0] stimulus_fmt;

  logic [63:0] reference_data_unboxed_a;  // Expected pin values for the current replay cycle.
  logic [63:0] reference_data_unboxed_b;
  logic [63:0] reference_data_unboxed_c;

  logic [63:0] compare_mask_unboxed_a;  // Mask only fields that are meaningful for this response.
  logic [63:0] compare_mask_unboxed_b;
  logic [63:0] compare_mask_unboxed_c;
  int unsigned issued;  // Track the number of requests issued by the sequence.

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(string name = "directed");  // Instance name registered with UVM.
    super.new(name);
  endfunction

  // Clear the next expectation without disturbing held input values.
  function void clear_prediction();
    {reference_data_unboxed_a, reference_data_unboxed_b, reference_data_unboxed_c} = '0;
    {compare_mask_unboxed_a, compare_mask_unboxed_b, compare_mask_unboxed_c}       = '0;
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Publish the expected response before the driver can launch its input vector.
  task tick();
    pu_riscv_pfpu32_item   stimulus_item;
    pu_riscv_pfpu32_record prediction;
    stimulus_item = pu_riscv_pfpu32_item::type_id::create("stimulus_item");
    prediction    = pu_riscv_pfpu32_record::type_id::create("prediction");
    start_item(stimulus_item);
    issued++;
    prediction.cycle_id = issued;
    prediction.inputs   = {stimulus_a, stimulus_b, stimulus_c, stimulus_source_fmt, stimulus_fmt};
    prediction.values   = {reference_data_unboxed_a, reference_data_unboxed_b, reference_data_unboxed_c};
    prediction.mask     = {compare_mask_unboxed_a, compare_mask_unboxed_b, compare_mask_unboxed_c};
    predictions.write(prediction);
    stimulus_item.stimulus = prediction.inputs;
    finish_item(stimulus_item);
    clear_prediction();
  endtask

  // Check the source and instruction operand tags.
  // Only operand A follows the conversion source format.
  task automatic check_operands(input logic [1:0] source_format,  // Encoding of the conversion input format.
                                input logic [1:0] instruction_format,  // Precision encoded in the instruction.
                                input logic [63:0] raw_a,  // First boxed operand before unpacking.
                                input logic [63:0] raw_b,  // Second boxed operand before unpacking.
                                input logic [63:0] raw_c,  // Third boxed operand before unpacking.
                                input logic [63:0] expected_a,  // Expected first operand after NaN-box validation.
                                input logic [63:0] expected_b,  // Expected second operand after NaN-box validation.
                                input logic [63:0] expected_c);  // Expected third operand after NaN-box validation.
    stimulus_a                                                               = raw_a;
    stimulus_b                                                               = raw_b;
    stimulus_c                                                               = raw_c;
    stimulus_source_fmt                                                      = source_format;
    stimulus_fmt                                                             = instruction_format;
    reference_data_unboxed_a                                                 = expected_a;
    reference_data_unboxed_b                                                 = expected_b;
    reference_data_unboxed_c                                                 = expected_c;
    {compare_mask_unboxed_a, compare_mask_unboxed_b, compare_mask_unboxed_c} = '1;
    tick();
  endtask

  // All vectors are deterministic. Do not initialize predictor state from DUT outputs.
  virtual task body();
    {stimulus_a, stimulus_b, stimulus_c, stimulus_source_fmt, stimulus_fmt} = '0;
    clear_prediction();
    // All source and destination pairs, including minus zero and subnormals.
    check_operands(2'd2, 2'd2, 64'hffffffffffff8000, 64'hffffffffffff0001, 64'hffffffffffffbc00, 64'h0000000000008000,
                   64'h0000000000000001, 64'h000000000000bc00);
    check_operands(2'd2, 2'd2, 64'h7fffffffffff8000, 64'hfffffffffffe0001, 64'h7fffffffffffbc00, 64'h0000000000007e00,
                   64'h0000000000007e00, 64'h0000000000007e00);
    check_operands(2'd2, 2'd0, 64'hffffffffffff8000, 64'hffffffff00000001, 64'hffffffffbf800000, 64'h0000000000008000,
                   64'h0000000000000001, 64'h00000000bf800000);
    check_operands(2'd2, 2'd0, 64'h7fffffffffff8000, 64'hfffffffe00000001, 64'h7fffffffbf800000, 64'h0000000000007e00,
                   64'h000000007fc00000, 64'h000000007fc00000);
    check_operands(2'd2, 2'd1, 64'hffffffffffff8000, 64'h0000000000000001, 64'hbff0000000000000, 64'h0000000000008000,
                   64'h0000000000000001, 64'hbff0000000000000);
    check_operands(2'd2, 2'd1, 64'h7fffffffffff8000, 64'h0000000000000001, 64'h3ff0000000000000, 64'h0000000000007e00,
                   64'h0000000000000001, 64'h3ff0000000000000);
    check_operands(2'd0, 2'd2, 64'hffffffff80000000, 64'hffffffffffff0001, 64'hffffffffffffbc00, 64'h0000000080000000,
                   64'h0000000000000001, 64'h000000000000bc00);
    check_operands(2'd0, 2'd2, 64'h7fffffff80000000, 64'hfffffffffffe0001, 64'h7fffffffffffbc00, 64'h000000007fc00000,
                   64'h0000000000007e00, 64'h0000000000007e00);
    check_operands(2'd0, 2'd0, 64'hffffffff80000000, 64'hffffffff00000001, 64'hffffffffbf800000, 64'h0000000080000000,
                   64'h0000000000000001, 64'h00000000bf800000);
    check_operands(2'd0, 2'd0, 64'h7fffffff80000000, 64'hfffffffe00000001, 64'h7fffffffbf800000, 64'h000000007fc00000,
                   64'h000000007fc00000, 64'h000000007fc00000);
    check_operands(2'd0, 2'd1, 64'hffffffff80000000, 64'h0000000000000001, 64'hbff0000000000000, 64'h0000000080000000,
                   64'h0000000000000001, 64'hbff0000000000000);
    check_operands(2'd0, 2'd1, 64'h7fffffff80000000, 64'h0000000000000001, 64'h3ff0000000000000, 64'h000000007fc00000,
                   64'h0000000000000001, 64'h3ff0000000000000);
    check_operands(2'd1, 2'd2, 64'h8000000000000000, 64'hffffffffffff0001, 64'hffffffffffffbc00, 64'h8000000000000000,
                   64'h0000000000000001, 64'h000000000000bc00);
    check_operands(2'd1, 2'd2, 64'h0000000000000000, 64'hfffffffffffe0001, 64'h7fffffffffffbc00, 64'h0000000000000000,
                   64'h0000000000007e00, 64'h0000000000007e00);
    check_operands(2'd1, 2'd0, 64'h8000000000000000, 64'hffffffff00000001, 64'hffffffffbf800000, 64'h8000000000000000,
                   64'h0000000000000001, 64'h00000000bf800000);
    check_operands(2'd1, 2'd0, 64'h0000000000000000, 64'hfffffffe00000001, 64'h7fffffffbf800000, 64'h0000000000000000,
                   64'h000000007fc00000, 64'h000000007fc00000);
    check_operands(2'd1, 2'd1, 64'h8000000000000000, 64'h0000000000000001, 64'hbff0000000000000, 64'h8000000000000000,
                   64'h0000000000000001, 64'hbff0000000000000);
    check_operands(2'd1, 2'd1, 64'h0000000000000000, 64'h0000000000000001, 64'h3ff0000000000000, 64'h0000000000000000,
                   64'h0000000000000001, 64'h3ff0000000000000);
  endtask
endclass

// Apply new inputs only while the clock is low and acknowledge after the sample edge.
class pu_riscv_pfpu32_driver extends uvm_driver #(pu_riscv_pfpu32_item);
  `uvm_component_utils(pu_riscv_pfpu32_driver)
  // Drive the virtual interface obtained during build.
  pins_t vif;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);  // Current UVM scheduler phase.
    super.build_phase(phase);
    if (!uvm_config_db#(pins_t)::get(this, "", "pins", vif)) begin
      `uvm_fatal("CONFIG", "Missing driver interface")
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Execute the component throughout the UVM run phase.
  virtual task run_phase(uvm_phase phase);
    pu_riscv_pfpu32_item transfer;
    forever begin
      seq_item_port.get_next_item(transfer);
      vif.drive = transfer.stimulus;
      @(negedge vif.clk);
      seq_item_port.item_done();
    end
  endtask
endclass

// Sample every active edge, including reset, idle, wait cycles and response drain.
class pu_riscv_pfpu32_monitor extends uvm_monitor;
  `uvm_component_utils(pu_riscv_pfpu32_monitor)
  // Publish sampled pin data through the analysis port.
  uvm_analysis_port #(pu_riscv_pfpu32_record) observations;
  pins_t vif;
  int unsigned observed_cycles;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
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

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Execute the component throughout the UVM run phase.
  virtual task run_phase(uvm_phase phase);
    pu_riscv_pfpu32_record snapshot;
    forever begin
      @(posedge vif.clk);

      snapshot = pu_riscv_pfpu32_record::type_id::create("snapshot");
      observed_cycles++;
      snapshot.cycle_id = observed_cycles;
      snapshot.inputs   = vif.drive;
      snapshot.values   = vif.observed;
      observations.write(snapshot);
    end
  endtask
endclass

// Consume each prediction once. A missing, extra or reordered cycle cannot pass.
class pu_riscv_pfpu32_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(pu_riscv_pfpu32_scoreboard)
  // Compare observed cycles against the predicted transaction stream.
  uvm_analysis_imp #(pu_riscv_pfpu32_record, pu_riscv_pfpu32_scoreboard) observed;
  uvm_tlm_analysis_fifo #(pu_riscv_pfpu32_record) predictions;
  int unsigned checked_cycles;
  int unsigned completed;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
    observed    = new("observed", this);
    predictions = new("predictions", this);
  endfunction

  // Consume the next expected cycle and compare the selected outputs.
  virtual function void write(pu_riscv_pfpu32_record snap);
    pu_riscv_pfpu32_record prediction;
    if (!predictions.try_get(prediction)) begin
      `uvm_fatal("EXTRA", "Unexpected pin sample")
      return;
    end
    checked_cycles++;
    if (prediction.cycle_id != snap.cycle_id || snap.inputs !== prediction.inputs || $isunknown(snap.inputs)) begin
      `uvm_fatal("REPLAY", $sformatf("Input mismatch on cycle %0d", snap.cycle_id))
    end
    // All three unboxed operands must match on every sample.
    completed++;
    if ((snap.values & prediction.mask) !== (prediction.values & prediction.mask)) begin
      `uvm_fatal("PINS", $sformatf("Cycle %0d observed=%h expected=%h mask=%h", snap.cycle_id, snap.values,
                                   prediction.values, prediction.mask))
    end
  endfunction
endclass

// A passive agent contains no sequencer or pin driver.
class pu_riscv_pfpu32_agent extends uvm_agent;
  `uvm_component_utils(pu_riscv_pfpu32_agent)
  // Keep the driver and sequencer optional in passive mode.
  pu_riscv_pfpu32_driver driver;
  pu_riscv_pfpu32_monitor observer;
  uvm_sequencer #(pu_riscv_pfpu32_item) sequencer;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    observer = pu_riscv_pfpu32_monitor::type_id::create("observer", this);
    if (get_is_active() == UVM_ACTIVE) begin
      driver    = pu_riscv_pfpu32_driver::type_id::create("driver", this);
      sequencer = uvm_sequencer#(pu_riscv_pfpu32_item)::type_id::create("sequencer", this);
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
class pu_riscv_pfpu32_env extends uvm_env;
  `uvm_component_utils(pu_riscv_pfpu32_env)
  // Connect the local agent to its scoreboard.
  pu_riscv_pfpu32_agent agent;
  pu_riscv_pfpu32_scoreboard scoreboard;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    agent      = pu_riscv_pfpu32_agent::type_id::create("agent", this);
    scoreboard = pu_riscv_pfpu32_scoreboard::type_id::create("scoreboard", this);
  endfunction

  // Connect the transaction paths after building the child components.
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    agent.observer.observations.connect(scoreboard.observed);
  endfunction
endclass

// Hold the objection until all accepted observations have been compared.
class pu_riscv_pfpu32_test extends uvm_test;
  `uvm_component_utils(pu_riscv_pfpu32_test)
  // Own the component environment for this test.
  pu_riscv_pfpu32_env env;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env = pu_riscv_pfpu32_env::type_id::create("env", this);
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Execute the component throughout the UVM run phase.
  virtual task run_phase(uvm_phase phase);
    pu_riscv_pfpu32_sequence directed;
    phase.raise_objection(this);
    directed             = pu_riscv_pfpu32_sequence::type_id::create("directed");
    directed.predictions = env.scoreboard.predictions;

    directed.start(env.agent.sequencer);
    if (!env.scoreboard.predictions.is_empty() || env.scoreboard.checked_cycles != directed.issued ||
        env.scoreboard.completed != REQUIRED || directed.issued == 0) begin
      `uvm_fatal("DRAIN", $sformatf("Checked %0d of %0d cycles, completed %0d of %0d cases",
                                    env.scoreboard.checked_cycles, directed.issued, env.scoreboard.completed, REQUIRED))
    end
    phase.drop_objection(this);
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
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
      $display("UVM pu_riscv_pfpu32 XLEN=%0d checks=%0d", XLEN, env.scoreboard.completed);
      $display("* PASSED 1");
    end
  endfunction
endclass
