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
//              Instruction memory controller unit tasks                      //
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

////////////////////////////////////////////////////////////////////////////////
// Tasks
////////////////////////////////////////////////////////////////////////////////
// Check responses and drive directed scenarios for imem_ctrl in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "imem_ctrl sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// RV64 registers permissions before both cache lookup and direct access.
// Page-table requests also occupy the probe register for one cycle.
task automatic check_permission_delay(input integer cycles);  // Quiet edges before the first permitted request.
  if (XLEN == 64) begin
    repeat (cycles) begin
      check_value({biu_stb_o, parcel_valid_o}, 0);
      tick();
    end
  end
endtask

// Only cached RV32 requests pay the launch delay before the walker.
// The other profiles apply the permission latency at the output instead.
task automatic check_launch_delay(input integer cycles);  // Registered permission latency.
  if (no_cache || XLEN == 64) begin
    check_permission_delay(cycles);
  end else begin
    check_value({biu_stb_o, parcel_valid_o}, 0);
    tick();
  end
endtask

// Sample both the initial request and two wait states before accepting.
task automatic accept_read(input logic [PLEN-1:0] address,  // Expected physical address.
                           input logic [2:0] size,  // Encoded BIU access size.
                           input logic [2:0] protection);  // Expected privilege and access kind.
  check_value(biu_adri_o, address);
  check_value({biu_stb_o, biu_we_o, biu_size_o, biu_prot_o}, {1'b1, 1'b0, size, protection});
  repeat (2) begin
    tick();
    check_value(biu_adri_o, address);
    check_value({biu_stb_o, biu_we_o, biu_size_o, biu_prot_o}, {1'b1, 1'b0, size, protection});
  end
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;
endtask

// Flush a pending virtual fetch and reject both leaked PTE reads and parcels.
task automatic check_redirect(input bit after_probe);  // Select the cancellation edge.
  nxt_pc_i      = 'h1000;
  dcflush_rdy_i = 1'b1;
  tick();
  dcflush_rdy_i = 1'b0;
  if (after_probe) begin
    check_permission_delay(1);
  end else begin
    check_value({biu_stb_o, parcel_valid_o}, 0);
  end
  flush_i = 1'b1;
  tick();
  flush_i = 1'b0;
  repeat (3) begin
    check_value({biu_stb_o, parcel_valid_o}, 0);
    tick();
  end
endtask

// The virtual address selects root entry 256 in Sv32 and entry 1 in Sv39.
// An aligned superpage maps the request to physical address 0x180.
task automatic check_superpage;
  if (!no_cache || XLEN == 64) begin
    check_redirect(no_cache);
  end
  // Cached RV64 must also cancel after the translation probe is registered.
  if (!no_cache && XLEN == 64) begin
    check_redirect(1'b1);
  end

  nxt_pc_i      = 'h4000_0180;
  dcflush_rdy_i = 1'b1;
  tick();
  dcflush_rdy_i = 1'b0;
  #1;
  check_launch_delay(2);
  accept_read((XLEN == 32) ? 'h2400 : 'h2008, (XLEN == 32) ? 3'd2 : 3'd3, 3'b011);

  // The PTE response belongs only to the walker.
  biu_q_i   = 'h49;
  biu_ack_i = 1'b1;
  tick();
  biu_ack_i = 1'b0;
  #1;
  check_value({biu_stb_o, parcel_valid_o}, 0);
  tick();
  check_permission_delay(1);
  accept_read('h180, 3'd2, 3'b010);
  biu_q_i   = 'h213;
  biu_ack_i = 1'b1;
  tick();
  biu_ack_i = 1'b0;
  #1;
  check_value({parcel_valid_o, page_fault_o, err_o, misaligned_o}, 7'b0011_000);
  check_value(parcel_pc_o, 32'h4000_0180);
  check_value(parcel_o[31:0], 32'h213);
  flush_i = 1'b1;
  tick();
  flush_i = 1'b0;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples = 0;
  // Run both configurations with independent reset and identical stimulus.
  for (int profile = 0; profile < 2; profile++) begin
    no_cache      = profile != 0;
    rst_ni        = '0;
    clk_i         = '0;
    pma_cfg_i     = '0;
    pma_adr_i     = '0;
    nxt_pc_i      = '0;
    stall_i       = '0;
    flush_i       = '0;
    cache_flush_i = '0;
    dcflush_rdy_i = '0;
    st_pmpcfg_i   = '0;
    st_pmpaddr_i  = '0;
    st_prv_i      = '0;
    biu_stb_ack_i = '0;
    biu_d_ack_i   = '0;
    biu_adro_i    = '0;
    biu_q_i       = '0;
    biu_ack_i     = '0;
    biu_err_i     = '0;
    vm_context_i  = '0;
    tick();
    tick();
    rst_ni = 1;
    #1;

    run_profile();
  end
endtask

// Replay one controller profile from its reset state.
task automatic run_profile;
  // Configure executable uncached memory. No fetch may start during a data flush.
  st_prv_i     = 2'b11;
  pma_cfg_i[0] = 14'h1e01;
  pma_adr_i[0] = 'h400;
  nxt_pc_i     = 'h100;
  #1;
  check_value(stall_nxt_pc_o, 1'b1);
  check_value(parcel_valid_o, 1'b0);
  dcflush_rdy_i = 1'b1;
  #1;
  check_value(stall_nxt_pc_o, 1'b0);
  tick();
  dcflush_rdy_i = 1'b0;
  #1;
  check_launch_delay(1);
  check_value(biu_stb_o, 1'b1);
  check_value(biu_adri_o, 16'h100);
  check_value(biu_we_o, 1'b0);
  check_value(biu_size_o, 3'd2);
  check_value(biu_d_o, 0);
  check_value(biu_lock_o, 0);
  check_value(biu_prot_o, 2);
  check_value(biu_type_o, 0);
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;
  biu_q_i       = 'h0000_0013;
  biu_ack_i     = 1'b1;
  tick();
  biu_ack_i = 1'b0;
  #1;
  check_value(parcel_valid_o, 4'b0011);
  check_value(parcel_pc_o, 16'h100);
  check_value(parcel_o[31:0], 32'h0000_0013);
  check_value(err_o, 1'b0);
  check_value(misaligned_o, 0);
  check_value(page_fault_o, 0);

  // Hold the lower word through backpressure while the second request is pending.
  stall_i = 1'b1;
  tick();
  check_value(parcel_valid_o, 4'b0011);
  check_value(parcel_pc_o, 16'h100);
  // Reopen the queue with a different input PC. The pending half must
  // still use the saved address and a separate protected word read.
  stall_i       = 1'b0;
  nxt_pc_i      = 'h108;
  dcflush_rdy_i = 1'b1;
  #1;
  check_value(stall_nxt_pc_o, 1'b1);
  tick();
  // Expose queue backpressure while the saved upper request is registered.
  check_value(stall_nxt_pc_o, !no_cache);
  dcflush_rdy_i = 1'b0;
  #1;
  check_value(parcel_valid_o, 4'b0000);
  check_launch_delay(1);
  check_value(biu_stb_o, 1'b1);
  check_value(biu_adri_o, 16'h104);
  check_value(biu_we_o, 1'b0);
  check_value(biu_size_o, 3'd2);
  check_value(biu_prot_o, 2);
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;
  // Poison the unselected lane of a 64-bit bus response.
  biu_q_i       = XLEN == 64 ? XLEN'(64'h0010_0093_ffff_ffff) : XLEN'(32'h0010_0093);
  biu_ack_i     = 1'b1;
  tick();
  biu_ack_i = 1'b0;
  #1;
  check_value(parcel_valid_o, 4'b0011);
  check_value(parcel_pc_o, 16'h104);
  check_value(parcel_o[31:0], 32'h0010_0093);
  check_value(err_o, 1'b0);
  check_value(misaligned_o, 1'b0);
  check_value(page_fault_o, 1'b0);
  stall_i = 1'b1;
  flush_i = 1'b1;
  tick();
  check_value(parcel_valid_o, 1'b0);
  stall_i = 1'b0;
  flush_i = 1'b0;

  // Enable Sv32 or Sv39 with root page 2 and a readable 32 KiB TOR region.
  pma_cfg_i[0]    = 'h1e01;
  pma_adr_i[0]    = 'h2000;
  st_pmpcfg_i[0]  = 'hf;
  st_pmpaddr_i[0] = 'h2000;

  // A supervisor fetch must issue a PTE read, not an instruction read.
  st_prv_i     = 'h1;
  vm_context_i = {1'b1, {XLEN - 9{1'b0}}, 13'h40};
  check_superpage();

  nxt_pc_i      = 'h180;
  dcflush_rdy_i = 1'b1;
  tick();
  dcflush_rdy_i = 1'b0;
  #1;
  check_launch_delay(2);
  check_value(biu_stb_o, 64'h1);
  check_value(biu_adri_o, 64'h2000);
  check_value(biu_size_o, (XLEN == 32 ? 2 : 3));
  check_value(biu_we_o, 64'h0);
  check_value(biu_prot_o, 64'h3);

  // The permitted PTE read must survive backpressure as a supervisor read.
  repeat (2) begin
    tick();
    check_value(biu_adri_o, 64'h2000);
    check_value({biu_stb_o, biu_we_o, biu_size_o, biu_prot_o}, (XLEN == 32) ? 8'b1_0_010_011 : 8'b1_0_011_011);
  end
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;

  // An invalid root PTE produces a page fault without a final bus access.
  biu_q_i   = '0;
  biu_ack_i = 1'b1;
  tick();
  biu_ack_i = 1'b0;
  #1;
  tick();
  check_value(page_fault_o, 64'h1);
  check_value(err_o, 64'h0);
  check_value(parcel_valid_o, 4'b0011);
  check_value(parcel_pc_o, 64'h180);
  check_value(biu_stb_o, 64'h0);
  tick();
  check_value(parcel_valid_o, 64'h0);

  // A page fault redirects the fetch stream. Cancel the queued 0x184
  // request before changing the translation context and restarting at 0x180.
  flush_i = 1'b1;
  tick();
  flush_i = 1'b0;
  #1;
  check_value(parcel_valid_o, 4'b0000);
  check_value(biu_stb_o, 1'b0);

  // Move the root above both protection limits. The walker must not issue a read.
  vm_context_i  = {1'b1, {XLEN - 9{1'b0}}, 13'h200};
  dcflush_rdy_i = 1'b1;
  tick();
  dcflush_rdy_i = 1'b0;
  #1;
  check_launch_delay(2);
  check_value(biu_stb_o, 64'h0);
  tick();
  tick();
  check_value(page_fault_o, 64'h0);
  check_value(err_o, 64'h1);
  check_value(parcel_valid_o, 4'b0011);
  check_value(parcel_pc_o, 64'h180);
  check_value(biu_stb_o, 64'h0);
endtask
