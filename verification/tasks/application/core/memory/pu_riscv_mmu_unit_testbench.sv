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
//              Task-based verification                                       //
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

// Exercise the mmu component in isolation using the tasks methodology.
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

  // Count successful comparisons in execution order.
  integer samples;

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

  `include "pu_riscv_mmu_unit_tasks.svh"

  // Completion requires the full directed test, including the last comparison.
  initial begin : p_test
    // Drive the directed transactions before checking the final comparison count.
    run_scenarios();
    if (samples != ((XLEN == 32) ? 70 : 78)) begin
      $fatal(1, "Incomplete mmu sequence");
    end
    $display("TASKS mmu checks=%0d", samples);
    $display("* PASSED 1");
    $finish;
  end
endmodule
