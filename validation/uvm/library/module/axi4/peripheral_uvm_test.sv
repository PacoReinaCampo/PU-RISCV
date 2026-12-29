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
//              Test                                                          //
//              UVM verification for AXI4                                     //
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

// The external runner accepts only a clean report with a checked terminal event.
class peripheral_uvm_test extends uvm_test;
  `uvm_component_utils(peripheral_uvm_test)
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Own the agent and its scoreboard for this test.
  peripheral_uvm_environment environment;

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
    environment = peripheral_uvm_environment::type_id::create("environment", this);
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Observe execution during the active simulation phase.
  task run_phase(uvm_phase phase);  // Current UVM phase.
    // Keep the test alive until the observation window closes.
    peripheral_uvm_sequence program_window;
    phase.raise_objection(this);
    program_window = peripheral_uvm_sequence::type_id::create("program_window");
    program_window.start(environment.agent.sequencer);
    phase.drop_objection(this);
  endtask

  // Publish success only after all UVM checks pass.
  function void report_phase(uvm_phase phase);  // Current UVM phase.
    // Include errors from all components in the final verdict.
    uvm_report_server reports;
    reports = uvm_report_server::get_server();
    if (environment.scoreboard.completed && reports.get_severity_count(
        UVM_ERROR
      ) == 0 && reports.get_severity_count(
        UVM_FATAL
      ) == 0) begin
      $display("UVM retired=%0d cycles=%0d", environment.scoreboard.retired, environment.scoreboard.last_cycle);
      $display("* PASSED 1");
    end
  endfunction
endclass
