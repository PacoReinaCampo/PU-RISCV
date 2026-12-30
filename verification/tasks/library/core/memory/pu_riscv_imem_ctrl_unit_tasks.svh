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

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples       = 0;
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
  check_value(parcel_valid_o[1:0], 2'b11);
  check_value(parcel_pc_o, 16'h100);
  check_value(parcel_o[31:0], 32'h0000_0013);
  check_value(err_o, 1'b0);
  check_value(misaligned_o, 0);
  check_value(page_fault_o, 0);

  // The fetch queue retains a stalled instruction until a pipeline flush.
  stall_i = 1'b1;
  tick();
  check_value(parcel_valid_o[1:0], 2'b11);
  check_value(parcel_pc_o, 16'h100);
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
  st_prv_i      = 'h1;
  vm_context_i  = {1'b1, {XLEN - 9{1'b0}}, 13'h40};
  nxt_pc_i      = 'h180;
  dcflush_rdy_i = 1'b1;
  tick();
  dcflush_rdy_i = 1'b0;
  #1;
  check_value(biu_stb_o, 64'h1);
  check_value(biu_adri_o, 64'h2000);
  check_value(biu_size_o, (XLEN == 32 ? 2 : 3));
  check_value(biu_we_o, 64'h0);
  check_value(biu_prot_o, 64'h3);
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
  check_value(parcel_valid_o[1:0], 64'h3);
  check_value(parcel_pc_o, 64'h180);
  check_value(biu_stb_o, 64'h0);
  tick();
  check_value(parcel_valid_o, 64'h0);

  // Move the root above both protection limits. The walker must not issue a read.
  vm_context_i  = {1'b1, {XLEN - 9{1'b0}}, 13'h200};
  dcflush_rdy_i = 1'b1;
  tick();
  dcflush_rdy_i = 1'b0;
  #1;
  check_value(biu_stb_o, 64'h0);
  tick();
  tick();
  check_value(page_fault_o, 64'h0);
  check_value(err_o, 64'h1);
  check_value(parcel_valid_o[1:0], 64'h3);
  check_value(parcel_pc_o, 64'h180);
  check_value(biu_stb_o, 64'h0);
endtask
