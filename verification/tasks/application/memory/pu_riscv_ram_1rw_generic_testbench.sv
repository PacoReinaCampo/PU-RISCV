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
//              RAM 1rw generic testbench                                     //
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

// Check synchronous transfers after the nonblocking updates have settled.
module pu_riscv_ram_1rw_generic_testbench #(
  // Architectural width selected by the simulation launcher.
  parameter integer XLEN  = 32,
  // RAM address width.
  parameter integer ABITS = 10,
  // Number of bits stored in each word.
  parameter integer DBITS = XLEN
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Replicate distinct byte patterns across both architectural widths.
  localparam integer LANES = DBITS / 8;
  // First memory word before masking.
  localparam [DBITS-1:0] FIRST = {LANES{8'hA5}};
  // Pattern at the opposite end of the address space.
  localparam [DBITS-1:0] LAST = {LANES{8'h3C}};
  // Expected result of updating only the least significant byte.
  localparam [DBITS-1:0] MERGED = {FIRST[DBITS-1:8], 8'h3C};

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Active-low reset and rising-edge clock.
  logic               rst_ni;
  // All requests change during the low phase.
  logic               clk_i;
  // Count successful checks before reporting completion.
  integer             checks;
  // Synchronous write request.
  logic               we_i;
  // Enabled byte lanes.
  logic   [LANES-1:0] be_i;
  // New write payload.
  logic   [DBITS-1:0] din_i;
  // Registered read response.
  wire    [DBITS-1:0] dout_o;
  // Address shared by read and write operations.
  logic   [ABITS-1:0] addr_i;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind the memory to the selected word size.
  pu_riscv_ram_1rw_generic #(
    .ABITS(ABITS),
    .DBITS(DBITS)
  ) u_memory (
    .rst_ni(rst_ni),
    .clk_i (clk_i),
    .addr_i(addr_i),
    // Keep requests active high throughout the agent. The VHDL single-port
    // RAM samples both write enable and per-byte strobes active low.
`ifdef PU_RISCV_VHDL
    .we_i  (~we_i),
    .be_i  (~be_i),
`else
    .we_i  (we_i),
    .be_i  (be_i),
`endif
    .din_i (din_i),
    .dout_o(dout_o)
  );

  `include "pu_riscv_ram_1rw_generic_tasks.svh"

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Stop a stalled scenario even if no transaction completes.
  initial begin : p_timeout
    #10000;
    $fatal(1, "Memory test timeout");
  end

  // Verify independent locations, collision timing and byte enables.
  initial begin : p_scenario
    checks = 0;
    clk_i  = 0;
    rst_ni = 0;
    we_i   = 0;
    be_i   = '0;
    din_i  = '0;
    addr_i = '0;
    tick();
    rst_ni = 1;
    we_i   = 1;
    be_i   = '1;
    din_i  = FIRST;
    tick();
    addr_i = '1;
    din_i  = LAST;
    tick();
    we_i   = 0;
    addr_i = '1;
    tick();
    check_word(LAST);

    // Check an update while the read address selects the same word.
    we_i  = 1;
    din_i = FIRST;
    tick();
    check_word(LAST);
    we_i = 0;
    tick();
    check_word(FIRST);

    // A masked write changes only byte zero. An empty mask changes nothing.
    addr_i = '0;
    we_i   = 1;
    be_i   = 1;
    din_i  = LAST;
    tick();
    we_i = 0;
    tick();
    check_word(MERGED);
    we_i  = 1;
    be_i  = '0;
    din_i = '0;
    tick();
    we_i = 0;
    tick();
    check_word(MERGED);
    addr_i = '1;
    tick();
    check_word(FIRST);
    if (checks != 6) begin
      $fatal(1, "Incomplete RAM test");
    end
    $display("TASKS pu_riscv_ram_1rw_generic checks=%0d", checks);
    $display("* PASSED 1");
    $finish;
  end
endmodule
