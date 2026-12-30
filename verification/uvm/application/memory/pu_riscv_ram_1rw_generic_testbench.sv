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
//              UVM verification                                              //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2022-2025 by the author(s)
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

// Bind the pu_riscv_ram_1rw_generic pins to the native memory verification agent.
module pu_riscv_ram_1rw_generic_testbench #(
  // Architectural width selected by the simulation launcher.
  parameter integer XLEN = 32
);
  import uvm_pkg::*;
  import pu_riscv_ram_1rw_generic_uvm_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Local interface and the registered response before zero extension.
  pu_riscv_ram_1rw_generic_if u_memory ();

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Response after the synchronous memory update.
  wire [XLEN-1:0] read_data;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Preserve all four data states at the selected width.
  assign u_memory.response = read_data;

  // Exercise the selected RTL with its native port contract.
  pu_riscv_ram_1rw_generic #(
    .ABITS(10),
    .DBITS(XLEN)
  ) u_dut (
    .rst_ni(u_memory.rst_n),
    .clk_i (u_memory.clk),
    .addr_i(u_memory.read_addr),
    // Keep requests active high throughout the agent. The VHDL single-port
    // RAM samples both write enable and per-byte strobes active low.
`ifdef PU_RISCV_VHDL
    .we_i  (~u_memory.push),
    .be_i  (~u_memory.strobes[XLEN/8-1:0]),
`else
    .we_i  (u_memory.push),
    .be_i  (u_memory.strobes[XLEN/8-1:0]),
`endif
    .din_i (u_memory.payload[XLEN-1:0]),
    .dout_o(read_data)
  );

  // RAM has no queue status outputs.
  assign u_memory.flags = '0;

  // Select the scenario and register the interface before UVM construction.
  initial begin : p_configure_test
    if (XLEN != 32 && XLEN != 64) begin
      $fatal(1, "Unsupported XLEN");
    end
    u_memory.memory_name  = "pu_riscv_ram_1rw_generic";
    u_memory.is_fifo      = 0;
    u_memory.is_dual      = 0;
    u_memory.forward_data = 0;
    u_memory.target_count = 11;
    u_memory.word_mask    = {XLEN{1'b1}};
    uvm_config_db#(virtual pu_riscv_ram_1rw_generic_if)::set(null, "uvm_test_top.environment.agent", "memory_vif",
                                                             u_memory);
    run_test("pu_riscv_ram_1rw_generic_test");
  end

  // Abort stalled sequences and missing handshakes.
  initial begin : p_timeout
    #10000;
    $fatal(1, "UVM memory test timeout");
  end
endmodule
