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
//              State unit testbench                                          //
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

// Exercise the state component in isolation using the classes methodology.
module pu_riscv_state_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);
`ifdef PU_RISCV_MSIM_VHDL
  // ModelSim maps a driving zero to std_logic enumeration position two.
  // Enumeration position of '0' in VHDL std_logic.
  localparam integer LOGIC_ZERO = 2;
`else
  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Other bindings consume the binary parameter directly.
  // Binary zero for a directly mapped logic generic.
  localparam integer LOGIC_ZERO = 0;
`endif

  // Match the native port widths and feature configuration.
  localparam FLEN = 64;
  localparam ILEN = 64;
  localparam EXCEPTION_SIZE = 16;
  localparam [XLEN-1:0] PC_INIT = 'h200;
  localparam IS_RV32E = 0;
  localparam HAS_RVN = 1;
  localparam HAS_RVC = 1;
  localparam HAS_FPU = 1;
  localparam HAS_MMU = 1;
  localparam HAS_RVM = 1;
  localparam HAS_RVA = 1;
  localparam HAS_RVB = 1;
  localparam HAS_RVT = 1;
  localparam HAS_RVP = 1;
  localparam HAS_EXT = 1;
  localparam HAS_USER = 1;
  localparam HAS_SUPER = 1;
  localparam HAS_HYPER = 1;
  localparam MNMIVEC_DEFAULT = PC_INIT - 'h004;
  localparam MTVEC_DEFAULT = PC_INIT - 'h040;
  localparam HTVEC_DEFAULT = PC_INIT - 'h080;
  localparam STVEC_DEFAULT = PC_INIT - 'h0C0;
  localparam UTVEC_DEFAULT = PC_INIT - 'h100;
  localparam JEDEC_BANK = 9;
  localparam JEDEC_MANUFACTURER_ID = 8'h8a;
  localparam PMP_CNT = 16;
  localparam HARTID = 0;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                      rstn;
  logic                      clk;
  logic [          XLEN-1:0] id_pc;
  logic                      id_bubble;
  logic [          ILEN-1:0] id_instr;
  logic                      id_stall;
  logic                      bu_flush;
  logic [          XLEN-1:0] bu_nxt_pc;
  logic [          XLEN-1:0] wb_pc;
  logic                      wb_bubble;
  logic [          ILEN-1:0] wb_instr;
  logic [EXCEPTION_SIZE-1:0] wb_exception;
  logic [          XLEN-1:0] wb_badaddr;
  logic [               3:0] ext_int;
  logic                      ext_tint;
  logic                      ext_sint;
  logic                      ext_nmi;
  logic [              11:0] ex_csr_reg;
  logic                      ex_csr_we;
  logic [          XLEN-1:0] ex_csr_wval;
  logic                      du_stall;
  logic                      du_flush;
  logic                      du_we_csr;
  logic [          XLEN-1:0] du_dato;
  logic [              11:0] du_addr;
  logic [              31:0] du_ie;

  // Observe only the DUT response pins.
  wire                    st_flush;
  wire [   XLEN-1:0]      st_nxt_pc;
  wire                    st_interrupt;
  wire [        1:0]      st_prv;
  wire [        1:0]      st_xlen;
  wire                    st_tvm;
  wire                    st_tw;
  wire                    st_tsr;
  wire [   XLEN-1:0]      st_mcounteren;
  wire [   XLEN-1:0]      st_scounteren;
  wire [PMP_CNT-1:0][7:0] st_pmpcfg;
`ifdef PU_RISCV_VHDL
  // The VHDL state unit uses the package constant PLEN for every PMP address.
  wire [PMP_CNT-1:0][63:0] st_pmpaddr;
`else
  // The native SystemVerilog port follows the active register width.
  wire [PMP_CNT-1:0][XLEN-1:0] st_pmpaddr;
`endif
  // Inspect software-visible CSR data and debug exception flags.
  wire [XLEN-1:0] st_csr_rval;
  wire [    31:0] du_exceptions;

  // Mirror the floating-point commit and control paths at the CSR boundary.
  logic [4:0] fp_flags = 5'b0;
  logic       fp_dirty = 1'b0;
  // Block-zero authorization, floating-point enable and rounding mode.
  wire  [4:0] fp_control;

  import pu_riscv_state_unit_classes_pkg::*;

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
  pu_riscv_state #(
    .XLEN                 (XLEN),
    .FLEN                 (FLEN),
    .ILEN                 (ILEN),
    .EXCEPTION_SIZE       (EXCEPTION_SIZE),
`ifdef PU_RISCV_VHDL
    .PC_INIT              (64'(PC_INIT)),
`else
    .PC_INIT              (PC_INIT),
`endif
    .IS_RV32E             (LOGIC_ZERO + IS_RV32E),
    .HAS_RVN              (LOGIC_ZERO + HAS_RVN),
    .HAS_RVC              (LOGIC_ZERO + HAS_RVC),
    .HAS_FPU              (LOGIC_ZERO + HAS_FPU),
    .HAS_MMU              (LOGIC_ZERO + HAS_MMU),
    .HAS_RVM              (LOGIC_ZERO + HAS_RVM),
    .HAS_RVA              (LOGIC_ZERO + HAS_RVA),
    .HAS_RVB              (LOGIC_ZERO + HAS_RVB),
    .HAS_RVT              (LOGIC_ZERO + HAS_RVT),
    .HAS_RVP              (LOGIC_ZERO + HAS_RVP),
    .HAS_EXT              (LOGIC_ZERO + HAS_EXT),
    .HAS_USER             (LOGIC_ZERO + HAS_USER),
    .HAS_SUPER            (LOGIC_ZERO + HAS_SUPER),
    .HAS_HYPER            (LOGIC_ZERO + HAS_HYPER),
`ifdef PU_RISCV_VHDL
    .MNMIVEC_DEFAULT      (64'(MNMIVEC_DEFAULT)),
    .MTVEC_DEFAULT        (64'(MTVEC_DEFAULT)),
    .HTVEC_DEFAULT        (64'(HTVEC_DEFAULT)),
    .STVEC_DEFAULT        (64'(STVEC_DEFAULT)),
    .UTVEC_DEFAULT        (64'(UTVEC_DEFAULT)),
`else
    .MNMIVEC_DEFAULT      (MNMIVEC_DEFAULT),
    .MTVEC_DEFAULT        (MTVEC_DEFAULT),
    .HTVEC_DEFAULT        (HTVEC_DEFAULT),
    .STVEC_DEFAULT        (STVEC_DEFAULT),
    .UTVEC_DEFAULT        (UTVEC_DEFAULT),
`endif
    .JEDEC_BANK           (JEDEC_BANK),
    .JEDEC_MANUFACTURER_ID(JEDEC_MANUFACTURER_ID),
    .PMP_CNT              (PMP_CNT),
    .HARTID               (HARTID)
  ) u_dut (
    .vm_context_o  (),
    .fp_flags      (fp_flags),
    .fp_dirty      (fp_dirty),
    .fp_control    (fp_control),
    .rstn          (rstn),
    .clk           (clk),
    .id_pc         (id_pc),
    .id_bubble     (id_bubble),
    .id_instr      (id_instr),
    .id_stall      (id_stall),
    .bu_flush      (bu_flush),
    .bu_nxt_pc     (bu_nxt_pc),
    .st_flush      (st_flush),
    .st_nxt_pc     (st_nxt_pc),
    .wb_pc         (wb_pc),
    .wb_bubble     (wb_bubble),
    .wb_instr      (wb_instr),
    .wb_exception  (wb_exception),
    .wb_badaddr    (wb_badaddr),
    .irq_hold      (),
    .trigger_enable(),
    .st_interrupt  (st_interrupt),
    .st_prv        (st_prv),
    .st_xlen       (st_xlen),
    .st_tvm        (st_tvm),
    .st_tw         (st_tw),
    .st_tsr        (st_tsr),
    .st_mcounteren (st_mcounteren),
    .st_scounteren (st_scounteren),
    .st_pmpcfg     (st_pmpcfg),
    .st_pmpaddr    (st_pmpaddr),
    .ext_int       (ext_int),
    .ext_tint      (ext_tint),
    .ext_sint      (ext_sint),
    .ext_nmi       (ext_nmi),
    .ex_csr_reg    (ex_csr_reg),
    .ex_csr_we     (ex_csr_we),
    .ex_csr_wval   (ex_csr_wval),
    .st_csr_rval   (st_csr_rval),
    .du_stall      (du_stall),
    .du_flush      (du_flush),
    .du_we_csr     (du_we_csr),
    .du_dato       (du_dato),
    .du_addr       (du_addr),
    .du_ie         (du_ie),
    .du_exceptions (du_exceptions)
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
    $fatal(1, "state unit timeout");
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

  `include "pu_riscv_state_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 60, 60);
    if (environment == null) begin
      $fatal(1, "* FAILED: state environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: state construction");
    end
    driver.start(XLEN);
    rstn         = '0;
    clk          = '0;
    id_pc        = '0;
    id_bubble    = '0;
    id_instr     = '0;
    id_stall     = '0;
    bu_flush     = '0;
    bu_nxt_pc    = '0;
    wb_pc        = '0;
    wb_bubble    = '0;
    wb_instr     = '0;
    wb_exception = '0;
    wb_badaddr   = '0;
    ext_int      = '0;
    ext_tint     = '0;
    ext_sint     = '0;
    ext_nmi      = '0;
    ex_csr_reg   = '0;
    ex_csr_we    = '0;
    ex_csr_wval  = '0;
    du_stall     = '0;
    du_flush     = '0;
    du_we_csr    = '0;
    du_dato      = '0;
    du_addr      = '0;
    du_ie        = '0;
    tick();
    tick();
    rstn = 1;
    #1;

    run_component_scenario();
    driver.stop(environment.goal);
    environment.drain(generator.issued, monitor.observed, scoreboard.checked, scoreboard.zeros, scoreboard.nonzeros);
    $display("CLASSES state RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
