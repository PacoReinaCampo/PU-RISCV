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
//              MMU scenario                                                  //
//              Class-based verification                                      //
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
// Hold the request across stalled grants and delay the returned PTE.
// A PTE response must not be interpreted until its completion qualifier.
task automatic read_entry(input logic [PLEN-1:0] pointer,  // Expected physical PTE address.
                          input logic [XLEN-1:0] entry);  // PTE returned on completion.
  repeat (3) begin
    check_value(walk_status, 4'b1000);
    check_value(walk_pointer, pointer);
    tick();
  end
  walk_grant = 1'b1;
  tick();
  walk_grant = 1'b0;
  check_value(walk_status, 0);
  walk_entry = '1;
  tick();
  check_value(walk_status, 0);
  walk_entry = entry;
  walk_done  = 1'b1;
  tick();
  walk_done  = 1'b0;
  walk_entry = '0;
endtask

// Use fixed PTE addresses and physical results rather than the RTL index logic.
task automatic check_translation;
  // Select the root address and executable PTE for the active page-table format.
  logic [PLEN-1:0] root_pointer;
  logic [XLEN-1:0] leaf_entry;
  root_pointer = (XLEN == 32) ? 'h2808 : 'h2010;
  leaf_entry   = (XLEN == 32) ? XLEN'(32'h159e_2449) : XLEN'(64'h0002_848d_159e_2449);

  // The MMU forwards the second request even when its metadata differs.
  vreq_i  = 1'b1;
  vadr_i  = 'h104;
  vsize_i = 3'd1;
  vlock_i = 1'b0;
  vprot_i = 3'b010;
  vwe_i   = 1'b0;
  vd_i    = '0;
  tick();
  check_value({preq_o, psize_o, plock_o, pprot_o, pwe_o}, 9'b1_001_0_010_0);
  check_value(padr_o, 'h104);
  vreq_i = 1'b0;

  // Translate an executable, accessed page under supervisor privilege.
  walk_input   = {XLEN'(32'h80a0_3abc), 5'b00100, XLEN'(32'hfeed_f00d)};
  walk_request = 1'b1;
  tick();
  walk_request = 1'b0;
  walk_input   = '0;
  read_entry(root_pointer, 'hc01);
  if (XLEN == 64) begin
    read_entry('h3028, 'h1001);
  end
  read_entry((XLEN == 32) ? 'h380c : 'h4018, leaf_entry);
  check_value(walk_status, 4'b0100);
  check_value(walk_address, (XLEN == 32) ? 64'h5678_9abc : 64'h000a_1234_5678_9abc);
  check_value(walk_output[2*XLEN+4:XLEN+5], 32'h80a0_3abc);
  check_value(walk_output[XLEN+4:XLEN], 5'b00100);
  check_value(walk_output[XLEN-1:0], 32'hfeed_f00d);
  tick();
  check_value(walk_status, 0);

  // Change only the byte offset. A fence must prevent reuse of that hit.
  walk_input   = {XLEN'(32'h80a0_3020), 5'b00100, XLEN'(0)};
  walk_request = 1'b1;
  #1;
  check_value(walk_status, 4'b0100);
  check_value(walk_address, (XLEN == 32) ? 64'h5678_9020 : 64'h000a_1234_5678_9020);
  tick();
  walk_fence = 1'b1;
  #1;
  check_value(walk_status, 0);
  tick();
  walk_request = 1'b0;
  walk_fence   = 1'b0;
  // A readable but non-executable aligned superpage must fault on fetch.
  read_entry(root_pointer, 'h1000_0043);
  check_value(walk_status, 4'b0010);
  tick();
  check_value(walk_status, 0);

  // Permission denial before the bus grant and a read error after the
  // grant must both produce one access error without a page fault.
  walk_request = 1'b1;
  tick();
  walk_request = 1'b0;
  check_value(walk_status, 4'b1000);
  walk_denied = 1'b1;
  tick();
  walk_denied = 1'b0;
  check_value(walk_status, 4'b0001);
  tick();
  check_value(walk_status, 0);
  walk_request = 1'b1;
  tick();
  walk_request = 1'b0;
  walk_grant   = 1'b1;
  tick();
  walk_grant = 1'b0;
  check_value(walk_status, 0);
  walk_error = 1'b1;
  tick();
  walk_error = 1'b0;
  check_value(walk_status, 4'b0001);
  tick();
  check_value(walk_status, 0);

  // Cancel an outstanding read, request a different mapping and drain the
  // old error before accepting any response for the replacement request.
  walk_request = 1'b1;
  tick();
  walk_request = 1'b0;
  walk_grant   = 1'b1;
  tick();
  walk_grant = 1'b0;
  walk_clear = 1'b1;
  tick();
  walk_clear = 1'b0;
  check_value(walk_status, 0);
  walk_input   = {XLEN'(32'h0040_0120), 5'b00100, XLEN'(0)};
  walk_request = 1'b1;
  tick();
  walk_request = 1'b0;
  check_value(walk_status, 0);
  tick();
  check_value(walk_status, 0);
  walk_error = 1'b1;
  tick();
  walk_error = 1'b0;
  read_entry((XLEN == 32) ? 'h2004 : 'h2000, 'h1000_0049);
  check_value(walk_status, 4'b0100);
  check_value(walk_address, (XLEN == 32) ? 32'h4000_0120 : 32'h4040_0120);
  tick();
  check_value(walk_status, 0);
endtask

// Directed classes transactions for the mmu interface.
task automatic run_component_scenario;
  // The current translation stage forwards the virtual address unchanged.
  vreq_i  = 1'b1;
  vadr_i  = {1'b1, {(XLEN - 1) {1'b0}}};
  vsize_i = 3'd2;
  vlock_i = 1'b1;
  vprot_i = 3'b101;
  vwe_i   = 1'b1;
  vd_i    = 'h1234_abcd;
  tick();
  check_value(preq_o, 1'b1);
  check_value(padr_o, 64'd1 << (XLEN - 1));
  check_value(psize_o, 3'd2);
  check_value(plock_o, 1'b1);
  check_value(pprot_o, 3'b101);
  check_value(pwe_o, 1'b1);
  check_value(pd_o, 32'h1234_abcd);
  check_value(page_fault_o, 1'b0);

  // A clear kills the request. A later read starts a new address phase.
  clr_i = 1'b1;
  tick();
  check_value(preq_o, 1'b0);
  clr_i  = 1'b0;
  vwe_i  = 1'b0;
  vadr_i = 'h80;
  tick();
  check_value(preq_o, 1'b1);
  check_value(pwe_o, 1'b0);
  check_value(padr_o, 8'h80);
  vreq_i = 1'b0;
  tick();
  check_value(preq_o, 1'b0);
  check_translation();
endtask
