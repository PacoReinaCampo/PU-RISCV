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
//              Data memory controller                                        //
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
import peripheral_biu_verilog_pkg::*;

// Check load and store addresses before routing requests to cache or external memory.
module pu_riscv_dmem_ctrl #(
  // Processor word width in bits.
  parameter XLEN = 64,
  parameter PLEN = 64,

  // Supported instruction set extensions.
  parameter HAS_RVC = 1,

  // Physical memory attribute region count.
  parameter PMA_CNT = 4,
  parameter PMP_CNT = 16,

  // Data cache capacity in KiB.
  parameter DCACHE_SIZE        = 64,
  parameter DCACHE_BLOCK_SIZE  = 64,
  parameter DCACHE_WAYS        = 2,
  parameter DCACHE_REPLACE_ALG = 2,
  parameter DTCM_SIZE          = 0,

  // Memory implementation selected by the platform.
  parameter TECHNOLOGY = "GENERIC"
) (
  // Active-low reset and rising-edge clock.
  input wire rst_ni,
  input wire clk_i,

  // Physical memory region configuration.
  input wire [PMA_CNT-1:0][    13:0] pma_cfg_i,
  input      [PMA_CNT-1:0][XLEN-1:0] pma_adr_i,

  // CPU side
  input  wire            mem_req_i,
  input  wire [XLEN-1:0] mem_adr_i,
  input  wire [     2:0] mem_size_i,
  input  wire            mem_lock_i,
  input  wire            mem_we_i,
  input  wire [XLEN-1:0] mem_d_i,
  output reg  [XLEN-1:0] mem_q_o,
  output reg             mem_ack_o,
  output reg             mem_err_o,
  output reg             mem_misaligned_o,
  output reg             mem_page_fault_o,
  input  wire            cache_flush_i,
  output reg             dcflush_rdy_o,

  // Memory protection configuration and region bounds.
  input      [PMP_CNT-1:0][     7:0] st_pmpcfg_i,
  input wire [PMP_CNT-1:0][XLEN-1:0] st_pmpaddr_i,
  input wire [        1:0]           st_prv_i,

  // BIU ports
  output reg             biu_stb_o,
  input  wire            biu_stb_ack_i,
  input  wire            biu_d_ack_i,
  output reg  [PLEN-1:0] biu_adri_o,
  input  wire [PLEN-1:0] biu_adro_i,
  output reg  [     2:0] biu_size_o,
  output reg  [     2:0] biu_type_o,
  output reg             biu_we_o,
  output reg             biu_lock_o,
  output reg  [     2:0] biu_prot_o,
  output reg  [XLEN-1:0] biu_d_o,
  input  wire [XLEN-1:0] biu_q_i,
  input  wire            biu_ack_i,
  input  wire            biu_err_i,
  input  wire [XLEN+4:0] vm_context_i
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Number of competing request paths.
  localparam MUX_PORTS = 3;

  // Memory routing selections.
  localparam EXT = 0;
  localparam CACHE = 1;
  localparam TCM = 2;
  localparam SEL_EXT = (1 << EXT);
  localparam SEL_CACHE = (1 << CACHE);
  localparam SEL_TCM = (1 << TCM);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Keep the permission result aligned with its physical request.
  logic              check_preq;
  logic [PLEN - 1:0] check_padr;
  logic [       2:0] check_psize;
  logic              check_plock;
  logic [       2:0] check_pprot;
  logic              check_misaligned;
  logic              check_pma_exception;
  logic              check_pmp_exception;
  logic              check_is_cache_access;
  logic              check_is_tcm_access;
  logic              check_is_ext_access;
  logic              check_pwe;
  logic [XLEN - 1:0] check_pd;
  logic [      13:0] check_attributes;
  logic              probe_request;
  logic [PLEN - 1:0] probe_address;
  logic [       2:0] probe_size;
  logic              probe_lock;
  logic              probe_write;
  logic [       1:0] check_mode;
  logic              probe_walk;
  logic              checking_walk;
  logic              walk_denied;

  // The walker retains the virtual address and all write attributes during a miss.
  wire               raw_req;
  wire  [2*XLEN+4:0] raw_data;
  wire  [2*XLEN+4:0] translated_data;
  wire  [  PLEN-1:0] translated_address;
  wire               translation_fault;
  wire               walk_access_error;
  wire               walk_request;
  // Hold the PTE permission failures until the walker leaves the issue phase.
  logic              walk_pmp_error;
  logic              walk_pma_error;
  // The walker supplies the physical PTE address and supervisor transfer size.
  wire  [  PLEN-1:0] walk_pointer;
  wire  [       2:0] walk_size;
  wire  [       1:0] access_mode;

  // An unaligned main-memory access is checked as a whole before being
  // replayed as bytes. Hold the original request in the queue until done.
  localparam LANE_BITS = $clog2(XLEN / 8);
  // Keep the original address, payload and protection during a split access.
  logic [         13:0] attributes;
  logic                 split_active;
  logic                 split_probe;
  logic                 split_issue;
  logic                 split_write;
  logic [     PLEN-1:0] split_base;
  logic [     XLEN-1:0] split_payload;
  logic [     XLEN-1:0] split_data;
  logic [          2:0] split_prot;
  logic [          2:0] split_index;
  logic [          2:0] split_last;
  // Capture each acknowledged byte before advancing to the next lane.
  logic [     XLEN-1:0] response;
  logic                 beat_ack;
  // Place and extract a byte at the lane selected by the current physical address.
  wire  [     PLEN-1:0] split_address = split_base + split_index;
  wire  [LANE_BITS-1:0] lane = split_address[LANE_BITS-1:0];
  wire  [          7:0] store_byte = split_payload >> (8 * split_index);
  wire  [          7:0] load_byte = response >> (8 * lane);
  wire  [     XLEN-1:0] assembled = split_data | ({{XLEN - 8{1'b0}}, load_byte} << (8 * split_index));

  // Buffered memory request signals
  // Virtual memory access signals
  logic [2*XLEN+5 -1:0] queue_d;
  logic [2*XLEN+5 -1:0] queue_q;

  // Buffered memory request and payload.
  logic            buf_req;
  logic [XLEN-1:0] buf_adr;
  logic [     2:0] buf_size;
  logic            buf_lock;
  logic [     2:0] buf_prot;
  logic            buf_we;
  logic [XLEN-1:0] buf_d;

  // Misalignment check
  logic misaligned;

  // MMU signals
  // Physical memory access signals
  logic            preq;
  logic [PLEN-1:0] padr;
  logic [     2:0] psize;
  logic            plock;
  logic [     2:0] pprot;
  logic            pwe;
  logic [XLEN-1:0] pd;

  // from PMA check
  logic pma_exception;
  logic is_cache_access;
  logic is_ext_access;
  logic ext_access_req;
  logic is_tcm_access;

  // from PMP check
  logic pmp_exception;

  // all exceptions
  logic exception;

  // From Cache Controller Core
  logic [XLEN-1:0] cache_q;
  logic            cache_ack;
  logic            cache_err;

  // From TCM
  logic [XLEN-1:0] tcm_q;
  logic            tcm_ack;

  // From IO
  logic [XLEN-1:0] ext_q;
  logic            ext_ack;
  logic            ext_err;

  // BIU ports
  logic [MUX_PORTS-1:0]           biu_stb;
  logic [MUX_PORTS-1:0]           biu_stb_ack;
  logic [MUX_PORTS-1:0]           biu_d_ack;
  logic [MUX_PORTS-1:0][PLEN-1:0] biu_adro;
  logic [MUX_PORTS-1:0][PLEN-1:0] biu_adri;
  logic [MUX_PORTS-1:0][     2:0] biu_size;
  logic [MUX_PORTS-1:0][     2:0] biu_type;
  logic [MUX_PORTS-1:0]           biu_we;
  logic [MUX_PORTS-1:0]           biu_lock;
  logic [MUX_PORTS-1:0][     2:0] biu_prot;
  logic [MUX_PORTS-1:0][XLEN-1:0] biu_d;
  logic [MUX_PORTS-1:0][XLEN-1:0] biu_q;
  logic [MUX_PORTS-1:0]           biu_ack;
  logic [MUX_PORTS-1:0]           biu_err;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  //  // For debugging
  //  int fd;
  //  initial fd = $fopen("memtrace.dat");

  //  logic [XLEN-1:0] adr_dly, d_dly;
  //  logic            we_dly;
  //  int n = 0;

  //  always @(posedge clk_i) begin
  //    if (buf_req) begin
  //      adr_dly <= buf_adr;
  //      d_dly   <= buf_d;
  //      we_dly  <= buf_we;
  //    end

  //    else if (mem_ack_o) begin
  //      n++;
  //      if (we_dly) $fdisplay (fd, "%0d, [%0x] <= %x", n, adr_dly, d_dly);
  //      else        $fdisplay (fd, "%0d, [%0x] == %x", n, adr_dly, mem_q_o);
  //    end
  //  end

  // Hookup Access Buffer

  // Queue Input Data
  assign queue_d[2*XLEN+4:XLEN+5] = mem_adr_i;
  assign queue_d[XLEN+4:XLEN+2]   = mem_size_i;
  assign queue_d[XLEN+1]          = mem_lock_i;
  assign queue_d[XLEN]            = mem_we_i;
  assign queue_d[XLEN-1:0]        = mem_d_i;

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Buffer memory requests until the downstream path accepts them.
  pu_riscv_membuf #(
    .DEPTH(2),
    .DBITS(2 * XLEN + 5)
  ) u_membuf (
    .rst_ni(rst_ni),
    .clk_i (clk_i),

    .clr_i(exception),
    .ena_i(1'b1),

    .req_i(mem_req_i),
    .d_i  (queue_d),

    .req_o(raw_req),
    .q_o  (raw_data),
    .ack_i(mem_ack_o),

    .empty_o(),
    .full_o ()
  );

  assign buf_adr  = queue_q[2*XLEN+4:XLEN+5];
  assign buf_size = queue_q[XLEN+4:XLEN+2];
  assign buf_lock = queue_q[XLEN+1];
  assign buf_we   = queue_q[XLEN];
  assign buf_d    = queue_q[XLEN-1:0];
  assign buf_prot = PROT_DATA | ((access_mode == PRV_U) ? PROT_USER : PROT_PRIVILEGED);

  assign queue_q     = translated_data;
  assign access_mode = vm_context_i[4] === 1'b1 ? vm_context_i[3:2] : st_prv_i;

  // Resolve the data address and check the effective privilege on a page walk.
  pu_riscv_page_walk #(
    .XLEN       (XLEN),
    .PLEN       (PLEN),
    .INSTRUCTION(0)
  ) u_page_walk (
    .clk_i         (clk_i),
    .rst_ni        (rst_ni),
    .clear_i       (mem_misaligned_o | mem_err_o),
    .fence_i       (cache_flush_i),
    .context_i     (vm_context_i),
    .privilege_i   (st_prv_i),
    .request_i     (raw_req),
    .payload_i     (raw_data),
    .valid_o       (buf_req),
    .payload_o     (translated_data),
    .address_o     (translated_address),
    .fault_o       (translation_fault),
    .access_error_o(walk_access_error),
    .denied_i      (walk_denied),
    .read_o        (walk_request),
    .pointer_o     (walk_pointer),
    .grant_i       (biu_stb_ack[2]),
    .done_i        (biu_ack[2]),
    .error_i       (biu_err[2]),
    .entry_i       (biu_q[2])
  );

  // Page table entries are naturally aligned, single-beat supervisor reads.
  assign walk_size   = XLEN == 32 ? WORD : DWORD;
  assign biu_size[2] = walk_size;
  assign biu_adri[2] = walk_pointer;
  assign walk_denied = walk_pma_error || walk_pmp_error;
  assign biu_type[2] = SINGLE;
  assign biu_lock[2] = 1'b0;
  assign biu_we[2]   = 1'b0;
  assign biu_prot[2] = PROT_DATA | PROT_PRIVILEGED;
  assign biu_d[2]    = '0;

  // Never split device, locked, unsupported-width or cross-page operations.
  // Probe every byte first to exclude overlapping IO mappings before issuing
  // any bus request. PMP and PMA checks stay active for each actual transfer.
  wire [12:0] end_offset = {1'b0, padr[11:0]} + (13'd1 << psize) - 13'd1;
  wire        main_memory = attributes[13:12] == MEM_TYPE_MAIN;
  wire        assist;
  assign assist = preq && misaligned && main_memory && !plock && !end_offset[12] &&
    (psize == HWORD || psize == WORD || (XLEN == 64 && psize == DWORD));
  // Select a complete request or one byte of a split access after permission checks.
  wire            pass_request = !misaligned && !split_probe && !exception;
  wire            request_valid = split_active ? split_issue : buf_req;
  wire [PLEN-1:0] request_address = split_active ? split_address : translated_address;
  wire [     2:0] request_size = split_active ? BYTE : buf_size;
  wire            request_lock = split_active ? 1'b0 : buf_lock;
  wire [     2:0] request_prot = split_active ? split_prot : buf_prot;
  wire            request_write = split_active ? split_write : buf_we;
  wire [XLEN-1:0] request_data = split_active ? ({{XLEN - 8{1'b0}}, store_byte} << (8 * lane)) : buf_d;

  assign mem_misaligned_o = (misaligned && !assist) || (split_active && preq && !main_memory);
  assign beat_ack         = ext_ack || cache_ack || tcm_ack;
  assign mem_ack_o        = beat_ack && (!split_active || split_index == split_last);
  assign mem_q_o          = split_active ? assembled : response;

  // Byte requests reuse the translated physical pipeline. No partial result
  // is returned if a protection fault or bus error aborts the sequence.
  always @(posedge clk_i or negedge rst_ni) begin : p_split_access
    if (!rst_ni) begin
      split_active <= 1'b0;
      split_probe  <= 1'b0;
      split_issue  <= 1'b0;
      split_index  <= '0;
    end else if (exception) begin
      split_active <= 1'b0;
      split_probe  <= 1'b0;
      split_issue  <= 1'b0;
    end else begin
      split_issue <= 1'b0;
      if (assist) begin
        split_active  <= 1'b1;
        split_probe   <= 1'b1;
        split_issue   <= 1'b1;
        split_base    <= padr;
        split_last    <= (4'd1 << psize) - 1'b1;
        split_index   <= '0;
        split_write   <= pwe;
        split_payload <= pd;
        split_prot    <= pprot;
        split_data    <= '0;
      end else if (split_active && ((split_probe && preq) || beat_ack)) begin
        if (!split_probe) begin
          split_data <= assembled;
        end
        if (split_index != split_last) begin
          split_issue <= 1'b1;
          split_index <= split_index + 1'b1;
        end else if (split_probe) begin
          split_probe <= 1'b0;
          split_issue <= 1'b1;
          split_index <= '0;
        end else begin
          split_active <= 1'b0;
        end
      end
    end
  end

  // The uncached RV64 path multiplexes PTE probes onto the MMU input.
  assign probe_request = request_valid || probe_walk;
  assign probe_address = probe_walk ? walk_pointer : request_address;
  assign probe_size    = probe_walk ? walk_size : request_size;
  assign probe_lock    = !probe_walk && request_lock;
  assign check_mode    = checking_walk ? pu_riscv_verilog_pkg::PRV_S : access_mode;
  assign probe_write   = !probe_walk && request_write;

  // Check alignment on the original virtual address before any PTE probe.
  pu_riscv_memmisaligned #(
    .XLEN   (XLEN),
    .HAS_RVC(HAS_RVC)
  ) u_misaligned (
    .clk_i        (clk_i),
    .instruction_i(1'b0),             // data cache
    .req_i        (buf_req),
    .adr_i        (buf_adr),
    .size_i       (buf_size),
    .misaligned_o (check_misaligned)
  );

  // Register the translated physical request.

  pu_riscv_mmu #(
    .XLEN(XLEN),
    .PLEN(PLEN)
  ) u_mmu (
    .rst_ni(rst_ni),
    .clk_i (clk_i),
    .clr_i (exception),

    .vreq_i (probe_request),
    .vadr_i (probe_address),
    .vsize_i(probe_size),
    .vlock_i(probe_lock),
    .vprot_i(request_prot),
    .vwe_i  (probe_write),
    .vd_i   (request_data),

    .preq_o (check_preq),
    .padr_o (check_padr),
    .psize_o(check_psize),
    .plock_o(check_plock),
    .pprot_o(check_pprot),
    .pwe_o  (check_pwe),
    .pd_o   (check_pd),
    .pq_i   ({XLEN{1'b0}}),
    .pack_i (1'b0),

    .page_fault_o()
  );

  // Select the physical memory region and its access attributes.
  pu_riscv_pmachk #(
    .XLEN   (XLEN),
    .PLEN   (PLEN),
    .PMA_CNT(PMA_CNT)
  ) u_pmachk (
    // Configuration
    .pma_cfg_i(pma_cfg_i),
    .pma_adr_i(pma_adr_i),

    // misaligned
    .misaligned_i(check_misaligned),

    // Memory Access
    .instruction_i(1'b0),         // Data access
    .req_i        (check_preq),
    .adr_i        (check_padr),
    .size_i       (check_psize),
    .lock_i       (check_plock),
    .we_i         (check_pwe),

    // Output
    .pma_o            (check_attributes),
    .exception_o      (check_pma_exception),
    .misaligned_o     (),
    .is_cache_access_o(check_is_cache_access),
    .is_ext_access_o  (check_is_ext_access),
    .is_tcm_access_o  (check_is_tcm_access)
  );

  // Check execute and data permissions at the effective privilege.
  pu_riscv_pmpchk #(
    .XLEN   (XLEN),
    .PLEN   (PLEN),
    .PMP_CNT(PMP_CNT)
  ) u_pmpchk (
    .st_pmpcfg_i (st_pmpcfg_i),
    .st_pmpaddr_i(st_pmpaddr_i),
    .st_prv_i    (check_mode),

    .instruction_i(1'b0),         // This is a data access
    .req_i        (check_preq),   // Memory access request
    .adr_i        (check_padr),   // Physical Memory address (i.e. after translation)
    .size_i       (check_psize),  // Transfer size
    .we_i         (check_pwe),    // Read/Write enable

    .exception_o(check_pmp_exception)
  );

  generate
    // Share the MMU and register the permission decision on the uncached RV64 path.
    if (XLEN == 64 && DCACHE_SIZE == 0) begin : gen_registered_access
      // Retain a single permission decision until the BIU accepts the PTE read.
      logic walk_ready;
      assign probe_walk = walk_request && !checking_walk && !walk_ready && !request_valid;
      assign biu_stb[2] = walk_request && walk_ready && !walk_denied;

      // A killed walk cannot authorize a later request, even with a stalled bus.
      always @(posedge clk_i or negedge rst_ni) begin : p_walk_permission
        if (!rst_ni) begin
          checking_walk  <= 1'b0;
          walk_ready     <= 1'b0;
          walk_pma_error <= 1'b0;
          walk_pmp_error <= 1'b0;
        end else if (!walk_request || biu_stb_ack[2]) begin
          checking_walk  <= 1'b0;
          walk_ready     <= 1'b0;
          walk_pma_error <= 1'b0;
          walk_pmp_error <= 1'b0;
        end else begin
          checking_walk <= probe_walk;
          if (checking_walk && check_preq) begin
            walk_ready     <= 1'b1;
            walk_pma_error <= check_pma_exception;
            walk_pmp_error <= check_pmp_exception;
          end
        end
      end

      // Data and controls cross the permission boundary on the same edge.
      always @(posedge clk_i) begin : p_access_payload
        padr       <= check_padr;
        psize      <= check_psize;
        plock      <= check_plock;
        pprot      <= check_pprot;
        pwe        <= check_pwe;
        pd         <= check_pd;
        attributes <= check_attributes;
      end

      // Suppress a flushed transfer and never deliver a PTE as a CPU response.
      always @(posedge clk_i or negedge rst_ni) begin : p_access_valid
        if (!rst_ni) begin
          preq            <= 1'b0;
          misaligned      <= 1'b0;
          pma_exception   <= 1'b0;
          pmp_exception   <= 1'b0;
          is_cache_access <= 1'b0;
          is_tcm_access   <= 1'b0;
          is_ext_access   <= 1'b0;
        end else if (exception || checking_walk || !check_preq) begin
          preq            <= 1'b0;
          misaligned      <= 1'b0;
          pma_exception   <= 1'b0;
          pmp_exception   <= 1'b0;
          is_cache_access <= 1'b0;
          is_tcm_access   <= 1'b0;
          is_ext_access   <= 1'b0;
        end else begin
          preq            <= check_preq;
          misaligned      <= check_misaligned;
          pma_exception   <= check_pma_exception;
          pmp_exception   <= check_pmp_exception;
          is_cache_access <= check_is_cache_access;
          is_tcm_access   <= check_is_tcm_access;
          is_ext_access   <= check_is_ext_access;
        end
      end
    end else begin : gen_direct_access  // Preserve direct timing for cached and RV32 transfers.
      assign probe_walk      = 1'b0;
      assign checking_walk   = 1'b0;
      assign biu_stb[2]      = walk_request && !walk_denied;
      assign preq            = check_preq;
      assign padr            = check_padr;
      assign psize           = check_psize;
      assign plock           = check_plock;
      assign pprot           = check_pprot;
      assign misaligned      = check_misaligned;
      assign pma_exception   = check_pma_exception;
      assign pmp_exception   = check_pmp_exception;
      assign is_cache_access = check_is_cache_access;
      assign is_tcm_access   = check_is_tcm_access;
      assign is_ext_access   = check_is_ext_access;
      assign pwe             = check_pwe;
      assign pd              = check_pd;
      assign attributes      = check_attributes;

      // Independent supervisor read checks for the direct path.
      pu_riscv_pmpchk #(
        .XLEN   (XLEN),
        .PLEN   (PLEN),
        .PMP_CNT(PMP_CNT)
      ) u_walk_pmp (
        .st_pmpcfg_i  (st_pmpcfg_i),
        .st_pmpaddr_i (st_pmpaddr_i),
        .st_prv_i     (pu_riscv_verilog_pkg::PRV_S),
        .instruction_i(1'b0),
        .req_i        (walk_request),
        .adr_i        (walk_pointer),
        .size_i       (walk_size),
        .we_i         (1'b0),
        .exception_o  (walk_pmp_error)
      );
      // Check that the page table entry resides in a readable physical region.
      pu_riscv_pmachk #(
        .XLEN   (XLEN),
        .PLEN   (PLEN),
        .PMA_CNT(PMA_CNT)
      ) u_walk_pma (
        .pma_cfg_i        (pma_cfg_i),
        .pma_adr_i        (pma_adr_i),
        .misaligned_i     (1'b0),
        .instruction_i    (1'b0),
        .req_i            (walk_request),
        .adr_i            (walk_pointer),
        .size_i           (walk_size),
        .lock_i           (1'b0),
        .we_i             (1'b0),
        .exception_o      (walk_pma_error),
        .pma_o            (),
        .misaligned_o     (),
        .is_cache_access_o(),
        .is_ext_access_o  (),
        .is_tcm_access_o  ()
      );
    end
  endgenerate


  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  // Hookup Cache, TCM, external-interface
  generate
    // Route eligible memory accesses through the cache.
    if (DCACHE_SIZE > 0) begin : gen_cache
      // Instantiate Data Cache Core
      pu_riscv_dcache_core #(
        .XLEN(XLEN),
        .PLEN(PLEN),

        .DCACHE_SIZE       (DCACHE_SIZE),
        .DCACHE_BLOCK_SIZE (DCACHE_BLOCK_SIZE),
        .DCACHE_WAYS       (DCACHE_WAYS),
        .DCACHE_REPLACE_ALG(DCACHE_REPLACE_ALG),

        .TECHNOLOGY(TECHNOLOGY)
      ) u_dcache (
        // common signals
        .rst_ni(rst_ni),
        .clk_i (clk_i),

        // from MMU/PMA
        .mem_vreq_i(request_valid),
        .mem_preq_i(is_cache_access & pass_request),
        .mem_vadr_i(buf_adr),
        .mem_padr_i(padr),
        .mem_size_i(request_size),
        .mem_lock_i(request_lock),
        .mem_prot_i(request_prot),
        .mem_we_i  (request_write),
        .mem_d_i   (request_data),
        .mem_q_o   (cache_q),
        .mem_ack_o (cache_ack),
        .mem_err_o (cache_err),
        .flush_i   (cache_flush_i),
        .flushrdy_o(dcflush_rdy_o),

        // To BIU
        .biu_stb_o    (biu_stb[CACHE]),
        .biu_stb_ack_i(biu_stb_ack[CACHE]),
        .biu_d_ack_i  (biu_d_ack[CACHE]),
        .biu_adri_o   (biu_adri[CACHE]),
        .biu_adro_i   (biu_adro[CACHE]),
        .biu_size_o   (biu_size[CACHE]),
        .biu_type_o   (biu_type[CACHE]),
        .biu_lock_o   (biu_lock[CACHE]),
        .biu_prot_o   (biu_prot[CACHE]),
        .biu_we_o     (biu_we[CACHE]),
        .biu_d_o      (biu_d[CACHE]),
        .biu_q_i      (biu_q[CACHE]),
        .biu_ack_i    (biu_ack[CACHE]),
        .biu_err_i    (biu_err[CACHE])
      );
    end else begin : gen_no_cache  // Use the uncached memory path.
      // No cache
      assign cache_q         = 'h0;
      assign cache_ack       = 1'b0;
      // Drive every input of the disabled cache port of the BIU multiplexer.
      assign biu_stb[CACHE]  = 1'b0;
      assign biu_adri[CACHE] = '0;
      assign biu_size[CACHE] = '0;
      assign biu_type[CACHE] = '0;
      assign biu_we[CACHE]   = 1'b0;
      assign biu_lock[CACHE] = 1'b0;
      assign biu_prot[CACHE] = '0;
      assign biu_d[CACHE]    = '0;
      assign cache_err       = 1'b0;
      assign dcflush_rdy_o   = 1'b1;
    end

    // No local TCM exists. Keep the optional response inactive and route
    // TCM attributes to the external interface, as for the zero-size profile.
    assign tcm_q          = '0;
    assign tcm_ack        = 1'b0;
    assign ext_access_req = is_ext_access | is_tcm_access | ((DCACHE_SIZE <= 0) & is_cache_access);

`ifndef SYNTHESIS
    // Reject a nonzero TCM configuration instead of exposing a floating memory response.
    if (DTCM_SIZE != 0) begin : gen_unsupported_tcm
      // Report the unsupported configuration at simulation startup.
      initial begin : p_reject_tcm
        $fatal(1, "DTCM_SIZE must be zero. TCM is not implemented.");
      end
    end
`endif

    // A translation fault never advances to the registered physical request.
    // Only upstream faults can cancel that request. Feeding the external
    // response back into its own strobe or clear would form a logic loop.
    wire ext_cancel = mem_misaligned_o | pma_exception | pmp_exception | cache_err | walk_access_error;
    wire ext_request = ext_access_req & ~misaligned & ~split_probe & ~ext_cancel;

    // Route uncached accesses to the external data interface.
    pu_riscv_dext #(
      .XLEN (XLEN),
      .PLEN (PLEN),
      .DEPTH(2)
    ) u_dext (
      .rst_ni(rst_ni),
      .clk_i (clk_i),
      .clr_i (ext_cancel),

      .mem_req_i    (ext_request),
      .mem_adr_i    (padr),
      .mem_size_i   (psize),
      .mem_type_i   (peripheral_biu_verilog_pkg::SINGLE),
      .mem_lock_i   (plock),
      .mem_prot_i   (pprot),
      .mem_we_i     (pwe),
      .mem_d_i      (pd),
      .mem_adr_ack_o(),
      .mem_adr_o    (),
      .mem_q_o      (ext_q),
      .mem_ack_o    (ext_ack),
      .mem_err_o    (ext_err),

      .biu_stb_o    (biu_stb[EXT]),
      .biu_stb_ack_i(biu_stb_ack[EXT]),
      .biu_adri_o   (biu_adri[EXT]),
      .biu_adro_i   (),
      .biu_size_o   (biu_size[EXT]),
      .biu_type_o   (biu_type[EXT]),
      .biu_lock_o   (biu_lock[EXT]),
      .biu_prot_o   (biu_prot[EXT]),
      .biu_we_o     (biu_we[EXT]),
      .biu_d_o      (biu_d[EXT]),
      .biu_q_i      (biu_q[EXT]),
      .biu_ack_i    (biu_ack[EXT]),
      .biu_err_i    (biu_err[EXT])
    );
  endgenerate

  // Arbitrate the cache, uncached and PTE channels on the same BIU.
  pu_riscv_mux #(
    .XLEN (XLEN),
    .PLEN (PLEN),
    .PORTS(MUX_PORTS)
  ) u_pu_riscv_mux (  // Return each response to the port that issued the request.
    .rst_ni(rst_ni),
    .clk_i (clk_i),

    .biu_req_i    (biu_stb),      // access request
    .biu_req_ack_o(biu_stb_ack),  // access request acknowledge
    .biu_d_ack_o  (biu_d_ack),
    .biu_adri_i   (biu_adri),     // access start address
    .biu_adro_o   (biu_adro),     // transfer addresss
    .biu_size_i   (biu_size),     // access data size
    .biu_type_i   (biu_type),     // access burst type
    .biu_lock_i   (biu_lock),     // access locked access
    .biu_prot_i   (biu_prot),     // access protection bits
    .biu_we_i     (biu_we),       // access write enable
    .biu_d_i      (biu_d),        // access write data
    .biu_q_o      (biu_q),        // access read data
    .biu_ack_o    (biu_ack),      // transfer acknowledge
    .biu_err_o    (biu_err),      // transfer error

    .biu_req_o    (biu_stb_o),
    .biu_req_ack_i(biu_stb_ack_i),
    .biu_d_ack_i  (biu_d_ack_i),
    .biu_adri_o   (biu_adri_o),
    .biu_adro_i   (biu_adro_i),
    .biu_size_o   (biu_size_o),
    .biu_type_o   (biu_type_o),
    .biu_lock_o   (biu_lock_o),
    .biu_prot_o   (biu_prot_o),
    .biu_we_o     (biu_we_o),
    .biu_d_o      (biu_d_o),
    .biu_q_i      (biu_q_i),
    .biu_ack_i    (biu_ack_i),
    .biu_err_i    (biu_err_i)
  );

  // Results back to CPU
  assign mem_page_fault_o = translation_fault;

  assign mem_err_o = ext_err | cache_err | pma_exception | pmp_exception | walk_access_error;

  // Select the data returned by the responding memory path.
  always @(*) begin : p_read_response
    case ({
      ext_ack, cache_ack, tcm_ack
    })
      3'b001: begin
        response = tcm_q;
      end
      3'b010: begin
        response = cache_q;
      end
      default: begin
        response = ext_q;
      end
    endcase
  end

  // All exceptions
  assign exception = mem_misaligned_o | mem_err_o | mem_page_fault_o;
endmodule
