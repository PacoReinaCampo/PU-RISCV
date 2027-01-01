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
//              Task-based verification for AHB4                              //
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

// Run the processor against a shared AHB-Lite RAM image with debug and host monitoring.
`ifdef PU_RISCV_MODULE
// Exercise the complete wrapper and its external debug interface.
`define PU_RISCV_AHB4_TB_NAME pu_riscv_module_testbench_ahb4
`else
// Exercise the processor directly with the selected memory bus.
`define PU_RISCV_AHB4_TB_NAME pu_riscv_testbench_ahb4
`endif

// Both entry points share the same stimulus and memory model.
module `PU_RISCV_AHB4_TB_NAME;
  // ModelSim maps integer generics to std_logic by enumeration position.
  // Positions two and three represent the driving values zero and one.
`ifdef PU_RISCV_MSIM_VHDL
  // Enumeration position of '0' in VHDL std_logic.
  localparam integer LOGIC_ZERO = 2;
`else
  // Binary zero for a directly mapped logic generic.
  localparam integer LOGIC_ZERO = 0;
`endif

  `undef PU_RISCV_AHB4_TB_NAME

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
  // Enable per-beat variation independently on each AHB port.
  parameter MEM_JITTER = 0;

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Limit the requested multiplier latency to four cycles.
  localparam MULLAT = MULT_LATENCY > 3 ? 3 : MULT_LATENCY;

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
  logic            ins_hsel;
  logic [PLEN-1:0] ins_haddr;
  logic [XLEN-1:0] ins_hrdata;
  logic [XLEN-1:0] ins_hwdata;
  logic            ins_hwrite;
  logic [     2:0] ins_hsize;
  logic [     2:0] ins_hburst;
  logic [     3:0] ins_hprot;
  logic [     1:0] ins_htrans;
  logic            ins_hmastlock;
  logic            ins_hready;
  logic            ins_hresp;

  // Data interface
  logic            dat_hsel;
  logic [PLEN-1:0] dat_haddr;
  logic [XLEN-1:0] dat_hwdata;
  logic [XLEN-1:0] dat_hrdata;
  logic            dat_hwrite;
  logic [     2:0] dat_hsize;
  logic [     2:0] dat_hburst;
  logic [     3:0] dat_hprot;
  logic [     1:0] dat_htrans;
  logic            dat_hmastlock;
  logic            dat_hready;
  logic            dat_hresp;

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
  logic [1:0][     1:0] mem_htrans;
  logic [1:0][     2:0] mem_hburst;
  logic [1:0]           mem_hready;
  logic [1:0]           mem_hresp;
  logic [1:0][PLEN-1:0] mem_haddr;
  logic [1:0][XLEN-1:0] mem_hwdata;
  logic [1:0][XLEN-1:0] mem_hrdata;
  logic [1:0][     2:0] mem_hsize;
  logic [1:0]           mem_hwrite;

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
  `define PU_RISCV_AHB4_TB_TARGET pu_riscv_ahb4
`elsif PU_RISCV_MODULE
  `define PU_RISCV_AHB4_TB_TARGET pu_riscv_module_ahb4
`else
  `define PU_RISCV_AHB4_TB_TARGET pu_riscv_ahb4
`endif
  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Bind the selected processor implementation to the testbench interface.
  `PU_RISCV_AHB4_TB_TARGET #(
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

    .PMA_CNT          (PMA_CNT),
    .ICACHE_SIZE      (ICACHE_SIZE),
    .ICACHE_BLOCK_SIZE(64),
    .ICACHE_WAYS      (1),
    .DCACHE_SIZE      (DCACHE_SIZE),
    .DCACHE_BLOCK_SIZE(64),
    .DTCM_SIZE        (0),
    .WRITEBUFFER_SIZE (WRITEBUFFER_SIZE),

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

    .ins_hsel     (ins_hsel),
    .ins_haddr    (ins_haddr),
    .ins_hrdata   (ins_hrdata),
    .ins_hwdata   (ins_hwdata),
    .ins_hwrite   (ins_hwrite),
    .ins_hsize    (ins_hsize),
    .ins_hburst   (ins_hburst),
    .ins_hprot    (ins_hprot),
    .ins_htrans   (ins_htrans),
    .ins_hmastlock(ins_hmastlock),
    .ins_hready   (ins_hready),
    .ins_hresp    (ins_hresp),
    .dat_hsel     (dat_hsel),
    .dat_haddr    (dat_haddr),
    .dat_hwdata   (dat_hwdata),
    .dat_hrdata   (dat_hrdata),
    .dat_hwrite   (dat_hwrite),
    .dat_hsize    (dat_hsize),
    .dat_hburst   (dat_hburst),
    .dat_hprot    (dat_hprot),
    .dat_htrans   (dat_htrans),
    .dat_hmastlock(dat_hmastlock),
    .dat_hready   (dat_hready),
    .dat_hresp    (dat_hresp),
    .dbg_stall    (dbg_stall),
    .dbg_strb     (dbg_strb),
    .dbg_we       (dbg_we),
    .dbg_addr     (dbg_addr),
    .dbg_dati     (dbg_dati),
    .dbg_dato     (dbg_dato),
    .dbg_ack      (dbg_ack),
    .dbg_bp       (dbg_bp)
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
  assign mem_htrans[0] = ins_htrans;
  assign mem_hburst[0] = ins_hburst;
  assign mem_haddr[0]  = ins_haddr;
  assign mem_hwrite[0] = ins_hwrite;
  assign mem_hsize[0]  = ins_hsize;
  assign mem_hwdata[0] = ins_hwdata;
  assign ins_hrdata    = mem_hrdata[0];
  assign ins_hready    = mem_hready[0];
  assign ins_hresp     = mem_hresp[0];

  assign mem_htrans[1] = dat_htrans;
  assign mem_hburst[1] = dat_hburst;
  assign mem_haddr[1]  = dat_haddr;
  assign mem_hwrite[1] = dat_hwrite;
  assign mem_hsize[1]  = dat_hsize;
  assign mem_hwdata[1] = dat_hwdata;
  assign dat_hrdata    = mem_hrdata[1];
  assign dat_hready    = mem_hready[1];
  assign dat_hresp     = mem_hresp[1];

  // Track completions at the master pins, independently of the RAM counters.
  integer       completed       [0:1];
  integer       pending_wait    [0:1];
  integer       wait_edges      [0:1];
  integer       reads           [0:1];
  integer       bursts          [0:1];
  integer       cache_replies   [0:1];
  // Sample the cache acknowledgement on each port where it is visible.
  wire    [1:0] cache_response;
  // Measure progress only after reset has actually been observed.
  integer       elapsed_edges;
  // This flag arms the timing checks at the first reset edge.
  bit           monitor_enabled;

  // Separate snapshots keep overlapping instruction and data phases distinct.
  generate
    // The two ports advance independently when one memory stalls.
    for (genvar port_index = 0; port_index < 2; port_index++) begin : gen_bus_monitor
      // Remember the previous transfer and freeze its payload during waits.
      logic            active;
      logic            writing;
      logic            holding_control;
      logic            holding_data;
      logic [PLEN+8:0] address_phase;
      logic [XLEN-1:0] write_phase;
      // Compare only the fields belonging to the address phase.
      wire  [PLEN+8:0] controls;
      assign controls = {
        mem_htrans[port_index],
        mem_haddr[port_index],
        mem_hwrite[port_index],
        mem_hsize[port_index],
        mem_hburst[port_index]
      };

      // Check the previous data phase before sampling a new address phase.
      always @(posedge hclk or negedge hreset_n) begin : p_check_transfer
        if (!hreset_n) begin
          active                    <= 1'b0;
          writing                   <= 1'b0;
          holding_control           <= 1'b0;
          holding_data              <= 1'b0;
          pending_wait[port_index]  <= 0;
          completed[port_index]     <= 0;
          reads[port_index]         <= 0;
          wait_edges[port_index]    <= 0;
          bursts[port_index]        <= 0;
          cache_replies[port_index] <= 0;
        end else if (monitor_enabled && MEM_JITTER != 0) begin
          if ((^{mem_hready[port_index], mem_hresp[port_index], mem_htrans[port_index]}) === 1'bx ||
              mem_hresp[port_index] !== 1'b0) begin
            $fatal(1, "* FAILED: unknown transfer or unexpected AHB response on port %0d", port_index);
          end
          if (holding_control && controls !== address_phase) begin
            $fatal(1, "* FAILED: AHB control changed while stalled on port %0d", port_index);
          end
          if (holding_data && mem_hwdata[port_index] !== write_phase) begin
            $fatal(1, "* FAILED: stalled AHB write data changed on port %0d", port_index);
          end
          holding_control <= !mem_hready[port_index] && mem_htrans[port_index][1];
          holding_data    <= !mem_hready[port_index] && active && writing;
          address_phase   <= controls;
          write_phase     <= mem_hwdata[port_index];
          if (cache_response[port_index]) begin
            cache_replies[port_index] <= cache_replies[port_index] + 1;
          end
          if (!mem_hready[port_index]) begin
            if (!active || pending_wait[port_index] >= MEM_LATENCY) begin
              $fatal(1, "* FAILED: unexpected or excessive AHB wait on port %0d", port_index);
            end
            pending_wait[port_index] <= pending_wait[port_index] + 1;
            wait_edges[port_index]   <= wait_edges[port_index] + 1;
          end else begin
            if (active) begin
              if (pending_wait[port_index] != completed[port_index] % (MEM_LATENCY + 1)) begin
                $fatal(1, "* FAILED: AHB wait mismatch port=%0d beat=%0d observed=%0d", port_index,
                       completed[port_index], pending_wait[port_index]);
              end
              completed[port_index] <= completed[port_index] + 1;
              if (!writing) begin
                reads[port_index] <= reads[port_index] + 1;
              end
            end
            pending_wait[port_index] <= 0;
            active                   <= mem_htrans[port_index][1];
            writing                  <= mem_hwrite[port_index];
            if (mem_htrans[port_index][1] &&
                ((^controls) === 1'bx || (port_index == 0 && mem_hwrite[port_index]))) begin
              $fatal(1, "* FAILED: invalid AHB address phase on port %0d", port_index);
            end
            if (mem_htrans[port_index] == 2'b11) begin
              bursts[port_index] <= bursts[port_index] + 1;
            end
          end
        end
      end
    end
  endgenerate

  // Ignore the initial high reset value until a real reset has been sampled.
  always @(posedge hclk or negedge hreset_n) begin : p_count_edges
    if (!hreset_n) begin
      monitor_enabled <= 1'b1;
      elapsed_edges   <= 0;
    end else if (monitor_enabled && MEM_JITTER != 0) begin
      elapsed_edges <= elapsed_edges + 1;
    end
  end

`ifdef PU_RISCV_XSIM_TAPS
  assign cache_response = '0;
`elsif PU_RISCV_VHDL
  assign cache_response = {u_dut.u_dmem_ctrl.cache_ack, u_dut.u_imem_ctrl.cache_ack};
`elsif PU_RISCV_MODULE
  assign cache_response = {u_dut.u_pu.u_dmem_ctrl.cache_ack, u_dut.u_pu.u_imem_ctrl.cache_ack};
`else
  assign cache_response = {u_dut.u_dmem_ctrl.cache_ack, u_dut.u_imem_ctrl.cache_ack};
`endif

  // hookup memory model
  pu_riscv_memory_model_ahb4 #(
    .XLEN       (XLEN),
    .PLEN       (PLEN),
    .BASE       (BASE),
    .MEM_LATENCY(MEM_LATENCY),
    .MEM_JITTER (MEM_JITTER),
    .HEX_FILE   (HEX_FILE),
    .MEM_FILE   (MEM_FILE)
  ) u_memory_model (
    .hreset_n(hreset_n),
    .hclk    (hclk),
    .htrans  (mem_htrans),
    .hready  (mem_hready),
    .hresp   (mem_hresp),
    .haddr   (mem_haddr),
    .hwrite  (mem_hwrite),
    .hsize   (mem_hsize),
    .hburst  (mem_hburst),
    .hwdata  (mem_hwdata),
    .hrdata  (mem_hrdata)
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
      // Report measured waits before the completion observer can terminate.
      bit         timing_reported;

      // Report once after the rising-edge counters have settled.
      always @(negedge hclk) begin : p_report_timing
        if (!hreset_n) begin
          timing_reported <= 1'b0;
        end else if (MEM_JITTER != 0 && host_done && !timing_reported) begin
          timing_reported <= 1'b1;
          if (completed[0] == 0 || completed[1] == 0 ||
              (MEM_LATENCY > 0 && completed[0] > 1 && wait_edges[0] == 0)) begin
            $fatal(1, "* FAILED: incomplete AHB timing coverage");
          end
          if (MEM_LATENCY < 0 || MEM_JITTER != 1) begin
            $fatal(1, "* FAILED: invalid AHB delay settings");
          end
          $display(
            "P2 AHB4 cycles=%0d beats_i=%0d beats_d=%0d waits_i=%0d waits_d=%0d reads_d=%0d seq_i=%0d seq_d=%0d",
            elapsed_edges, completed[0], completed[1], wait_edges[0], wait_edges[1], reads[1], bursts[0], bursts[1]);
          $display("P2 PENDING open_i=%0d open_d=%0d", pending_wait[0], pending_wait[1]);
`ifndef PU_RISCV_XSIM_TAPS
          if ((ICACHE_SIZE > 0) != (cache_replies[0] > 0) || (DCACHE_SIZE == 0 && cache_replies[1] != 0) ||
              (bursts[1] > 0 && DCACHE_SIZE > 0 && cache_replies[1] == 0)) begin
            $fatal(1, "* FAILED: missing or unexpected cache response");
          end
          $display("P2 CACHE replies_i=%0d replies_d=%0d", cache_replies[0], cache_replies[1]);
`endif

        end
      end

      // Delay completion until the accepted host store leaves the pipeline.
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
      // Latch status on the completion edge so the report uses the same sample.
      bit          completion_pending;
      logic [31:0] completion_status;

      // Sample completion on the same rising edge as writeback.
      always @(posedge hclk or negedge hreset_n) begin : p_check_program
        if (!hreset_n) begin
          completion_pending <= 1'b0;
          completion_status  <= '0;
        end else begin
          completion_pending <= reset_seen && host_done;
          if (reset_seen && host_done) begin
            completion_status <= u_mmio_if.observed_status;
          end
        end
      end

      // Allow the checked counter to settle before reporting that edge.
      always @(posedge completion_pending) begin : p_report_completion
        if (completion_status !== 32'd1 || checked_retirements == 0) begin
          $fatal(1, "* FAILED: PU completed without checked retirement");
        end
        $display("PU retired=%0d", checked_retirements);
        $display("* PASSED 1");
        $finish;
      end
`endif

      // New MMIO interface
      pu_riscv_mmio_if_ahb4 #(
        .HDATA_SIZE   (XLEN),
        .HADDR_SIZE   (PLEN),
        .CATCH_TEST   (TOHOST),
        .CATCH_UART_TX(UART_TX)
      ) u_mmio_if (
        .hreset_n (hreset_n),
        .hclk     (hclk),
        .hready   (dat_hready),
        .htrans   (dat_htrans),
        .hwrite   (dat_hwrite),
        .hsize    (dat_hsize),
        .hburst   (dat_hburst),
        .haddr    (dat_haddr),
        .hwdata   (dat_hwdata),
        .hrdata   (),
        .hreadyout(),
        .hresp    ()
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

    hreset_n = 'b1;
    repeat (5) begin
      @(negedge hclk);
    end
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
`undef PU_RISCV_AHB4_TB_TARGET
