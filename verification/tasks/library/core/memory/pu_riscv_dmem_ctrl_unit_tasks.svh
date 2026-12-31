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
//              Data memory controller unit tasks                             //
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
// Check responses and drive directed scenarios for dmem_ctrl in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "dmem_ctrl sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// The uncached RV64 path registers one permission decision for an ordinary
// transfer. Page-table requests also occupy the probe register for one cycle.
task automatic check_permission_delay(input integer cycles);  // Quiet edges before the first permitted request.
  if (no_cache && XLEN == 64) begin
    repeat (cycles) begin
      check_value({biu_stb_o, mem_ack_o, mem_page_fault_o, mem_err_o, mem_misaligned_o}, 0);
      tick();
    end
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

// The virtual address selects root entry 256 in Sv32 and entry 1 in Sv39.
// An aligned superpage maps the request to physical address 0x180.
task automatic check_superpage;
  mem_adr_i = 'h4000_0180;
  mem_req_i = 1'b1;
  tick();
  mem_req_i = 1'b0;
  #1;
  check_permission_delay(2);
  accept_read((XLEN == 32) ? 'h2400 : 'h2008, (XLEN == 32) ? 3'd2 : 3'd3, 3'b011);

  // The PTE response belongs only to the walker.
  biu_q_i   = 'h43;
  biu_ack_i = 1'b1;
  tick();
  biu_ack_i = 1'b0;
  #1;
  check_value({biu_stb_o, mem_ack_o, mem_err_o, mem_page_fault_o}, 0);
  tick();
  check_permission_delay(1);
  accept_read('h180, 3'd2, 3'b011);
  biu_q_i   = 'h213;
  biu_ack_i = 1'b1;
  #1;
  check_value({mem_ack_o, mem_err_o, mem_page_fault_o, mem_misaligned_o}, 4'b1000);
  check_value(mem_q_o, 32'h213);
  tick();
  biu_ack_i = 1'b0;
  tick();
  check_value({biu_stb_o, mem_ack_o}, 0);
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
    mem_req_i     = '0;
    mem_adr_i     = '0;
    mem_size_i    = '0;
    mem_lock_i    = '0;
    mem_we_i      = '0;
    mem_d_i       = '0;
    cache_flush_i = '0;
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
  // Configure writable, uncached I/O below the 4 KiB TOR bound.
  st_prv_i     = 2'b11;
  pma_cfg_i[0] = 14'h2c01;
  pma_adr_i[0] = 'h400;
  mem_size_i   = 3'd2;
  mem_adr_i    = 'h180;
  mem_req_i    = 1'b1;
  tick();
  mem_req_i = 1'b0;
  #1;
  check_permission_delay(1);
  check_value(biu_stb_o, 1'b1);
  check_value(biu_adri_o, 16'h180);
  check_value(biu_size_o, 3'd2);
  check_value(biu_we_o, 1'b0);
  check_value(mem_ack_o, 1'b0);
  check_value(biu_d_o, 0);
  check_value(biu_lock_o, 0);
  check_value(biu_prot_o, 3);
  check_value(biu_type_o, 0);
  check_value(dcflush_rdy_o, 1);
  biu_stb_ack_i = 1'b1;
  tick();
  biu_stb_ack_i = 1'b0;
  biu_ack_i     = 1'b1;
  biu_q_i       = 'h89ab_cdef;
  #1;
  check_value(mem_ack_o, 1'b1);
  check_value(mem_q_o, 32'h89ab_cdef);
  check_value(mem_err_o, 1'b0);
  tick();
  biu_ack_i = 1'b0;

  // A misaligned word is rejected before a second BIU request.
  mem_adr_i = 'h181;
  mem_req_i = 1'b1;
  tick();
  mem_req_i = 1'b0;
  check_permission_delay(1);
  check_value(mem_misaligned_o, 1'b1);
  check_value(biu_stb_o, 1'b0);
  tick();

  // An address outside all PMA regions reports an access fault.
  mem_adr_i = 'h1000;
  mem_req_i = 1'b1;
  tick();
  mem_req_i = 1'b0;
  check_permission_delay(1);
  check_value(mem_err_o, 1'b1);
  check_value(mem_page_fault_o, 1'b0);
  check_value(biu_stb_o, 1'b0);
  tick();

  // Enable Sv32 or Sv39 with root page 2 and a readable 32 KiB TOR region.
  pma_cfg_i[0]    = 'h1e01;
  pma_adr_i[0]    = 'h2000;
  st_pmpcfg_i[0]  = 'hf;
  st_pmpaddr_i[0] = 'h2000;

  // MPRV with MPP=S must translate a data request made in machine mode.
  st_prv_i     = 'h3;
  vm_context_i = {1'b1, {XLEN - 9{1'b0}}, 13'h54};
  check_superpage();

  mem_adr_i = 'h180;
  mem_req_i = 1'b1;
  tick();
  mem_req_i = 1'b0;
  #1;
  check_permission_delay(2);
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
  check_value(mem_page_fault_o, 64'h1);
  check_value(mem_err_o, 64'h0);
  check_value(mem_ack_o, 64'h0);
  check_value(biu_stb_o, 64'h0);
  tick();
  check_value(mem_page_fault_o, 64'h0);

  // Move the root above both protection limits. The walker must not issue a read.
  vm_context_i = {1'b1, {XLEN - 9{1'b0}}, 13'h214};
  mem_req_i    = 1'b1;
  tick();
  mem_req_i = 1'b0;
  #1;
  check_permission_delay(2);
  check_value(biu_stb_o, 64'h0);
  tick();
  check_value(mem_page_fault_o, 64'h0);
  check_value(mem_err_o, 64'h1);
  check_value(mem_ack_o, 64'h0);
  check_value(biu_stb_o, 64'h0);
endtask
