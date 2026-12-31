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
//              Data memory controller unit testbench                         //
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

// Exercise the dmem_ctrl component in isolation using the classes methodology.
module pu_riscv_dmem_ctrl_unit_testbench #(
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
  localparam HAS_RVC = 1;
  localparam PMA_CNT = 4;
  localparam PMP_CNT = 16;
  localparam DCACHE_SIZE = 64;
  localparam DCACHE_BLOCK_SIZE = 64;
  localparam DCACHE_WAYS = 2;
  localparam DCACHE_REPLACE_ALG = 2;
  localparam DTCM_SIZE = 0;
  localparam TECHNOLOGY = "GENERIC";

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Drive every request and control input from the directed sequence.
  logic                         rst_ni;
  logic                         clk_i;
  logic [PMA_CNT-1:0][    13:0] pma_cfg_i;
  logic [PMA_CNT-1:0][XLEN-1:0] pma_adr_i;
  logic                         mem_req_i;
  logic [   XLEN-1:0]           mem_adr_i;
  logic [        2:0]           mem_size_i;
  logic                         mem_lock_i;
  logic                         mem_we_i;
  logic [   XLEN-1:0]           mem_d_i;
  logic                         cache_flush_i;
  logic [PMP_CNT-1:0][     7:0] st_pmpcfg_i;
  logic [PMP_CNT-1:0][XLEN-1:0] st_pmpaddr_i;
  logic [        1:0]           st_prv_i;
  logic                         biu_stb_ack_i;
  logic                         biu_d_ack_i;
  logic [   PLEN-1:0]           biu_adro_i;
  logic [   XLEN-1:0]           biu_q_i;
  logic                         biu_ack_i;
  logic                         biu_err_i;

  // The walker requires an explicit translation context for MPRV requests.
  logic [XLEN+4:0] vm_context_i;

  // Select observations only from the active instance.
  logic no_cache;

  // Retain distinct response wires for the two controller configurations.
  wire [XLEN-1:0] response_mem_q_o         [0:1];
  wire            response_mem_ack_o       [0:1];
  wire            response_mem_err_o       [0:1];
  wire            response_mem_misaligned_o[0:1];
  wire            response_mem_page_fault_o[0:1];
  wire            response_dcflush_rdy_o   [0:1];
  wire            response_biu_stb_o       [0:1];
  wire [PLEN-1:0] response_biu_adri_o      [0:1];
  wire [     2:0] response_biu_size_o      [0:1];
  wire [     2:0] response_biu_type_o      [0:1];
  wire            response_biu_we_o        [0:1];
  wire            response_biu_lock_o      [0:1];
  wire [     2:0] response_biu_prot_o      [0:1];
  wire [XLEN-1:0] response_biu_d_o         [0:1];

  // Observe only the DUT response pins.
  wire [XLEN-1:0] mem_q_o;
  wire            mem_ack_o;
  wire            mem_err_o;
  wire            mem_misaligned_o;
  wire            mem_page_fault_o;
  wire            dcflush_rdy_o;
  wire            biu_stb_o;
  wire [PLEN-1:0] biu_adri_o;
  wire [     2:0] biu_size_o;
  wire [     2:0] biu_type_o;
  wire            biu_we_o;
  wire            biu_lock_o;
  wire [     2:0] biu_prot_o;
  wire [XLEN-1:0] biu_d_o;

  import pu_riscv_dmem_ctrl_unit_classes_pkg::*;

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
  assign mem_q_o          = response_mem_q_o[no_cache];
  assign mem_ack_o        = response_mem_ack_o[no_cache];
  assign mem_err_o        = response_mem_err_o[no_cache];
  assign mem_misaligned_o = response_mem_misaligned_o[no_cache];
  assign mem_page_fault_o = response_mem_page_fault_o[no_cache];
  assign dcflush_rdy_o    = response_dcflush_rdy_o[no_cache];
  assign biu_stb_o        = response_biu_stb_o[no_cache];
  assign biu_adri_o       = response_biu_adri_o[no_cache];
  assign biu_size_o       = response_biu_size_o[no_cache];
  assign biu_type_o       = response_biu_type_o[no_cache];
  assign biu_we_o         = response_biu_we_o[no_cache];
  assign biu_lock_o       = response_biu_lock_o[no_cache];
  assign biu_prot_o       = response_biu_prot_o[no_cache];
  assign biu_d_o          = response_biu_d_o[no_cache];

  generate
    // Use the ordinary cached controller and the uncached timing profile.
    for (genvar variant = 0; variant < 2; variant++) begin : gen_memory_profile
      // Slot zero has a cache. Slot one exercises the uncached permission path.
      localparam integer SLOT = variant;
      // Bind all pins explicitly so interface changes fail during elaboration.
      pu_riscv_dmem_ctrl #(
        .XLEN              (XLEN),
        .PLEN              (PLEN),
        .HAS_RVC           (LOGIC_ZERO + HAS_RVC),
        .PMA_CNT           (PMA_CNT),
        .PMP_CNT           (PMP_CNT),
        .DCACHE_SIZE       (SLOT == 0 ? DCACHE_SIZE : 0),
        .DCACHE_BLOCK_SIZE (DCACHE_BLOCK_SIZE),
        .DCACHE_WAYS       (DCACHE_WAYS),
        .DCACHE_REPLACE_ALG(DCACHE_REPLACE_ALG),
        .DTCM_SIZE         (DTCM_SIZE),
        .TECHNOLOGY        (TECHNOLOGY)
      ) u_dut (
        .rst_ni          (rst_ni && (no_cache == SLOT)),
        .clk_i           (clk_i),
        .pma_cfg_i       (pma_cfg_i),
        .pma_adr_i       (pma_adr_i),
        .vm_context_i    (vm_context_i),
        .mem_req_i       (mem_req_i),
        .mem_adr_i       (mem_adr_i),
        .mem_size_i      (mem_size_i),
        .mem_lock_i      (mem_lock_i),
        .mem_we_i        (mem_we_i),
        .mem_d_i         (mem_d_i),
        .mem_q_o         (response_mem_q_o[SLOT]),
        .mem_ack_o       (response_mem_ack_o[SLOT]),
        .mem_err_o       (response_mem_err_o[SLOT]),
        .mem_misaligned_o(response_mem_misaligned_o[SLOT]),
        .mem_page_fault_o(response_mem_page_fault_o[SLOT]),
        .cache_flush_i   (cache_flush_i),
        .dcflush_rdy_o   (response_dcflush_rdy_o[SLOT]),
        .st_pmpcfg_i     (st_pmpcfg_i),
        .st_pmpaddr_i    (st_pmpaddr_i),
        .st_prv_i        (st_prv_i),
        .biu_stb_o       (response_biu_stb_o[SLOT]),
        .biu_stb_ack_i   (biu_stb_ack_i),
        .biu_d_ack_i     (biu_d_ack_i),
        .biu_adri_o      (response_biu_adri_o[SLOT]),
        .biu_adro_i      (biu_adro_i),
        .biu_size_o      (response_biu_size_o[SLOT]),
        .biu_type_o      (response_biu_type_o[SLOT]),
        .biu_we_o        (response_biu_we_o[SLOT]),
        .biu_lock_o      (response_biu_lock_o[SLOT]),
        .biu_prot_o      (response_biu_prot_o[SLOT]),
        .biu_d_o         (response_biu_d_o[SLOT]),
        .biu_q_i         (biu_q_i),
        .biu_ack_i       (biu_ack_i),
        .biu_err_i       (biu_err_i)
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
    $fatal(1, "dmem_ctrl unit timeout");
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

  `include "pu_riscv_dmem_ctrl_scenario.svh"

  // Start one bounded scenario for the selected component.
  initial begin : p_run_scenario
    environment = new(XLEN, 106, 116);
    if (environment == null) begin
      $fatal(1, "* FAILED: dmem_ctrl environment unavailable");
    end
    generator   = new(environment.goal);
    driver      = new();
    monitor     = new();
    scoreboard  = new();
    prediction  = new();
    observation = new();
    if (driver == null || monitor == null || generator == null || scoreboard == null || prediction == null ||
        observation == null) begin
      $fatal(1, "* FAILED: dmem_ctrl construction");
    end
    driver.start(XLEN);
    // Run both configurations with independent reset and identical stimulus.
    for (int profile = 0; profile < 2; profile++) begin
      no_cache      = profile != 0;
      rst_ni        = '0;
      clk_i         = '0;
      pma_cfg_i     = '0;
      pma_adr_i     = '0;
      mem_req_i     = '0;
      mem_adr_i     = '0;
      mem_size_i    = '0;
      mem_lock_i    = '0;
      mem_we_i      = '0;
      mem_d_i       = '0;
      cache_flush_i = '0;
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
    $display("CLASSES dmem_ctrl RV%0d", XLEN);
    $display("* PASSED 1");
    $finish;
  end
endmodule
