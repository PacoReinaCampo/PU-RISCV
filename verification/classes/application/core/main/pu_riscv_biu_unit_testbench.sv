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
//              BIU unit testbench                                            //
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

// Exercise the biu component in isolation using the classes methodology.
module pu_riscv_biu_unit_testbench #(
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
  localparam [XLEN-1:0] PC_INIT = 'h8000_0000;
  localparam HAS_USER = 1;
  localparam HAS_SUPER = 1;
  localparam HAS_HYPER = 1;
  localparam HAS_BPU = 1;
  localparam HAS_FPU = 1;
  localparam HAS_MMU = 1;
  localparam HAS_RVM = 1;
  localparam HAS_RVA = 1;
  localparam HAS_RVC = 1;
  localparam IS_RV32E = 0;
  localparam MULT_LATENCY = 1;
  localparam BREAKPOINTS = 8;
  localparam PMA_CNT = 4;
  localparam PMP_CNT = 16;
  localparam BP_GLOBAL_BITS = 2;
  localparam BP_LOCAL_BITS = 10;
  localparam BP_LOCAL_BITS_LSB = 2;
  localparam ICACHE_SIZE = 64;
  localparam ICACHE_BLOCK_SIZE = 64;
  localparam ICACHE_WAYS = 2;
  localparam ICACHE_REPLACE_ALG = 0;
  localparam ITCM_SIZE = 0;
  localparam DCACHE_SIZE = 64;
  localparam DCACHE_BLOCK_SIZE = 64;
  localparam DCACHE_WAYS = 2;
  localparam DCACHE_REPLACE_ALG = 0;
  localparam DTCM_SIZE = 0;
  localparam WRITEBUFFER_SIZE = 8;
  localparam TECHNOLOGY = "GENERIC";
  localparam [XLEN-1:0] MNMIVEC_DEFAULT = PC_INIT - 'h004;
  localparam [XLEN-1:0] MTVEC_DEFAULT = PC_INIT - 'h040;
  localparam [XLEN-1:0] HTVEC_DEFAULT = PC_INIT - 'h080;
  localparam [XLEN-1:0] STVEC_DEFAULT = PC_INIT - 'h0C0;
  localparam [XLEN-1:0] UTVEC_DEFAULT = PC_INIT - 'h100;
  localparam JEDEC_BANK = 10;
  localparam JEDEC_MANUFACTURER_ID = 8'h6e;
  localparam HARTID = 0;
  localparam PARCEL_SIZE = 32;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                         hreset_n;
  logic                         hclk;
  logic [PMA_CNT-1:0][    13:0] pma_cfg_i;
  logic [PMA_CNT-1:0][XLEN-1:0] pma_adr_i;
  logic                         ibiu_stb_ack;
  logic                         ibiu_d_ack;
  logic [   PLEN-1:0]           ibiu_adro;
  logic [   XLEN-1:0]           ibiu_q;
  logic                         ibiu_ack;
  logic                         ibiu_err;
  logic                         dbiu_stb_ack;
  logic                         dbiu_d_ack;
  logic [   PLEN-1:0]           dbiu_adro;
  logic [   XLEN-1:0]           dbiu_q;
  logic                         dbiu_ack;
  logic                         dbiu_err;
  logic                         ext_nmi;
  logic                         ext_tint;
  logic                         ext_sint;
  logic [        3:0]           ext_int;
  logic                         dbg_stall;
  logic                         dbg_strb;
  logic                         dbg_we;
  logic [   PLEN-1:0]           dbg_addr;
  logic [   XLEN-1:0]           dbg_dati;

  // Observe only the DUT response pins.
  wire            ibiu_stb;
  wire [PLEN-1:0] ibiu_adri;
  wire [     2:0] ibiu_size;
  wire [     2:0] ibiu_type;
  wire            ibiu_we;
  wire            ibiu_lock;
  wire [     2:0] ibiu_prot;
  wire [XLEN-1:0] ibiu_d;
  wire            dbiu_stb;
  wire [PLEN-1:0] dbiu_adri;
  wire [     2:0] dbiu_size;
  wire [     2:0] dbiu_type;
  wire            dbiu_we;
  wire            dbiu_lock;
  wire [     2:0] dbiu_prot;
  wire [XLEN-1:0] dbiu_d;
  wire [XLEN-1:0] dbg_dato;
  wire            dbg_ack;
  wire            dbg_bp;

  import pu_riscv_biu_unit_classes_pkg::*;

  // Compose class handles at the pin adapter for Icarus compatibility.
  unit_environment environment;
  unit_generator   generator;
  unit_driver      driver;
  unit_monitor     monitor;
  unit_scoreboard  scoreboard;
  unit_transaction prediction;
  unit_transaction observation;

`ifdef PU_RISCV_VHDL
  // The VHDL implementation exposes two AHB transfer phases.
  wire [1:0] ins_transfer;
  wire [1:0] dat_transfer;
  wire [3:0] ins_attributes;
  wire [3:0] dat_attributes;
  // Map the external AHB protection bits back to BIU semantics.
  assign ibiu_prot = {ins_attributes[3], ins_attributes[1:0]};
  assign dbiu_prot = {dat_attributes[3], dat_attributes[1:0]};
  assign ibiu_stb  = ins_transfer == 2'b10;  // NONSEQ starts a new BIU request.
  assign dbiu_stb  = dat_transfer[1];
`endif
  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind all pins explicitly so interface changes fail during elaboration.
  pu_riscv_biu #(
    .XLEN                 (XLEN),
    .PLEN                 (PLEN),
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
    .HAS_RVM              (LOGIC_ZERO + HAS_RVM),
    .HAS_RVA              (LOGIC_ZERO + HAS_RVA),
    .HAS_RVC              (LOGIC_ZERO + HAS_RVC),
    .IS_RV32E             (LOGIC_ZERO + IS_RV32E),
    .MULT_LATENCY         (LOGIC_ZERO + MULT_LATENCY),
    .BREAKPOINTS          (BREAKPOINTS),
    .PMA_CNT              (PMA_CNT),
    .PMP_CNT              (PMP_CNT),
    .BP_GLOBAL_BITS       (BP_GLOBAL_BITS),
    .BP_LOCAL_BITS        (BP_LOCAL_BITS),
    .BP_LOCAL_BITS_LSB    (BP_LOCAL_BITS_LSB),
    .ICACHE_SIZE          (ICACHE_SIZE),
    .ICACHE_BLOCK_SIZE    (ICACHE_BLOCK_SIZE),
    .ICACHE_WAYS          (ICACHE_WAYS),
    .ICACHE_REPLACE_ALG   (ICACHE_REPLACE_ALG),
    .ITCM_SIZE            (ITCM_SIZE),
    .DCACHE_SIZE          (DCACHE_SIZE),
    .DCACHE_BLOCK_SIZE    (DCACHE_BLOCK_SIZE),
    .DCACHE_WAYS          (DCACHE_WAYS),
    .DCACHE_REPLACE_ALG   (DCACHE_REPLACE_ALG),
    .DTCM_SIZE            (DTCM_SIZE),
    .WRITEBUFFER_SIZE     (WRITEBUFFER_SIZE),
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
    .HRESETn      (hreset_n),
    .HCLK         (hclk),
    .pma_cfg_i    (pma_cfg_i),
    .pma_adr_i    (pma_adr_i),
`ifdef PU_RISCV_VHDL
    .ins_hsel     (),
    .ins_haddr    (ibiu_adri),
    .ins_hwdata   (ibiu_d),
    .ins_hrdata   (ibiu_q),
    .ins_hwrite   (ibiu_we),
    .ins_hsize    (ibiu_size),
    .ins_hburst   (ibiu_type),
    .ins_hprot    (ins_attributes),
    .ins_htrans   (ins_transfer),
    .ins_hmastlock(ibiu_lock),
    .ins_hready   (ibiu_stb_ack),
    .ins_hresp    (ibiu_err),
    .dat_hsel     (),
    .dat_haddr    (dbiu_adri),
    .dat_hwdata   (dbiu_d),
    .dat_hrdata   (dbiu_q),
    .dat_hwrite   (dbiu_we),
    .dat_hsize    (dbiu_size),
    .dat_hburst   (dbiu_type),
    .dat_hprot    (dat_attributes),
    .dat_htrans   (dat_transfer),
    .dat_hmastlock(dbiu_lock),
    .dat_hready   (dbiu_stb_ack),
    .dat_hresp    (dbiu_err),
`else
    .ibiu_stb     (ibiu_stb),
    .ibiu_stb_ack (ibiu_stb_ack),
    .ibiu_d_ack   (ibiu_d_ack),
    .ibiu_adri    (ibiu_adri),
    .ibiu_adro    (ibiu_adro),
    .ibiu_size    (ibiu_size),
    .ibiu_type    (ibiu_type),
    .ibiu_we      (ibiu_we),
    .ibiu_lock    (ibiu_lock),
    .ibiu_prot    (ibiu_prot),
    .ibiu_d       (ibiu_d),
    .ibiu_q       (ibiu_q),
    .ibiu_ack     (ibiu_ack),
    .ibiu_err     (ibiu_err),
    .dbiu_stb     (dbiu_stb),
    .dbiu_stb_ack (dbiu_stb_ack),
    .dbiu_d_ack   (dbiu_d_ack),
    .dbiu_adri    (dbiu_adri),
    .dbiu_adro    (dbiu_adro),
    .dbiu_size    (dbiu_size),
    .dbiu_type    (dbiu_type),
    .dbiu_we      (dbiu_we),
    .dbiu_lock    (dbiu_lock),
    .dbiu_prot    (dbiu_prot),
    .dbiu_d       (dbiu_d),
    .dbiu_q       (dbiu_q),
    .dbiu_ack     (dbiu_ack),
    .dbiu_err     (dbiu_err),
`endif
    .ext_nmi      (ext_nmi),
    .ext_tint     (ext_tint),
    .ext_sint     (ext_sint),
    .ext_int      (ext_int),
    .dbg_stall    (dbg_stall),
    .dbg_strb     (dbg_strb),
    .dbg_we       (dbg_we),
    .dbg_addr     (dbg_addr),
    .dbg_dati     (dbg_dati),
    .dbg_dato     (dbg_dato),
    .dbg_ack      (dbg_ack),
    .dbg_bp       (dbg_bp)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Settle responses away from the rising edge, including combinational units.
  task automatic tick;
    #4;
    hclk = 1;
    #5;
    hclk = 0;
    #1;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Detect a stalled sequence independently of the scoreboard.
  initial begin : p_timeout
    #100000;
    $fatal(1, "biu unit timeout");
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

  `include "pu_riscv_biu_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 25, 25);
    if (environment == null) begin
      $fatal(1, "* FAILED: biu environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: biu construction");
    end
    driver.start(XLEN);
    hreset_n     = '0;
    hclk         = '0;
    pma_cfg_i    = '0;
    pma_adr_i    = '0;
    ibiu_stb_ack = '0;
    ibiu_d_ack   = '0;
    ibiu_adro    = '0;
    ibiu_q       = '0;
    ibiu_ack     = '0;
    ibiu_err     = '0;
    dbiu_stb_ack = '0;
    dbiu_d_ack   = '0;
    dbiu_adro    = '0;
    dbiu_q       = '0;
    dbiu_ack     = '0;
    dbiu_err     = '0;
    ext_nmi      = '0;
    ext_tint     = '0;
    ext_sint     = '0;
    ext_int      = '0;
    dbg_stall    = '0;
    dbg_strb     = '0;
    dbg_we       = '0;
    dbg_addr     = '0;
    dbg_dati     = '0;
    tick();
    tick();
    hreset_n = 1;
    #1;

    run_component_scenario();
    driver.stop(environment.goal);
    environment.drain(generator.issued, monitor.observed, scoreboard.checked, scoreboard.zeros, scoreboard.nonzeros);
    $display("CLASSES biu RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
