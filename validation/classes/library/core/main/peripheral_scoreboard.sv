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
  logic [63:0] entry_target;
  bit check_target;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Start a new boot sequence.
  function void clear();
    commits      = 0;
    check_target = 1'b0;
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

  // At least one instruction after the reset vector must have retired.
  function void drain();
    if (commits < 2 || check_target) begin
      $fatal(1, "* FAILED: incomplete core boot sequence");
    end
    $display("CLASSES CORE commits=%0d", commits);
  endfunction
endclass
