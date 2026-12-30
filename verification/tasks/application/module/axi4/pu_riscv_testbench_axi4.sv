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
//              Testbench                                                     //
//              Task-based verification for AXI4                              //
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

import pu_riscv_verilog_pkg::*;

// Run the processor against a shared AXI4 RAM image with debug and host monitoring.
`ifdef PU_RISCV_MODULE
// Exercise the complete wrapper and its external debug interface.
`define PU_RISCV_AXI4_TB_NAME pu_riscv_module_testbench_axi4
`else
// Exercise the processor directly with the selected memory bus.
`define PU_RISCV_AXI4_TB_NAME pu_riscv_testbench_axi4
`endif

// Both entry points share the same stimulus and memory model.
module `PU_RISCV_AXI4_TB_NAME;
  // ModelSim maps integer generics to std_logic by enumeration position.
  // Positions two and three represent the driving values zero and one.
`ifdef PU_RISCV_MSIM_VHDL
  // Enumeration position of '0' in VHDL std_logic.
  localparam integer LOGIC_ZERO = 2;
`else
  // Binary zero for a directly mapped logic generic.
  localparam integer LOGIC_ZERO = 0;
`endif

  `undef PU_RISCV_AXI4_TB_NAME

  // core parameters
  parameter XLEN = 64;
  parameter PLEN = 64;  // 64bit address bus
  parameter PC_INIT = 'h8000_0000;  // Start here after reset
  parameter BASE = PC_INIT;  // offset where to load program in memory
  parameter HEX_FILE = "test.hex";
  parameter MEM_FILE = "test.mem";
  parameter MEM_LATENCY = 1;
  parameter WRITEBUFFER_SIZE = 4;
  parameter HAS_U = 1;
  parameter HAS_S = 1;
  parameter HAS_H = 0;
  parameter HAS_MMU = 1;
  parameter HAS_FPU = 1;
  parameter HAS_RVA = 1;
  parameter HAS_RVM = 1;
  parameter MULT_LATENCY = 1;
  parameter CORES = 1;

  parameter HTIF = 0;  // Host-interface
  parameter TOHOST = 32'h80001000;
  parameter UART_TX = 32'h80001080;

  // caches
  // Instruction cache capacity in KiB.
  parameter ICACHE_SIZE = 64;
  // Data cache capacity in KiB.
  parameter DCACHE_SIZE = 64;

  // Physical memory attribute region count.
  parameter PMA_CNT = 4;

  // MPSoC
  // Processor grid dimensions.
  parameter X = 1;
  parameter Y = 1;
  parameter Z = 1;

  // Number of nodes in the configured grid.
  parameter NODES = X * Y * Z;

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Limit the requested multiplier latency to four cycles.
  localparam MULLAT = MULT_LATENCY > 3 ? 3 : MULT_LATENCY;

  // Transaction identifier width in bits.
  localparam AXI_ID_WIDTH = 10;
  localparam AXI_ADDR_WIDTH = PLEN;
  localparam AXI_DATA_WIDTH = XLEN;
  localparam AXI_STRB_WIDTH = AXI_DATA_WIDTH / 8;
  localparam AXI_USER_WIDTH = 10;

  // Address and data widths for the compatibility interface.
  localparam AHB_ADDR_WIDTH = PLEN;
  localparam AHB_DATA_WIDTH = XLEN;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Processor index for generated instances.
  genvar p;

  // Clock for the processor and memory links.
  logic hclk;
  // Active-low reset driven by the test sequence.
  logic hreset_n;

  // PMA configuration
  logic [PMA_CNT-1:0][    13:0] pma_cfg;
  logic [PMA_CNT-1:0][PLEN-1:0] pma_adr;

  // Instruction interface
  logic [AXI_ID_WIDTH    -1:0] axi4_ins_aw_id;
  logic [AXI_ADDR_WIDTH  -1:0] axi4_ins_aw_addr;
  logic [                 7:0] axi4_ins_aw_len;
  logic [                 2:0] axi4_ins_aw_size;
  logic [                 1:0] axi4_ins_aw_burst;
  logic                        axi4_ins_aw_lock;
  logic [                 3:0] axi4_ins_aw_cache;
  logic [                 2:0] axi4_ins_aw_prot;
  logic [                 3:0] axi4_ins_aw_qos;
  logic [                 3:0] axi4_ins_aw_region;
  logic [AXI_USER_WIDTH  -1:0] axi4_ins_aw_user;
  logic                        axi4_ins_aw_valid;
  logic                        axi4_ins_aw_ready;

  // Read address channel.
  logic [AXI_ID_WIDTH    -1:0] axi4_ins_ar_id;
  logic [AXI_ADDR_WIDTH  -1:0] axi4_ins_ar_addr;
  logic [                 7:0] axi4_ins_ar_len;
  logic [                 2:0] axi4_ins_ar_size;
  logic [                 1:0] axi4_ins_ar_burst;
  logic                        axi4_ins_ar_lock;
  logic [                 3:0] axi4_ins_ar_cache;
  logic [                 2:0] axi4_ins_ar_prot;
  logic [                 3:0] axi4_ins_ar_qos;
  logic [                 3:0] axi4_ins_ar_region;
  logic [AXI_USER_WIDTH  -1:0] axi4_ins_ar_user;
  logic                        axi4_ins_ar_valid;
  logic                        axi4_ins_ar_ready;

  // Write data channel.
  logic [AXI_DATA_WIDTH  -1:0] axi4_ins_w_data;
  logic [AXI_STRB_WIDTH  -1:0] axi4_ins_w_strb;
  logic                        axi4_ins_w_last;
  logic [AXI_USER_WIDTH  -1:0] axi4_ins_w_user;
  logic                        axi4_ins_w_valid;
  logic                        axi4_ins_w_ready;

  // Read data and response channel.
  logic [AXI_ID_WIDTH    -1:0] axi4_ins_r_id;
  logic [AXI_DATA_WIDTH  -1:0] axi4_ins_r_data;
  logic [                 1:0] axi4_ins_r_resp;
  logic                        axi4_ins_r_last;
  logic [AXI_USER_WIDTH  -1:0] axi4_ins_r_user;
  logic                        axi4_ins_r_valid;
  logic                        axi4_ins_r_ready;

  // Write response channel.
  logic [AXI_ID_WIDTH    -1:0] axi4_ins_b_id;
  logic [                 1:0] axi4_ins_b_resp;
  logic [AXI_USER_WIDTH  -1:0] axi4_ins_b_user;
  logic                        axi4_ins_b_valid;
  logic                        axi4_ins_b_ready;

  // Data interface
  logic [AXI_ID_WIDTH    -1:0] axi4_dat_aw_id;
  logic [AXI_ADDR_WIDTH  -1:0] axi4_dat_aw_addr;
  logic [                 7:0] axi4_dat_aw_len;
  logic [                 2:0] axi4_dat_aw_size;
  logic [                 1:0] axi4_dat_aw_burst;
  logic                        axi4_dat_aw_lock;
  logic [                 3:0] axi4_dat_aw_cache;
  logic [                 2:0] axi4_dat_aw_prot;
  logic [                 3:0] axi4_dat_aw_qos;
  logic [                 3:0] axi4_dat_aw_region;
  logic [AXI_USER_WIDTH  -1:0] axi4_dat_aw_user;
  logic                        axi4_dat_aw_valid;
  logic                        axi4_dat_aw_ready;

  // Read address channel.
  logic [AXI_ID_WIDTH    -1:0] axi4_dat_ar_id;
  logic [AXI_ADDR_WIDTH  -1:0] axi4_dat_ar_addr;
  logic [                 7:0] axi4_dat_ar_len;
  logic [                 2:0] axi4_dat_ar_size;
  logic [                 1:0] axi4_dat_ar_burst;
  logic                        axi4_dat_ar_lock;
  logic [                 3:0] axi4_dat_ar_cache;
  logic [                 2:0] axi4_dat_ar_prot;
  logic [                 3:0] axi4_dat_ar_qos;
  logic [                 3:0] axi4_dat_ar_region;
  logic [AXI_USER_WIDTH  -1:0] axi4_dat_ar_user;
  logic                        axi4_dat_ar_valid;
  logic                        axi4_dat_ar_ready;

  // Write data channel.
  logic [AXI_DATA_WIDTH  -1:0] axi4_dat_w_data;
  logic [AXI_STRB_WIDTH  -1:0] axi4_dat_w_strb;
  logic                        axi4_dat_w_last;
  logic [AXI_USER_WIDTH  -1:0] axi4_dat_w_user;
  logic                        axi4_dat_w_valid;
  logic                        axi4_dat_w_ready;

  // Read data and response channel.
  logic [AXI_ID_WIDTH    -1:0] axi4_dat_r_id;
  logic [AXI_DATA_WIDTH  -1:0] axi4_dat_r_data;
  logic [                 1:0] axi4_dat_r_resp;
  logic                        axi4_dat_r_last;
  logic [AXI_USER_WIDTH  -1:0] axi4_dat_r_user;
  logic                        axi4_dat_r_valid;
  logic                        axi4_dat_r_ready;

  // Write response channel.
  logic [AXI_ID_WIDTH    -1:0] axi4_dat_b_id;
  logic [                 1:0] axi4_dat_b_resp;
  logic [AXI_USER_WIDTH  -1:0] axi4_dat_b_user;
  logic                        axi4_dat_b_valid;
  logic                        axi4_dat_b_ready;

  // Debug Interface
  logic            dbg_bp;
  logic            dbg_stall;
  logic            dbg_strb;
  logic            dbg_ack;
  logic            dbg_we;
  logic [PLEN-1:0] dbg_addr;
  logic [XLEN-1:0] dbg_dati;
  logic [XLEN-1:0] dbg_dato;

  // Host Interface
  logic            host_csr_req;
  logic            host_csr_ack;
  logic            host_csr_we;
  logic [XLEN-1:0] host_csr_tohost;
  logic [XLEN-1:0] host_csr_fromhost;

  // Unified memory interface
  logic [1:0][AXI_ID_WIDTH    -1:0] mem_aw_id;
  logic [1:0][AXI_ADDR_WIDTH  -1:0] mem_aw_addr;
  logic [1:0][                 7:0] mem_aw_len;
  logic [1:0][                 2:0] mem_aw_size;
  logic [1:0][                 1:0] mem_aw_burst;
  logic [1:0]                       mem_aw_lock;
  logic [1:0][                 3:0] mem_aw_cache;
  logic [1:0][                 2:0] mem_aw_prot;
  logic [1:0][                 3:0] mem_aw_qos;
  logic [1:0][                 3:0] mem_aw_region;
  logic [1:0][AXI_USER_WIDTH  -1:0] mem_aw_user;
  logic [1:0]                       mem_aw_valid;
  logic [1:0]                       mem_aw_ready;

  // Read address channel.
  logic [1:0][AXI_ID_WIDTH    -1:0] mem_ar_id;
  logic [1:0][AXI_ADDR_WIDTH  -1:0] mem_ar_addr;
  logic [1:0][                 7:0] mem_ar_len;
  logic [1:0][                 2:0] mem_ar_size;
  logic [1:0][                 1:0] mem_ar_burst;
  logic [1:0]                       mem_ar_lock;
  logic [1:0][                 3:0] mem_ar_cache;
  logic [1:0][                 2:0] mem_ar_prot;
  logic [1:0][                 3:0] mem_ar_qos;
  logic [1:0][                 3:0] mem_ar_region;
  logic [1:0][AXI_USER_WIDTH  -1:0] mem_ar_user;
  logic [1:0]                       mem_ar_valid;
  logic [1:0]                       mem_ar_ready;

  // Write data channel.
  logic [1:0][AXI_DATA_WIDTH  -1:0] mem_w_data;
  logic [1:0][AXI_STRB_WIDTH  -1:0] mem_w_strb;
  logic [1:0]                       mem_w_last;
  logic [1:0][AXI_USER_WIDTH  -1:0] mem_w_user;
  logic [1:0]                       mem_w_valid;
  logic [1:0]                       mem_w_ready;

  // Read data and response channel.
  logic [1:0][AXI_ID_WIDTH    -1:0] mem_r_id;
  logic [1:0][AXI_DATA_WIDTH  -1:0] mem_r_data;
  logic [1:0][                 1:0] mem_r_resp;
  logic [1:0]                       mem_r_last;
  logic [1:0][AXI_USER_WIDTH  -1:0] mem_r_user;
  logic [1:0]                       mem_r_valid;
  logic [1:0]                       mem_r_ready;

  // Write response channel.
  logic [1:0][AXI_ID_WIDTH    -1:0] mem_b_id;
  logic [1:0][                 1:0] mem_b_resp;
  logic [1:0][AXI_USER_WIDTH  -1:0] mem_b_user;
  logic [1:0]                       mem_b_valid;
  logic [1:0]                       mem_b_ready;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Define PMA regions

  // crt.0 (ROM) region
  assign pma_adr[0] = TOHOST >> 2;
  assign pma_cfg[0] = {MEM_TYPE_MAIN, 8'b1111_1000, AMO_TYPE_NONE, TOR};

  // The host mailbox is readable for software polling and writable for completion.
  assign pma_adr[1] = ((TOHOST >> 2) & ~'hf) | 'h7;
  assign pma_cfg[1] = {MEM_TYPE_IO, 8'b1100_0000, AMO_TYPE_NONE, NAPOT};

  // UART-Tx region
  assign pma_adr[2] = UART_TX >> 2;
  assign pma_cfg[2] = {MEM_TYPE_IO, 8'b0100_0000, AMO_TYPE_NONE, NA4};

  // RAM region
  assign pma_adr[3] = (BASE + 32'h0100_0000) >> 2;
  assign pma_cfg[3] = {MEM_TYPE_MAIN, 8'b1111_0000, AMO_TYPE_NONE, TOR};

  // Sample the translation root and privilege, never the translated fetch address.
  wire  [63:0] mon_vm_satp;
  wire  [ 1:0] mon_vm_prv;
  wire         mon_vm_ex_stall;
  wire         mon_vm_wb_stall;
  // Track the privilege and translation context across pipeline stalls.
  logic [65:0] ex_vm;
  logic [65:0] mem_vm;
  logic [65:0] wb_vm;

`ifdef PU_RISCV_VHDL
  // Vivado exposes these observations as ports on a temporary mixed-language wrapper.
  // ModelSim can sample the same signals directly through the VHDL hierarchy.
  wire [31:0] mon_fetch_word;
  wire [ 1:0] mon_fetch_valid;
  wire        mon_fetch_is_word;
  wire        mon_wb_valid;
  wire [63:0] mon_wb_pc;
  wire [31:0] mon_wb_instr;

`ifndef PU_RISCV_XSIM_TAPS
  assign mon_vm_satp       = 64'(u_dut.u_core.vm_context_o[XLEN+4:5]);
  assign mon_vm_prv        = u_dut.u_core.st_prv_sgn;
  assign mon_vm_ex_stall   = u_dut.u_core.ex_stall;
  assign mon_vm_wb_stall   = u_dut.u_core.wb_stall;
  assign mon_fetch_word    = u_dut.u_core.u_if_unit.active_parcel[31:0];
  assign mon_fetch_valid   = u_dut.u_core.u_if_unit.parcel_sr_valid[1:0];
  assign mon_fetch_is_word = u_dut.u_core.u_if_unit.is_32bit_instruction;
  assign mon_wb_valid      = !u_dut.u_core.wb_bubble && !u_dut.u_core.wb_stall && !(|u_dut.u_core.wb_exception);
  assign mon_wb_pc         = u_dut.u_core.wb_pc;
  assign mon_wb_instr      = u_dut.u_core.wb_instr[31:0];
`endif
`elsif PU_RISCV_MODULE
  assign mon_vm_satp     = 64'(u_dut.u_pu.u_core.vm_context_o[XLEN+4:5]);
  assign mon_vm_prv      = u_dut.u_pu.u_core.st_prv;
  assign mon_vm_ex_stall = u_dut.u_pu.u_core.ex_stall;
  assign mon_vm_wb_stall = u_dut.u_pu.u_core.wb_stall;
`else
  assign mon_vm_satp     = 64'(u_dut.u_core.vm_context_o[XLEN+4:5]);
  assign mon_vm_prv      = u_dut.u_core.st_prv;
  assign mon_vm_ex_stall = u_dut.u_core.ex_stall;
  assign mon_vm_wb_stall = u_dut.u_core.wb_stall;
`endif

  // Hookup Device Under Test
  // The VHDL module and PU expose the same entity in separate source trees.
`ifdef PU_RISCV_VHDL
  `define PU_RISCV_AXI4_TB_TARGET pu_riscv_axi4
`elsif PU_RISCV_MODULE
  `define PU_RISCV_AXI4_TB_TARGET pu_riscv_module_axi4
`else
  `define PU_RISCV_AXI4_TB_TARGET pu_riscv_axi4
`endif
  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind the selected processor implementation to the testbench interface.
  `PU_RISCV_AXI4_TB_TARGET #(
    .AXI_ID_WIDTH  (10),
    .AXI_ADDR_WIDTH(PLEN),
    .AXI_DATA_WIDTH(XLEN),
    .AXI_STRB_WIDTH(AXI_STRB_WIDTH),
    .AXI_USER_WIDTH(10),

    .AHB_ADDR_WIDTH(PLEN),
    .AHB_DATA_WIDTH(XLEN),

    .XLEN        (XLEN),
    .PLEN        (PLEN),
`ifdef PU_RISCV_VHDL
    .PC_INIT     (64'(PC_INIT)),
    .IS_RV32E    (LOGIC_ZERO + 1'b0),
`else
    .PC_INIT     (PC_INIT),
`endif
    .HAS_USER    (LOGIC_ZERO + HAS_U),
    .HAS_SUPER   (LOGIC_ZERO + HAS_S),
    .HAS_HYPER   (LOGIC_ZERO + HAS_H),
    .HAS_RVA     (LOGIC_ZERO + HAS_RVA),
    .HAS_RVM     (LOGIC_ZERO + HAS_RVM),
    .HAS_FPU     (LOGIC_ZERO + HAS_FPU),
    .HAS_MMU     (LOGIC_ZERO + HAS_MMU),
    .MULT_LATENCY(MULLAT),

    .PMA_CNT         (PMA_CNT),
    .ICACHE_SIZE     (ICACHE_SIZE),
    .ICACHE_WAYS     (1),
    .DCACHE_SIZE     (DCACHE_SIZE),
    .DTCM_SIZE       (0),
    .WRITEBUFFER_SIZE(WRITEBUFFER_SIZE),

`ifdef PU_RISCV_VHDL
    .MTVEC_DEFAULT(64'h0000_0000_8000_0004)
`else
    .MTVEC_DEFAULT(32'h80000004)
`endif
  ) u_dut (
`ifdef PU_RISCV_XSIM_TAPS
    .mon_vm_satp      (mon_vm_satp),
    .mon_vm_prv       (mon_vm_prv),
    .mon_vm_ex_stall  (mon_vm_ex_stall),
    .mon_vm_wb_stall  (mon_vm_wb_stall),
    .mon_fetch_word   (mon_fetch_word),
    .mon_fetch_valid  (mon_fetch_valid),
    .mon_fetch_is_word(mon_fetch_is_word),
    .mon_wb_valid     (mon_wb_valid),
    .mon_wb_pc        (mon_wb_pc),
    .mon_wb_instr     (mon_wb_instr),
`endif
    .hresetn          (hreset_n),
    .hclk             (hclk),

    .pma_cfg_i(pma_cfg),
    .pma_adr_i(pma_adr),

    .ext_nmi (1'b0),
    .ext_tint(1'b0),
    .ext_sint(1'b0),
    .ext_int (4'h0),

    .axi4_ins_aw_id    (axi4_ins_aw_id),
    .axi4_ins_aw_addr  (axi4_ins_aw_addr),
    .axi4_ins_aw_len   (axi4_ins_aw_len),
    .axi4_ins_aw_size  (axi4_ins_aw_size),
    .axi4_ins_aw_burst (axi4_ins_aw_burst),
    .axi4_ins_aw_lock  (axi4_ins_aw_lock),
    .axi4_ins_aw_cache (axi4_ins_aw_cache),
    .axi4_ins_aw_prot  (axi4_ins_aw_prot),
    .axi4_ins_aw_qos   (axi4_ins_aw_qos),
    .axi4_ins_aw_region(axi4_ins_aw_region),
    .axi4_ins_aw_user  (axi4_ins_aw_user),
    .axi4_ins_aw_valid (axi4_ins_aw_valid),
    .axi4_ins_aw_ready (axi4_ins_aw_ready),
    .axi4_ins_ar_id    (axi4_ins_ar_id),
    .axi4_ins_ar_addr  (axi4_ins_ar_addr),
    .axi4_ins_ar_len   (axi4_ins_ar_len),
    .axi4_ins_ar_size  (axi4_ins_ar_size),
    .axi4_ins_ar_burst (axi4_ins_ar_burst),
    .axi4_ins_ar_lock  (axi4_ins_ar_lock),
    .axi4_ins_ar_cache (axi4_ins_ar_cache),
    .axi4_ins_ar_prot  (axi4_ins_ar_prot),
    .axi4_ins_ar_qos   (axi4_ins_ar_qos),
    .axi4_ins_ar_region(axi4_ins_ar_region),
    .axi4_ins_ar_user  (axi4_ins_ar_user),
    .axi4_ins_ar_valid (axi4_ins_ar_valid),
    .axi4_ins_ar_ready (axi4_ins_ar_ready),
    .axi4_ins_w_data   (axi4_ins_w_data),
    .axi4_ins_w_strb   (axi4_ins_w_strb),
    .axi4_ins_w_last   (axi4_ins_w_last),
    .axi4_ins_w_user   (axi4_ins_w_user),
    .axi4_ins_w_valid  (axi4_ins_w_valid),
    .axi4_ins_w_ready  (axi4_ins_w_ready),
    .axi4_ins_r_id     (axi4_ins_r_id),
    .axi4_ins_r_data   (axi4_ins_r_data),
    .axi4_ins_r_resp   (axi4_ins_r_resp),
    .axi4_ins_r_last   (axi4_ins_r_last),
    .axi4_ins_r_user   (axi4_ins_r_user),
    .axi4_ins_r_valid  (axi4_ins_r_valid),
    .axi4_ins_r_ready  (axi4_ins_r_ready),
    .axi4_ins_b_id     (axi4_ins_b_id),
    .axi4_ins_b_resp   (axi4_ins_b_resp),
    .axi4_ins_b_user   (axi4_ins_b_user),
    .axi4_ins_b_valid  (axi4_ins_b_valid),
    .axi4_ins_b_ready  (axi4_ins_b_ready),
    .axi4_dat_aw_id    (axi4_dat_aw_id),
    .axi4_dat_aw_addr  (axi4_dat_aw_addr),
    .axi4_dat_aw_len   (axi4_dat_aw_len),
    .axi4_dat_aw_size  (axi4_dat_aw_size),
    .axi4_dat_aw_burst (axi4_dat_aw_burst),
    .axi4_dat_aw_lock  (axi4_dat_aw_lock),
    .axi4_dat_aw_cache (axi4_dat_aw_cache),
    .axi4_dat_aw_prot  (axi4_dat_aw_prot),
    .axi4_dat_aw_qos   (axi4_dat_aw_qos),
    .axi4_dat_aw_region(axi4_dat_aw_region),
    .axi4_dat_aw_user  (axi4_dat_aw_user),
    .axi4_dat_aw_valid (axi4_dat_aw_valid),
    .axi4_dat_aw_ready (axi4_dat_aw_ready),
    .axi4_dat_ar_id    (axi4_dat_ar_id),
    .axi4_dat_ar_addr  (axi4_dat_ar_addr),
    .axi4_dat_ar_len   (axi4_dat_ar_len),
    .axi4_dat_ar_size  (axi4_dat_ar_size),
    .axi4_dat_ar_burst (axi4_dat_ar_burst),
    .axi4_dat_ar_lock  (axi4_dat_ar_lock),
    .axi4_dat_ar_cache (axi4_dat_ar_cache),
    .axi4_dat_ar_prot  (axi4_dat_ar_prot),
    .axi4_dat_ar_qos   (axi4_dat_ar_qos),
    .axi4_dat_ar_region(axi4_dat_ar_region),
    .axi4_dat_ar_user  (axi4_dat_ar_user),
    .axi4_dat_ar_valid (axi4_dat_ar_valid),
    .axi4_dat_ar_ready (axi4_dat_ar_ready),
    .axi4_dat_w_data   (axi4_dat_w_data),
    .axi4_dat_w_strb   (axi4_dat_w_strb),
    .axi4_dat_w_last   (axi4_dat_w_last),
    .axi4_dat_w_user   (axi4_dat_w_user),
    .axi4_dat_w_valid  (axi4_dat_w_valid),
    .axi4_dat_w_ready  (axi4_dat_w_ready),
    .axi4_dat_r_id     (axi4_dat_r_id),
    .axi4_dat_r_data   (axi4_dat_r_data),
    .axi4_dat_r_resp   (axi4_dat_r_resp),
    .axi4_dat_r_last   (axi4_dat_r_last),
    .axi4_dat_r_user   (axi4_dat_r_user),
    .axi4_dat_r_valid  (axi4_dat_r_valid),
    .axi4_dat_r_ready  (axi4_dat_r_ready),
    .axi4_dat_b_id     (axi4_dat_b_id),
    .axi4_dat_b_resp   (axi4_dat_b_resp),
    .axi4_dat_b_user   (axi4_dat_b_user),
    .axi4_dat_b_valid  (axi4_dat_b_valid),
    .axi4_dat_b_ready  (axi4_dat_b_ready),
    .dbg_stall         (dbg_stall),
    .dbg_strb          (dbg_strb),
    .dbg_we            (dbg_we),
    .dbg_addr          (dbg_addr),
    .dbg_dati          (dbg_dati),
    .dbg_dato          (dbg_dato),
    .dbg_ack           (dbg_ack),
    .dbg_bp            (dbg_bp)
  );

`ifdef PU_RISCV_VHDL
  // Reject unknown raw writeback qualifiers independently of the observer.
  initial begin : p_check_writeback
    @(negedge hreset_n);
    @(posedge hreset_n);
    forever begin
      @(posedge hclk);
      if (hreset_n && mon_wb_valid !== 1'b0 && mon_wb_valid !== 1'b1) begin
        $fatal(1, "* FAILED: unknown retirement qualifier after reset");
      end
    end
  end
`endif

  // Hookup Debug Unit
  pu_riscv_dbg_bfm #(
    .XLEN(XLEN),
    .PLEN(PLEN)
  ) u_dbg_ctrl (
    .rstn(hreset_n),
    .clk (hclk),

    .cpu_bp_i   (dbg_bp),
    .cpu_stall_o(dbg_stall),
    .cpu_stb_o  (dbg_strb),
    .cpu_we_o   (dbg_we),
    .cpu_adr_o  (dbg_addr),
    .cpu_dat_o  (dbg_dati),
    .cpu_dat_i  (dbg_dato),
    .cpu_ack_i  (dbg_ack)
  );

  // bus <-> memory model connections

  // Instruction interface
  assign mem_aw_id[0]     = axi4_ins_aw_id;
  assign mem_aw_addr[0]   = axi4_ins_aw_addr;
  assign mem_aw_len[0]    = axi4_ins_aw_len;
  assign mem_aw_size[0]   = axi4_ins_aw_size;
  assign mem_aw_burst[0]  = axi4_ins_aw_burst;
  assign mem_aw_lock[0]   = axi4_ins_aw_lock;
  assign mem_aw_cache[0]  = axi4_ins_aw_cache;
  assign mem_aw_prot[0]   = axi4_ins_aw_prot;
  assign mem_aw_qos[0]    = axi4_ins_aw_qos;
  assign mem_aw_region[0] = axi4_ins_aw_region;
  assign mem_aw_user[0]   = axi4_ins_aw_user;
  assign mem_aw_valid[0]  = axi4_ins_aw_valid;

  assign axi4_ins_aw_ready = mem_aw_ready[0];

  assign mem_ar_id[0]     = axi4_ins_ar_id;
  assign mem_ar_addr[0]   = axi4_ins_ar_addr;
  assign mem_ar_len[0]    = axi4_ins_ar_len;
  assign mem_ar_size[0]   = axi4_ins_ar_size;
  assign mem_ar_burst[0]  = axi4_ins_ar_burst;
  assign mem_ar_lock[0]   = axi4_ins_ar_lock;
  assign mem_ar_cache[0]  = axi4_ins_ar_cache;
  assign mem_ar_prot[0]   = axi4_ins_ar_prot;
  assign mem_ar_qos[0]    = axi4_ins_ar_qos;
  assign mem_ar_region[0] = axi4_ins_ar_region;
  assign mem_ar_user[0]   = axi4_ins_ar_user;
  assign mem_ar_valid[0]  = axi4_ins_ar_valid;

  assign axi4_ins_ar_ready = mem_ar_ready[0];

  assign mem_w_data[0]  = axi4_ins_w_data;
  assign mem_w_strb[0]  = axi4_ins_w_strb;
  assign mem_w_last[0]  = axi4_ins_w_last;
  assign mem_w_user[0]  = axi4_ins_w_user;
  assign mem_w_valid[0] = axi4_ins_w_valid;

  assign axi4_ins_w_ready = mem_w_ready[0];

  assign axi4_ins_r_id    = mem_r_id[0];
  assign axi4_ins_r_data  = mem_r_data[0];
  assign axi4_ins_r_resp  = mem_r_resp[0];
  assign axi4_ins_r_last  = mem_r_last[0];
  assign axi4_ins_r_user  = mem_r_user[0];
  assign axi4_ins_r_valid = mem_r_valid[0];

  assign mem_r_ready[0] = axi4_ins_r_ready;

  assign axi4_ins_b_id    = mem_b_id[0];
  assign axi4_ins_b_resp  = mem_b_resp[0];
  assign axi4_ins_b_user  = mem_b_user[0];
  assign axi4_ins_b_valid = mem_b_valid[0];

  assign mem_b_ready[0] = axi4_ins_b_ready;

  // Data interface
  assign mem_aw_id[1]     = axi4_dat_aw_id;
  assign mem_aw_addr[1]   = axi4_dat_aw_addr;
  assign mem_aw_len[1]    = axi4_dat_aw_len;
  assign mem_aw_size[1]   = axi4_dat_aw_size;
  assign mem_aw_burst[1]  = axi4_dat_aw_burst;
  assign mem_aw_lock[1]   = axi4_dat_aw_lock;
  assign mem_aw_cache[1]  = axi4_dat_aw_cache;
  assign mem_aw_prot[1]   = axi4_dat_aw_prot;
  assign mem_aw_qos[1]    = axi4_dat_aw_qos;
  assign mem_aw_region[1] = axi4_dat_aw_region;
  assign mem_aw_user[1]   = axi4_dat_aw_user;
  assign mem_aw_valid[1]  = axi4_dat_aw_valid;

  assign axi4_dat_aw_ready = mem_aw_ready[1];

  assign mem_ar_id[1]     = axi4_dat_ar_id;
  assign mem_ar_addr[1]   = axi4_dat_ar_addr;
  assign mem_ar_len[1]    = axi4_dat_ar_len;
  assign mem_ar_size[1]   = axi4_dat_ar_size;
  assign mem_ar_burst[1]  = axi4_dat_ar_burst;
  assign mem_ar_lock[1]   = axi4_dat_ar_lock;
  assign mem_ar_cache[1]  = axi4_dat_ar_cache;
  assign mem_ar_prot[1]   = axi4_dat_ar_prot;
  assign mem_ar_qos[1]    = axi4_dat_ar_qos;
  assign mem_ar_region[1] = axi4_dat_ar_region;
  assign mem_ar_user[1]   = axi4_dat_ar_user;
  assign mem_ar_valid[1]  = axi4_dat_ar_valid;

  assign axi4_dat_ar_ready = mem_ar_ready[1];

  assign mem_w_data[1]  = axi4_dat_w_data;
  assign mem_w_strb[1]  = axi4_dat_w_strb;
  assign mem_w_last[1]  = axi4_dat_w_last;
  assign mem_w_user[1]  = axi4_dat_w_user;
  assign mem_w_valid[1] = axi4_dat_w_valid;

  assign axi4_dat_w_ready = mem_w_ready[1];

  assign axi4_dat_r_id    = mem_r_id[1];
  assign axi4_dat_r_data  = mem_r_data[1];
  assign axi4_dat_r_resp  = mem_r_resp[1];
  assign axi4_dat_r_last  = mem_r_last[1];
  assign axi4_dat_r_user  = mem_r_user[1];
  assign axi4_dat_r_valid = mem_r_valid[1];

  assign mem_r_ready[1] = axi4_dat_r_ready;

  assign axi4_dat_b_id    = mem_b_id[1];
  assign axi4_dat_b_resp  = mem_b_resp[1];
  assign axi4_dat_b_user  = mem_b_user[1];
  assign axi4_dat_b_valid = mem_b_valid[1];

  assign mem_b_ready[1] = axi4_dat_b_ready;

  // hookup memory model
  pu_riscv_memory_model_axi4 #(
    .HEX_FILE      (HEX_FILE),
    .MEM_FILE      (MEM_FILE),
    .XLEN          (XLEN),
    .PLEN          (PLEN),
    .BASE          (BASE),
    .MEM_LATENCY   (MEM_LATENCY),
    .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH),
    .AXI_DATA_WIDTH(AXI_DATA_WIDTH),
    .AXI_STRB_WIDTH(AXI_STRB_WIDTH)
  ) u_memory_model (
    .hreset_n(hreset_n),
    .hclk    (hclk),

    .axi4_aw_id    (mem_aw_id),
    .axi4_aw_addr  (mem_aw_addr),
    .axi4_aw_len   (mem_aw_len),
    .axi4_aw_size  (mem_aw_size),
    .axi4_aw_burst (mem_aw_burst),
    .axi4_aw_lock  (mem_aw_lock),
    .axi4_aw_cache (mem_aw_cache),
    .axi4_aw_prot  (mem_aw_prot),
    .axi4_aw_qos   (mem_aw_qos),
    .axi4_aw_region(mem_aw_region),
    .axi4_aw_user  (mem_aw_user),
    .axi4_aw_valid (mem_aw_valid),
    .axi4_aw_ready (mem_aw_ready),

    .axi4_ar_id    (mem_ar_id),
    .axi4_ar_addr  (mem_ar_addr),
    .axi4_ar_len   (mem_ar_len),
    .axi4_ar_size  (mem_ar_size),
    .axi4_ar_burst (mem_ar_burst),
    .axi4_ar_lock  (mem_ar_lock),
    .axi4_ar_cache (mem_ar_cache),
    .axi4_ar_prot  (mem_ar_prot),
    .axi4_ar_qos   (mem_ar_qos),
    .axi4_ar_region(mem_ar_region),
    .axi4_ar_user  (mem_ar_user),
    .axi4_ar_valid (mem_ar_valid),
    .axi4_ar_ready (mem_ar_ready),

    .axi4_w_data (mem_w_data),
    .axi4_w_strb (mem_w_strb),
    .axi4_w_last (mem_w_last),
    .axi4_w_user (mem_w_user),
    .axi4_w_valid(mem_w_valid),
    .axi4_w_ready(mem_w_ready),

    .axi4_r_id   (mem_r_id),
    .axi4_r_data (mem_r_data),
    .axi4_r_resp (mem_r_resp),
    .axi4_r_last (mem_r_last),
    .axi4_r_user (mem_r_user),
    .axi4_r_valid(mem_r_valid),
    .axi4_r_ready(mem_r_ready),

    .axi4_b_id   (mem_b_id),
    .axi4_b_resp (mem_b_resp),
    .axi4_b_user (mem_b_user),
    .axi4_b_valid(mem_b_valid),
    .axi4_b_ready(mem_b_ready)
  );

  // Predict instruction bytes from the loaded image, independently of writeback.
  // Keep the address space aligned with writeback through memory stalls.
  always @(posedge hclk) begin : p_track_context
    if (!mon_vm_ex_stall) begin
      ex_vm <= {mon_vm_prv, mon_vm_satp};
    end
    if (!mon_vm_wb_stall) begin
      mem_vm <= ex_vm;
      wb_vm  <= mem_vm;
    end
  end

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Independently walk the page tables held in the program RAM. A malformed
  // or non-executable mapping cannot account for a retired instruction.
  function automatic logic [XLEN-1:0] map_fetch(input logic [XLEN-1:0] address);  // Virtual halfword byte address.
    // Traverse page-table entries independently of the processor translation cache.
    logic   [63:0] root;
    // Track the current page table entry and the offset mask of its leaf.
    logic   [63:0] pointer;
    logic   [63:0] pte;
    logic   [63:0] page_mask;
    logic          leaf;
    integer        level;
    integer        vpn_bits;
    integer        shift;
    integer        slot;
    map_fetch = address;
    if ((^wb_vm) === 1'bx) begin
      $fatal(1, "* FAILED: unknown privilege or SATP at retirement");
    end
    if (wb_vm[65:64] != 3 && wb_vm[XLEN-1]) begin
      if (XLEN == 64 && wb_vm[63:60] != 8) begin
        $fatal(1, "* FAILED: expected Sv39 translation");
      end
      vpn_bits = XLEN == 64 ? 9 : 10;
      root     = XLEN == 64 ? {8'b0, wb_vm[43:0], 12'b0} : {30'b0, wb_vm[21:0], 12'b0};
      leaf     = 0;
      for (level = XLEN == 64 ? 2 : 1; level >= 0 && !leaf; level--) begin
        shift   = 12 + level * vpn_bits;
        slot    = (address >> shift) & ((1 << vpn_bits) - 1);
        pointer = root + slot * (XLEN / 8);
        if ((pointer >> PLEN) != 0) begin
          $fatal(1, "* FAILED: page table outside physical width");
        end
        pte = u_memory_model.mem_array[u_memory_model.word_index(PLEN'(pointer))];
        if ((^pte) === 1'bx || !pte[0] || pte[2:1] == 2'b10 || |pte[63:54]) begin
          $fatal(1, "* FAILED: invalid instruction PTE for %h", address);
        end
        root = (pte >> 10) << 12;
        leaf = pte[1] || pte[3];
        if (leaf) begin
          page_mask = (64'd1 << shift) - 1;
          if (!pte[3] || !pte[6] || ((wb_vm[65:64] == 0) != pte[4]) || (root & page_mask) != 0 ||
              (root >> PLEN) != 0) begin
            $fatal(1, "* FAILED: invalid executable mapping for %h", address);
          end
          map_fetch = root | (address & page_mask);
        end
      end
      if (!leaf) begin
        $fatal(1, "* FAILED: missing instruction page for %h", address);
      end
    end
  endfunction

  // A 32-bit instruction can straddle two unrelated virtual pages.
  function automatic logic [31:0] read_instruction(input logic [XLEN-1:0] pc);  // Virtual PC at retirement.
    // Translated byte address used to read the instruction from program RAM.
    logic [XLEN-1:0] physical;
    logic [    31:0] code;
    physical   = map_fetch(pc);
    code[15:0] = u_memory_model.mem_array[u_memory_model.word_index(physical)][8*(physical%(XLEN/8))+:16];
    if (code[1:0] == 2'b11) begin
      physical    = map_fetch(pc + 2);
      code[31:16] = u_memory_model.mem_array[u_memory_model.word_index(physical)][8*(physical%(XLEN/8))+:16];
    end else begin
      code[31:16] = 0;
    end
    read_instruction = code;
  endfunction

  // Recreate the expected pipeline word from the compressed program bytes.
  // Control-transfer suffix 01 represents a two-byte return address increment.
  function automatic logic [31:0] expected_c(input logic [15:0] h);  // Raw instruction halfword before decompression.
    // Assemble the expected operation from compressed register and immediate fields.
    logic [31:0] want;
    logic [ 4:0] src;
    logic [ 4:0] dst;
    logic [ 4:0] cr;
    logic [11:0] imm_ci;
    logic [20:0] jump_disp;
    logic [12:0] branch_disp;
    logic [11:0] word_off;
    logic [11:0] wide_off;
    logic [11:0] stack_word;
    logic [11:0] stack_wide;
    want        = 32'b11111111111111111111111111111111;
    src         = {2'b01, h[9:7]};
    dst         = {2'b01, h[4:2]};
    cr          = h[11:7];
    imm_ci      = {{6{h[12]}}, h[12], h[6:2]};
    jump_disp   = {{10{h[12]}}, h[8], h[10:9], h[6], h[7], h[2], h[11], h[5:3], 1'b0};
    branch_disp = {{5{h[12]}}, h[6:5], h[2], h[11:10], h[4:3], 1'b0};
    word_off    = {5'b00000, h[5], h[12:10], h[6], 2'b00};
    wide_off    = {4'b0000, h[6:5], h[12:10], 3'b000};
    stack_word  = {4'b0000, h[8:7], h[12:9], 2'b00};
    stack_wide  = {3'b000, h[9:7], h[12:10], 3'b000};
    // FLD and FSD use the doubleword offset on both integer widths.
    if (h[15:13] == 3'b001 && h[1:0] == 2'b00) begin
      want = {wide_off, src, 3'b011, dst, 7'b0000111};
    end
    if (h[15:13] == 3'b101 && h[1:0] == 2'b00) begin
      want = {wide_off[11:5], dst, src, 3'b011, wide_off[4:0], 7'b0100111};
    end
    // Stack-relative floating loads may use f0 as the destination.
    if (h[15:13] == 3'b001 && h[1:0] == 2'b10) begin
      want = {3'b000, h[4:2], h[12], h[6:5], 3'b000, 5'b00010, 3'b011, cr, 7'b0000111};
    end
    if (h[15:13] == 3'b101 && h[1:0] == 2'b10) begin
      want = {stack_wide[11:5], h[6:2], 5'b00010, 3'b011, stack_wide[4:0], 7'b0100111};
    end
    // Only RV32 maps the LD and SD encodings to single-precision transfers.
    if (h[15:13] == 3'b011 && h[1:0] == 2'b00 && XLEN == 32) begin
      want = {word_off, src, 3'b010, dst, 7'b0000111};
    end
    if (h[15:13] == 3'b111 && h[1:0] == 2'b00 && XLEN == 32) begin
      want = {word_off[11:5], dst, src, 3'b010, word_off[4:0], 7'b0100111};
    end
    if (h[15:13] == 3'b011 && h[1:0] == 2'b10 && XLEN == 32) begin
      want = {4'b0000, h[3:2], h[12], h[6:4], 2'b00, 5'b00010, 3'b010, cr, 7'b0000111};
    end
    if (h[15:13] == 3'b111 && h[1:0] == 2'b10 && XLEN == 32) begin
      want = {stack_word[11:5], h[6:2], 5'b00010, 3'b010, stack_word[4:0], 7'b0100111};
    end
    // ADDI4SPN
    if (h[15:13] == 3'b000 && h[1:0] == 2'b00 && h[12:5] != 8'b00000000) begin
      want = {2'b00, h[10:7], h[12:11], h[5], h[6], 10'b0000010000, dst, 7'b0010011};
    end
    // ADDI / NOP
    if (h[15:13] == 3'b000 && h[1:0] == 2'b01) begin
      want = {imm_ci, cr, 3'b000, cr, 7'b0010011};
    end
    // SLLI
    if (h[15:13] == 3'b000 && h[1:0] == 2'b10 && XLEN == 32 && h[12] == 1'b0) begin
      want = {6'b000000, imm_ci[5:0], cr, 3'b001, cr, 7'b0010011};
    end
    // SLLI
    if (h[15:13] == 3'b000 && h[1:0] == 2'b10 && XLEN == 64) begin
      want = {6'b000000, imm_ci[5:0], cr, 3'b001, cr, 7'b0010011};
    end
    // JAL
    if (h[15:13] == 3'b001 && h[1:0] == 2'b01 && XLEN == 32) begin
      want = {jump_disp[20], jump_disp[10:1], jump_disp[11], jump_disp[19:12], 5'b00001, 7'b1101101};
    end
    // J
    if (h[15:13] == 3'b101 && h[1:0] == 2'b01) begin
      want = {jump_disp[20], jump_disp[10:1], jump_disp[11], jump_disp[19:12], 5'b00000, 7'b1101101};
    end
    // ADDIW
    if (h[15:13] == 3'b001 && h[1:0] == 2'b01 && XLEN == 64 && cr != 5'b00000) begin
      want = {imm_ci, cr, 3'b000, cr, 7'b0011011};
    end
    // LW
    if (h[15:13] == 3'b010 && h[1:0] == 2'b00) begin
      want = {word_off, src, 3'b010, dst, 7'b0000011};
    end
    // LI
    if (h[15:13] == 3'b010 && h[1:0] == 2'b01) begin
      want = {imm_ci, 8'b00000000, cr, 7'b0010011};
    end
    // LWSP
    if (h[15:13] == 3'b010 && h[1:0] == 2'b10 && cr != 5'b00000) begin
      want = {4'b0000, h[3:2], h[12], h[6:4], 10'b0000010010, cr, 7'b0000011};
    end
    // LD
    if (h[15:13] == 3'b011 && h[1:0] == 2'b00 && XLEN == 64) begin
      want = {wide_off, src, 3'b011, dst, 7'b0000011};
    end
    // ADDI16SP
    if (h[15:13] == 3'b011 && h[1:0] == 2'b01 && cr == 5'b00010 && imm_ci != 12'b000000000000) begin
      want = {{3{h[12]}}, h[4:3], h[5], h[2], h[6], 24'b000000010000000100010011};
    end
    // LUI
    if (h[15:13] == 3'b011 && h[1:0] == 2'b01 && cr != 5'b00010 && imm_ci != 12'b000000000000) begin
      want = {{8{h[12]}}, imm_ci, cr, 7'b0110111};
    end
    // LDSP
    if (h[15:13] == 3'b011 && h[1:0] == 2'b10 && XLEN == 64 && cr != 5'b00000) begin
      want = {3'b000, h[4:2], h[12], h[6:5], 11'b00000010011, cr, 7'b0000011};
    end
    // SRLI or SRAI
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11] == 1'b0 && XLEN == 32 && h[12] == 1'b0) begin
      want = {1'b0, h[10], 4'b0000, imm_ci[5:0], src, 3'b101, src, 7'b0010011};
    end
    // SRLI or SRAI
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11] == 1'b0 && XLEN == 64) begin
      want = {1'b0, h[10], 4'b0000, imm_ci[5:0], src, 3'b101, src, 7'b0010011};
    end
    // ANDI
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b10) begin
      want = {imm_ci, src, 3'b111, src, 7'b0010011};
    end
    // SUB
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b0 && h[6:5] == 2'b00) begin
      want = {7'b0100000, dst, src, 3'b000, src, 3'b011, h[12], 3'b011};
    end
    // XOR
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b0 && h[6:5] == 2'b01) begin
      want = {7'b0000000, dst, src, 3'b100, src, 3'b011, h[12], 3'b011};
    end
    // OR
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b0 && h[6:5] == 2'b10) begin
      want = {7'b0000000, dst, src, 3'b110, src, 3'b011, h[12], 3'b011};
    end
    // AND
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b0 && h[6:5] == 2'b11) begin
      want = {7'b0000000, dst, src, 3'b111, src, 3'b011, h[12], 3'b011};
    end
    // SUBW
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b1 && h[6:5] == 2'b00 &&
        XLEN == 64) begin
      want = {7'b0100000, dst, src, 3'b000, src, 3'b011, h[12], 3'b011};
    end
    // ADDW
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b1 && h[6:5] == 2'b01 &&
        XLEN == 64) begin
      want = {7'b0000000, dst, src, 3'b000, src, 3'b011, h[12], 3'b011};
    end
    // JR
    if (h[15:13] == 3'b100 && h[1:0] == 2'b10 && h[12] == 1'b0 && h[6:2] == 5'b00000 && cr != 5'b00000) begin
      want = {12'b000000000000, cr, 15'b000000001100101};
    end
    // JALR
    if (h[15:13] == 3'b100 && h[1:0] == 2'b10 && h[12] == 1'b1 && h[6:2] == 5'b00000 && cr != 5'b00000) begin
      want = {12'b000000000000, cr, 15'b000000011100101};
    end
    // MV
    if (h[15:13] == 3'b100 && h[1:0] == 2'b10 && h[12] == 1'b0 && h[6:2] != 5'b00000) begin
      want = {7'b0000000, h[6:2], 8'b00000000, cr, 7'b0110011};
    end
    // ADD
    if (h[15:13] == 3'b100 && h[1:0] == 2'b10 && h[12] == 1'b1 && h[6:2] != 5'b00000) begin
      want = {7'b0000000, h[6:2], cr, 3'b000, cr, 7'b0110011};
    end
    // EBREAK
    if (h[15:13] == 3'b100 && h[1:0] == 2'b10 && h[12:2] == 11'b10000000000) begin
      want = 32'b00000000000100000000000001110011;
    end
    // SW
    if (h[15:13] == 3'b110 && h[1:0] == 2'b00) begin
      want = {word_off[11:5], dst, src, 3'b010, word_off[4:0], 7'b0100011};
    end
    // SD
    if (h[15:13] == 3'b111 && h[1:0] == 2'b00 && XLEN == 64) begin
      want = {wide_off[11:5], dst, src, 3'b011, wide_off[4:0], 7'b0100011};
    end
    // SWSP
    if (h[15:13] == 3'b110 && h[1:0] == 2'b10) begin
      want = {stack_word[11:5], h[6:2], 5'b00010, 3'b010, stack_word[4:0], 7'b0100011};
    end
    // SDSP
    if (h[15:13] == 3'b111 && h[1:0] == 2'b10 && XLEN == 64) begin
      want = {stack_wide[11:5], h[6:2], 5'b00010, 3'b011, stack_wide[4:0], 7'b0100011};
    end
    // BEQZ / BNEZ
    if (h[15:13] == 3'b110 && h[1:0] == 2'b01) begin
      want = {
        branch_disp[12], branch_disp[10:5], 5'b00000, src, 2'b00, h[13], branch_disp[4:1], branch_disp[11], 7'b1100001
      };
    end
    // BEQZ / BNEZ
    if (h[15:13] == 3'b111 && h[1:0] == 2'b01) begin
      want = {
        branch_disp[12], branch_disp[10:5], 5'b00000, src, 2'b00, h[13], branch_disp[4:1], branch_disp[11], 7'b1100001
      };
    end
    expected_c = want;
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Compare the retiring instruction with the program image at its virtual PC.
  task automatic check_retirement(
  // Sample both fields at the same writeback edge.
                                  input logic [XLEN-1:0] pc,  // Byte address in program memory.
                                  input logic [31:0] instruction);
    // Reassemble the instruction in little-endian byte order.
    logic [31:0] expected;
    if ((^{pc, instruction}) === 1'bx || pc[0]) begin
      $fatal(1, "* FAILED: invalid retirement pc=%h instruction=%h", pc, instruction);
    end
    expected = read_instruction(pc);
    if (expected[1:0] != 2'b11) begin
      expected = expected_c(expected[15:0]);
      if (expected == 32'hffff_ffff) begin
        $fatal(1, "* FAILED: reserved compressed instruction at pc=%h", pc);
      end
    end
    if (instruction !== expected) begin
      $fatal(1, "* FAILED: retirement pc=%h expected=%h instruction=%h", pc, expected, instruction);
    end
  endtask

  // Observe only the post-reset epoch, including configurations that start deasserted.
  bit     reset_seen;
  integer checked_retirements;
`ifdef PU_RISCV_VHDL
  // Qualify the PC and instruction at the raw writeback source.
  wire            retirement_valid = mon_wb_valid;
  wire [XLEN-1:0] retirement_pc = mon_wb_pc[XLEN-1:0];
  wire [    31:0] retirement_instruction = mon_wb_instr;
`elsif PU_RISCV_MODULE
  // Qualify the PC and instruction at the raw writeback source.
  wire retirement_valid;
  assign retirement_valid = !u_dut.u_pu.u_core.wb_bubble && !u_dut.u_pu.u_core.wb_stall &&
    !(|u_dut.u_pu.u_core.wb_exception);
  // Program counter at the writeback stage.
  wire [XLEN-1:0] retirement_pc = u_dut.u_pu.u_core.wb_pc;
  // Low 32 bits of the instruction at writeback.
  wire [    31:0] retirement_instruction = u_dut.u_pu.u_core.wb_instr[31:0];
`else
  // Qualify the PC and instruction at the raw writeback source.
  wire            retirement_valid = !u_dut.u_core.wb_bubble && !u_dut.u_core.wb_stall && !(|u_dut.u_core.wb_exception);
  wire [XLEN-1:0] retirement_pc = u_dut.u_core.wb_pc;
  wire [    31:0] retirement_instruction = u_dut.u_core.wb_instr[31:0];
`endif

  // Keep the program reference independent of the wrapper's event count.
  always @(posedge hclk or negedge hreset_n) begin : p_program_retirement
    if (!hreset_n) begin
      reset_seen          <= 1'b1;
      checked_retirements <= 0;
    end else if (reset_seen) begin
      if ((^retirement_valid) === 1'bx) begin
        $fatal(1, "* FAILED: unknown retirement qualifier");
      end
      if (retirement_valid) begin
        check_retirement(retirement_pc, retirement_instruction);
        checked_retirements <= checked_retirements + 1;
      end
    end
  end

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  generate
    // Reject the legacy CSR transport on processors with only memory-mapped host I/O.
    if (HTIF) begin : gen_unsupported_htif
      // Fail immediately when the selected target cannot provide HTIF.
      initial begin : p_reject_htif
        $fatal(1, "The DUT exposes memory-mapped tohost only. Set HTIF=0.");
      end
    end else begin : gen_memory_mapped_io  // Otherwise observe writes to the configured MMIO addresses.
      // Acknowledge the host store before stopping the retirement checker.
      logic [3:0] host_drain;
      wire        host_done = host_drain[3];  // Qualify host completion after the final pipeline drain.
      always @(posedge hclk or negedge hreset_n) begin : p_drain_host_store
        if (!hreset_n) begin
          host_drain <= '0;
        end else begin
          host_drain <= {host_drain[2:0], |u_mmio_if.observed_status};
        end
      end

`ifdef PU_RISCV_OBSERVER
      // Retire one instruction when writeback advances without an exception.
      // Monitor the selected implementation at its writeback boundary.
      pu_riscv_observer u_observer (
        .clk_i      (hclk),
        .rst_ni     (hreset_n && reset_seen),
`ifdef PU_RISCV_MODULE
        .debug_ack_i(dbg_strb && dbg_we && dbg_ack),
`endif
`ifdef PU_RISCV_VHDL
        .valid_i    (mon_wb_valid),
        .pc_i       (mon_wb_pc),
        .instr_i    (mon_wb_instr),
`elsif PU_RISCV_MODULE
        .valid_i    (!u_dut.u_pu.u_core.wb_bubble && !u_dut.u_pu.u_core.wb_stall && !(|u_dut.u_pu.u_core.wb_exception)),
        .pc_i       (64'(u_dut.u_pu.u_core.wb_pc)),
        .instr_i    (u_dut.u_pu.u_core.wb_instr[31:0]),
`else
        .valid_i    (!u_dut.u_core.wb_bubble && !u_dut.u_core.wb_stall && !(|u_dut.u_core.wb_exception)),
        .pc_i       (64'(u_dut.u_core.wb_pc)),
        .instr_i    (u_dut.u_core.wb_instr[31:0]),
`endif
`ifdef PU_RISCV_MODULE
        // Short programs may finish before the first debug transaction.
        .done_i     (host_done && u_dbg_ctrl.control_verified),
`else
        .done_i     (host_done),
`endif
        .status_i   (u_mmio_if.observed_status)
      );

      // Check the observer input and count independently at a settled edge.
      always @(posedge hclk) begin : p_check_observer
        if (hreset_n && reset_seen) begin
          if (u_observer.valid_i !== retirement_valid || u_observer.retired !== checked_retirements) begin
            $fatal(1, "* FAILED: module retirement stream lost an event");
          end
          if (retirement_valid &&
              {u_observer.pc_i, u_observer.instr_i} !== {64'(retirement_pc), retirement_instruction}) begin
            $fatal(1, "* FAILED: module retirement stream changed an instruction");
          end
        end
      end
`else
      // The PU has no wrapper observer, so finish only after checked writeback.
      always @(posedge hclk) begin : p_check_program
        if (hreset_n && reset_seen && host_done) begin
          if (u_mmio_if.observed_status !== 32'd1 || checked_retirements == 0) begin
            $fatal(1, "* FAILED: PU completed without checked retirement");
          end
          $display("PU retired=%0d", checked_retirements);
          $display("* PASSED 1");
          $finish;
        end
      end
`endif

      // New MMIO interface
      pu_riscv_mmio_if_axi4 #(
        .AXI_ID_WIDTH  (10),
        .AXI_ADDR_WIDTH(PLEN),
        .AXI_DATA_WIDTH(XLEN),
        .AXI_STRB_WIDTH(AXI_STRB_WIDTH),
        .AXI_USER_WIDTH(10),

        .AHB_ADDR_WIDTH(PLEN),
        .AHB_DATA_WIDTH(XLEN),

        .CATCH_TEST   (TOHOST),
        .CATCH_UART_TX(UART_TX)
      ) u_mmio_if (
        .hreset_n(hreset_n),
        .hclk    (hclk),

        .axi4_aw_id    (axi4_dat_aw_id),
        .axi4_aw_addr  (axi4_dat_aw_addr),
        .axi4_aw_len   (axi4_dat_aw_len),
        .axi4_aw_size  (axi4_dat_aw_size),
        .axi4_aw_burst (axi4_dat_aw_burst),
        .axi4_aw_lock  (axi4_dat_aw_lock),
        .axi4_aw_cache (axi4_dat_aw_cache),
        .axi4_aw_prot  (axi4_dat_aw_prot),
        .axi4_aw_qos   (axi4_dat_aw_qos),
        .axi4_aw_region(axi4_dat_aw_region),
        .axi4_aw_user  (axi4_dat_aw_user),
        .axi4_aw_valid (axi4_dat_aw_valid && axi4_dat_aw_ready),
        .axi4_aw_ready (),

        .axi4_ar_id    (axi4_dat_ar_id),
        .axi4_ar_addr  (axi4_dat_ar_addr),
        .axi4_ar_len   (axi4_dat_ar_len),
        .axi4_ar_size  (axi4_dat_ar_size),
        .axi4_ar_burst (axi4_dat_ar_burst),
        .axi4_ar_lock  (axi4_dat_ar_lock),
        .axi4_ar_cache (axi4_dat_ar_cache),
        .axi4_ar_prot  (axi4_dat_ar_prot),
        .axi4_ar_qos   (axi4_dat_ar_qos),
        .axi4_ar_region(axi4_dat_ar_region),
        .axi4_ar_user  (axi4_dat_ar_user),
        .axi4_ar_valid (axi4_dat_ar_valid),
        .axi4_ar_ready (),

        .axi4_w_data (axi4_dat_w_data),
        .axi4_w_strb (axi4_dat_w_strb),
        .axi4_w_last (axi4_dat_w_last),
        .axi4_w_user (axi4_dat_w_user),
        .axi4_w_valid(axi4_dat_w_valid && axi4_dat_w_ready),
        .axi4_w_ready(),

        .axi4_r_id   (),
        .axi4_r_data (),
        .axi4_r_resp (),
        .axi4_r_last (),
        .axi4_r_user (),
        .axi4_r_valid(),
        .axi4_r_ready(axi4_dat_r_ready),

        .axi4_b_id   (),
        .axi4_b_resp (),
        .axi4_b_user (),
        .axi4_b_valid(),
        .axi4_b_ready(axi4_dat_b_ready && axi4_dat_b_valid && !axi4_dat_b_resp[1])
      );
    end
  endgenerate

`ifdef PU_RISCV_VHDL
  // Sample settled predecode state only after two valid instruction halfwords.
  // RV32 and RV64 base instructions end in 11 and have bits 4 through 2 below 111.

  always @(negedge hclk) begin : p_check_fetch_width
    if (hreset_n && mon_fetch_valid === 2'b11) begin
      if ((^mon_fetch_word) === 1'bx) begin
        $fatal(1, "* FAILED: unknown instruction in a valid parcel %h", mon_fetch_word);
      end
      if (mon_fetch_word[1:0] == 2'b11 && mon_fetch_word[4:2] != 3'b111 && mon_fetch_is_word !== 1'b1) begin
        $fatal(1, "* FAILED: predecode rejected 32-bit instruction %h", mon_fetch_word);
      end
    end
  end
`endif

  // Generate clock
  always begin : p_clock
    #1 hclk = ~hclk;
  end

  // Display the selected test and processor configuration.
  initial begin : p_configuration
    $display("\n");
    $display(
      "                                                                                                         ");
    $display(
      "                                                                                                         ");
    $display(
      "                                                              ***                     ***          **    ");
    $display(
      "                                                            ** ***    *                ***          **   ");
    $display(
      "                                                           **   ***  ***                **          **   ");
    $display(
      "                                                           **         *                 **          **   ");
    $display(
      "    ****    **   ****                                      **                           **          **   ");
    $display(
      "   * ***  *  **    ***  *    ***       ***    ***  ****    ******   ***        ***      **      *** **   ");
    $display(
      "  *   ****   **     ****    * ***     * ***    **** **** * *****     ***      * ***     **     ********* ");
    $display(
      " **    **    **      **    *   ***   *   ***    **   ****  **         **     *   ***    **    **   ****  ");
    $display(
      " **    **    **      **   **    *** **    ***   **    **   **         **    **    ***   **    **    **   ");
    $display(
      " **    **    **      **   ********  ********    **    **   **         **    ********    **    **    **   ");
    $display(
      " **    **    **      **   *******   *******     **    **   **         **    *******     **    **    **   ");
    $display(
      " **    **    **      **   **        **          **    **   **         **    **          **    **    **   ");
    $display(
      "  *******     ******* **  ****    * ****    *   **    **   **         **    ****    *   **    **    **   ");
    $display(
      "   ******      *****   **  *******   *******    ***   ***  **         *** *  *******    *** *  *****     ");
    $display(
      "       **                   *****     *****      ***   ***  **         ***    *****      ***    ***      ");
    $display(
      "       **                                                                                                ");
    $display(
      "       **                                                                                                ");
    $display(
      "        **                                                                                               ");
    $display(
      "- RISC-V Regression TestBench ---------------------------------------------------------------------------");
    $display("  XLEN | PRIV | MMU | FPU | RVA | RVM | MULLAT");
    $display("  %4d | M%c%c  | %3d | %3d | %3d | %3d | %6d", XLEN, HAS_S > 0 ? "S" : " ", HAS_U > 0 ? "U" : " ",
             HAS_MMU, HAS_FPU, HAS_RVA, HAS_RVM, MULLAT);
    $display("------------------------------------------------------------------------------");
    $display("  CORES | NODES | X | Y | Z | CORES_PER_TILE | CORES_PER_MISD | CORES_PER_SIMD");
    $display("    1   | %5d | %1d | %1d | %1d |       --       |       --       |       --       ", NODES, X, Y, Z);
    $display("------------------------------------------------------------------------------");
    $display("  Test   = %s", HEX_FILE);
    $display("  ICache = %0dkB", ICACHE_SIZE);
    $display("  DCache = %0dkB", DCACHE_SIZE);
    $display("------------------------------------------------------------------------------");
  end

  // Load the test image, release reset and exercise debug stepping.
  initial begin : p_reset_and_debug

`ifdef WAVES
    $dumpfile("waves.vcd");
    $dumpvars(0, u_dut);
    $display("INFO: Signal dump enabled ...\n");
`endif

    // memory_model.read_elf2hex;
    u_memory_model.read_ihex;
    // memory_model.read_mem;

    hclk = 'b0;

    hreset_n = 'b0;
    repeat (5) begin
      @(negedge hclk);
    end
    hreset_n = 'b1;

    #112;
    // stall CPU
    u_dbg_ctrl.stall;

    // Enable BREAKPOINT to call external debugger
    // dbg_ctrl.write('h0004,'h0008);

    // Enable Single Stepping
    u_dbg_ctrl.write('h0000, 'h0001);
`ifdef PU_RISCV_MODULE
    u_dbg_ctrl.verify_single_step();
`endif

    // single step through 10 instructions
    repeat (100) begin
      u_dbg_ctrl.wait_stall();
      repeat (15) begin
        @(posedge hclk);
      end
      u_dbg_ctrl.write('h0001, 'h0000);  // clear single-step-hit
      u_dbg_ctrl.unstall;
    end

    // last time ...
    @(posedge hclk);
    u_dbg_ctrl.wait_stall();
    // disable Single Stepping
    u_dbg_ctrl.write('h0000, 'h0000);
    u_dbg_ctrl.write('h0001, 'h0000);
    u_dbg_ctrl.unstall;
  end
endmodule
`undef PU_RISCV_AXI4_TB_TARGET
