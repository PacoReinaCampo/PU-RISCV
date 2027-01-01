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

// Inspect core execution independently of the PU host-completion scoreboard.
package pu_riscv_core_pkg;
  import uvm_pkg::*;
  import pu_riscv_uvm_pkg::*;
  `include "uvm_macros.svh"

  //////////////////////////////////////////////////////////////////////////////
  // Classes
  //////////////////////////////////////////////////////////////////////////////
  // Observe the ordered retirement checkpoints through the UVM analysis port.
  class pu_riscv_core_test extends peripheral_uvm_test;
    `uvm_component_utils(pu_riscv_core_test)

    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Track the reset vector and the next required target of a direct jump.
    uvm_analysis_imp #(peripheral_uvm_sequence_item, pu_riscv_core_test) instructions;
    bit expect_target;
    logic [63:0] target;
    int unsigned checked;
    int unsigned jumps;
    // Track checkpoint delivery through the analysis subscription.
    int precision_profile;
    int unsigned precision_events;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    function new(input string name,  // Name used in the UVM hierarchy.
                 input uvm_component parent);  // Component that owns this instance.
      super.new(name, parent);
      instructions  = new("instructions", this);
      expect_target = 1;
      target        = 64'h0000_0000_8000_0000;
    endfunction

    // Check the order of the handler, resume and dependent results on the
    // observed instruction stream independently of the native memory port.
    function void observe_precision(input int profile,  // Directed program selected by the driver.
                                    input logic [63:0] address);  // Accepted architectural PC.
      integer event_index;
      event_index = -1;
      if (profile == 1) begin
        case (address)
          64'h0000_0000_8000_0038: begin
            event_index = 0;
          end
          64'h0000_0000_8000_0200: begin
            event_index = 1;
          end
          64'h0000_0000_8000_0214: begin
            event_index = 2;
          end
          64'h0000_0000_8000_003c: begin
            event_index = 3;
          end
          64'h0000_0000_8000_0300: begin
            event_index = 4;
          end
          64'h0000_0000_8000_0320: begin
            event_index = 5;
          end
          64'h0000_0000_8000_0064: begin
            event_index = 6;
          end
          default: begin
            // Instructions outside this ordered subset use the normal checker.
          end
        endcase
      end
      if (profile == 2) begin
        case (address)
          64'h0000_0000_8000_0050: begin
            event_index = 0;
          end
          64'h0000_0000_8000_0200: begin
            event_index = 1;
          end
          64'h0000_0000_8000_0214: begin
            event_index = 2;
          end
          64'h0000_0000_8000_0054: begin
            event_index = 3;
          end
          64'h0000_0000_8000_0300: begin
            event_index = 4;
          end
          64'h0000_0000_8000_0320: begin
            event_index = 5;
          end
          64'h0000_0000_8000_0080: begin
            event_index = 6;
          end
          default: begin
            // Instructions outside this ordered subset use the normal checker.
          end
        endcase
      end
      if (profile == 3) begin
        case (address)
          64'h0000_0000_8000_0034: begin
            event_index = 0;
          end
          64'h0000_0000_8000_0038: begin
            event_index = 1;
          end
          64'h0000_0000_8000_0050: begin
            event_index = 2;
          end
          64'h0000_0000_8000_0300: begin
            event_index = 3;
          end
          64'h0000_0000_8000_0310: begin
            event_index = 4;
          end
          64'h0000_0000_8000_0320: begin
            event_index = 5;
          end
          64'h0000_0000_8000_006c: begin
            event_index = 6;
          end
          default: begin
            // Instructions outside this ordered subset use the normal checker.
          end
        endcase
      end
      if (event_index >= 0) begin
        if (event_index != precision_events) begin
          `uvm_fatal("PRECISION", $sformatf("Expected event %0d, observed %0d at PC %h", precision_events, event_index,
                                            address))
        end
        precision_events++;
      end
    endfunction

    // Require every checkpoint before reporting software completion.
    function void drain_precision();
      if (precision_events != 7) begin
        `uvm_fatal("PRECISION", "Incomplete precision sequence")
      end
      $display("UVM P1 events=%0d", precision_events);
    endfunction

    // Subscribe alongside the original scoreboard without driving the core.
    function void connect_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      super.connect_phase(phase);
      if (!uvm_config_db#(int)::get(this, "", "precision_profile", precision_profile)) begin
        `uvm_fatal("CONFIG", "Missing core precision profile")
      end
      environment.agent.monitor.observed.connect(instructions);
    endfunction

    // Decode the J immediate from the retired instruction, independently of the DUT.
    function void write(peripheral_uvm_sequence_item item);  // Observation delivered by the analysis port.
      // The encoded jump displacement is signed and relative to the instruction PC.
      logic [63:0] displacement;
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      if (item.valid) begin
        if (item.pc[0] !== 1'b0 || item.instr[4:2] === 3'b111) begin
          `uvm_fatal("ISA", "Expected a word-aligned, 32-bit RISC-V instruction")
        end
        if (expect_target && item.pc !== target) begin
          `uvm_fatal("TARGET", $sformatf("Expected PC %h, observed %h", target, item.pc))
        end
        if (precision_profile != 0) begin
          observe_precision(precision_profile, item.pc);
        end
        checked++;
        expect_target = item.instr[6:0] == 7'b1101111;
        if (expect_target) begin
          displacement = {{44{item.instr[31]}}, item.instr[19:12], item.instr[20], item.instr[30:21], 1'b0};
          target       = item.pc + displacement;
          jumps++;
        end
      end
    endfunction

    // Verify that the independent subscriber saw the complete retirement stream.
    function void check_phase(uvm_phase phase);  // Phase supplied by the UVM scheduler.
      super.check_phase(phase);
      if (precision_profile != 0) begin
        drain_precision();
      end
      if (checked == 0 || checked != environment.scoreboard.retired) begin
        `uvm_error("CORE", "Incomplete retirement analysis")
      end
      $display("UVM CORE retired=%0d jumps=%0d", checked, jumps);
    endfunction
  endclass
endpackage
