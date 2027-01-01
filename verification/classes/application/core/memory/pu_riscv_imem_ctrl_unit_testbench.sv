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
//              Instruction memory controller unit testbench                  //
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

// Exercise the imem_ctrl component in isolation using the classes methodology.
module pu_riscv_imem_ctrl_unit_testbench #(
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
  localparam PARCEL_SIZE = 64;
  localparam HAS_RVC = 1;
  localparam PMA_CNT = 4;
  localparam PMP_CNT = 16;
  localparam ICACHE_SIZE = 64;
  localparam ICACHE_BLOCK_SIZE = 64;
  localparam ICACHE_WAYS = 2;
  localparam ICACHE_REPLACE_ALG = 2;
  localparam ITCM_SIZE = 0;
  localparam TECHNOLOGY = "GENERIC";

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                         rst_ni;
  logic                         clk_i;
  logic [PMA_CNT-1:0][    13:0] pma_cfg_i;
  logic [PMA_CNT-1:0][XLEN-1:0] pma_adr_i;
  logic [   XLEN-1:0]           nxt_pc_i;
  logic                         stall_i;
  logic                         flush_i;
  logic                         cache_flush_i;
  logic                         dcflush_rdy_i;
  logic [PMP_CNT-1:0][     7:0] st_pmpcfg_i;
  logic [PMP_CNT-1:0][XLEN-1:0] st_pmpaddr_i;
  logic [        1:0]           st_prv_i;
  logic                         biu_stb_ack_i;
  logic                         biu_d_ack_i;
  logic [   PLEN-1:0]           biu_adro_i;
  logic [   XLEN-1:0]           biu_q_i;
  logic                         biu_ack_i;
  logic                         biu_err_i;

  // Carry the translation and privilege context of this request.
  logic [XLEN+4:0] vm_context_i;

  // Select observations only from the active instance.
  logic no_cache;

  // Retain distinct response wires for the two controller configurations.
  wire                      response_stall_nxt_pc_o[0:1];
  wire [          XLEN-1:0] response_parcel_pc_o   [0:1];
  wire [   PARCEL_SIZE-1:0] response_parcel_o      [0:1];
  wire [PARCEL_SIZE/16-1:0] response_parcel_valid_o[0:1];
  wire                      response_err_o         [0:1];
  wire                      response_misaligned_o  [0:1];
  wire                      response_page_fault_o  [0:1];
  wire                      response_biu_stb_o     [0:1];
  wire [          PLEN-1:0] response_biu_adri_o    [0:1];
  wire [               2:0] response_biu_size_o    [0:1];
  wire [               2:0] response_biu_type_o    [0:1];
  wire                      response_biu_we_o      [0:1];
  wire                      response_biu_lock_o    [0:1];
  wire [               2:0] response_biu_prot_o    [0:1];
  wire [          XLEN-1:0] response_biu_d_o       [0:1];

  // Observe only the DUT response pins.
  wire                      stall_nxt_pc_o;
  wire [          XLEN-1:0] parcel_pc_o;
  wire [   PARCEL_SIZE-1:0] parcel_o;
  wire [PARCEL_SIZE/16-1:0] parcel_valid_o;
  wire                      err_o;
  wire                      misaligned_o;
  wire                      page_fault_o;
  wire                      biu_stb_o;
  wire [          PLEN-1:0] biu_adri_o;
  wire [               2:0] biu_size_o;
  wire [               2:0] biu_type_o;
  wire                      biu_we_o;
  wire                      biu_lock_o;
  wire [               2:0] biu_prot_o;
  wire [          XLEN-1:0] biu_d_o;

  import pu_riscv_imem_ctrl_unit_classes_pkg::*;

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
  assign stall_nxt_pc_o = response_stall_nxt_pc_o[no_cache];
  assign parcel_pc_o    = response_parcel_pc_o[no_cache];
  assign parcel_o       = response_parcel_o[no_cache];
  assign parcel_valid_o = response_parcel_valid_o[no_cache];
  assign err_o          = response_err_o[no_cache];
  assign misaligned_o   = response_misaligned_o[no_cache];
  assign page_fault_o   = response_page_fault_o[no_cache];
  assign biu_stb_o      = response_biu_stb_o[no_cache];
  assign biu_adri_o     = response_biu_adri_o[no_cache];
  assign biu_size_o     = response_biu_size_o[no_cache];
  assign biu_type_o     = response_biu_type_o[no_cache];
  assign biu_we_o       = response_biu_we_o[no_cache];
  assign biu_lock_o     = response_biu_lock_o[no_cache];
  assign biu_prot_o     = response_biu_prot_o[no_cache];
  assign biu_d_o        = response_biu_d_o[no_cache];

  generate
    // Use the ordinary cached controller and the uncached timing profile.
    for (genvar variant = 0; variant < 2; variant++) begin : gen_memory_profile
      // Slot zero has a cache. Slot one exercises the uncached permission path.
      localparam integer SLOT = variant;
      // Bind all pins explicitly so interface changes fail during elaboration.
      pu_riscv_imem_ctrl #(
        .XLEN              (XLEN),
        .PLEN              (PLEN),
        .PARCEL_SIZE       (PARCEL_SIZE),
        .HAS_RVC           (LOGIC_ZERO + HAS_RVC),
        .PMA_CNT           (PMA_CNT),
        .PMP_CNT           (PMP_CNT),
        .ICACHE_SIZE       (SLOT == 0 ? ICACHE_SIZE : 0),
        .ICACHE_BLOCK_SIZE (ICACHE_BLOCK_SIZE),
        .ICACHE_WAYS       (ICACHE_WAYS),
        .ICACHE_REPLACE_ALG(ICACHE_REPLACE_ALG),
        .ITCM_SIZE         (ITCM_SIZE),
        .TECHNOLOGY        (TECHNOLOGY)
      ) u_dut (
        .rst_ni        (rst_ni && (no_cache == SLOT)),
        .clk_i         (clk_i),
        .pma_cfg_i     (pma_cfg_i),
        .pma_adr_i     (pma_adr_i),
        .nxt_pc_i      (nxt_pc_i),
        .stall_nxt_pc_o(response_stall_nxt_pc_o[SLOT]),
        .stall_i       (stall_i),
        .flush_i       (flush_i),
        .vm_context_i  (vm_context_i),
        .parcel_pc_o   (response_parcel_pc_o[SLOT]),
        .parcel_o      (response_parcel_o[SLOT]),
        .parcel_valid_o(response_parcel_valid_o[SLOT]),
        .err_o         (response_err_o[SLOT]),
        .misaligned_o  (response_misaligned_o[SLOT]),
        .page_fault_o  (response_page_fault_o[SLOT]),
        .cache_flush_i (cache_flush_i),
        .dcflush_rdy_i (dcflush_rdy_i),
        .st_pmpcfg_i   (st_pmpcfg_i),
        .st_pmpaddr_i  (st_pmpaddr_i),
        .st_prv_i      (st_prv_i),
        .biu_stb_o     (response_biu_stb_o[SLOT]),
        .biu_stb_ack_i (biu_stb_ack_i),
        .biu_d_ack_i   (biu_d_ack_i),
        .biu_adri_o    (response_biu_adri_o[SLOT]),
        .biu_adro_i    (biu_adro_i),
        .biu_size_o    (response_biu_size_o[SLOT]),
        .biu_type_o    (response_biu_type_o[SLOT]),
        .biu_we_o      (response_biu_we_o[SLOT]),
        .biu_lock_o    (response_biu_lock_o[SLOT]),
        .biu_prot_o    (response_biu_prot_o[SLOT]),
        .biu_d_o       (response_biu_d_o[SLOT]),
        .biu_q_i       (biu_q_i),
        .biu_ack_i     (biu_ack_i),
        .biu_err_i     (biu_err_i)
      );
    end
  endgenerate

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Settle responses away from the rising edge, including combinational units.
  task automatic tick;
    #4;
    clk_i = 1;
    #5;
    clk_i = 0;
    #1;
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Detect a stalled sequence independently of the scoreboard.
  initial begin : p_timeout
    #100000;
    $fatal(1, "imem_ctrl unit timeout");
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

  `include "pu_riscv_imem_ctrl_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 155, 176);
    if (environment == null) begin
      $fatal(1, "* FAILED: imem_ctrl environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: imem_ctrl construction");
    end
    driver.start(XLEN);
    // Run both configurations with independent reset and identical stimulus.
    for (int profile = 0; profile < 2; profile++) begin
      no_cache      = profile != 0;
      rst_ni        = '0;
      clk_i         = '0;
      pma_cfg_i     = '0;
      pma_adr_i     = '0;
      nxt_pc_i      = '0;
      stall_i       = '0;
      flush_i       = '0;
      cache_flush_i = '0;
      dcflush_rdy_i = '0;
      st_pmpcfg_i   = '0;
      st_pmpaddr_i  = '0;
      st_prv_i      = '0;
      biu_stb_ack_i = '0;
      biu_d_ack_i   = '0;
      biu_adro_i    = '0;
      biu_q_i       = '0;
      biu_ack_i     = '0;
      biu_err_i     = '0;
      vm_context_i  = '0;
      tick();
      tick();
      rst_ni = 1;
      #1;

      run_component_scenario();
    end
    driver.stop(environment.goal);
    environment.drain(generator.issued, monitor.observed, scoreboard.checked, scoreboard.zeros, scoreboard.nonzeros);
    $display("CLASSES imem_ctrl RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
