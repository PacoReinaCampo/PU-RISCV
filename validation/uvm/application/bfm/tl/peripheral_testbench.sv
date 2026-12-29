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
//              Testbench                                                     //
//              UVM verification for TileLink                                 //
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

// All adapters use the same normalized full-word readback event.
`include "peripheral_uvm_test.sv"

// Translate the harness signals into the virtual interfaces used by UVM.
module pu_riscv_bfm_observer (
  // Sample completed reads and the terminal event on the rising edge.
  input logic        clk_i,
  input logic        rst_ni,
  input logic        valid_i,
  input logic [63:0] address_i,
  input logic [63:0] expected_i,
  input logic [63:0] actual_i,
  input logic        done_i
);
  import uvm_pkg::*;
  import pu_riscv_bfm_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // The local driver owns all stimulus, including the response timeout.
  pu_riscv_bfm_if u_readbacks (
    .clk_i     (clk_i),
    .rst_ni    (rst_ni),
    .valid_i   (valid_i),
    .address_i (address_i),
    .expected_i(expected_i),
    .actual_i  (actual_i),
    .done_i    (done_i)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Publish the readback interface before UVM constructs the monitor.
  initial begin : p_run_uvm
    // Expose the local readback signals to the passive monitor.
    uvm_config_db#(virtual pu_riscv_bfm_if)::set(null, "uvm_test_top.monitor", "vif", u_readbacks);
    // Start the configured test through the UVM factory.
    run_test("pu_riscv_bfm_test");
  end
endmodule
