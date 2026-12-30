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
//              Core unit testbench                                           //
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

// Exercise the core component in isolation using the classes methodology.
module pu_riscv_core_unit_testbench #(
  // Architectural width selected at elaboration.
  parameter integer XLEN = 32
);
`ifdef PU_RISCV_MSIM_VHDL
  // ModelSim maps a driving zero to std_logic enumeration position two.
  localparam integer LOGIC_ZERO = 2;
`else
  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Other bindings consume the binary parameter directly.
  localparam integer LOGIC_ZERO = 0;
`endif

  // Match the native port widths and feature configuration.
  localparam PLEN = XLEN;
  localparam ILEN = 64;
  localparam EXCEPTION_SIZE = 16;
  localparam [XLEN-1:0] PC_INIT = 'h200;
  localparam HAS_USER = 1;
  localparam HAS_SUPER = 1;
  localparam HAS_HYPER = 1;
  localparam HAS_BPU = 1;
  localparam HAS_FPU = 1;
  localparam HAS_MMU = 1;
  localparam HAS_RVA = 1;
  localparam HAS_RVM = 1;
  localparam HAS_RVC = 1;
  localparam IS_RV32E = 1;
  localparam MULT_LATENCY = 1;
  localparam BREAKPOINTS = 8;
  localparam PMA_CNT = 4;
  localparam PMP_CNT = 16;
  localparam BP_GLOBAL_BITS = 2;
  localparam BP_LOCAL_BITS = 10;
  localparam BP_LOCAL_BITS_LSB = 2;
  localparam DU_ADDR_SIZE = 12;
  localparam MAX_BREAKPOINTS = 8;
  localparam TECHNOLOGY = "GENERIC";
  localparam MNMIVEC_DEFAULT = PC_INIT - 'h004;
  localparam MTVEC_DEFAULT = PC_INIT - 'h040;
  localparam HTVEC_DEFAULT = PC_INIT - 'h080;
  localparam STVEC_DEFAULT = PC_INIT - 'h0C0;
  localparam UTVEC_DEFAULT = PC_INIT - 'h100;
  localparam JEDEC_BANK = 10;
  localparam JEDEC_MANUFACTURER_ID = 8'h6e;
  localparam HARTID = 0;
  localparam PARCEL_SIZE = 64;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                      rstn;
  logic                      clk;
  logic                      if_stall_nxt_pc;
  logic [   PARCEL_SIZE-1:0] if_parcel;
  logic [          XLEN-1:0] if_parcel_pc;
  logic [PARCEL_SIZE/16-1:0] if_parcel_valid;
  logic                      if_parcel_misaligned;
  logic                      if_parcel_page_fault;
  logic [          XLEN-1:0] dmem_q;
  logic                      dmem_ack;
  logic                      dmem_err;
  logic                      dmem_misaligned;
  logic                      dmem_page_fault;
  logic                      ext_nmi;
  logic                      ext_tint;
  logic                      ext_sint;
  logic [               3:0] ext_int;
  logic                      dbg_stall;
  logic                      dbg_strb;
  logic                      dbg_we;
  logic [          PLEN-1:0] dbg_addr;
  logic [          XLEN-1:0] dbg_dati;

  // Observe only the DUT response pins.
  wire [   XLEN-1:0]           if_nxt_pc;
  wire                         if_stall;
  wire                         if_flush;
  wire [   XLEN-1:0]           dmem_adr;
  wire [   XLEN-1:0]           dmem_d;
  wire                         dmem_we;
  wire [        2:0]           dmem_size;
  wire                         dmem_req;
  wire [        1:0]           st_prv;
  wire [PMP_CNT-1:0][     7:0] st_pmpcfg;
  wire [PMP_CNT-1:0][XLEN-1:0] st_pmpaddr;
  wire                         bu_cacheflush;
  wire [   XLEN-1:0]           dbg_dato;
  wire                         dbg_ack;
  wire                         dbg_bp;

  import pu_riscv_core_unit_classes_pkg::*;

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
  pu_riscv_core #(
    .XLEN                 (XLEN),
    .PLEN                 (PLEN),
    .ILEN                 (ILEN),
    .EXCEPTION_SIZE       (EXCEPTION_SIZE),
`ifdef PU_RISCV_VHDL
    .PC_INIT              (64'(PC_INIT)),
`else
    .PC_INIT              (PC_INIT),
`endif
    .HAS_USER             (LOGIC_ZERO + HAS_USER),
    .HAS_SUPER            (LOGIC_ZERO + HAS_SUPER),
    .HAS_HYPER            (LOGIC_ZERO + HAS_HYPER),
    .HAS_BPU              (LOGIC_ZERO + HAS_BPU),
    .HAS_FPU              (LOGIC_ZERO + HAS_FPU),
    .HAS_MMU              (LOGIC_ZERO + HAS_MMU),
    .HAS_RVA              (LOGIC_ZERO + HAS_RVA),
    .HAS_RVM              (LOGIC_ZERO + HAS_RVM),
    .HAS_RVC              (LOGIC_ZERO + HAS_RVC),
    .IS_RV32E             (LOGIC_ZERO + IS_RV32E),
    .MULT_LATENCY         (MULT_LATENCY),
    .BREAKPOINTS          (BREAKPOINTS),
    .PMA_CNT              (PMA_CNT),
    .PMP_CNT              (PMP_CNT),
    .BP_GLOBAL_BITS       (BP_GLOBAL_BITS),
    .BP_LOCAL_BITS        (BP_LOCAL_BITS),
    .BP_LOCAL_BITS_LSB    (BP_LOCAL_BITS_LSB),
    .DU_ADDR_SIZE         (DU_ADDR_SIZE),
    .MAX_BREAKPOINTS      (MAX_BREAKPOINTS),
    .TECHNOLOGY           (TECHNOLOGY),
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
    .HARTID               (HARTID),
    .PARCEL_SIZE          (PARCEL_SIZE)
  ) u_dut (
    .rstn                (rstn),
    .clk                 (clk),
    .if_stall_nxt_pc     (if_stall_nxt_pc),
    .if_nxt_pc           (if_nxt_pc),
    .if_stall            (if_stall),
    .if_flush            (if_flush),
    .if_parcel           (if_parcel),
    .if_parcel_pc        (if_parcel_pc),
    .if_parcel_error     (1'b0),
    .if_parcel_valid     (if_parcel_valid),
    .if_parcel_misaligned(if_parcel_misaligned),
    .if_parcel_page_fault(if_parcel_page_fault),
    .dmem_adr            (dmem_adr),
    .dmem_d              (dmem_d),
    .dmem_q              (dmem_q),
    .dmem_we             (dmem_we),
    .dmem_size           (dmem_size),
    .dmem_req            (dmem_req),
    .dmem_ack            (dmem_ack),
    .dmem_err            (dmem_err),
    .dmem_misaligned     (dmem_misaligned),
    .dmem_page_fault     (dmem_page_fault),
    .st_prv              (st_prv),
    .st_pmpcfg           (st_pmpcfg),
    .st_pmpaddr          (st_pmpaddr),
    .bu_cacheflush       (bu_cacheflush),
    .ext_nmi             (ext_nmi),
    .ext_tint            (ext_tint),
    .ext_sint            (ext_sint),
    .ext_int             (ext_int),
    .dbg_stall           (dbg_stall),
    .dbg_strb            (dbg_strb),
    .dbg_we              (dbg_we),
    .dbg_addr            (dbg_addr),
    .dbg_dati            (dbg_dati),
    .dbg_dato            (dbg_dato),
    .dbg_ack             (dbg_ack),
    .dbg_bp              (dbg_bp)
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
    $fatal(1, "core unit timeout");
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

  `include "pu_riscv_core_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 52, 52);
    if (environment == null) begin
      $fatal(1, "* FAILED: core environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: core construction");
    end
    driver.start(XLEN);
    rstn                 = '0;
    clk                  = '0;
    if_stall_nxt_pc      = '0;
    if_parcel            = '0;
    if_parcel_pc         = '0;
    if_parcel_valid      = '0;
    if_parcel_misaligned = '0;
    if_parcel_page_fault = '0;
    dmem_q               = '0;
    dmem_ack             = '0;
    dmem_err             = '0;
    dmem_misaligned      = '0;
    dmem_page_fault      = '0;
    ext_nmi              = '0;
    ext_tint             = '0;
    ext_sint             = '0;
    ext_int              = '0;
    dbg_stall            = '0;
    dbg_strb             = '0;
    dbg_we               = '0;
    dbg_addr             = '0;
    dbg_dati             = '0;
    tick();
    tick();
    rstn = 1;
    #1;

    run_component_scenario();
    driver.stop(environment.goal);
    environment.drain(generator.issued, monitor.observed, scoreboard.checked, scoreboard.zeros, scoreboard.nonzeros);
    $display("CLASSES core RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
