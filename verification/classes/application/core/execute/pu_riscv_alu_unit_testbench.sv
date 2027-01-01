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
//              ALU unit testbench                                            //
//              Class-based verification                                      //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2017-2018 by the author(s)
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

// Exercise the alu component in isolation using the classes methodology.
module pu_riscv_alu_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);
  // ModelSim maps integer generics to std_logic by enumeration position.
  // Positions two and three represent the driving values zero and one.
`ifdef PU_RISCV_MSIM_VHDL
  // ModelSim encodes the VHDL std_logic zero literal at ordinal two.
  localparam integer LOGIC_ZERO = 2;
`else
  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Native SystemVerilog uses the binary value directly.
  localparam integer LOGIC_ZERO = 0;
`endif

  // Six comparisons per pattern, then a held result and its consumer.
  localparam integer REDUCTION_CHECKS = 6 * (XLEN + 4) + 2 + ((XLEN == 64) ? 6 * (32 + 4) + 2 : 0);

  // Match the native port widths and feature configuration.
  localparam ILEN = 64;
  localparam HAS_RVC = 1;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic            rstn;
  logic            clk;
  logic            ex_stall;
  logic [XLEN-1:0] id_pc;
  logic            id_bubble;
  logic [ILEN-1:0] id_instr;
  logic [XLEN-1:0] op_a;
  logic [XLEN-1:0] op_b;
  logic [XLEN-1:0] st_csr_rval;
  logic [     1:0] st_xlen;

  // Observe only the DUT response pins.
  wire            alu_bubble;
  wire [XLEN-1:0] alu_r;
  wire [    11:0] ex_csr_reg;
  wire [XLEN-1:0] ex_csr_wval;
  wire            ex_csr_we;

  import pu_riscv_alu_unit_classes_pkg::*;

  // Compose class handles at the pin adapter for Icarus compatibility.
  unit_environment environment;
  unit_generator   generator;
  unit_driver      driver;
  unit_monitor     monitor;
  unit_scoreboard  scoreboard;
  unit_transaction prediction;
  unit_transaction observation;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_alu #(
    .XLEN   (XLEN),
    .ILEN   (ILEN),
    .HAS_RVC(LOGIC_ZERO + HAS_RVC)
  ) u_dut (
    .rstn       (rstn),
    .clk        (clk),
    .ex_stall   (ex_stall),
    .id_pc      (id_pc),
    .id_bubble  (id_bubble),
    .id_instr   (id_instr),
    .opa        (op_a),
    .opb        (op_b),
    .alu_bubble (alu_bubble),
    .alu_r      (alu_r),
    .ex_csr_reg (ex_csr_reg),
    .ex_csr_wval(ex_csr_wval),
    .ex_csr_we  (ex_csr_we),
    .st_csr_rval(st_csr_rval),
    .st_xlen    (st_xlen)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Settle responses away from the rising edge, including combinational units.
  task automatic tick;
    #4;
    clk = 1;
    #5;
    clk = 0;
    #1;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Detect a stalled sequence independently of the scoreboard.
  initial begin : p_timeout
    #100000;
    $fatal(1, "alu unit timeout");
  end

  // Separate expected values from the sampled four-state DUT outputs.
  task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                             input logic [63:0] expected);  // Predicted value for this response.
    driver.advance(scoreboard.checked);
    prediction.capture(generator.next_step(), expected);
    monitor.sample(actual);
    observation.capture(monitor.observed, monitor.sampled);
    scoreboard.compare(prediction.ordinal, prediction.value, observation.ordinal, observation.value);
  endtask

  `include "pu_riscv_alu_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 15 + REDUCTION_CHECKS, 15 + REDUCTION_CHECKS);
    if (environment == null) begin
      $fatal(1, "* FAILED: alu environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: alu construction");
    end
    driver.start(XLEN);
    rstn        = '0;
    clk         = '0;
    ex_stall    = '0;
    id_pc       = '0;
    id_bubble   = '0;
    id_instr    = '0;
    op_a        = '0;
    op_b        = '0;
    st_csr_rval = '0;
    st_xlen     = '0;
    tick();
    tick();
    rstn = 1;
    #1;

    run_component_scenario();
    driver.stop(environment.goal);
    environment.drain(generator.issued, monitor.observed, scoreboard.checked, scoreboard.zeros, scoreboard.nonzeros);
    $display("CLASSES alu RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
