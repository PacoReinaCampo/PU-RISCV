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
//              BFM driver                                                    //
//              Task-based verification for BackBone                          //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2018-2019 by the author(s)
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

`ifndef PU_RISCV_BFM_DRIVER_SVH
`define PU_RISCV_BFM_DRIVER_SVH

// Drive single, full-width transfers across the common processor BIU interface.
module pu_riscv_bfm_driver #(
  // Word and address widths match the adapter under test.
  parameter integer XLEN        = 32,
  parameter integer PLEN        = XLEN,
  parameter integer MEM_LATENCY = 1
) (
  // Clock, reset and request phase.
  output logic            clk_o,
  output logic            rst_no,
  output logic            request_o,
  output logic            write_o,
  output logic [PLEN-1:0] address_o,
  output logic [XLEN-1:0] data_o,
  // Request acceptance and completion are distinct edge samples.
  input  wire             accepted_i,
  input  wire             ack_i,
  input  wire             error_i,
  input  wire  [PLEN-1:0] address_i,
  input  wire  [XLEN-1:0] data_i
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // One naturally aligned location per word of the original AXI4 example.
  localparam integer WORD_BYTES = XLEN / 8;
  localparam integer WORDS = 4;
  localparam integer TIMEOUT_CYCLES = 128 + (2 * WORDS * MEM_LATENCY);

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // The checked readback remains stable for one full observer cycle.
  logic              valid;
  logic              done;
  logic   [XLEN-1:0] expected;
  logic   [XLEN-1:0] actual;
  integer            reads;
  integer            writes;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Distinct upper halves exercise every byte lane in RV64.
  function automatic logic [XLEN-1:0] pattern(input integer index);  // Select the address-dependent pattern.
    case (index)
      0: begin
        pattern = XLEN'(64'h0123_4567_dead_beef);
      end
      1: begin
        pattern = XLEN'(64'h89ab_cdef_1234_5678);
      end
      2: begin
        pattern = XLEN'(64'hcafe_3401_abcd_ef00);
      end
      3: begin
        pattern = XLEN'(64'h55aa_9944_aa55_66bb);
      end
      default: begin
        pattern = 'x;
      end
    endcase
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Drive on falling edges and sample only on rising edges. Keep the write
  // payload stable through the separate AHB address and data phases.
  task automatic transfer(input logic writing,  // Select the write phase or the subsequent readback.
                          input integer index);  // Select one of the four directed patterns.
    // Associate the response with the request before advancing the driver.
    logic [XLEN-1:0] sample;
    @(negedge clk_o);
    address_o = PLEN'((index + 1) * WORD_BYTES);
    write_o   = writing;
    data_o    = writing ? pattern(index) : '0;
    request_o = 1'b1;
    do begin
      @(posedge clk_o);
      if (error_i !== 1'b0 || ack_i !== 1'b0) begin
        $fatal(1, "Unexpected BIU response before acceptance at %h", address_o);
      end
    end while (accepted_i !== 1'b1);
    @(negedge clk_o);
    request_o = 1'b0;
    do begin
      @(posedge clk_o);
      if (error_i !== 1'b0 || accepted_i !== 1'b0) begin
        $fatal(1, "BIU error or duplicate acceptance at %h", address_o);
      end
    end while (ack_i !== 1'b1);
    if (address_i !== address_o) begin
      $fatal(1, "BIU address mismatch expected %h got %h", address_o, address_i);
    end
    sample = data_i;
    @(negedge clk_o);
    if (writing) begin
      writes = writes + 1;
    end else begin
      expected = pattern(index);
      actual   = sample;
      if (actual !== expected) begin
        $fatal(1, "Read %h expected %h got %h", address_o, expected, actual);
      end
      reads = reads + 1;
      valid = 1'b1;
    end
    @(posedge clk_o);
    if (ack_i !== 1'b0 || error_i !== 1'b0) begin
      $fatal(1, "Extra BIU response at %h", address_o);
    end
    @(negedge clk_o);
    valid = 1'b0;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Generate the simulation clock independently of the timed stimulus.
  initial begin : p_clock
    clk_o = 1'b0;
    forever begin
      #5 clk_o = ~clk_o;
    end
  end

  // A stalled adapter or observer must not turn a missing response into a pass.
  initial begin : p_watchdog
    repeat (TIMEOUT_CYCLES) begin
      @(posedge clk_o);
    end
    $fatal(1, "BIU watchdog expired after %0d writes and %0d reads", writes, reads);
  end

  // Write all four locations first so that a broken address decoder is visible.
  initial begin : p_exercise_memory
    if ((XLEN != 32 && XLEN != 64) || (PLEN != 32 && PLEN != 64) || MEM_LATENCY < 0) begin
      $fatal(1, "Invalid BFM widths or memory latency");
    end
    rst_no    = 1'b0;
    request_o = 1'b0;
    write_o   = 1'b0;
    address_o = '0;
    data_o    = '0;
    valid     = 1'b0;
    done      = 1'b0;
    expected  = '0;
    actual    = '0;
    reads     = 0;
    writes    = 0;
    repeat (5) begin
      @(negedge clk_o);
    end
    rst_no = 1'b1;
    for (integer index = 0; index < WORDS; index++) begin
      transfer(1'b1, index);
    end
    for (integer index = 0; index < WORDS; index++) begin
      transfer(1'b0, index);
    end
    if (writes != WORDS || reads != WORDS) begin
      $fatal(1, "Incomplete BIU data checks");
    end
    $display("BFM writes=%0d reads=%0d latency=%0d", writes, reads, MEM_LATENCY);
    done = 1'b1;
    @(negedge clk_o);
    done = 1'b0;
`ifndef PU_RISCV_OBSERVER
    $display("* PASSED 1");
    $finish;
`endif
  end

`ifdef PU_RISCV_OBSERVER
  // A methodology-specific observer owns final success after the last sample.
  pu_riscv_bfm_observer u_observer (
    .clk_i     (clk_o),
    .rst_ni    (rst_no),
    .valid_i   (valid),
    .address_i (64'(address_o)),
    .expected_i(64'(expected)),
    .actual_i  (64'(actual)),
    .done_i    (done)
  );
`endif
endmodule
`endif
