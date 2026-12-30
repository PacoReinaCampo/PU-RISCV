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
//              WB to APB bridge support                                      //
//              UVM verification                                              //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

// Include inside the testbench module so each instance uses its own XLEN and pins.
////////////////////////////////////////////////////////////////////////////////
// Classes
////////////////////////////////////////////////////////////////////////////////
// The driver receives only pin stimulus, never reference values.
class riscv_wb2apb_item extends uvm_sequence_item;
  `uvm_object_utils(riscv_wb2apb_item)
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
class riscv_wb2apb_record extends uvm_object;
  `uvm_object_utils(riscv_wb2apb_record)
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
class riscv_wb2apb_sequence extends uvm_sequence #(riscv_wb2apb_item);
  `uvm_object_utils(riscv_wb2apb_sequence)
  // Publish a reference for each generated cycle.
  uvm_tlm_analysis_fifo #(riscv_wb2apb_record)               predictions;
  // Update individual pins and pack only complete cycles to avoid partial
  // writes to packed class properties changing adjacent pins in XSim.
  logic                                                      stimulus_rst_l;
  logic                                        [ XLEN - 1:0] stimulus_wb_adr_i;
  logic                                        [ XLEN - 1:0] stimulus_wb_dat_i;
  logic                                        [LANES - 1:0] stimulus_wb_sel_i;
  logic                                                      stimulus_wb_we_i;
  logic                                                      stimulus_wb_cyc_i;
  logic                                                      stimulus_wb_stb_i;
  logic                                        [        2:0] stimulus_wb_cti_i;
  logic                                        [        1:0] stimulus_wb_bte_i;
  logic                                        [ XLEN - 1:0] stimulus_prdata;
  logic                                                      stimulus_pready;
  logic                                                      stimulus_pslverr;

  logic [ XLEN - 1:0] reference_data_wb_dat_o;  // Expected pin values for the current replay cycle.
  logic               reference_data_wb_ack_o;
  logic               reference_data_wb_err_o;
  logic [        2:0] reference_data_wb_rty_o;
  logic               reference_data_psel;
  logic               reference_data_penable;
  logic [ XLEN - 1:0] reference_data_paddr;
  logic [        2:0] reference_data_pprot;
  logic               reference_data_pwrite;
  logic [LANES - 1:0] reference_data_pstrb;
  logic [ XLEN - 1:0] reference_data_pwdata;

  logic        [ XLEN - 1:0] compare_mask_wb_dat_o;  // Mask only fields that are meaningful for this response.
  logic                      compare_mask_wb_ack_o;
  logic                      compare_mask_wb_err_o;
  logic        [        2:0] compare_mask_wb_rty_o;
  logic                      compare_mask_psel;
  logic                      compare_mask_penable;
  logic        [ XLEN - 1:0] compare_mask_paddr;
  logic        [        2:0] compare_mask_pprot;
  logic                      compare_mask_pwrite;
  logic        [LANES - 1:0] compare_mask_pstrb;
  logic        [ XLEN - 1:0] compare_mask_pwdata;
  int unsigned               issued;  // Track the number of requests issued by the sequence.

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(string name = "directed");  // Instance name registered with UVM.
    super.new(name);
  endfunction

  // Clear the next expectation without disturbing held input values.
  function void clear_prediction();
    {reference_data_wb_dat_o, reference_data_wb_ack_o, reference_data_wb_err_o, reference_data_wb_rty_o,
     reference_data_psel, reference_data_penable, reference_data_paddr, reference_data_pprot, reference_data_pwrite,
     reference_data_pstrb, reference_data_pwdata} = '0;
    {compare_mask_wb_dat_o, compare_mask_wb_ack_o, compare_mask_wb_err_o, compare_mask_wb_rty_o, compare_mask_psel,
     compare_mask_penable, compare_mask_paddr, compare_mask_pprot, compare_mask_pwrite, compare_mask_pstrb,
     compare_mask_pwdata} = '0;
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Publish the expected response before the driver can launch its input vector.
  task tick();
    riscv_wb2apb_item   stimulus_item;
    riscv_wb2apb_record prediction;
    stimulus_item = riscv_wb2apb_item::type_id::create("stimulus_item");
    prediction    = riscv_wb2apb_record::type_id::create("prediction");
    start_item(stimulus_item);
    issued++;
    prediction.cycle_id = issued;
    prediction.inputs = {
      stimulus_rst_l,
      stimulus_wb_adr_i,
      stimulus_wb_dat_i,
      stimulus_wb_sel_i,
      stimulus_wb_we_i,
      stimulus_wb_cyc_i,
      stimulus_wb_stb_i,
      stimulus_wb_cti_i,
      stimulus_wb_bte_i,
      stimulus_prdata,
      stimulus_pready,
      stimulus_pslverr
    };
    prediction.values = {
      reference_data_wb_dat_o,
      reference_data_wb_ack_o,
      reference_data_wb_err_o,
      reference_data_wb_rty_o,
      reference_data_psel,
      reference_data_penable,
      reference_data_paddr,
      reference_data_pprot,
      reference_data_pwrite,
      reference_data_pstrb,
      reference_data_pwdata
    };
    prediction.mask = {
      compare_mask_wb_dat_o,
      compare_mask_wb_ack_o,
      compare_mask_wb_err_o,
      compare_mask_wb_rty_o,
      compare_mask_psel,
      compare_mask_penable,
      compare_mask_paddr,
      compare_mask_pprot,
      compare_mask_pwrite,
      compare_mask_pstrb,
      compare_mask_pwdata
    };
    predictions.write(prediction);
    stimulus_item.stimulus = prediction.inputs;
    finish_item(stimulus_item);
    clear_prediction();
  endtask

  task automatic transfer(input logic write_en,  // Set for writes and clear for reads.
                          input logic failed,  // Inject a downstream error response.
                          input logic partial);  // Select just the most significant byte lane.
    // Derive enabled bytes independently of the outgoing bus mask.
    logic [LANES - 1:0] mask;
    mask = ALL_LANES;
    if (partial) begin
      mask = LAST_LANE;
    end
    // Issue the upstream request with a nonzero tag where supported.
    stimulus_wb_adr_i = TEST_ADDR;
    stimulus_wb_cyc_i = 1'b1;
    stimulus_wb_stb_i = 1'b1;
    stimulus_wb_we_i  = write_en;
    stimulus_wb_sel_i = mask;
    stimulus_wb_dat_i = WRITE_DATA;
    tick();
    // Check payload and control on consecutive cycles under backpressure.
    reference_data_psel    = 1'b1;
    compare_mask_psel      = '1;
    reference_data_penable = 1'b0;
    compare_mask_penable   = '1;
    reference_data_paddr   = TEST_ADDR;
    compare_mask_paddr     = '1;
    reference_data_pwrite  = write_en;
    compare_mask_pwrite    = '1;
    reference_data_pstrb   = (write_en ? mask : '0);
    compare_mask_pstrb     = '1;
    tick();
    repeat (2) begin
      reference_data_wb_ack_o = 1'b0;
      compare_mask_wb_ack_o   = '1;
      reference_data_wb_err_o = 1'b0;
      compare_mask_wb_err_o   = '1;
      reference_data_psel     = 1'b1;
      compare_mask_psel       = '1;
      reference_data_penable  = 1'b1;
      compare_mask_penable    = '1;
      reference_data_paddr    = TEST_ADDR;
      compare_mask_paddr      = '1;
      reference_data_pwrite   = write_en;
      compare_mask_pwrite     = '1;
      reference_data_pstrb    = (write_en ? mask : '0);
      compare_mask_pstrb      = '1;
      if (write_en) begin
        reference_data_pwdata = WRITE_DATA;
        compare_mask_pwdata   = '1;
      end
      tick();
    end
    stimulus_pready  = 1'b1;
    stimulus_pslverr = failed;
    stimulus_prdata  = READ_DATA;
    tick();
    stimulus_pready         = 1'b0;
    stimulus_pslverr        = 1'b0;
    // Check response identity, data and error propagation before consuming it.
    reference_data_wb_ack_o = !failed;
    compare_mask_wb_ack_o   = '1;
    reference_data_wb_err_o = failed;
    compare_mask_wb_err_o   = '1;
    reference_data_wb_rty_o = 3'd0;
    compare_mask_wb_rty_o   = '1;
    if (!write_en && !failed) begin
      reference_data_wb_dat_o = READ_DATA;
      compare_mask_wb_dat_o   = '1;
    end
    tick();
    stimulus_wb_cyc_i       = 1'b0;
    stimulus_wb_stb_i       = 1'b0;
    reference_data_wb_ack_o = 1'b0;
    compare_mask_wb_ack_o   = '1;
    reference_data_wb_err_o = 1'b0;
    compare_mask_wb_err_o   = '1;
    reference_data_psel     = 1'b0;
    compare_mask_psel       = '1;
  endtask

  // All vectors are deterministic. Do not initialize predictor state from DUT outputs.
  virtual task body();
    {stimulus_rst_l, stimulus_wb_adr_i, stimulus_wb_dat_i, stimulus_wb_sel_i, stimulus_wb_we_i, stimulus_wb_cyc_i,
     stimulus_wb_stb_i, stimulus_wb_cti_i, stimulus_wb_bte_i, stimulus_prdata, stimulus_pready, stimulus_pslverr} = '0;
    clear_prediction();

    // Keep active-low reset asserted across both edges.
    tick();
    tick();
    stimulus_rst_l = 1'b1;
    tick();
    // Full read and write, top byte write, failed read and failed write.
    transfer(1'b0, 1'b0, 1'b0);
    transfer(1'b1, 1'b0, 1'b0);
    transfer(1'b1, 1'b0, 1'b1);
    transfer(1'b0, 1'b1, 1'b0);
    transfer(1'b1, 1'b1, 1'b0);
    tick();
  endtask
endclass

// Apply new inputs only while the clock is low and acknowledge after the sample edge.
class riscv_wb2apb_driver extends uvm_driver #(riscv_wb2apb_item);
  `uvm_component_utils(riscv_wb2apb_driver)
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
    riscv_wb2apb_item transfer;
    forever begin
      seq_item_port.get_next_item(transfer);
      vif.drive = transfer.stimulus;
      @(negedge vif.clk);
      seq_item_port.item_done();
    end
  endtask
endclass

// Sample every active edge, including reset, idle, wait cycles and response drain.
class riscv_wb2apb_monitor extends uvm_monitor;
  `uvm_component_utils(riscv_wb2apb_monitor)
  // Publish sampled pin data through the analysis port.
  uvm_analysis_port #(riscv_wb2apb_record) observations;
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
    riscv_wb2apb_record snapshot;
    forever begin
      @(posedge vif.clk);

      snapshot = riscv_wb2apb_record::type_id::create("snapshot");
      observed_cycles++;
      snapshot.cycle_id = observed_cycles;
      snapshot.inputs   = vif.drive;
      snapshot.values   = vif.observed;
      observations.write(snapshot);
    end
  endtask
endclass

// Consume each prediction once. A missing, extra or reordered cycle cannot pass.
class riscv_wb2apb_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(riscv_wb2apb_scoreboard)
  // Compare observed cycles against the predicted transaction stream.
  uvm_analysis_imp #(riscv_wb2apb_record, riscv_wb2apb_scoreboard) observed;
  uvm_tlm_analysis_fifo #(riscv_wb2apb_record) predictions;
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
  virtual function void write(riscv_wb2apb_record snap);
    riscv_wb2apb_record prediction;
    if (!predictions.try_get(prediction)) begin
      `uvm_fatal("EXTRA", "Unexpected pin sample")
      return;
    end
    checked_cycles++;
    if (prediction.cycle_id != snap.cycle_id || snap.inputs !== prediction.inputs || $isunknown(snap.inputs)) begin
      `uvm_fatal("REPLAY", $sformatf("Input mismatch on cycle %0d", snap.cycle_id))
    end
    // Count only completed source-side transfers, including rejected requests.
    if (snap.inputs.wb_cyc_i && snap.inputs.wb_stb_i && (snap.values.wb_ack_o || snap.values.wb_err_o)) begin
      completed++;
    end

    if ((snap.values & prediction.mask) !== (prediction.values & prediction.mask)) begin
      `uvm_fatal("PINS", $sformatf("Cycle %0d observed=%h expected=%h mask=%h", snap.cycle_id, snap.values,
                                   prediction.values, prediction.mask))
    end
  endfunction
endclass

// A passive agent contains no sequencer or pin driver.
class riscv_wb2apb_agent extends uvm_agent;
  `uvm_component_utils(riscv_wb2apb_agent)
  // Keep the driver and sequencer optional in passive mode.
  riscv_wb2apb_driver driver;
  riscv_wb2apb_monitor observer;
  uvm_sequencer #(riscv_wb2apb_item) sequencer;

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
    observer = riscv_wb2apb_monitor::type_id::create("observer", this);
    if (get_is_active() == UVM_ACTIVE) begin
      driver    = riscv_wb2apb_driver::type_id::create("driver", this);
      sequencer = uvm_sequencer#(riscv_wb2apb_item)::type_id::create("sequencer", this);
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
class riscv_wb2apb_env extends uvm_env;
  `uvm_component_utils(riscv_wb2apb_env)
  // Connect the local agent to its scoreboard.
  riscv_wb2apb_agent agent;
  riscv_wb2apb_scoreboard scoreboard;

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
    agent      = riscv_wb2apb_agent::type_id::create("agent", this);
    scoreboard = riscv_wb2apb_scoreboard::type_id::create("scoreboard", this);
  endfunction

  // Connect the transaction paths after building the child components.
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    agent.observer.observations.connect(scoreboard.observed);
  endfunction
endclass

// Hold the objection until all accepted observations have been compared.
class riscv_wb2apb_test extends uvm_test;
  `uvm_component_utils(riscv_wb2apb_test)
  // Own the component environment for this test.
  riscv_wb2apb_env env;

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
    env = riscv_wb2apb_env::type_id::create("env", this);
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Execute the component throughout the UVM run phase.
  virtual task run_phase(uvm_phase phase);
    riscv_wb2apb_sequence directed;
    phase.raise_objection(this);
    directed             = riscv_wb2apb_sequence::type_id::create("directed");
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
      $display("PASS riscv_wb2apb_testbench XLEN=%0d transactions=%0d", XLEN, env.scoreboard.completed);
    end
  endfunction
endclass
