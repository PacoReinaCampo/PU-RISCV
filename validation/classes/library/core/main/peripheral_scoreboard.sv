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
//              Class-based verification                                      //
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

// Check boot flow independently of the memory bus and host-completion scoreboard.
class core_scoreboard;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Count instruction commits since reset and retain the first direct jump target.
  int unsigned commits;
  int unsigned precision_events;
  logic [63:0] entry_target;
  bit check_target;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Start a new boot sequence.
  function void clear();
    commits          = 0;
    precision_events = 0;
    check_target     = 1'b0;
  endfunction

  // The reset vector contains a direct jump in the standard RISC-V test images.
  function void compare(input logic [63:0] pc,  // Address of the retiring instruction.
                        input logic [31:0] instruction);  // Decode the original jump displacement.
    // Sign-extend the J-type immediate before adding it to the jump PC.
    logic [63:0] displacement;
    if (commits == 0) begin
      if (pc !== 64'h0000_0000_8000_0000) begin
        $fatal(1, "* FAILED: unexpected reset vector %h", pc);
      end
      if (instruction[6:0] == 7'b1101111) begin
        displacement = {{44{instruction[31]}}, instruction[19:12], instruction[20], instruction[30:21], 1'b0};
        entry_target = pc + displacement;
        check_target = 1'b1;
      end
    end else if (check_target) begin
      if (pc !== entry_target) begin
        $fatal(1, "* FAILED: boot jump expected %h, observed %h", entry_target, pc);
      end
      check_target = 1'b0;
    end
    commits = commits + 1;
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
        $fatal(1, $sformatf("Expected event %0d, observed %0d at PC %h", precision_events, event_index, address));
      end
      precision_events++;
    end
  endfunction

  // Require every checkpoint before reporting software completion.
  function void drain_precision();
    if (precision_events != 7) begin
      $fatal(1, "Incomplete precision sequence");
    end
    $display("CLASSES P1 events=%0d", precision_events);
  endfunction

  // At least one instruction after the reset vector must have retired.
  function void drain();
    if (commits < 2 || check_target) begin
      $fatal(1, "* FAILED: incomplete core boot sequence");
    end
    $display("CLASSES CORE commits=%0d", commits);
  endfunction
endclass
