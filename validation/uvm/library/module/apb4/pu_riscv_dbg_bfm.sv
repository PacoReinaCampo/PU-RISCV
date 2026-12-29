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
//              Debug BFM                                                     //
//              UVM verification for APB4                                     //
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

// Drive synchronous debug transfers and hold the core after a breakpoint.
module pu_riscv_dbg_bfm #(
  // Register data and physical address widths in bits.
  parameter XLEN = 64,
  parameter PLEN = 64
) (
  // The active-low reset clears the breakpoint latch asynchronously.
  input rstn,
  input clk,

  // A breakpoint immediately requests a stall.
  input cpu_bp_i,

  // Strobe, direction, payload and acknowledgement for the debug port.
  output                 cpu_stall_o,
  output reg             cpu_stb_o,
  output reg             cpu_we_o,
  output reg [PLEN -1:0] cpu_adr_o,
  output reg [XLEN -1:0] cpu_dat_o,
  input      [XLEN -1:0] cpu_dat_i,
  input                  cpu_ack_i
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Hold a stall until reset or an explicit release by the test.
  logic stall_cpu;

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////

  // The host verdict waits for a successful debug control readback.
  logic control_verified;

  // Sample only after the request has been driven for a full clock cycle.
  task automatic wait_ack;
    // Count elapsed rising edges for this request only.
    integer cycles;
    cycles = 0;
    do begin
      @(posedge clk);
      cycles = cycles + 1;
      if (rstn !== 1'b1 || cpu_stb_o !== 1'b1 || (^cpu_ack_i) === 1'bx) begin
        $fatal(1, "* FAILED: invalid debug handshake at %h", cpu_adr_o);
      end
      if (cycles >= 256 && !cpu_ack_i) begin
        $fatal(1, "* FAILED: debug acknowledgement timeout at %h", cpu_adr_o);
      end
    end while (cpu_ack_i !== 1'b1);
  endtask

  // Bound each single-step interval independently of the program watchdog.
  task automatic wait_stall;
    // Count elapsed rising edges for this request only.
    integer cycles;
    cycles = 0;
    while (stall_cpu !== 1'b1) begin
      if (rstn !== 1'b1 || stall_cpu !== 1'b0 || cycles >= 65536) begin
        $fatal(1, "* FAILED: debug stall missing or unknown");
      end
      @(posedge clk);
      cycles = cycles + 1;
    end
  endtask

  // Stall CPU
  task automatic stall;
    @(posedge clk);
    stall_cpu <= 1'b1;
  endtask

  // Unstall CPU
  task automatic unstall;
    @(posedge clk) stall_cpu <= 1'b0;
  endtask

  // Write to CPU (via DBG interface)
  task automatic write;
    input [PLEN-1:0] addr;  // address to write to
    input [XLEN-1:0] data;  // data to write

    // setup DBG bus
    @(posedge clk);
    cpu_stb_o <= 1'b1;
    cpu_we_o  <= 1'b1;
    cpu_dat_o <= data;
    cpu_adr_o <= addr;

    // wait for ack
    wait_ack();

    // clear DBG bus
    cpu_stb_o <= 1'b0;
    cpu_we_o  <= 1'b0;
  endtask

  // Read from CPU (via DBG interface)
  task automatic read;
    input [PLEN-1:0] addr;  // address to read from
    output [XLEN-1:0] data;  // data read from CPU

    // setup DBG bus
    @(posedge clk);
    cpu_stb_o <= 1'b1;
    cpu_we_o  <= 1'b0;
    cpu_adr_o <= addr;

    // wait for ack
    wait_ack();
    data = cpu_dat_i;

    // clear DBG bus
    cpu_stb_o <= 1'b0;
    cpu_we_o  <= 1'b0;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Start with no outstanding request.
  initial begin : p_idle_debug_port
    cpu_stb_o = 1'b0;
    cpu_we_o  = 1'b0;
    cpu_dat_o = '0;
    cpu_adr_o = '0;
  end

  // Check real acknowledged data, independently of write acceptance.
  task automatic verify_single_step;
    // Verify the enabled control bit after writing single-step mode.
    logic [XLEN-1:0] control;
    read('0, control);
    if (control !== XLEN'(1)) begin
      $fatal(1, "* FAILED: single-step readback %h", control);
    end
    control_verified <= 1'b1;
  endtask

  // A new reset epoch requires a new successful control transaction.
  always @(negedge rstn) begin : p_reset_readback
    control_verified <= 1'b0;
  end

  assign cpu_stall_o = cpu_bp_i | stall_cpu;

  // Latch the breakpoint so a short request survives the next cycle.
  always @(posedge clk, negedge rstn) begin : p_breakpoint_stall
    if (!rstn) begin
      stall_cpu <= 1'b0;
    end else if (cpu_bp_i) begin
      stall_cpu <= 1'b1;  // The unstall task releases this latch.
    end
  end
endmodule
