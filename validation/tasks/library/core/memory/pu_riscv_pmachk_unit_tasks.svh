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
//              PMA check unit tasks                                          //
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
// Check responses and drive directed scenarios for pmachk in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "pmachk sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  samples       = 0;
  pma_cfg_i     = '0;
  pma_adr_i     = '0;
  instruction_i = '0;
  req_i         = '0;
  adr_i         = '0;
  size_i        = '0;
  lock_i        = '0;
  we_i          = '0;
  misaligned_i  = '0;
  tick();
  tick();


  // Restrict the first 4 KiB to cacheable read-only main memory with TOR matching.
  pma_cfg_i[0] = 14'h1901;
  pma_adr_i[0] = 'h400;
  req_i        = 1'b1;
  adr_i        = 'hffc;
  size_i       = 3'd2;
  #1;
  check_value(exception_o, 1'b0);
  check_value(is_cache_access_o, 1'b1);
  check_value(is_ext_access_o, 1'b0);
  check_value(pma_o, 14'h1961);
  we_i = 1'b1;
  #1;
  check_value(exception_o, 1'b1);
  check_value(is_cache_access_o, 1'b0);

  // The first address beyond the exclusive upper bound is inaccessible.
  we_i  = 1'b0;
  adr_i = 'h1000;
  #1;
  check_value(exception_o, 1'b1);
  adr_i        = 'h102;
  misaligned_i = 1'b1;
  #1;
  check_value(misaligned_o, 1'b1);
  check_value(is_cache_access_o, 1'b0);

  // Reclassify the same region as readable I/O, then tightly coupled memory.
  misaligned_i = 1'b0;
  adr_i        = 'h100;
  pma_cfg_i[0] = 14'h2801;
  #1;
  check_value(is_ext_access_o, 1'b1);
  check_value(is_cache_access_o, 1'b0);
  check_value(pma_o, 14'h2801);
  pma_cfg_i[0] = 14'h3801;
  #1;
  check_value(is_tcm_access_o, 1'b1);
  check_value(is_ext_access_o, 1'b0);
  check_value(pma_o, 14'h3861);

  // NAPOT spans the entire physical address space. A request may end at
  // its last byte, but it may not cross that byte and wrap to address zero.
  pma_cfg_i[0] = 14'h1903;
  pma_adr_i[0] = {XLEN{1'b1}} >> 3;
  adr_i        = '0;
  #1;
  check_value(exception_o, 1'b0);
  adr_i = {PLEN{1'b1}} - 3;
  #1;
  check_value(exception_o, 1'b0);
  check_value(is_cache_access_o, 1'b1);
  adr_i = '1;
  #1;
  check_value(exception_o, 1'b1);

  // A final-word NA4 range must include only the last four bytes.
  pma_cfg_i[0] = 14'h1902;
  pma_adr_i[0] = {XLEN{1'b1}} >> 2;
  adr_i        = {PLEN{1'b1}} - 3;
  #1;
  check_value(exception_o, 1'b0);
  adr_i = {PLEN{1'b1}} - 7;
  #1;
  check_value(exception_o, 1'b1);

  // TOR with a zero endpoint is empty. Follow 8-byte NAPOT by TOR at 8.
  pma_cfg_i[0] = 14'h1901;
  pma_adr_i[0] = '0;
  adr_i        = '0;
  #1;
  check_value(exception_o, 1'b1);
  pma_cfg_i[0] = 14'h1903;
  pma_cfg_i[1] = 14'h2801;
  pma_adr_i[1] = 'h4;
  adr_i        = 'h4;
  #1;
  check_value(is_cache_access_o, 1'b1);
  adr_i = 'h8;
  #1;
  check_value(is_ext_access_o, 1'b1);
  adr_i = 'h10;
  #1;
  check_value(exception_o, 1'b1);
endtask
