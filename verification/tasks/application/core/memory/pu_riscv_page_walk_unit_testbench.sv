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
//              Task-based verification                                       //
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
  // Count all completed vectors independently of the timeout.
  integer              samples;
  // Drive explicit operands and control inputs for each scenario.
  logic                clk;
  logic                rstn;
  logic                clear;
  logic                fence;
  logic   [  XLEN+4:0] vm_context;
  logic   [       1:0] privilege;
  logic   [       1:0] request;
  logic   [2*XLEN+4:0] payload;
  logic   [2*XLEN+4:0] original;
  logic                denied;
  logic                grant;
  logic                done;
  logic                bus_error;
  logic   [  XLEN-1:0] pte;
  logic                fetch;
  // Observe results directly at the DUT boundary.
  wire    [       1:0] valid;
  wire    [       1:0] fault;
  wire    [       1:0] access_error;
  wire    [       1:0] read_request;
  wire    [  XLEN-1:0] pointer      [0:1];
  wire    [  XLEN-1:0] physical     [0:1];
  wire    [2*XLEN+4:0] returned     [0:1];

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
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Advance one cycle and sample after nonblocking assignments have settled.
  task automatic tick;
    #4;
    clk = 1;
    #5;
    clk = 0;
    #1;
  endtask

  // Keep the previous cached mapping out of each independent scenario.
  task automatic start_walk(input logic instruction_path,  // Select instruction fetch or data access.
                            input logic [1:0] mode,  // Privilege of the requester.
                            input logic [4:0] controls,  // Permission overrides for this translation.
                            input logic store);  // Request write access when set.
    fence = 1;
    tick();
    fence      = 0;
    fetch      = instruction_path;
    privilege  = mode;
    vm_context = {1'b1, {(XLEN - 2) {1'b0}}, 1'b1, controls};
    original   = {XLEN'(32'h41234567), 4'b1010, store, XLEN'(32'h12345678)};
    payload    = original;
    request    = fetch ? 2'b10 : 2'b01;
    #1;
  endtask

  // Change the live payload after acceptance to check the replay register.
  task automatic accept_walk;
    if ({valid, fault, access_error} !== 6'b0) begin
      $fatal(1, "Early translation %0d", samples);
    end
    tick();
    request = 0;
    payload = 0;
    #1;
  endtask

  task automatic check_read(input logic [31:0] expected);  // Expected response for this test vector.
    if (read_request !== (fetch ? 2'b10 : 2'b01) || pointer[fetch] !== XLEN'(expected) ||
        {valid, fault, access_error} !== 6'b0) begin
      $fatal(1, "Walk %0d PTE address %h expected %h", samples, pointer[fetch], expected);
    end
  endtask

  // Insert stalls before grant and before data, with no premature completion.
  task automatic respond(input logic [31:0] expected,  // Expected response for this test vector.
                         input logic [31:0] entry,  // Page table entry supplied by the test memory.
                         input logic failed);  // Inject a downstream error response.
    check_read(expected);
    tick();
    check_read(expected);
    grant = 1;
    tick();
    grant = 0;
    tick();
    if ({valid, fault, access_error, read_request} !== 8'b0) begin
      $fatal(1, "Response before data");
    end
    pte       = XLEN'(entry);
    done      = !failed;
    bus_error = failed;
    tick();
    done      = 0;
    bus_error = 0;
    pte       = 0;
  endtask

  // Distinguish translation failure from protection or bus errors on a PTE.
  task automatic expect_result(input logic [2:0] outcome,  // Expected translation status.
                               input logic [31:0] expected);  // Expected response for this test vector.
    #1;
    if ({valid[fetch], fault[fetch], access_error[fetch]} !== outcome ||
        {valid[!fetch], fault[!fetch], access_error[!fetch], read_request} !== 5'b0 ||
        returned[fetch] !== original) begin
      $fatal(1, "Walk %0d status %b expected %b", samples, {valid[fetch], fault[fetch], access_error[fetch]}, outcome);
    end
    if (outcome == TRANSLATED && physical[fetch] !== XLEN'(expected)) begin
      $fatal(1, "Walk %0d address %h expected %h", samples, physical[fetch], expected);
    end
    request = 0;
    tick();
    if ({valid, fault, access_error, read_request} !== 8'b0) begin
      $fatal(1, "Duplicate response");
    end
    samples = samples + 1;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Run the directed vectors and check the final response count.
  initial begin : p_test
    if (XLEN != 32 && XLEN != 64) begin
      $fatal(1, "Invalid XLEN");
    end
    samples    = 0;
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
    if ({valid, fault, access_error, read_request} !== 8'b0) begin
      $fatal(1, "Walker reset");
    end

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
    denied = 1;
    tick();
    denied = 0;
    expect_result(ACCESS_ERROR, 0);

    // Instruction PTE read denied by protection checks.
    start_walk(1, 1, 5'b00000, 0);
    accept_walk();
    check_read(ROOT_PTE);
    denied = 1;
    tick();
    denied = 0;
    expect_result(ACCESS_ERROR, 0);

    // Bus fault after PTE grant.
    start_walk(0, 1, 5'b00000, 0);
    accept_walk();
    respond(ROOT_PTE, 32'h00000000, 1);
    expect_result(ACCESS_ERROR, 0);

    if (samples != 24) begin
      $fatal(1, "Incomplete page_walk sequence");
    end
    $display("TASKS page_walk XLEN=%0d checks=%0d", XLEN, samples);
    $display("* PASSED 1");
    $finish;
  end

  // Bound completion independently of transaction-level checks.
  initial begin : p_timeout
    #100000;
    $fatal(1, "page_walk timeout");
  end
endmodule
