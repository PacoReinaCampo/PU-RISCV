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
//              Native class verification                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps

// Check PTE addresses, protection faults and successful translations for both virtual memory modes.
module pu_riscv_page_walk_unit_testbench #(
  // Select the processor word width in bits.
  parameter integer XLEN = 32
);
  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // The virtual address 0x41234567 selects different PTE offsets at each level.
  localparam [31:0] ROOT_PTE = XLEN == 32 ? 32'h1410 : 32'h1008;
  localparam [31:0] ROOT_TRANSLATION = XLEN == 32 ? 32'h80234567 : 32'h81234567;
  localparam [2:0] TRANSLATED = 3'b100;
  localparam [2:0] PAGE_FAULT = 3'b010;
  localparam [2:0] ACCESS_ERROR = 3'b001;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Drive explicit operands and control inputs for each scenario.
  logic              clk;
  logic              rstn;
  logic              clear;
  logic              fence;
  logic [  XLEN+4:0] vm_context;
  logic [       1:0] privilege;
  logic [       1:0] request;
  logic [2*XLEN+4:0] payload;
  logic              denied;
  logic              grant;
  logic              done;
  logic              bus_error;
  logic [  XLEN-1:0] pte;
  // Observe results directly at the DUT boundary.
  wire  [       1:0] valid;
  wire  [       1:0] fault;
  wire  [       1:0] access_error;
  wire  [       1:0] read_request;
  wire  [  XLEN-1:0] pointer      [0:1];
  wire  [  XLEN-1:0] physical     [0:1];
  wire  [2*XLEN+4:0] returned     [0:1];

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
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
      .rst_ni        (rstn),
      .clear_i       (clear),
      .fence_i       (fence),
      .context_i     (vm_context),
      .privilege_i   (privilege),
      .request_i     (request[path]),
      .payload_i     (payload),
      .valid_o       (valid[path]),
      .payload_o     (returned[path]),
      .address_o     (physical[path]),
      .fault_o       (fault[path]),
      .access_error_o(access_error[path]),
      .denied_i      (denied),
      .read_o        (read_request[path]),
      .pointer_o     (pointer[path]),
      .grant_i       (grant),
      .done_i        (done),
      .error_i       (bus_error),
      .entry_i       (pte)
    );
  end

  //////////////////////////////////////////////////////////////////////////////
  // Classes
  //////////////////////////////////////////////////////////////////////////////
  // Every item contains its own independent PTE sequence and expected outcome.
  class walk_transaction;
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Keep the request identifier, inputs and expected result together.
    int unsigned tag;
    bit fetch;
    bit [1:0] mode;
    bit [4:0] controls;
    bit store;
    bit deny_access;
    bit failed;
    bit [31:0] locations[$];
    bit [31:0] entries[$];
    bit [2:0] outcome;
    bit [31:0] translation;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Initialize the request from the directed scenario.
    function new(
    // Select the access path, privilege mode and request controls.
                 input int unsigned number,  // Directed scenario index.
                 input bit instruction_path,  // Select the fetch port.
                 input bit [1:0] privilege_mode,  // Effective privilege mode.
                 input bit [4:0] overrides,  // Access permission overrides.
                 input bit write_en  // Store request flag.
                   );
      tag      = number;
      fetch    = instruction_path;
      mode     = privilege_mode;
      controls = overrides;
      store    = write_en;
    endfunction

    // Append the expected PTE address and the planned memory response.
    function void add_read(
    // Specify the address, PTE data and bus fault indication.
                           input bit [31:0] address,  // Expected PTE location.
                           input bit [31:0] entry,  // Planned table entry.
                           input bit bus_fault  // Inject an access error.
                             );
      if (entries.size() == 3 || failed) begin
        $fatal(1, "Invalid page table response plan");
      end
      locations.push_back(address);
      entries.push_back(entry);
      failed = bus_fault;
    endfunction

    // Set the expected translation and completion status.
    function void predict(
    // Describe the outcome and physical address.
                          input bit [2:0] status,  // Predicted status bits.
                          input bit [31:0] expected  // Reference value.
                            );
      outcome     = status;
      translation = expected;
    endfunction
  endclass

  // Keep the address translations independent of the selected DUT implementation.
  class walk_generator;
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Keep the directed stimulus state private to the generator.
    local walk_transaction pending[$];

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Populate the queue with precomputed reference vectors.
    function new();
      // Hold the request for the current transaction.
      walk_transaction req;
      req = new(0, 0, 1, 0, 0);
      req.add_read(ROOT_PTE, 32'h801, 0);
      if (XLEN == 32) begin
        req.add_read(32'h28d0, 32'h08d15843, 0);
      end else begin
        req.add_read(32'h2048, 32'hc01, 0);
        req.add_read(32'h31a0, 32'h08d15843, 0);
      end
      req.predict(TRANSLATED, 32'h23456567);
      pending.push_back(req);
      // Check an intermediate Sv39 superpage or the matching Sv32 root leaf.
      req = new(1, 0, 1, 0, 0);
      if (XLEN == 64) begin
        req.add_read(ROOT_PTE, 32'h801, 0);
        req.add_read(32'h2048, 32'h20000043, 0);
        req.predict(TRANSLATED, 32'h80034567);
      end else begin
        req.add_read(ROOT_PTE, 32'h20000043, 0);
        req.predict(TRANSLATED, ROOT_TRANSLATION);
      end
      pending.push_back(req);
      // Aligned superpage.
      req = new(2, 0, 1, 5'b00000, 0);
      req.add_read(ROOT_PTE, 32'h20000043, 0);
      req.predict(TRANSLATED, ROOT_TRANSLATION);
      pending.push_back(req);
      // Misaligned superpage.
      req = new(3, 0, 1, 5'b00000, 0);
      req.add_read(ROOT_PTE, 32'h20000443, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // Accessed bit clear.
      req = new(4, 0, 1, 5'b00000, 0);
      req.add_read(ROOT_PTE, 32'h20000003, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // Write with dirty bit clear.
      req = new(5, 0, 1, 5'b00000, 1);
      req.add_read(ROOT_PTE, 32'h20000047, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // Write with A and D set.
      req = new(6, 0, 1, 5'b00000, 1);
      req.add_read(ROOT_PTE, 32'h200000c7, 0);
      req.predict(TRANSLATED, ROOT_TRANSLATION);
      pending.push_back(req);
      // Read of execute-only page without MXR.
      req = new(7, 0, 1, 5'b00000, 0);
      req.add_read(ROOT_PTE, 32'h20000049, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // Read of execute-only page with MXR.
      req = new(8, 0, 1, 5'b00001, 0);
      req.add_read(ROOT_PTE, 32'h20000049, 0);
      req.predict(TRANSLATED, ROOT_TRANSLATION);
      pending.push_back(req);
      // Supervisor reading user memory with SUM clear.
      req = new(9, 0, 1, 5'b00000, 0);
      req.add_read(ROOT_PTE, 32'h20000053, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // Supervisor reading user memory with SUM set.
      req = new(10, 0, 1, 5'b00010, 0);
      req.add_read(ROOT_PTE, 32'h20000053, 0);
      req.predict(TRANSLATED, ROOT_TRANSLATION);
      pending.push_back(req);
      // Supervisor cannot execute user memory even with SUM.
      req = new(11, 1, 1, 5'b00010, 0);
      req.add_read(ROOT_PTE, 32'h20000059, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // User cannot read supervisor memory.
      req = new(12, 0, 0, 5'b00000, 0);
      req.add_read(ROOT_PTE, 32'h20000043, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // User instruction fetch.
      req = new(13, 1, 0, 5'b00000, 0);
      req.add_read(ROOT_PTE, 32'h20000059, 0);
      req.predict(TRANSLATED, ROOT_TRANSLATION);
      pending.push_back(req);
      // Read permission alone does not permit instruction fetch.
      req = new(14, 1, 1, 5'b00000, 0);
      req.add_read(ROOT_PTE, 32'h20000043, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // MPRV with MPP=S translates M-mode loads.
      req = new(15, 0, 3, 5'b10100, 0);
      req.add_read(ROOT_PTE, 32'h20000043, 0);
      req.predict(TRANSLATED, ROOT_TRANSLATION);
      pending.push_back(req);
      // MPRV with MPP=U enforces U permission.
      req = new(16, 0, 3, 5'b10000, 0);
      req.add_read(ROOT_PTE, 32'h20000043, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // MPRV never affects instruction fetch.
      req = new(17, 1, 3, 5'b10000, 0);
      req.predict(TRANSLATED, 32'h41234567);
      pending.push_back(req);
      // M-mode ignores translation without MPRV.
      req = new(18, 0, 3, 5'b00000, 0);
      req.predict(TRANSLATED, 32'h41234567);
      pending.push_back(req);
      // Reserved write-only PTE.
      req = new(19, 0, 1, 5'b00000, 1);
      req.add_read(ROOT_PTE, 32'h200000c5, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // Invalid PTE.
      req = new(20, 0, 1, 5'b00000, 0);
      req.add_read(ROOT_PTE, 32'h20000000, 0);
      req.predict(PAGE_FAULT, 0);
      pending.push_back(req);
      // PMP or PMA denied the root PTE read.
      req             = new(21, 0, 1, 5'b00000, 0);
      req.deny_access = 1;
      req.predict(ACCESS_ERROR, 0);
      pending.push_back(req);
      // Instruction PTE read denied by protection checks.
      req             = new(22, 1, 1, 5'b00000, 0);
      req.deny_access = 1;
      req.predict(ACCESS_ERROR, 0);
      pending.push_back(req);
      // Bus fault after PTE grant.
      req = new(23, 0, 1, 5'b00000, 0);
      req.add_read(ROOT_PTE, 32'h00000000, 1);
      req.predict(ACCESS_ERROR, 0);
      pending.push_back(req);
    endfunction

    // Return the next directed request and reject excess traffic.
    virtual function walk_transaction next_item();
      if (!pending.size()) begin
        $fatal(1, "Missing translation request");
      end
      return pending.pop_front();
    endfunction

    // Reject entries left over at the transaction boundary.
    function void drain();
      if (pending.size() != 0) begin
        $fatal(1, "Unissued translation request");
      end
    endfunction
  endclass

  // Commands and PTE responses are held stable around each active edge.
  class walk_driver;
    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Advance the driver and the DUT through one clock cycle.
    task tick();
      #4 clk = 1;
      #5 clk = 0;
      #1;
    endtask

    // Return control inputs to idle and release reset before issuing requests.
    task reset_unit();
      clk        = 0;
      rstn       = 0;
      clear      = 0;
      fence      = 0;
      vm_context = 0;
      privilege  = 0;
      request    = 0;
      payload    = 0;
      denied     = 0;
      grant      = 0;
      done       = 0;
      bus_error  = 0;
      pte        = 0;
      tick();
      rstn = 1;
    endtask

    // Apply the transaction at the DUT boundary.
    virtual task drive(input walk_transaction req);
      fence = 1;
      tick();
      fence      = 0;
      privilege  = req.mode;
      vm_context = {1'b1, {(XLEN - 2) {1'b0}}, 1'b1, req.controls};
      payload    = {XLEN'(32'h41234567), 4'b1010, req.store, XLEN'(32'h12345678)};
      request    = req.fetch ? 2'b10 : 2'b01;
      #1;
    endtask

    // Deassert the walker request after sampling.
    task release_request();
      tick();
      request = 0;
      payload = 0;
      #1;
    endtask

    // Exercise the denied page-table access path.
    task refuse_access();
      denied = 1;
      tick();
      denied = 0;
    endtask

    // Grant the pending memory access.
    task grant_access();
      grant = 1;
      tick();
      grant = 0;
      tick();
    endtask

    // Return a page-table entry or an access fault.
    task supply(
    // Select the memory value and fault status.
                input logic [31:0] value,  // Returned PTE.
                input bit failed  // Bus error flag.
                  );
      pte       = XLEN'(value);
      done      = !failed;
      bus_error = failed;
      tick();
      done      = 0;
      bus_error = 0;
      pte       = '0;
    endtask

    // Complete the response handshake.
    task close_request();
      request = 0;
      tick();
    endtask
  endclass

  // Preserve all response bits from both walkers, including unknown levels.
  class walk_monitor;
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Retain independent observations until the scoreboard consumes them.
    logic [2:0] status;
    logic [2:0] other_status;
    logic [1:0] reads;
    logic [XLEN-1:0] location;
    logic [XLEN-1:0] translation;
    logic [2*XLEN+4:0] replay;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Snapshot the observable DUT response for independent checking.
    function void capture(input bit fetch);
      status       = {valid[fetch], fault[fetch], access_error[fetch]};
      other_status = {valid[!fetch], fault[!fetch], access_error[!fetch]};
      reads        = read_request;
      location     = pointer[fetch];
      translation  = physical[fetch];
      replay       = returned[fetch];
    endfunction
  endclass

  // A read must remain outstanding until granted. Each walk has one completion.
  class walk_scoreboard;
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Track completed checks and scenario coverage.
    local int unsigned checked;
    local bit [2:0] statuses;
    local bit [1:0] paths;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Reject unexpected activity on the memory interface.
    function void quiet(input walk_monitor obs);  // Monitor for the page-table walk.
      if ({obs.status, obs.other_status, obs.reads} !== 8'b0) begin
        $fatal(1, "Unexpected response at translation %0d", checked);
      end
    endfunction

    // Check the requested page-table entry address.
    function void check_read(
    // Select the monitored path and expected entry address.
                             input walk_monitor obs,  // Page walk monitor.
                             input bit fetch,  // Instruction path selector.
                             input bit [31:0] expected  // Reference value.
                               );
      if (obs.reads !== (fetch ? 2'b10 : 2'b01) || obs.location !== XLEN'(expected) ||
          {obs.status, obs.other_status} !== 6'b0) begin
        $fatal(1, "Walk %0d PTE address %h expected %h", checked, obs.location, expected);
      end
    endfunction

    // Check the observed response against the current request.
    virtual function void check_response(
    // Use the transaction and the monitor for the same operation.
                                         input walk_transaction req,  // Issued request.
                                         input walk_monitor obs  // Page walk monitor.
                                           );
      if (req.tag != checked || obs.status !== req.outcome || {obs.other_status, obs.reads} !== 5'b0 ||
          obs.replay !== {XLEN'(32'h41234567), 4'b1010, req.store, XLEN'(32'h12345678)}) begin
        $fatal(1, "Walk %0d status %b expected %b", checked, obs.status, req.outcome);
      end
      if (req.outcome == TRANSLATED && obs.translation !== XLEN'(req.translation)) begin
        $fatal(1, "Walk %0d translation %h expected %h", checked, obs.translation, req.translation);
      end
      statuses |= obs.status;
      paths[req.fetch] = 1;
      checked++;
    endfunction

    // Require the complete set of directed checks before declaring success.
    function void finish_checks();
      if (checked != 24 || statuses != 3'b111 || paths != 2'b11) begin
        $fatal(1, "Incomplete walk scenario coverage");
      end
      $display("CLASSES page_walk XLEN=%0d checks=%0d", XLEN, checked);
    endfunction
  endclass

  // Stall the grant and the PTE response independently for every transfer.
  class walk_environment;
    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Own one set of cooperating agents for this test.
    local walk_driver driver;
    local walk_generator generator;
    local walk_monitor observer;
    local walk_scoreboard scoreboard;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Construct the driver, generator, monitor and scoreboard.
    function new();
      generator  = new();
      driver     = new();
      observer   = new();
      scoreboard = new();
      if (generator == null || driver == null || observer == null || scoreboard == null) begin
        $fatal(1, "Invalid walk environment");
      end
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // Drive the directed stream and verify every completed transaction.
    task run();
      // Hold the request for the current transaction.
      walk_transaction req;
      driver.reset_unit();
      observer.capture(0);
      scoreboard.quiet(observer);
      repeat (24) begin
        req = generator.next_item();
        if (req == null) begin
          $fatal(1, "Missing walk request");
        end
        driver.drive(req);
        if (req.deny_access || req.entries.size() != 0) begin
          observer.capture(req.fetch);
          if ({observer.status, observer.other_status} !== 6'b0) begin
            $fatal(1, "Early translation");
          end
          driver.release_request();
          if (req.deny_access) begin
            observer.capture(req.fetch);
            scoreboard.check_read(observer, req.fetch, ROOT_PTE);
            driver.refuse_access();
          end
          for (int level = 0; level < req.entries.size(); level++) begin
            observer.capture(req.fetch);
            scoreboard.check_read(observer, req.fetch, req.locations[level]);
            driver.tick();
            observer.capture(req.fetch);
            scoreboard.check_read(observer, req.fetch, req.locations[level]);
            driver.grant_access();
            observer.capture(req.fetch);
            scoreboard.quiet(observer);
            driver.supply(req.entries[level], req.failed && level == req.entries.size() - 1);
          end
        end
        #1;
        observer.capture(req.fetch);
        scoreboard.check_response(req, observer);
        driver.close_request();
        observer.capture(req.fetch);
        scoreboard.quiet(observer);
      end
      generator.drain();
      scoreboard.finish_checks();
    endtask
  endclass

  // Retain agent state for the lifetime of the testbench.
  walk_environment environment;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Run the environment at the selected processor width.
  initial begin : p_test
    if (XLEN != 32 && XLEN != 64) begin
      $fatal(1, "Unsupported XLEN");
    end
    environment = new();
    environment.run();
    $display("* PASSED 1");
    $finish;
  end

  // Terminate a stalled scenario.
  initial begin : p_timeout
    #100000;
    $fatal(1, "Walker timeout");
  end
endmodule
