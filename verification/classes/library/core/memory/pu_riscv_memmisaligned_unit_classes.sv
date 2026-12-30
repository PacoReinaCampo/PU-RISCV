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
//              Misalignment check unit classes                               //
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

// Keep the directed scenario and the sampled DUT response on independent paths.
package pu_riscv_memmisaligned_unit_classes_pkg;

  //////////////////////////////////////////////////////////////////////////////
  // Classes
  //////////////////////////////////////////////////////////////////////////////
  // A checkpoint is a single four-state observation or prediction.
  class unit_transaction;

    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // The ordinal is one-based and local to the current reset scenario.
    int unsigned ordinal;
    logic [63:0] value;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Reject malformed checkpoints before passing them to the scoreboard.
    function void capture(input int unsigned position,  // Index in the ordered stream of transactions.
                          input logic [63:0] data);  // Word attached to this transaction.
      //////////////////////////////////////////////////////////////////////////
      // Body
      //////////////////////////////////////////////////////////////////////////
      if (position == 0 || (^data === 1'bx)) begin
        $fatal(1, "* FAILED: invalid checkpoint %0d, value %h", position, data);
      end
      ordinal = position;
      value   = data;
    endfunction
  endclass

  // Convert the selected RV32 or RV64 scenario into a finite step sequence.
  class unit_generator;
    // Issue a distinct ordinal for each directed reference.
    int unsigned issued;
    int unsigned budget;

    // Reserve exactly one sequence of checks for this component.
    function new(input int unsigned goal);  // Number of responses required by this test.
      issued = 0;
      budget = goal;
      if (goal == 0) begin
        $fatal(1, "* FAILED: empty scenario");
      end
    endfunction

    // Issue only in-range directed checkpoints.
    function int unsigned next_step();
      if (issued >= budget) begin
        $fatal(1, "* FAILED: excess prediction");
      end
      issued    = issued + 1;
      next_step = issued;
    endfunction
  endclass

  // The host module owns pin assignments and the manually stepped clock.
  class unit_driver;
    // Permit only one active directed sequence at a time.
    bit running;
    int unsigned accepted;

    // Grant the pin adapter permission to start its reset sequence.
    function void start(input int width);  // Configured architectural width in bits.
      if (running || (width != 32 && width != 64)) begin
        $fatal(1, "* FAILED: invalid scenario start");
      end
      running  = 1;
      accepted = 0;
    endfunction

    // Admit the next sample only after the previous comparison has drained.
    function void advance(input int unsigned drained);  // Number of comparisons completed before this request.
      if (!running || drained != accepted) begin
        $fatal(1, "* FAILED: driver overrun");
      end
      accepted = accepted + 1;
    endfunction

    // Withdraw the grant once every directed step has completed.
    function void stop(input int unsigned goal);  // Number of responses required by this test.
      if (!running || accepted != goal) begin
        $fatal(1, "* FAILED: driver completed %0d of %0d steps", accepted, goal);
      end
      running = 0;
    endfunction
  endclass

  // The monitor sees only four-state DUT output sampled by the pin adapter.
  class unit_monitor;
    // Number and value of the last observation.
    int unsigned observed;
    logic [63:0] sampled;

    // Start the monitor with no observations.
    function new();
      observed = 0;
    endfunction

    // Preserve unknowns through the call boundary for transaction validation.
    function void sample (input logic [63:0] pins);  // Four-state response sampled from the DUT.
      observed = observed + 1;
      sampled  = pins;
    endfunction
  endclass

  // Compare predictions and observations in order and track value coverage.
  class unit_scoreboard;
    // The two counters partition the accepted samples.
    int unsigned zeros;
    int unsigned nonzeros;
    int unsigned checked;

    // Reset the scoreboard independently for each simulation.
    function new();
      zeros    = 0;
      nonzeros = 0;
      checked  = 0;
    endfunction

    // Compare the independently sequenced transactions in lockstep.
    function void compare(input int unsigned predicted_id,  // Ordinal assigned by the sequence generator.
                          input logic [63:0] prediction,  // Expected word for this ordinal.
                          input int unsigned observed_id,  // Ordinal recorded by the monitor.
                          input logic [63:0] observation);  // Actual DUT response.
      if (predicted_id != checked + 1 || observed_id != predicted_id) begin
        $fatal(1, "* FAILED: out-of-order checkpoint");
      end
      if (observation !== prediction) begin
        $fatal(1, "* FAILED: checkpoint %0d expected %h observed %h", predicted_id, prediction, observation);
      end
      if (observation == 0) begin
        zeros = zeros + 1;
      end else begin
        nonzeros = nonzeros + 1;
      end
      checked = checked + 1;
    endfunction
  endclass

  // Manage scenario lifetime with synchronous dispatch and no worker queues.
  class unit_environment;
    // The expected count comes from the immutable per-component plan.
    int unsigned goal;
    bit done;

    // Choose the width-specific plan before the pin adapter starts reset.
    function new(input int width,  // Configured architectural width in bits.
                 input int unsigned count32,  // Observation budget for RV32.
                 input int unsigned count64);  // Observation budget for RV64.
      goal = (width == 32) ? count32 : count64;
      done = 0;
    endfunction

    // Require exact accounting before acknowledging completion.
    function void drain(input int unsigned issued,  // Transactions issued by the generator.
                        input int unsigned observed,  // Responses received by the monitor.
                        input int unsigned checked,  // Successful comparisons recorded by the scoreboard.
                        input int unsigned zeros,  // Accepted words whose bits were all clear.
                        input int unsigned nonzeros);  // Accepted words with at least one set bit.
      if (done || goal == 0 || issued != goal || observed != goal || checked != goal || zeros + nonzeros != goal) begin
        $fatal(1, "* FAILED: incomplete checkpoint stream");
      end
      done = 1;
      $display("CLASSES checks=%0d zero=%0d nonzero=%0d", checked, zeros, nonzeros);
    endfunction
  endclass
endpackage
