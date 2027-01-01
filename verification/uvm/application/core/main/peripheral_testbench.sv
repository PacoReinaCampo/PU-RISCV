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

// Extend the PU monitor and its bounded sequence at the core boundary.
`include "peripheral_uvm_interface.sv"
`include "peripheral_uvm_package.sv"
`include "peripheral_uvm_test.sv"

// Translate the harness signals into the virtual interfaces used by UVM.
module pu_riscv_observer #(
  // Optional precision sequence selected by the program driver.
  parameter integer P1_CHECK = 0
) (
  // Observe processor writeback and completion on the rising edge.
  input logic        clk_i,
  input logic        rst_ni,
  input logic        valid_i,
  // Faulting PCs and asynchronous redirects interrupt the sequential stream.
  input logic        trap_i,
  input logic        irq_i,
  input logic [63:0] pc_i,
  input logic [31:0] instr_i,
  // The younger slot is sampled on the same rising edge as the older slot.
  input logic        valid2_i,
  input logic [63:0] pc2_i,
  input logic [31:0] instr2_i,
  input logic        done_i,
  input logic [31:0] status_i
);
  import uvm_pkg::*;
  import pu_riscv_uvm_pkg::*;
  import pu_riscv_core_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Forward the same retirement stream to the UVM agent at every level.
  pu_riscv_retire_if u_observations (
    .clk_i   (clk_i),
    .rst_ni  (rst_ni),
    .valid_i (valid_i),
    .trap_i  (trap_i),
    .irq_i   (irq_i),
    .pc_i    (pc_i),
    .instr_i (instr_i),
    .valid2_i(valid2_i),
    .pc2_i   (pc2_i),
    .instr2_i(instr2_i),
    .done_i  (done_i),
    .status_i(status_i)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Publish all interfaces before the factory constructs the test.
  initial begin : p_run_uvm
    // Bind the writeback stream to the agent before construction.
    uvm_config_db#(virtual pu_riscv_retire_if)::set(null, "uvm_test_top.environment.agent.*", "vif", u_observations);
    // Start the configured test through the UVM factory.
    uvm_config_db#(int)::set(null, "uvm_test_top", "precision_profile", P1_CHECK);
    run_test("pu_riscv_core_test");
  end
endmodule
