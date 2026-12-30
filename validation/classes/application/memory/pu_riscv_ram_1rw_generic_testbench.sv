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
  import pu_riscv_ram_1rw_generic_classes_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Verification objects live for exactly one directed scenario.
  memory_transaction        request;
  memory_generator          generator;
  memory_driver             driver;
  memory_monitor            monitor;
  memory_scoreboard         scoreboard;
  memory_environment        environment;
  // Packed command returned before sampling the issue counter.
  logic              [78:0] command;
  // Raw payload before resizing to the DUT width.
  logic              [63:0] payload;
  // Raw lane enables.
  logic              [ 7:0] mask;
  // Drive the far end of the RAM when selected.
  logic                     write_last;
  logic                     read_last;
  // Pin controls for reset, enable, clear and transfer direction.
  logic                     flush;
  logic                     enable;
  logic                     read_enable;

  // Active-low reset and rising-edge clock.
  logic             rst_ni;
  // All requests change during the low phase.
  logic             clk_i;
  // Synchronous write request.
  logic             we_i;
  // Enabled byte lanes.
  logic [LANES-1:0] be_i;
  // New write payload.
  logic [DBITS-1:0] din_i;
  // Registered read response.
  wire  [DBITS-1:0] dout_o;
  // Address shared by read and write operations.
  logic [ABITS-1:0] addr_i;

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


  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Stop a stalled scenario even if no transaction completes.
  initial begin : p_timeout
    #10000;
    $fatal(1, "Memory test timeout");
  end

  // Drive on the low phase and sample after all nonblocking updates.
  initial begin : p_scenario
    generator   = new();
    driver      = new();
    request     = new();
    monitor     = new();
    scoreboard  = new(XLEN);
    environment = new(XLEN, 0, 0);
    if (generator == null || driver == null || request == null || monitor == null || scoreboard == null ||
        environment == null) begin
      $fatal(1, "Cannot construct memory environment");
    end
    clk_i = 0;
    repeat (environment.cycles) begin
      command = generator.next_ram();
      request.capture(generator.issued, command);
      driver.send(request.ordinal, request.command, monitor.observed);
      {rst_ni, flush, enable, we_i, read_enable, write_last, read_last, mask, payload} = driver.pins;

      din_i  = payload[DBITS-1:0];
      be_i   = mask[LANES-1:0];
      addr_i = {ABITS{write_last}};

      #5;
      clk_i = 1;
      #5;
      clk_i = 0;

      monitor.sample(dout_o, 4'b0000);
      scoreboard.compare_ram(monitor.observed, monitor.data, 0, 0);

    end
    environment.drain(generator.issued, driver.driven, scoreboard.received, scoreboard.checked);
    $display("* PASSED 1");
    $finish;
  end
endmodule
