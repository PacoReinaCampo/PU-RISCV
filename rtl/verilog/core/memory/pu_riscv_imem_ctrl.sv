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
//              Instruction memory controller                                 //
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

// Check fetch addresses and return instruction parcels with their program counters.
module pu_riscv_imem_ctrl #(
  // Processor word width in bits.
  parameter XLEN = 64,
  parameter PLEN = 64,

  // Instruction fetch parcel width in bits.
  parameter PARCEL_SIZE = 64,

  // Supported instruction set extensions.
  parameter HAS_RVC = 1,

  // Physical memory attribute region count.
  parameter PMA_CNT = 4,
  parameter PMP_CNT = 16,

  // Instruction cache capacity in KiB.
  parameter ICACHE_SIZE        = 64,
  parameter ICACHE_BLOCK_SIZE  = 64,
  parameter ICACHE_WAYS        = 2,
  parameter ICACHE_REPLACE_ALG = 2,
  parameter ITCM_SIZE          = 0,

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
  input  wire [XLEN          -1:0] nxt_pc_i,
  output reg                       stall_nxt_pc_o,
  input  wire                      stall_i,
  input  wire                      flush_i,
  output reg  [XLEN          -1:0] parcel_pc_o,
  output reg  [PARCEL_SIZE   -1:0] parcel_o,
  output reg  [PARCEL_SIZE/16-1:0] parcel_valid_o,
  output reg                       err_o,
  output reg                       misaligned_o,
  output reg                       page_fault_o,
  input  wire                      cache_flush_i,
  input  wire                      dcflush_rdy_i,

  // Memory protection configuration and region bounds.
  input      [PMP_CNT-1:0][     7:0] st_pmpcfg_i,
  input wire [PMP_CNT-1:0][XLEN-1:0] st_pmpaddr_i,
  input wire [        1:0]           st_prv_i,

  // BIU ports
  output reg                       biu_stb_o,
  input  wire                      biu_stb_ack_i,
  input  wire                      biu_d_ack_i,
  output reg  [PLEN          -1:0] biu_adri_o,
  input  wire [PLEN          -1:0] biu_adro_i,
  output reg  [               2:0] biu_size_o,
  output reg  [               2:0] biu_type_o,
  output reg                       biu_we_o,
  output reg                       biu_lock_o,
  output reg  [               2:0] biu_prot_o,
  output reg  [XLEN          -1:0] biu_d_o,
  input  wire [XLEN          -1:0] biu_q_i,
  input  wire                      biu_ack_i,
  input  wire                      biu_err_i,
  input  wire [          XLEN+4:0] vm_context_i
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Width of the transfer identifier.
  localparam TID_SIZE = 3;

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
  // Reserve the permission result until its own bus grant. Retain the
  // virtual PC separately from the next translated request.
  logic              piped_fetch;
  logic              hold_access;
  logic              repeat_check;
  logic              pending_page;
  logic              pending_error;
  logic              ordered_error;
  logic              denied_fetch;
  logic              drain_fault;
  logic              address_empty;
  logic              push_address;
  logic [  XLEN-1:0] granted_pc;
  logic [  XLEN-1:0] access_pc;
  logic [  XLEN-1:0] fault_pc;
  logic [  XLEN-1:0] checked_pc;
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
  logic              check_pma_misaligned;
  logic              probe_request;
  logic [PLEN - 1:0] probe_address;
  logic [       2:0] probe_size;
  logic              probe_lock;
  logic              check_instruction;
  logic [       1:0] check_mode;
  logic              probe_walk;
  logic              checking_walk;
  logic              walk_denied;

  // Keep the accepted PC and its request together across the cache timing boundary.
  wire               queued_req;
  wire  [  XLEN-1:0] queued_pc;
  // A redirect cancels the buffered request at the RV32 cache boundary.
  logic              raw_req;
  // The walker retains the virtual address and all write attributes during a miss.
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
  // Keep the virtual PC aligned with the request accepted by the walker.
  logic [  XLEN-1:0] raw_pc;

  // Buffered memory request signals
  // Virtual memory access signals
  logic            buf_req;
  logic            buf_ack;
  logic [XLEN-1:0] buf_adr;
  logic [XLEN-1:0] buf_adr_dly;
  logic [     2:0] buf_size;
  logic            buf_lock;
  logic [     2:0] buf_prot;

  // Queue control for pending fetch addresses.
  logic            nxt_pc_queue_req;
  logic            nxt_pc_queue_empty;
  logic            nxt_pc_queue_full;
  // Protect and acknowledge each half of a wide request independently.
  logic            upper_pending;
  logic            direct_candidate;
  logic            direct_lower;
  // Issue the upper word separately unless a complete cache hit supplied both words.
  wire             send_upper;
  wire             pair_hit;
  // Keep the address of the second word stable while the queue is full.
  logic [XLEN-1:0] upper_address;
  // Issue a word only when both FIFOs and the data cache can advance.
  wire             queue_ready;

  // Misalignment check
  logic misaligned;

  // MMU signals
  // Physical memory access signals
  logic            preq;
  logic [PLEN-1:0] padr;
  logic [     2:0] psize;
  logic            plock;
  logic [     2:0] pprot;
  logic            page_fault;

  // from PMA check
  logic pma_exception;
  logic pma_misaligned;
  logic is_cache_access;
  logic is_ext_access;
  logic ext_access_req;
  logic is_tcm_access;

  // from PMP check
  logic pmp_exception;

  // From Cache Controller Core
  logic [PARCEL_SIZE-1:0] cache_q;
  logic                   cache_ack;
  logic                   cache_err;

  // From TCM
  logic [XLEN-1:0] tcm_q;
  logic            tcm_ack;

  // From IO
  logic [XLEN-1:0] ext_vadr;
  logic [XLEN-1:0] ext_q;
  logic            ext_access_ack;  // address transfer acknowledge
  logic            ext_ack;  // data transfer acknowledge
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

  // to CPU
  logic [PARCEL_SIZE/16-1:0] parcel_valid;

  // Address metadata written into the parcel queue.
  logic [XLEN          -1:0] parcel_queue_d_pc;
  logic [PARCEL_SIZE   -1:0] parcel_queue_d_parcel;
  logic [PARCEL_SIZE/16-1:0] parcel_queue_d_valid;
  logic                      parcel_queue_d_misaligned;
  logic                      parcel_queue_d_page_fault;
  logic                      parcel_queue_d_error;

  // Address metadata read from the parcel queue.
  logic [XLEN          -1:0] parcel_queue_q_pc;
  logic [PARCEL_SIZE   -1:0] parcel_queue_q_parcel;
  logic [PARCEL_SIZE/16-1:0] parcel_queue_q_valid;
  logic                      parcel_queue_q_misaligned;
  logic                      parcel_queue_q_page_fault;
  logic                      parcel_queue_q_error;

  // Instruction parcels entering the queue.
  logic [XLEN + PARCEL_SIZE + PARCEL_SIZE/16 + 3 -1:0] parcel_queue_d;
  logic [XLEN + PARCEL_SIZE + PARCEL_SIZE/16 + 3 -1:0] parcel_queue_q;

  // Instruction queue occupancy flags.
  logic parcel_queue_empty;
  logic parcel_queue_full;

  assign parcel_queue_d = {
    parcel_queue_d_pc,
    parcel_queue_d_parcel,
    parcel_queue_d_valid,
    parcel_queue_d_misaligned,
    parcel_queue_d_page_fault,
    parcel_queue_d_error
  };

  assign {parcel_queue_q_pc, parcel_queue_q_parcel, parcel_queue_q_valid, parcel_queue_q_misaligned,
          parcel_queue_q_page_fault, parcel_queue_q_error} = parcel_queue_q;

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
  //    end

  //    else if (mem_ack_o) begin
  //      n++;
  //      if (we_dly) $fdisplay (fd, "%0d, [%0x] <= %x", n, adr_dly, d_dly);
  //      else        $fdisplay (fd, "%0d, [%0x] == %x", n, adr_dly, mem_q_o);
  //    end
  //  end

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Launch the synchronous tag lookup one cycle before its physical permission.
  // RV64 checks PTE reads in the same protection stage as instruction reads.
  wire            cache_launch = XLEN == 64 ? check_preq && !checking_walk : buf_req;
  wire [XLEN-1:0] cache_pc = XLEN == 64 ? buf_adr_dly : buf_adr;

  // Hookup Access Buffer
  pu_riscv_membuf #(
    .DEPTH(2),
    .DBITS(XLEN)
  ) u_nxt_pc_queue (
    .rst_ni(rst_ni),
    .clk_i (clk_i),

    .clr_i(flush_i),
    .ena_i(1'b1),

    .req_i(queue_ready),
    .d_i  (send_upper ? upper_address : nxt_pc_i),

    .req_o(queued_req),
    .q_o  (queued_pc),
    .ack_i(buf_ack),

    .empty_o(),
    .full_o (nxt_pc_queue_full)
  );

  // Only cached RV32 fetches register the buffered PC before the page walker.
  // RV64 instead registers the permission result after PMP, alongside the cache tag read.
  generate
    // A redirect cancels an accepted address before the walker can consume it.
    if (XLEN != 64 && ICACHE_SIZE > 0) begin : gen_cached_request
      // Register only requests presented by the memory buffer.
      always @(posedge clk_i or negedge rst_ni) begin : p_cache_request
        if (!rst_ni) begin
          raw_req <= 1'b0;
          raw_pc  <= '0;
        end else begin
          raw_req <= queued_req && !flush_i;
          raw_pc  <= queued_pc;
        end
      end
    end else if (XLEN == 64 && ICACHE_SIZE > 0) begin : gen_walk_replay  // Retry a successor after a walk fault.
      // The buffer can release the next PC on the same edge that the walker
      // reports a fault. Present that PC once the walker is idle again.
      logic            replay_valid;
      logic [XLEN-1:0] replay_pc;
      // Translation and PTE access failures both release the pending address.
      wire             walk_fault = translation_fault || walk_access_error;

      // Keep the accepted PC for one cycle unless a redirect invalidates it.
      always @(posedge clk_i or negedge rst_ni) begin : p_save_successor
        if (!rst_ni) begin
          replay_valid <= 1'b0;
          replay_pc    <= '0;
        end else begin
          replay_valid <= queued_req && walk_fault && !flush_i;
          replay_pc    <= queued_pc;
        end
      end
      assign raw_req = !flush_i && (replay_valid || (queued_req && !walk_fault));
      assign raw_pc  = replay_valid ? replay_pc : queued_pc;
    end else begin : gen_direct_request  // Uncached fetches use the original bypass.
      assign raw_req = queued_req;
      assign raw_pc  = queued_pc;
    end
  endgenerate

  // stall nxt_pc when queues full, or when DCACHE is flushing
  assign queue_ready = ~nxt_pc_queue_full & ~parcel_queue_full & dcflush_rdy_i &&
    !(PARCEL_SIZE == 64 && ICACHE_SIZE > 0 && (XLEN == 64 ? cache_launch : raw_req));
  assign stall_nxt_pc_o = !queue_ready || send_upper;
  assign send_upper = upper_pending && !pair_hit;

  // A complete aligned hit cannot cross a page or line. Check the full
  // protection range separately so a crossing falls back to word accesses.
  generate
    // Check an eight-byte access only on a wide cache path.
    if (PARCEL_SIZE == 64 && ICACHE_SIZE > 0 && ICACHE_BLOCK_SIZE >= 8) begin : gen_wide_permission
      // Only a direct hit may cancel the queued second word.
      wire range_cached;
      wire range_denied;
      wire range_fault;
      // Verify that the entire pair is cacheable and fault-free.
      pu_riscv_pmachk #(
        .XLEN   (XLEN),
        .PLEN   (PLEN),
        .PMA_CNT(PMA_CNT)
      ) u_range_pma (
        .pma_cfg_i        (pma_cfg_i),
        .pma_adr_i        (pma_adr_i),
        .misaligned_i     (1'b0),
        .instruction_i    (1'b1),
        .req_i            (check_preq),
        .adr_i            (check_padr),
        .size_i           (peripheral_biu_verilog_pkg::DWORD),
        .lock_i           (1'b0),
        .we_i             (1'b0),
        .pma_o            (),
        .exception_o      (range_fault),
        .misaligned_o     (),
        .is_cache_access_o(range_cached),
        .is_ext_access_o  (),
        .is_tcm_access_o  ()
      );
      // Reject the pair if execute permission covers only one word.
      pu_riscv_pmpchk #(
        .XLEN   (XLEN),
        .PLEN   (PLEN),
        .PMP_CNT(PMP_CNT)
      ) u_range_pmp (
        .st_pmpcfg_i  (st_pmpcfg_i),
        .st_pmpaddr_i (st_pmpaddr_i),
        .st_prv_i     (access_mode),
        .instruction_i(1'b1),
        .req_i        (check_preq),
        .adr_i        (check_padr),
        .size_i       (peripheral_biu_verilog_pkg::DWORD),
        .we_i         (1'b0),
        .exception_o  (range_denied)
      );
      // Carry the full pair permission alongside the ordinary word check.
      wire  range_allowed = range_cached && !range_fault && !range_denied;
      // Qualify a paired cache hit with permission for both words.
      logic range_ready;
      // RV64 captures both permission checks after PMP on the same edge.
      if (XLEN == 64) begin : gen_pair_register
        // The aligned request tag and preq qualify the saved result after reset.
        always @(posedge clk_i) begin : p_range_permission
          range_ready <= range_allowed;
        end
      end else begin : gen_pair_direct  // RV32 checks both ranges in the cache hit cycle.
        assign range_ready = range_allowed;
      end
      assign pair_hit = direct_lower && upper_pending && queue_ready && preq && cache_ack && !biu_ack[CACHE] &&
        is_cache_access && range_ready && !parcel_queue_d_error && !flush_i;
    end else begin : gen_word_access  // Narrow paths always use separate requests.
      assign pair_hit = 1'b0;
    end
  endgenerate

  // Align the lower-word candidate with the permission result before canceling the upper request.
  // A nonempty two-slot buffer is full, so a ready queue passes its input directly.
  // Exclude queued addresses, page walks and late responses from coalescing.
  always @(posedge clk_i or negedge rst_ni) begin : p_direct_lower
    if (!rst_ni) begin
      direct_lower     <= 1'b0;
      direct_candidate <= 1'b0;
    end else begin
      direct_candidate <= queue_ready && !send_upper && queued_req && nxt_pc_i[2:0] == 0 && !flush_i;
      direct_lower     <= direct_candidate && !flush_i;
    end
  end

  // IF1 accepts eight bytes once. Insert the second word without advancing IF1.
  always @(posedge clk_i or negedge rst_ni) begin : p_upper_request
    if (!rst_ni) begin
      upper_pending <= 1'b0;
      upper_address <= '0;
    end else if (flush_i || PARCEL_SIZE != 64) begin
      upper_pending <= 1'b0;
    end else if (queue_ready) begin
      upper_pending <= !send_upper;
      if (!send_upper) begin
        upper_address <= {nxt_pc_i[XLEN-1:3], 3'b100};
      end
    end
  end

  // Return the address credit at the permission boundary. Bus stalls
  // freeze both pipeline words without repeating an accepted transfer.
  assign piped_fetch = XLEN == 64 && ICACHE_SIZE == 0;
  assign denied_fetch = pma_exception || pmp_exception || pma_misaligned;
  assign hold_access = piped_fetch && preq && (denied_fetch ? !address_empty : !ext_access_ack);
  assign repeat_check = hold_access && check_preq && !checking_walk;
  assign checked_pc = repeat_check ? buf_adr_dly : buf_adr;
  assign push_address = piped_fetch ? ext_access_ack : ext_access_req && !pmp_exception;
  assign granted_pc = (XLEN == 64 || piped_fetch) ? access_pc : buf_adr_dly;
  assign drain_fault = !piped_fetch || (address_empty && !preq);
  assign page_fault = (translation_fault || pending_page) && drain_fault;
  assign ordered_error = (walk_access_error || pending_error) && drain_fault;
  assign buf_ack = piped_fetch ? (check_preq && !checking_walk && !hold_access) || page_fault || ordered_error :
    parcel_queue_d_error | page_fault | ext_access_ack | cache_ack | tcm_ack;

  // A walk failure must never displace a returning instruction parcel.
  always @(posedge clk_i or negedge rst_ni) begin : p_order_fault
    if (!rst_ni) begin
      pending_page  <= 1'b0;
      pending_error <= 1'b0;
    end else if (flush_i || drain_fault) begin
      pending_page  <= 1'b0;
      pending_error <= 1'b0;
    end else begin
      pending_page  <= pending_page || translation_fault;
      pending_error <= pending_error || walk_access_error;
    end
  end

  // Keep the address of a delayed fault independent of the queue head.
  always @(posedge clk_i) begin : p_fault_address
    if (translation_fault || walk_access_error) begin
      fault_pc <= buf_adr;
    end
  end
  assign buf_size = WORD;
  assign buf_lock = 1'b0;
  assign buf_prot = PROT_INSTRUCTION | ((access_mode == PRV_U) ? PROT_USER : PROT_PRIVILEGED);

  assign raw_data    = {raw_pc, WORD, 2'b00, {XLEN{1'b0}}};
  assign buf_adr     = translated_data[2*XLEN+4:XLEN+5];
  assign access_mode = st_prv_i;

  // Resolve the instruction address with execute permission checks.
  pu_riscv_page_walk #(
    .XLEN       (XLEN),
    .PLEN       (PLEN),
    .INSTRUCTION(1)
  ) u_page_walk (
    .clk_i         (clk_i),
    .rst_ni        (rst_ni),
    .clear_i       (flush_i),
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

  // The registered permission path shares the MMU input with supervisor PTE reads.
  assign probe_request     = buf_req || probe_walk || repeat_check;
  assign probe_address     = repeat_check ? check_padr : probe_walk ? walk_pointer : translated_address;
  assign probe_size        = probe_walk ? walk_size : buf_size;
  assign probe_lock        = !probe_walk && buf_lock;
  assign check_mode        = checking_walk ? pu_riscv_verilog_pkg::PRV_S : access_mode;
  assign check_instruction = !checking_walk;

  // Check alignment on the original virtual address before any PTE probe.
  pu_riscv_memmisaligned #(
    .XLEN   (XLEN),
    .HAS_RVC(HAS_RVC)
  ) u_misaligned (
    .clk_i        (clk_i),
    .instruction_i(1'b1),                     // instruction access
    .req_i        (buf_req || repeat_check),
    .adr_i        (checked_pc),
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
    .clr_i (flush_i),

    .vreq_i (probe_request),
    .vadr_i (probe_address),
    .vsize_i(probe_size),
    .vlock_i(probe_lock),
    .vprot_i(buf_prot),
    .vwe_i  (1'b0),           // instructions only read
    .vd_i   ({XLEN{1'b0}}),   // no write data

    .preq_o (check_preq),
    .padr_o (check_padr),
    .psize_o(check_psize),
    .plock_o(check_plock),
    .pprot_o(check_pprot),
    .pwe_o  (),
    .pd_o   (),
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
    .instruction_i(check_instruction),  // Implicit PTE reads use data permissions.
    .req_i        (check_preq),
    .adr_i        (check_padr),
    .size_i       (check_psize),
    .lock_i       (check_plock),
    .we_i         (1'b0),

    // Output
    .pma_o            (),
    .exception_o      (check_pma_exception),
    .misaligned_o     (check_pma_misaligned),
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

    .instruction_i(check_instruction),  // Implicit PTE reads use data permissions.
    .req_i        (check_preq),         // Memory access request
    .adr_i        (check_padr),         // Physical Memory address (i.e. after translation)
    .size_i       (check_psize),        // Transfer size
    .we_i         (1'b0),               // Read/Write enable

    .exception_o(check_pmp_exception)
  );

  generate
    // Register the PMP decision on RV64, whether the instruction cache is enabled or not.
    if (XLEN == 64) begin : gen_registered_access
      // Retain a single permission decision until the BIU accepts the PTE read.
      logic walk_ready;
      assign probe_walk = walk_request && !checking_walk && !walk_ready && !buf_req && !hold_access;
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
        if (!hold_access) begin
          access_pc <= buf_adr_dly;
          padr      <= check_padr;
          psize     <= check_psize;
          plock     <= check_plock;
          pprot     <= check_pprot;
        end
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
          pma_misaligned  <= 1'b0;
        end else if (flush_i || (!hold_access && (checking_walk || !check_preq))) begin
          preq            <= 1'b0;
          misaligned      <= 1'b0;
          pma_exception   <= 1'b0;
          pmp_exception   <= 1'b0;
          is_cache_access <= 1'b0;
          is_tcm_access   <= 1'b0;
          is_ext_access   <= 1'b0;
          pma_misaligned  <= 1'b0;
        end else if (!hold_access) begin
          preq            <= check_preq;
          misaligned      <= check_misaligned;
          pma_exception   <= check_pma_exception;
          pmp_exception   <= check_pmp_exception;
          is_cache_access <= check_is_cache_access;
          is_tcm_access   <= check_is_tcm_access;
          is_ext_access   <= check_is_ext_access;
          pma_misaligned  <= check_pma_misaligned;
        end
      end
    end else begin : gen_direct_access  // Check all RV32 fetches directly.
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
      assign pma_misaligned  = check_pma_misaligned;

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
      // Check physical access attributes for the page table read.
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
    if (ICACHE_SIZE > 0) begin : gen_cache
      // Instantiate Data Cache Core
      pu_riscv_icache_core #(
        .XLEN(XLEN),
        .PLEN(PLEN),

        .PARCEL_SIZE(PARCEL_SIZE),

        .ICACHE_SIZE       (ICACHE_SIZE),
        .ICACHE_BLOCK_SIZE (ICACHE_BLOCK_SIZE),
        .ICACHE_WAYS       (ICACHE_WAYS),
        .ICACHE_REPLACE_ALG(ICACHE_REPLACE_ALG),

        .TECHNOLOGY(TECHNOLOGY)
      ) u_icache (
        // common signals
        .rst_ni(rst_ni),
        .clk_i (clk_i),
        .clr_i (flush_i),

        // from MMU/PMA
        .mem_vreq_i(cache_launch),
        .mem_preq_i(is_cache_access & ~pmp_exception),
        .mem_vadr_i(cache_pc),
        .mem_padr_i(padr),
        .mem_size_i(buf_size),
        .mem_lock_i(buf_lock),
        .mem_prot_i(buf_prot),
        .mem_q_o   (cache_q),
        .mem_ack_o (cache_ack),
        .mem_err_o (cache_err),
        .flush_i   (cache_flush_i),
        .flushrdy_i(1'b1),                              // handled by stall_nxt_pc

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
    end

    // No local TCM exists. Keep the optional response inactive and route
    // TCM attributes to the external interface, as for the zero-size profile.
    assign tcm_q          = '0;
    assign tcm_ack        = 1'b0;
    assign ext_access_req = is_ext_access | is_tcm_access | ((ICACHE_SIZE <= 0) & is_cache_access);

`ifndef SYNTHESIS
    // Reject a nonzero TCM configuration instead of exposing a floating memory response.
    if (ITCM_SIZE != 0) begin : gen_unsupported_tcm
      // Report the unsupported configuration at simulation startup.
      initial begin : p_reject_tcm
        $fatal(1, "ITCM_SIZE must be zero. TCM is not implemented.");
      end
    end
`endif

    // Route uncached accesses to the external data interface.
    pu_riscv_dext #(
      .XLEN (XLEN),
      .PLEN (PLEN),
      .DEPTH(2)
    ) u_dext (
      .rst_ni(rst_ni),
      .clk_i (clk_i),
      .clr_i (flush_i),

      .mem_req_i    (ext_access_req & ~pmp_exception),
      .mem_adr_i    (padr),
      .mem_size_i   (psize),
      .mem_type_i   (peripheral_biu_verilog_pkg::SINGLE),
      .mem_lock_i   (plock),
      .mem_prot_i   (pprot),
      .mem_we_i     (1'b0),
      .mem_d_i      ({XLEN{1'b0}}),
      .mem_adr_ack_o(ext_access_ack),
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

    // store virtual addresses for external access
    pu_riscv_ram_queue #(
      .DEPTH                 (8),
      .DBITS                 (XLEN),
      .ALMOST_FULL_THRESHOLD (4),
      .ALMOST_EMPTY_THRESHOLD(0)
    ) u_ext_vadr_queue (
      .rst_ni(rst_ni),
      .clk_i (clk_i),

      .clr_i(flush_i),
      .ena_i(1'b1),

      .we_i(push_address),
      .d_i (granted_pc),

      .re_i(ext_ack || ext_err),
      .q_o (ext_vadr),

      .almost_empty_o(),
      .almost_full_o (),
      .empty_o       (address_empty),
      .full_o        ()                // stall access requests when full (AXI bus ...)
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
  assign parcel_valid = pair_hit ?
    4'b1111 : {2{ext_ack | cache_ack | tcm_ack | page_fault | parcel_queue_d_error | parcel_queue_d_misaligned}};

  // Instruction Queue
  always @(posedge clk_i) begin : p_delay_fetch_address
    if (buf_req) begin
      buf_adr_dly <= buf_adr;
    end
  end

  assign parcel_queue_d_pc = (page_fault || ordered_error) ?
    ((pending_page || pending_error) ? fault_pc : buf_adr) : (ext_ack || ext_err) ? ext_vadr : granted_pc;

  // Select the returning instruction parcel for the fetch queue.
  always @(*) begin : p_select_parcel
    case ({
      ext_ack, cache_ack, tcm_ack
    })
      3'b001: begin
        parcel_queue_d_parcel = tcm_q;
      end
      3'b010: begin
        parcel_queue_d_parcel = cache_q;
      end
      default: begin
        parcel_queue_d_parcel = ext_q >> (16 * parcel_queue_d_pc[1+:$clog2(XLEN/16)]);
      end
    endcase
  end

  assign parcel_queue_d_valid = parcel_valid;
  assign parcel_queue_d_misaligned = pma_misaligned && !hold_access;
  assign parcel_queue_d_page_fault = page_fault;
  assign
    parcel_queue_d_error = ext_err || cache_err || ((pma_exception || pmp_exception) && !hold_access) || ordered_error;

  // Instruction queue
  // Add some extra words for inflight instructions
  pu_riscv_ram_queue #(
    .DEPTH                 (8),
    .DBITS                 (XLEN + PARCEL_SIZE + PARCEL_SIZE / 16 + 3),
    // Reserve room for two additional in-flight words on the pipelined path.
    .ALMOST_FULL_THRESHOLD (ICACHE_SIZE == 0 && XLEN == 64 ? 2 : 4),
    .ALMOST_EMPTY_THRESHOLD(0)
  ) u_parcel_queue (
    .rst_ni(rst_ni),
    .clk_i (clk_i),

    .clr_i(flush_i),
    .ena_i(1'b1),

    .we_i(|parcel_valid),
    .d_i (parcel_queue_d),

    .re_i(~parcel_queue_empty & ~stall_i),
    .q_o (parcel_queue_q),

    .almost_empty_o(),
    .almost_full_o (parcel_queue_full),
    .empty_o       (parcel_queue_empty),
    .full_o        ()
  );

  // CPU signals
  assign parcel_pc_o    = parcel_queue_q_pc;
  assign parcel_o       = parcel_queue_q_parcel;
  assign parcel_valid_o = parcel_queue_q_valid & ~{PARCEL_SIZE / 16{parcel_queue_empty}};
  assign misaligned_o   = parcel_queue_q_misaligned;
  assign page_fault_o   = parcel_queue_q_page_fault;
  assign err_o          = parcel_queue_q_error;
endmodule
