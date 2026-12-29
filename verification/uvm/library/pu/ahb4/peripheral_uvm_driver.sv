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
//              Driver                                                        //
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

// Run a bounded observation window. Only the tasks harness drives the processor.
class peripheral_uvm_driver extends uvm_driver #(peripheral_uvm_sequence_item);
  `uvm_component_utils(peripheral_uvm_driver)
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // The processor harness provides the observation interface.
  virtual pu_riscv_retire_if vif;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  function new(input string name,  // Instance name for the UVM hierarchy.
               input uvm_component parent);  // Owning component in the UVM hierarchy.
    super.new(name, parent);
  endfunction

  // Set up component dependencies before execution.
  function void build_phase(uvm_phase phase);  // Current UVM phase.
    super.build_phase(phase);
    if (!uvm_config_db#(virtual pu_riscv_retire_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("CONFIG", "Missing program observation interface")
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Observe execution during the active simulation phase.
  task run_phase(uvm_phase phase);  // Current UVM phase.
    forever begin
      seq_item_port.get_next_item(req);
      repeat (req.cycle) begin
        @(posedge vif.clk_i);
        if (vif.rst_ni === 1'b1 && vif.done_i === 1'b1) begin
          break;
        end
      end
      if (vif.done_i !== 1'b1) begin
        `uvm_fatal("TIMEOUT", "No accepted host completion")
      end
      // Drain all analysis callbacks for the terminal edge before releasing the sequence.
      @(negedge vif.clk_i);
      seq_item_port.item_done();
    end
  endtask
endclass
