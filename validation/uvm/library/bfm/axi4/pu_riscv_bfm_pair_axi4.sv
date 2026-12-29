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
//              BFM pair                                                      //
//              UVM verification for AXI4                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2018-2019 by the author(s)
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

// Sample transfers on the rising clock edge.
interface pair_if (
  // Shared command and response clock.
  input wire hclk
);

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Keep the bus in reset until the first command is prepared.
  logic        hreset_n = 0;
  logic        cmd_valid = 0;
  logic        cmd_write = 0;
  logic [63:0] cmd_addr = 0;
  logic [63:0] cmd_wdata = 0;
  logic [ 7:0] cmd_strb = 0;
  // Observe command acceptance and the returned data and status.
  wire         cmd_ready;
  wire         result_valid;
  wire  [63:0] result_rdata;
  wire         result_error;
  // Delay acceptance to check that the response remains stable.
  logic        result_ready = 0;

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Reset only between completed commands. A stale response must never survive.
  task automatic reset_bus;
    @(negedge hclk);
    hreset_n = 0;
    repeat (3) begin
      @(posedge hclk);
    end
    if (result_valid !== 0 || cmd_ready !== 0) begin
      $fatal(1, "BFM active during reset");
    end
    @(negedge hclk);
    hreset_n = 1;
  endtask

  // Drive on falling edges and sample only on rising edges. Change the
  // payload after acceptance so a late capture cannot read the original pins.
  task automatic transfer(input logic wr,  // High for a write.
                          input logic [63:0] address,  // Byte address on the bus.
                          input logic [63:0] data,  // Payload in active byte lanes.
                          input logic [7:0] mask  // One bit per byte lane.
                            );
    // Remember the stalled payload for comparison on every subsequent edge.
    logic [63:0] held_data;
    logic        held_error;
    @(negedge hclk);
    cmd_valid = 1;
    cmd_write = wr;
    cmd_addr  = address;
    cmd_wdata = data;
    cmd_strb  = mask;
    do begin
      @(posedge hclk);
    end while (cmd_ready !== 1);
    @(negedge hclk);
    cmd_valid = 0;
    cmd_write = !wr;
    cmd_addr  = '1;
    cmd_wdata = ~data;
    cmd_strb  = 0;
    do begin
      @(posedge hclk);
    end while (result_valid !== 1);
    held_data  = result_rdata;
    held_error = result_error;
    repeat (2) begin
      @(posedge hclk);
      if (result_valid !== 1 || result_rdata !== held_data || result_error !== held_error) begin
        $fatal(1, "BFM changed a stalled response");
      end
    end
    @(negedge hclk);
    result_ready = 1;
    @(posedge hclk);
    if (result_valid !== 1 || result_rdata !== held_data || result_error !== held_error) begin
      $fatal(1, "BFM changed a retiring response");
    end
    @(negedge hclk);
    result_ready = 0;
    @(posedge hclk);
    if (result_valid !== 0) begin
      $fatal(1, "BFM repeated a response");
    end
  endtask
endinterface

`include "uvm_macros.svh"
import uvm_pkg::*;

// Commands and sampled responses travel on separate transaction handles.
class pair_item extends uvm_sequence_item;
  `uvm_object_utils(pair_item)
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Direction, byte address, write data and byte enables.
  logic wr;
  logic [63:0] address;
  logic [63:0] data;
  logic [7:0] mask;
  bit reset_first;
  logic error;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  function new(string name = "pair_item");  // Instance name used by the UVM factory.
    super.new(name);
  endfunction
endclass

// Program the address boundaries, byte write and reset sequence.
class pair_sequence extends uvm_sequence #(pair_item);
  `uvm_object_utils(pair_sequence)
  // Active byte lanes per word for the current XLEN.
  int lanes;

  function new(string name = "pair_sequence");  // Instance name used by the UVM factory.
    super.new(name);
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  virtual task body();  // Send the fixed command sequence through the active sequencer.
    // Carry one transaction through the sequence or monitor.
    pair_item        item;
    logic            wr;
    logic     [63:0] address;
    logic     [63:0] data;
    logic     [ 7:0] mask;
    for (int step = 0; step < 12; step++) begin
      item = pair_item::type_id::create("item");
      start_item(item);
      // Word zero and the last word contain complementary patterns.
      wr      = 0;
      address = 0;
      data    = 0;
      mask    = '1;
      case (step)
        0: begin
          wr   = 1;
          data = 64'h0123456789abcdef;
        end
        1: begin
          wr      = 1;
          address = 15 * lanes;
          data    = 64'hfedcba9876543210;
        end
        2, 4, 8, 11: begin
          address = 0;
        end
        3: begin
          wr   = 1;
          data = 64'hfedcba9876543210;
          mask = 8'h02;
        end
        5, 9: begin
          address = 15 * lanes;
        end
        6, 7: begin
          wr      = step == 6;
          address = 16 * lanes;
          data    = 64'hffaadd0033445566;
        end
        10: begin
          wr   = 1;
          data = 64'hcafef00d76543210;
        end
        default: begin
          $fatal(1, "Unknown BFM test step");
        end
      endcase

      item.reset_first = (step == 0 || step == 10);
      item.wr          = wr;
      item.address     = address;
      item.data        = data;
      item.mask        = mask;
      finish_item(item);
    end
  endtask
endclass

// Drive one command until its response has been consumed.
class pair_driver extends uvm_driver #(pair_item);
  `uvm_component_utils(pair_driver)
  // Use the command interface to drive or observe handshakes.
  virtual pair_if pins;

  function new(input string name,  // UVM instance name.
               input uvm_component parent  // Owner in the component hierarchy.
                 );
    super.new(name, parent);
  endfunction

  virtual task run_phase(  // Use the configured interface to process transactions during the run.
    // Current UVM phase supplied by the scheduler.
    uvm_phase phase);
    if (!uvm_config_db#(virtual pair_if)::get(this, "", "pins", pins)) begin
      `uvm_fatal("BFM", "Missing driver interface")
    end
    forever begin
      seq_item_port.get_next_item(req);
      if (req.reset_first) begin
        pins.reset_bus();
      end
      pins.transfer(req.wr, req.address, req.data, req.mask);
      seq_item_port.item_done();
    end
  endtask
endclass

// Publish only accepted responses, independently of sequence progression.
class pair_monitor extends uvm_monitor;
  `uvm_component_utils(pair_monitor)
  uvm_analysis_port #(pair_item) observed;
  virtual pair_if pins;
  int accepted;
  int retired;
  int stalled;

  function new(input string name,  // UVM instance name.
               input uvm_component parent  // Owner in the component hierarchy.
                 );
    super.new(name, parent);
    observed = new("observed", this);
  endfunction

  virtual task run_phase(  // Run the active test component under the UVM scheduler.
    uvm_phase phase);
    pair_item item;
    if (!uvm_config_db#(virtual pair_if)::get(this, "", "pins", pins)) begin
      `uvm_fatal("BFM", "Missing monitor interface")
    end
    forever begin
      @(posedge pins.hclk);
      if (pins.hreset_n) begin
        if (pins.cmd_valid && pins.cmd_ready) begin
          accepted++;
        end
        if (pins.result_valid !== 0) begin
          if (pins.result_valid !== 1 || accepted != retired + 1) begin
            `uvm_fatal("BFM", "Unexpected BFM result")
          end
          if (pins.result_ready) begin
            item       = pair_item::type_id::create("observed_response");
            item.error = pins.result_error;
            item.data  = pins.result_rdata;
            observed.write(item);
            retired++;
          end else begin
            stalled++;
          end
        end
      end
    end
  endtask
endclass

// Validate ordered results independently of the bus encoding.
class pair_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(pair_scoreboard)
  // Receive one item per completed response.
  uvm_analysis_imp #(pair_item, pair_scoreboard) sink;
  int width;
  int checked;
  int errors_seen;

  function new(input string name,  // UVM instance name.
               input uvm_component parent  // Owner in the component hierarchy.
                 );
    super.new(name, parent);
    sink = new("sink", this);
  endfunction

  // Check the result against the independent read and error expectations.
  function void check_result(input integer index,  // Zero-based response position.
                             input logic error,  // Observed response status.
                             input logic [63:0] data  // Payload in active byte lanes.
                               );
    // Expected read values are independent of bus encoding and DUT storage.
    // The second byte changes from CD to 32. Out-of-range writes must not wrap.
    logic [63:0] expected;
    logic [63:0] valid_bits;
    logic        expected_error;
    valid_bits     = width == 32 ? 64'h00000000ffffffff : '1;
    expected_error = index == 6 || index == 7;
    case (index)
      2: begin
        expected = 64'h0123456789abcdef;
      end
      4, 8: begin
        expected = 64'h0123456789ab32ef;
      end
      5, 9: begin
        expected = 64'hfedcba9876543210;
      end
      11: begin
        expected = 64'hcafef00d76543210;
      end
      default: begin
        expected = 0;
      end
    endcase
    if (error !== expected_error || (data & valid_bits) !== (expected & valid_bits)) begin
      $fatal(1, "BFM step %0d got error=%b data=%h expected error=%b data=%h", index, error, data & valid_bits,
             expected_error, expected & valid_bits);
    end

  endfunction

  virtual function void write(  // Check each response received through the analysis port.
    // Completed response from the monitor.
    pair_item item);
    check_result(checked, item.error, item.data);  // Check before incrementing the index.
    checked++;
    if (item.error) begin
      errors_seen++;
    end
  endfunction
endclass

// Connect stimulus and observation to the same interface.
class pair_agent extends uvm_agent;
  `uvm_component_utils(pair_agent)
  // Coordinate command generation, pin driving and observation.
  uvm_sequencer #(pair_item) sequencer;
  pair_driver driver;
  pair_monitor monitor;

  function new(input string name,  // UVM instance name.
               input uvm_component parent  // Owner in the component hierarchy.
                 );
    super.new(name, parent);
  endfunction

  virtual function void build_phase(  // Create the children needed by this test phase.
    // Current UVM phase supplied by the scheduler.
    uvm_phase phase);
    super.build_phase(phase);
    sequencer = uvm_sequencer#(pair_item)::type_id::create("sequencer", this);
    driver    = pair_driver::type_id::create("driver", this);
    monitor   = pair_monitor::type_id::create("monitor", this);
  endfunction

  virtual function void connect_phase(  // Bind the producer to its consumer before the replay starts.
    // Current UVM phase supplied by the scheduler.
    uvm_phase phase);
    driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction
endclass

// Route accepted responses to the scoreboard.
class pair_env extends uvm_env;
  `uvm_component_utils(pair_env)
  // Collect observed transfers for comparison with the expected sequence.
  pair_agent agent;
  pair_scoreboard scoreboard;

  function new(input string name,  // UVM instance name.
               input uvm_component parent  // Owner in the component hierarchy.
                 );
    super.new(name, parent);
  endfunction

  virtual function void build_phase(  // Create the children needed by this test phase.
    // Current UVM phase supplied by the scheduler.
    uvm_phase phase);
    super.build_phase(phase);
    agent      = pair_agent::type_id::create("agent", this);
    scoreboard = pair_scoreboard::type_id::create("scoreboard", this);
  endfunction

  virtual function void connect_phase(  // Bind the producer to its consumer before the replay starts.
    // Current UVM phase supplied by the scheduler.
    uvm_phase phase);
    agent.monitor.observed.connect(scoreboard.sink);
  endfunction
endclass

// Configure the replay, run it to completion and check the counts.
class pair_test extends uvm_test;
  `uvm_component_utils(pair_test)
  // Retain handles to the test components throughout the replay.
  pair_env env;
  int width;

  function new(input string name,  // UVM instance name.
               input uvm_component parent  // Owner in the component hierarchy.
                 );
    super.new(name, parent);
  endfunction

  virtual function void build_phase(  // Create the children needed by this test phase.
    // Current UVM phase supplied by the scheduler.
    uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(int)::get(this, "", "width", width)) begin
      `uvm_fatal("BFM", "Missing command width")
    end
    env = pair_env::type_id::create("env", this);
  endfunction

  virtual task run_phase(  // Run the active test component under the UVM scheduler.
    uvm_phase phase);
    pair_sequence stimulus;
    phase.raise_objection(this);
    env.scoreboard.width = width;
    stimulus             = pair_sequence::type_id::create("stimulus");
    stimulus.lanes       = width / 8;
    stimulus.start(env.agent.sequencer);
    phase.drop_objection(this);
  endtask

  virtual function void check_phase(uvm_phase phase);
    if (env.agent.monitor.accepted != 12 || env.scoreboard.checked != env.agent.monitor.accepted ||
        env.scoreboard.errors_seen != 2 || env.agent.monitor.stalled != 36) begin
      `uvm_fatal("BFM", "Incomplete BFM coverage")
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    $display("BFM PAIR PASSED checked=%0d errors_seen=%0d stalled=%0d", env.scoreboard.checked,
             env.scoreboard.errors_seen, env.agent.monitor.stalled);
    $display("* PASSED 1");
  endfunction
endclass

// End-to-end test of the command initiator, bus responder and storage model.
module pu_riscv_bfm_pair_axi4 #(
  // Select a 32-bit or 64-bit command interface.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // The address width follows the selected data width for this replay.
  localparam integer PLEN = XLEN;
  localparam integer AXI_ID_WIDTH = 10;
  localparam integer AXI_USER_WIDTH = 10;
  localparam integer MEMORY_DEPTH = 16;
  // Sample transfers on the rising clock edge.
  logic hclk = 0;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Use the command interface to drive or observe handshakes.
  pair_if u_pins (.hclk(hclk));

  // Connect each bus channel directly and preserve its specified width.
  wire [  AXI_ID_WIDTH - 1:0] axi4_aw_id;
  wire [          PLEN - 1:0] axi4_aw_addr;
  wire [                 7:0] axi4_aw_len;
  wire [                 2:0] axi4_aw_size;
  wire [                 1:0] axi4_aw_burst;
  wire                        axi4_aw_lock;
  wire [                 3:0] axi4_aw_cache;
  wire [                 2:0] axi4_aw_prot;
  wire [                 3:0] axi4_aw_qos;
  wire [                 3:0] axi4_aw_region;
  wire [AXI_USER_WIDTH - 1:0] axi4_aw_user;
  wire                        axi4_aw_valid;
  wire                        axi4_aw_ready;
  wire [          XLEN - 1:0] axi4_w_data;
  wire [      XLEN / 8 - 1:0] axi4_w_strb;
  wire                        axi4_w_last;
  wire [AXI_USER_WIDTH - 1:0] axi4_w_user;
  wire                        axi4_w_valid;
  wire                        axi4_w_ready;
  wire [  AXI_ID_WIDTH - 1:0] axi4_b_id;
  wire [                 1:0] axi4_b_resp;
  wire [AXI_USER_WIDTH - 1:0] axi4_b_user;
  wire                        axi4_b_valid;
  wire                        axi4_b_ready;
  wire [  AXI_ID_WIDTH - 1:0] axi4_ar_id;
  wire [          PLEN - 1:0] axi4_ar_addr;
  wire [                 7:0] axi4_ar_len;
  wire [                 2:0] axi4_ar_size;
  wire [                 1:0] axi4_ar_burst;
  wire                        axi4_ar_lock;
  wire [                 3:0] axi4_ar_cache;
  wire [                 2:0] axi4_ar_prot;
  wire [                 3:0] axi4_ar_qos;
  wire [                 3:0] axi4_ar_region;
  wire [AXI_USER_WIDTH - 1:0] axi4_ar_user;
  wire                        axi4_ar_valid;
  wire                        axi4_ar_ready;
  wire [  AXI_ID_WIDTH - 1:0] axi4_r_id;
  wire [          XLEN - 1:0] axi4_r_data;
  wire [                 1:0] axi4_r_resp;
  wire                        axi4_r_last;
  wire [AXI_USER_WIDTH - 1:0] axi4_r_user;
  wire                        axi4_r_valid;
  wire                        axi4_r_ready;

  // Convert local command handshakes into bus transactions.
  peripheral_bfm_master_axi4 #(
    .XLEN          (XLEN),
    .PLEN          (PLEN),
    .AXI_ID_WIDTH  (AXI_ID_WIDTH),
    .AXI_USER_WIDTH(AXI_USER_WIDTH)
  ) u_master (
    .hreset_n      (u_pins.hreset_n),
    .hclk          (hclk),
    .cmd_valid     (u_pins.cmd_valid),
    .cmd_ready     (u_pins.cmd_ready),
    .cmd_write     (u_pins.cmd_write),
    .cmd_addr      (u_pins.cmd_addr[PLEN-1:0]),
    .cmd_wdata     (u_pins.cmd_wdata[XLEN-1:0]),
    .cmd_strb      (u_pins.cmd_strb[XLEN/8-1:0]),
    .result_valid  (u_pins.result_valid),
    .result_ready  (u_pins.result_ready),
    .result_rdata  (u_pins.result_rdata[XLEN-1:0]),
    .result_error  (u_pins.result_error),
    .axi4_aw_id    (axi4_aw_id),
    .axi4_aw_addr  (axi4_aw_addr),
    .axi4_aw_len   (axi4_aw_len),
    .axi4_aw_size  (axi4_aw_size),
    .axi4_aw_burst (axi4_aw_burst),
    .axi4_aw_lock  (axi4_aw_lock),
    .axi4_aw_cache (axi4_aw_cache),
    .axi4_aw_prot  (axi4_aw_prot),
    .axi4_aw_qos   (axi4_aw_qos),
    .axi4_aw_region(axi4_aw_region),
    .axi4_aw_user  (axi4_aw_user),
    .axi4_aw_valid (axi4_aw_valid),
    .axi4_aw_ready (axi4_aw_ready),
    .axi4_ar_id    (axi4_ar_id),
    .axi4_ar_addr  (axi4_ar_addr),
    .axi4_ar_len   (axi4_ar_len),
    .axi4_ar_size  (axi4_ar_size),
    .axi4_ar_burst (axi4_ar_burst),
    .axi4_ar_lock  (axi4_ar_lock),
    .axi4_ar_cache (axi4_ar_cache),
    .axi4_ar_prot  (axi4_ar_prot),
    .axi4_ar_qos   (axi4_ar_qos),
    .axi4_ar_region(axi4_ar_region),
    .axi4_ar_user  (axi4_ar_user),
    .axi4_ar_valid (axi4_ar_valid),
    .axi4_ar_ready (axi4_ar_ready),
    .axi4_w_data   (axi4_w_data),
    .axi4_w_strb   (axi4_w_strb),
    .axi4_w_last   (axi4_w_last),
    .axi4_w_user   (axi4_w_user),
    .axi4_w_valid  (axi4_w_valid),
    .axi4_w_ready  (axi4_w_ready),
    .axi4_r_id     (axi4_r_id),
    .axi4_r_data   (axi4_r_data),
    .axi4_r_resp   (axi4_r_resp),
    .axi4_r_last   (axi4_r_last),
    .axi4_r_user   (axi4_r_user),
    .axi4_r_valid  (axi4_r_valid),
    .axi4_r_ready  (axi4_r_ready),
    .axi4_b_id     (axi4_b_id),
    .axi4_b_resp   (axi4_b_resp),
    .axi4_b_user   (axi4_b_user),
    .axi4_b_valid  (axi4_b_valid),
    .axi4_b_ready  (axi4_b_ready)
  );

  // Return status and data through the selected bus protocol.
  peripheral_bfm_slave_axi4 #(
    .XLEN          (XLEN),
    .PLEN          (PLEN),
    .AXI_ID_WIDTH  (AXI_ID_WIDTH),
    .AXI_USER_WIDTH(AXI_USER_WIDTH),
    .MEMORY_DEPTH  (MEMORY_DEPTH)
  ) u_slave (
    .hreset_n      (u_pins.hreset_n),
    .hclk          (hclk),
    .axi4_aw_id    (axi4_aw_id),
    .axi4_aw_addr  (axi4_aw_addr),
    .axi4_aw_len   (axi4_aw_len),
    .axi4_aw_size  (axi4_aw_size),
    .axi4_aw_burst (axi4_aw_burst),
    .axi4_aw_lock  (axi4_aw_lock),
    .axi4_aw_cache (axi4_aw_cache),
    .axi4_aw_prot  (axi4_aw_prot),
    .axi4_aw_qos   (axi4_aw_qos),
    .axi4_aw_region(axi4_aw_region),
    .axi4_aw_user  (axi4_aw_user),
    .axi4_aw_valid (axi4_aw_valid),
    .axi4_aw_ready (axi4_aw_ready),
    .axi4_ar_id    (axi4_ar_id),
    .axi4_ar_addr  (axi4_ar_addr),
    .axi4_ar_len   (axi4_ar_len),
    .axi4_ar_size  (axi4_ar_size),
    .axi4_ar_burst (axi4_ar_burst),
    .axi4_ar_lock  (axi4_ar_lock),
    .axi4_ar_cache (axi4_ar_cache),
    .axi4_ar_prot  (axi4_ar_prot),
    .axi4_ar_qos   (axi4_ar_qos),
    .axi4_ar_region(axi4_ar_region),
    .axi4_ar_user  (axi4_ar_user),
    .axi4_ar_valid (axi4_ar_valid),
    .axi4_ar_ready (axi4_ar_ready),
    .axi4_w_data   (axi4_w_data),
    .axi4_w_strb   (axi4_w_strb),
    .axi4_w_last   (axi4_w_last),
    .axi4_w_user   (axi4_w_user),
    .axi4_w_valid  (axi4_w_valid),
    .axi4_w_ready  (axi4_w_ready),
    .axi4_r_id     (axi4_r_id),
    .axi4_r_data   (axi4_r_data),
    .axi4_r_resp   (axi4_r_resp),
    .axi4_r_last   (axi4_r_last),
    .axi4_r_user   (axi4_r_user),
    .axi4_r_valid  (axi4_r_valid),
    .axi4_r_ready  (axi4_r_ready),
    .axi4_b_id     (axi4_b_id),
    .axi4_b_resp   (axi4_b_resp),
    .axi4_b_user   (axi4_b_user),
    .axi4_b_valid  (axi4_b_valid),
    .axi4_b_ready  (axi4_b_ready)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Toggle the clock every five simulation time units.
  always begin : p_clock
    #5 hclk = !hclk;
  end

  // Bound missing command acceptance, missing responses and stalled test phases.
  initial begin : p_watchdog
    #100000;
    $fatal(1, "BFM pair timeout");
  end

  // Publish the interface and data width before UVM constructs the test.
  initial begin : p_uvm
    uvm_config_db#(virtual pair_if)::set(null, "uvm_test_top*", "pins", u_pins);  // Share the interface with the agent.
    uvm_config_db#(int)::set(null, "uvm_test_top", "width", XLEN);  // Set the scoreboard width.
    run_test("pair_test");  // Launch the registered test.
  end
endmodule
