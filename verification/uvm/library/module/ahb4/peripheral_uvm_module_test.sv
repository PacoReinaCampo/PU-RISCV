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
//              Module test                                                   //
//              UVM verification for AHB4                                     //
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

// Sample the module boundary directly rather than inferring debug progress from retirement.
interface pu_riscv_debug_if (
  // Sample acknowledged debug requests on the rising edge.
  input logic clk_i,
  input logic rst_ni,
  input logic debug_ack_i
);
endinterface

// Combine the common retirement checks with the module debug handshake.
package pu_riscv_module_pkg;
  import uvm_pkg::*;
  import pu_riscv_uvm_pkg::*;
  `include "uvm_macros.svh"

  //////////////////////////////////////////////////////////////////////////////
  // Classes
  //////////////////////////////////////////////////////////////////////////////
  // Check wrapper activity during the inherited retirement test.
  class pu_riscv_module_test extends peripheral_uvm_test;
    `uvm_component_utils(pu_riscv_module_test)

    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Count accepted commands only after the external reset sequence.
    virtual pu_riscv_debug_if debug_vif;
    int unsigned acknowledged;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    function new(input string name,  // Name used in the UVM hierarchy.
                 input uvm_component parent);  // Component that owns this instance.
      super.new(name, parent);
    endfunction

    // Prepare component dependencies before starting observation.
    function void build_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      super.build_phase(phase);
      if (!uvm_config_db#(virtual pu_riscv_debug_if)::get(this, "", "debug_vif", debug_vif)) begin
        `uvm_fatal("CONFIG", "Missing module debug interface")
      end
    endfunction

    ////////////////////////////////////////////////////////////////////////////
    // Tasks
    ////////////////////////////////////////////////////////////////////////////
    // The inherited run phase owns the objection and drains the terminal sample.
    task run_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      fork : blk_monitor_execution
        super.run_phase(phase);
        observe_debug();
      join
    endtask

    // Ignore startup transitions until reset has been asserted and released.
    task observe_debug();
      wait (debug_vif.rst_ni === 1'b0);
      wait (debug_vif.rst_ni === 1'b1);
      forever begin
        @(posedge debug_vif.clk_i);
        if ($isunknown(debug_vif.debug_ack_i)) begin
          `uvm_fatal("DEBUG", "Unknown debug handshake")
        end
        if (debug_vif.debug_ack_i) begin
          acknowledged++;
        end
      end
    endtask

    // Check that the required activity occurred before shutdown.
    function void check_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      super.check_phase(phase);
      if (acknowledged == 0) begin
        `uvm_error("DEBUG", "No acknowledged debug command on the module port")
      end
      $display("UVM MODULE debug=%0d", acknowledged);
    endfunction
  endclass
endpackage
