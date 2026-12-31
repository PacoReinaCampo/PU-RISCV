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
//              Scoreboard                                                    //
//              UVM verification for BackBone                                 //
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

// Check retirement integrity separately from the program's tohost self-check.
class peripheral_uvm_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(peripheral_uvm_scoreboard)
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Receive events and retain the ordering and completion state.
  uvm_analysis_imp #(peripheral_uvm_sequence_item, peripheral_uvm_scoreboard) actual;
  longint unsigned last_cycle;
  int unsigned retired;
  bit completed;
  // A second item must follow exactly one valid primary on the same clock.
  bit second_allowed;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  function new(input string name,  // Instance name for the UVM hierarchy.
               input uvm_component parent);  // Owning component in the UVM hierarchy.
    super.new(name, parent);
    actual = new("actual", this);
  endfunction

  // Consume the next observed event in cycle order.
  function void write(peripheral_uvm_sequence_item item);  // Sample from the analysis port.
    if (completed || (item.secondary ? (!item.valid || !second_allowed || item.cycle != last_cycle) :
                      item.cycle <= last_cycle)) begin
      `uvm_fatal("ORDER", "Late, duplicate or reordered event")
    end
    last_cycle     = item.cycle;
    second_allowed = item.valid && !item.secondary;
    if (item.valid) begin
      if ($isunknown(
          {item.pc, item.instr}
        ) || item.pc[0] || (item.instr[1:0] != 2'b11 && item.instr[6:0] != 7'h6d && item.instr[6:0] != 7'h65 &&
                            item.instr[6:0] != 7'h61)) begin
        `uvm_fatal("RETIRE", $sformatf("cycle=%0d pc=%h instr=%h", item.cycle, item.pc, item.instr))
      end
      retired++;
    end
    if (item.done) begin
      if (item.status !== 32'd1 || retired == 0) begin
        `uvm_fatal("HOST", $sformatf("status=%h retired=%0d", item.status, retired))
      end
      completed = 1;
    end
  endfunction

  // Require a checked completion before reporting.
  function void check_phase(uvm_phase phase);  // Current UVM phase.
    if (!completed) begin
      `uvm_error("DRAIN", "No checked host completion")
    end
  endfunction
endclass
