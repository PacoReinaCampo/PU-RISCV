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
//              Monitor                                                       //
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

// Ignore the initial high reset level until the harness has actually asserted reset.
class peripheral_uvm_monitor extends uvm_monitor;
  `uvm_component_utils(peripheral_uvm_monitor)
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // The processor harness provides the observation interface.
  virtual pu_riscv_retire_if vif;
  uvm_analysis_port #(peripheral_uvm_sequence_item) observed;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  function new(input string name,  // Instance name for the UVM hierarchy.
               input uvm_component parent);  // Owning component in the UVM hierarchy.
    super.new(name, parent);
    observed = new("observed", this);
  endfunction

  // Set up component dependencies before execution.
  function void build_phase(uvm_phase phase);  // Current UVM phase.
    super.build_phase(phase);
    if (!uvm_config_db#(virtual pu_riscv_retire_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("CONFIG", "Missing retirement interface")
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Observe execution during the active simulation phase.
  task run_phase(uvm_phase phase);  // Current UVM phase.
    // Simulation cycle relative to reset release.
    longint unsigned             cycle;
    peripheral_uvm_sequence_item sample_item;
    wait (vif.rst_ni === 1'b0);
    wait (vif.rst_ni === 1'b1);
    forever begin
      @(posedge vif.clk_i);
      cycle++;
      if (vif.rst_ni !== 1'b1) begin
        `uvm_fatal("RESET", "Unexpected reset during program execution")
      end
      if ($isunknown({vif.valid_i, vif.valid2_i, vif.done_i, vif.trap_i, vif.irq_i})) begin
        `uvm_fatal("CONTROL", "Unknown event qualifier")
      end
      if (vif.valid2_i && !vif.valid_i) begin
        `uvm_fatal("PAIR", "Younger event without a primary retirement")
      end
      // Publish a distinct factory object for each accepted slot. Only the
      // final item of the clock may signal host completion to subscribers.
      if ((vif.trap_i && vif.irq_i) || ((vif.trap_i || vif.irq_i) && (vif.valid_i || vif.done_i))) begin
        `uvm_fatal("REDIRECT", "Trap, interrupt, retirement and completion must be distinct events")
      end
      if (vif.valid_i || vif.done_i || vif.irq_i || vif.trap_i) begin
        for (int lane = 0; lane < (vif.valid2_i ? 2 : 1); lane++) begin
          sample_item           = peripheral_uvm_sequence_item::type_id::create("sample_item");
          sample_item.cycle     = cycle;
          sample_item.secondary = lane == 1;
          sample_item.trap      = vif.trap_i;
          sample_item.irq       = vif.irq_i;
          sample_item.valid     = lane == 1 ? vif.valid2_i : vif.valid_i;
          sample_item.pc        = lane == 1 ? vif.pc2_i : vif.pc_i;
          sample_item.instr     = lane == 1 ? vif.instr2_i : vif.instr_i;
          sample_item.done      = vif.done_i && (lane == 1 || !vif.valid2_i);
          sample_item.status    = vif.status_i;
          observed.write(sample_item);
        end
      end
    end
  endtask
endclass
