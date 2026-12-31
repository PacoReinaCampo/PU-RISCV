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
//              Instruction cache core                                        //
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

import peripheral_biu_verilog_pkg::*;

// Track instruction tags, refill cache lines and select the requested instruction data.
module pu_riscv_icache_core #(
  // Processor word size and associated interface widths.
  parameter XLEN = 64,
  parameter PLEN = 64,

  // Instruction fetch granularity and buffering.
  parameter PARCEL_SIZE = 64,

  // Instruction cache capacity and line geometry.
  parameter ICACHE_SIZE        = 64,
  parameter ICACHE_BLOCK_SIZE  = 64,
  parameter ICACHE_WAYS        = 2,
  parameter ICACHE_REPLACE_ALG = 0,

  // Memory implementation and target technology.
  parameter TECHNOLOGY = "GENERIC"
) (
  // Reset and clock inputs.
  input wire rst_ni,
  input wire clk_i,
  input wire clr_i,   // clear any pending request

  // CPU side
  input  wire                   mem_vreq_i,
  input  wire                   mem_preq_i,
  input  wire [XLEN       -1:0] mem_vadr_i,
  input  wire [PLEN       -1:0] mem_padr_i,
  input  wire [            2:0] mem_size_i,
  input                         mem_lock_i,
  input  wire [            2:0] mem_prot_i,
  output reg  [PARCEL_SIZE-1:0] mem_q_o,
  output reg                    mem_ack_o,
  output reg                    mem_err_o,
  input  wire                   flush_i,
  input  wire                   flushrdy_i,

  // To BIU
  output reg                    biu_stb_o,      // access request
  input  wire                   biu_stb_ack_i,  // access acknowledge
  input  wire                   biu_d_ack_i,    // BIU needs new data (biu_d_o)
  output reg  [PLEN       -1:0] biu_adri_o,     // access start address
  input  wire [PLEN       -1:0] biu_adro_i,
  output reg  [            2:0] biu_size_o,     // transfer size
  output reg  [            2:0] biu_type_o,     // burst type
  output reg                    biu_lock_o,     // locked transfer
  output reg  [            2:0] biu_prot_o,     // protection bits
  output reg                    biu_we_o,       // write enable
  output reg  [XLEN       -1:0] biu_d_o,        // write data
  input  wire [XLEN       -1:0] biu_q_i,        // read data
  input  wire                   biu_ack_i,      // transfer acknowledge
  input  wire                   biu_err_i       // transfer error
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  //////////////////////////////////////////////////////////////////////////////
  // Cache
  //////////////////////////////////////////////////////////////////////////////
  localparam PAGE_SIZE = 4 * 1024;  // 4KB pages
  localparam MAX_IDX_BITS = $clog2(PAGE_SIZE) - $clog2(ICACHE_BLOCK_SIZE);  // Maximum IDX_BITS

  localparam SETS = (ICACHE_SIZE * 1024) / ICACHE_BLOCK_SIZE / ICACHE_WAYS;  // Number of sets TO-DO:SETS=1 doesn't work
  localparam BLK_OFF_BITS = $clog2(ICACHE_BLOCK_SIZE);  // Number of BlockOffset bits
  localparam IDX_BITS = $clog2(SETS);  // Number of Index-bits
  localparam TAG_BITS = PLEN - IDX_BITS - BLK_OFF_BITS;  // Number of TAG-bits
  localparam BLK_BITS = 8 * ICACHE_BLOCK_SIZE;  // Total number of bits in a Block
  localparam BURST_SIZE = BLK_BITS / XLEN;  // Number of transfers to load 1 Block
  localparam BURST_BITS = $clog2(BURST_SIZE);
  // Burst counter and addressing parameters.
  localparam BURST_OFF = XLEN / 8;
  localparam BURST_LSB = $clog2(BURST_OFF);

  // BLOCK decoding
  localparam DAT_OFF_BITS = $clog2(BLK_BITS / XLEN);  // Offset in block
  localparam PARCEL_OFF_BITS = $clog2(XLEN / 32);

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////

  // Select the byte lanes covered by a transfer.
  function automatic [XLEN/8-1:0] size2be;
    // Transfer size and associated address.
    input [2:0] size;
    input [XLEN-1:0] adr;

    // Low address bits for byte selection.
    logic [$clog2(XLEN/8)-1:0] adr_lsbs;

    adr_lsbs = adr[$clog2(XLEN/8)-1:0];

    case (size)
      BYTE: begin
        size2be = 'h1 << adr_lsbs;
      end
      HWORD: begin
        size2be = 'h3 << adr_lsbs;
      end
      WORD: begin
        size2be = 'hf << adr_lsbs;
      end
      DWORD: begin
        size2be = (XLEN / 8)'(8'hff) << adr_lsbs;
      end
      default: begin
      end
    endcase
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Transfer state encodings.
  localparam ARMED = 0;
  localparam FLUSH = 1;
  localparam WAIT4BIUCMD0 = 2;
  localparam RECOVER = 4;

  // Control state encodings.
  localparam [1:0] IDLE = 2'b00;
  localparam [1:0] WAIT4BIU = 2'b01;
  localparam [1:0] BURST = 2'b10;

  // Cache access command encodings.
  localparam NOP = 0;
  localparam WRITE_WAY = 1;
  localparam READ_WAY = 2;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Cache way selection and indexing.
  genvar way;
  integer n;

  // Memory Interface State Machine Section
  logic                              mem_vreq_dly;
  logic                              mem_preq_dly;
  logic [XLEN                  -1:0] mem_vadr_dly;
  logic [PLEN                  -1:0] mem_padr_dly;
  logic [XLEN/8                -1:0] mem_be;
  logic [XLEN/8                -1:0] mem_be_dly;

  // Address tag for the current core request.
  logic [TAG_BITS              -1:0] core_tag;
  logic [TAG_BITS              -1:0] core_tag_hold;

  logic hold_flush;  // stretch flush_i until FSM is ready to serve

  logic [2:0] memfsm_state;

  // Cache Section
  logic [IDX_BITS              -1:0] tag_idx;
  logic [IDX_BITS              -1:0] tag_idx_dly;  // delayed version for writing valid/dirty
  logic [IDX_BITS              -1:0] tag_idx_hold;  // stretched version for writing TAG during fill
  logic [IDX_BITS              -1:0] vadr_idx;  // index bits extracted from vadr_i
  logic [IDX_BITS              -1:0] vadr_dly_idx;  // index bits extracted from vadr_dly
  logic [IDX_BITS              -1:0] padr_idx;
  logic [IDX_BITS              -1:0] padr_dly_idx;

  // Write enables for the tag array.
  logic [ICACHE_WAYS           -1:0] tag_we;

  // Valid bits written with each tag.
  logic [ICACHE_WAYS           -1:0]               tag_in_valid;
  logic [ICACHE_WAYS           -1:0][TAG_BITS-1:0] tag_in_tag;

  // Validity and tag values read from the array.
  logic [ICACHE_WAYS           -1:0]               tag_out_valid;
  logic [ICACHE_WAYS           -1:0][TAG_BITS-1:0] tag_out_tag;

  // Index used by the tag bypass path.
  logic [ICACHE_WAYS           -1:0][IDX_BITS-1:0] tag_byp_idx;
  logic [ICACHE_WAYS           -1:0][TAG_BITS-1:0] tag_byp_tag;
  logic [ICACHE_WAYS           -1:0][SETS    -1:0] tag_valid;

  // Index into the data array.
  logic [IDX_BITS              -1:0]               dat_idx;
  logic [IDX_BITS              -1:0]               dat_idx_dly;
  logic [ICACHE_WAYS           -1:0]               dat_we;
  logic [BLK_BITS/8            -1:0]               dat_be;
  logic [BLK_BITS              -1:0]               dat_in;
  logic [ICACHE_WAYS           -1:0][BLK_BITS-1:0] dat_out;

  // Data selection across the cache ways.
  logic [              BLK_BITS-1:0] way_q_mux;
  logic [ICACHE_WAYS           -1:0] way_hit;

  // Word offset within a cache line.
  logic [DAT_OFF_BITS          -1:0] dat_offset;
  logic [       PARCEL_OFF_BITS : 0] parcel_offset;

  // Cache tag match and access status.
  logic        cache_hit;
  // A line hit can supply adjacent RV32 words in a single clock.
  logic [63:0] cache_q;

  // Replacement way selection.
  logic [                      19:0] way_random;
  logic [ICACHE_WAYS           -1:0] fill_way_select;
  logic [ICACHE_WAYS           -1:0] fill_way_select_hold;

  // Compare returning transfer addresses against the pending cache access.
  logic biu_adro_eq_cache_adr_dly;
  logic flushing;
  logic filling;

  // Bus Interface State Machine Section
  logic [1:0] biufsm_state;

  // Bus interface command and status.
  logic [1:0] biucmd;

  // Acknowledge progress through the bus state machine.
  logic                              biufsm_ack;
  logic                              biufsm_err;
  logic                              biufsm_ack_write_way;  // BIU FSM should generate biufsm_ack on WRITE_WAY
  logic [BLK_BITS              -1:0] biu_buffer;
  logic [BURST_SIZE            -1:0] biu_buffer_valid;
  logic                              in_biubuffer;

  // Retain the address while a request is pending.
  logic [PLEN                  -1:0] biu_adri_hold;
  logic [XLEN                  -1:0] biu_d_hold;

  // Track progress through a multibeat transfer.
  logic [BURST_BITS            -1:0] burst_cnt;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  //////////////////////////////////////////////////////////////////////////////
  // Memory Interface State Machine
  //////////////////////////////////////////////////////////////////////////////

  // generate cache_* signals
  assign mem_be = size2be(mem_size_i, mem_vadr_i);

  // generate delayed mem_* signals
  always @(posedge clk_i, negedge rst_ni) begin : p_mem_vreq_dly
    if (!rst_ni) begin
      mem_vreq_dly <= 1'b0;
    end else if (clr_i) begin
      mem_vreq_dly <= 1'b0;
    end else begin
      mem_vreq_dly <= mem_vreq_i | (mem_vreq_dly & ~mem_ack_o);
    end
  end

  // Delay the physical request for tag comparison.
  always @(posedge clk_i, negedge rst_ni) begin : p_mem_preq_dly
    if (!rst_ni) begin
      mem_preq_dly <= 1'b0;
    end else if (clr_i) begin
      mem_preq_dly <= 1'b0;
    end else begin
      mem_preq_dly <= (mem_preq_i | mem_preq_dly) & ~mem_ack_o;
    end
  end

  // register memory signals
  always @(posedge clk_i) begin : p_mem_vadr_dly
    if (mem_vreq_i) begin
      mem_vadr_dly <= mem_vadr_i;
      mem_be_dly   <= mem_be;
    end
  end

  // Align the physical address with the cache lookup.
  always @(posedge clk_i) begin : p_mem_padr_dly
    if (mem_preq_i) begin
      mem_padr_dly <= mem_padr_i;
    end
  end

  // extract index bits from virtual address(es)
  assign vadr_idx     = mem_vadr_i[BLK_OFF_BITS+:IDX_BITS];
  assign vadr_dly_idx = mem_vadr_dly[BLK_OFF_BITS+:IDX_BITS];
  assign padr_idx     = mem_padr_i[BLK_OFF_BITS+:IDX_BITS];
  assign padr_dly_idx = mem_padr_dly[BLK_OFF_BITS+:IDX_BITS];

  // extract core_tag from physical address
  assign core_tag = mem_padr_i[PLEN-1-:TAG_BITS];

  // hold core_tag during filling. Prevents new mem_req (during fill) to mess up the 'tag' value
  always @(posedge clk_i) begin : p_core_tag_hold
    if (!filling) begin
      core_tag_hold <= core_tag;
    end
  end

  // hold flush until ready to service it
  always @(posedge clk_i, negedge rst_ni) begin : p_hold_flush
    if (!rst_ni) begin
      hold_flush <= 1'b0;
    end else begin
      hold_flush <= ~flushing & (flush_i | hold_flush);
    end
  end

  // State Machine
  always @(posedge clk_i, negedge rst_ni) begin : p_memfsm_state
    if (!rst_ni) begin
      memfsm_state <= ARMED;
      flushing     <= 1'b0;
      filling      <= 1'b0;
      biucmd       <= NOP;
    end else begin
      case (memfsm_state)
        ARMED: begin
          if (flush_i || hold_flush) begin
            memfsm_state <= FLUSH;
            flushing     <= 1'b1;
          end else
            if (mem_vreq_dly && !cache_hit && (mem_preq_i || mem_preq_dly)) begin  // it takes 1 cycle to read TAG
            // Load way
            memfsm_state <= WAIT4BIUCMD0;
            biucmd       <= READ_WAY;
            filling      <= 1'b1;
          end else begin
            biucmd <= NOP;
          end
        end
        FLUSH: begin
          if (flushrdy_i) begin
            memfsm_state <= RECOVER;  // allow to read new tag_idx
            flushing     <= 1'b0;
          end
        end
        WAIT4BIUCMD0: begin
          // A redirect during a fill may leave the pending address on another
          // set. Read its tags and data before acknowledging a hit.
          if (biufsm_err || biufsm_ack) begin
            memfsm_state <= RECOVER;
            biucmd       <= NOP;
            filling      <= 1'b0;
          end
        end
        RECOVER: begin
          // Allow DATA memory read after writing/filling
          memfsm_state <= ARMED;
          biucmd       <= NOP;
          filling      <= 1'b0;
        end
      endcase
    end
  end

  // address check, used in a few places
  assign biu_adro_eq_cache_adr_dly = (biu_adro_i[PLEN-1:BURST_LSB] == mem_padr_i[PLEN-1:BURST_LSB]);

  // signal downstream that data is ready
  always @(*) begin : p_mem_ack_o
    case (memfsm_state)
      ARMED: begin
        mem_ack_o = !flush_i & !hold_flush & mem_vreq_dly & (mem_preq_i | mem_preq_dly) & cache_hit;
      end
      WAIT4BIUCMD0: begin
        mem_ack_o = !flush_i & !hold_flush & mem_vreq_dly & (mem_preq_i | mem_preq_dly) & biu_ack_i &
          biu_adro_eq_cache_adr_dly;
      end
      default: begin
        mem_ack_o = 1'b0;
      end
    endcase
  end

  // signal downstream the BIU reported an error
  assign mem_err_o = biu_err_i;

  // Assign mem_q
  // Select the addressed lanes on the memory beat or the wider cache hit.
  assign parcel_offset = mem_vadr_dly[1+PARCEL_OFF_BITS : 1];  // [1 +: PARCEL_OFF_BITS] errors out

  always @(*) begin : p_mem_q_o
    case (memfsm_state)
      WAIT4BIUCMD0: begin
        mem_q_o = PARCEL_SIZE'(biu_q_i >> (parcel_offset * 16));
      end
      default: begin
        mem_q_o = PARCEL_SIZE'(cache_q >> (parcel_offset * 16));
      end
    endcase
  end

  //////////////////////////////////////////////////////////////////////////////
  // End Memory Interface State Machine
  //////////////////////////////////////////////////////////////////////////////

  //////////////////////////////////////////////////////////////////////////////
  // TAG and Data memory
  //////////////////////////////////////////////////////////////////////////////

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  // TAG
  generate
    // Replicate tag storage for each cache way.
    for (way = 0; way < ICACHE_WAYS; way = way + 1) begin : gen_ways_tag
      // TAG is stored in RAM
      pu_riscv_ram_1rw #(
        .ABITS     (IDX_BITS),
        .DBITS     (TAG_BITS),
        .TECHNOLOGY(TECHNOLOGY)
      ) u_tag_ram (
        .rst_ni(rst_ni),
        .clk_i (clk_i),
        .addr_i(tag_idx),
        .we_i  (tag_we[way]),
        .be_i  ({(TAG_BITS + 7) / 8{1'b1}}),
        .din_i (tag_in_tag[way]),
        .dout_o(tag_out_tag[way])
      );

      // tag-register for bypass (RAW hazard)
      always @(posedge clk_i) begin : p_tag_byp_tag
        if (tag_we[way]) begin
          tag_byp_tag[way] <= tag_in_tag[way];
          tag_byp_idx[way] <= tag_idx;
        end
      end

      // Valid is stored in DFF
      always @(posedge clk_i, negedge rst_ni) begin : p_tag_valid
        if (!rst_ni) begin
          tag_valid[way] <= 'h0;
        end else if (flush_i || hold_flush || flushing) begin
          // Do not revalidate a stale burst completing after FENCE.I.
          tag_valid[way] <= 'h0;
        end else if (tag_we[way]) begin
          tag_valid[way][tag_idx] <= tag_in_valid[way];
        end
      end

      assign tag_out_valid[way] = tag_valid[way][tag_idx_dly];

      // compare way-tag to TAG;
      assign way_hit[way] = tag_out_valid[way] &
        (core_tag == (tag_idx_dly == tag_byp_idx[way] ? tag_byp_tag[way] : tag_out_tag[way]));
    end
  endgenerate

  // Generate 'hit'
  assign cache_hit = |way_hit;  // & mem_vreq_dly;

  // DATA
  generate
    // Replicate data storage for each cache way.
    for (way = 0; way < ICACHE_WAYS; way = way + 1) begin : gen_ways_dat
      // Store the data array for this cache way.
      pu_riscv_ram_1rw #(
        .ABITS     (IDX_BITS),
        .DBITS     (BLK_BITS),
        .TECHNOLOGY(TECHNOLOGY)
      ) u_data_ram (
        .rst_ni(rst_ni),
        .clk_i (clk_i),
        .addr_i(dat_idx),
        .we_i  (dat_we[way]),
        .be_i  (dat_be),
        .din_i (dat_in),
        .dout_o(dat_out[way])
      );

    end
  endgenerate

  // Reduce the selected data ways without a packed-vector feedback path.
  always @(*) begin : p_select_way
    way_q_mux = '0;
    for (integer index = 0; index < ICACHE_WAYS; index++) begin
      way_q_mux = way_q_mux | (dat_out[index] & {BLK_BITS{way_hit[index]}});
    end
  end

  // get requested data (XLEN-size) from way_q_mux(BLK_BITS-size)
  assign in_biubuffer = mem_preq_dly ?
    (biu_adri_hold[PLEN-1:BLK_OFF_BITS] == mem_padr_dly[PLEN-1:BLK_OFF_BITS]) & biu_buffer_valid[dat_offset] :
    (biu_adri_hold[PLEN-1:BLK_OFF_BITS] == mem_padr_i[PLEN-1:BLK_OFF_BITS]) & biu_buffer_valid[dat_offset];

  assign cache_q = 64'((in_biubuffer ? biu_buffer : way_q_mux) >> (dat_offset * XLEN));

  //////////////////////////////////////////////////////////////////////////////
  // END TAG and Data memory
  //////////////////////////////////////////////////////////////////////////////

  //////////////////////////////////////////////////////////////////////////////
  // TAG and Data memory control signals
  //////////////////////////////////////////////////////////////////////////////

  // Random generator for RANDOM replacement algorithm
  always @(posedge clk_i, negedge rst_ni) begin : p_way_random
    if (!rst_ni) begin
      way_random <= 'h0;
    end else if (!filling) begin
      way_random <= {way_random[18:0], way_random[19] ~^ way_random[16]};
    end
  end

  // select which way to fill
  assign fill_way_select = (ICACHE_WAYS <= 1) ? 1 : 1 << (way_random % ICACHE_WAYS);

  // FILL / WRITE_WAYS use fill_way_select 1 cycle later
  always @(posedge clk_i) begin : p_fill_way_select_hold
    case (memfsm_state)
      ARMED: begin
        fill_way_select_hold <= fill_way_select;
      end
      default: begin
      end
    endcase
  end

  // TAG Index
  always @(*) begin : p_tag_idx
    case (memfsm_state)
      // TAG write
      WAIT4BIUCMD0: begin
        tag_idx = tag_idx_hold;
      end
      // TAG read
      FLUSH: begin
        tag_idx = '0;
      end
      // pending access or new access
      RECOVER: begin
        tag_idx = mem_vreq_dly ? vadr_dly_idx : vadr_idx;
      end
      default: begin
        tag_idx = vadr_idx;
      end  // current access
    endcase
  end

  // registered version, for tag_valid
  always @(posedge clk_i) begin : p_tag_idx_dly
    tag_idx_dly <= tag_idx;
  end

  // hold tag-idx; prevent new mem_vreq_i from messing up tag during filling
  always @(posedge clk_i) begin : p_tag_idx_hold
    case (memfsm_state)
      ARMED: begin
        if (mem_vreq_dly && !cache_hit) begin
          tag_idx_hold <= vadr_dly_idx;
        end
      end
      // pending access or current access
      RECOVER: begin
        tag_idx_hold <= mem_vreq_dly ? vadr_dly_idx : vadr_idx;
      end
      default: begin
      end
    endcase
  end

  generate
    // TAG Write Enable
    // Update tag during flushing    (clear valid bits)
    for (way = 0; way < ICACHE_WAYS; way = way + 1) begin : gen_way_we
      // Enable the tag array during a cache update.
      always @(*) begin : p_tag_we
        case (memfsm_state)
          default: begin
            tag_we[way] = filling & fill_way_select_hold[way] & biufsm_ack;
          end
        endcase
      end
    end

    // TAG Write Data
    for (way = 0; way < ICACHE_WAYS; way = way + 1) begin : gen_tag
      // clear valid tag during flushing and cache-coherency checks
      assign tag_in_valid[way] = ~flushing & ~biufsm_err;

      assign tag_in_tag[way] = core_tag_hold;
    end
  endgenerate

  // Shift amount for data
  assign dat_offset = mem_vadr_dly[BLK_OFF_BITS-1-:DAT_OFF_BITS];

  // DAT Byte Enable
  assign dat_be = {BLK_BITS / 8{1'b1}};

  // DAT Index
  always @(*) begin : p_dat_idx
    case (memfsm_state)
      ARMED: begin
        dat_idx = vadr_idx;
      end  // read access
           // read pending cycle or read new access
      RECOVER: begin
        dat_idx = mem_vreq_dly ? vadr_dly_idx : vadr_idx;
      end
      default: begin
        dat_idx = tag_idx_hold;
      end
    endcase
  end

  // delayed dat_idx
  always @(posedge clk_i) begin : p_dat_idx_dly
    dat_idx_dly <= dat_idx;
  end

  generate
    // DAT Write Enable
    for (way = 0; way < ICACHE_WAYS; way = way + 1) begin : gen_dat_we
      // Control writes to the data array.
      always @(*) begin : p_dat_we
        case (memfsm_state)
          WAIT4BIUCMD0: begin
            dat_we[way] = fill_way_select_hold[way] & biufsm_ack;  // write BIU data
          end
          default: begin
            dat_we[way] = 1'b0;
          end
        endcase
      end
    end
  endgenerate

  // DAT Write Data
  always @(*) begin : p_dat_in
    dat_in                                                      = biu_buffer;  // dat_in = biu_buffer
    dat_in[biu_adro_i[BLK_OFF_BITS-1-:DAT_OFF_BITS]*XLEN+:XLEN] = biu_q_i;  // except for last transaction
  end

  //////////////////////////////////////////////////////////////////////////////
  // TAG and Data memory control signals
  //////////////////////////////////////////////////////////////////////////////

  //////////////////////////////////////////////////////////////////////////////
  // Bus Interface State Machine
  //////////////////////////////////////////////////////////////////////////////
  assign biu_lock_o = 1'b0;
  assign biu_prot_o = (mem_prot_i | PROT_CACHEABLE);

  // Sequence requests to the bus interface.
  always @(posedge clk_i, negedge rst_ni) begin : p_biufsm_state
    if (!rst_ni) begin
      biufsm_state <= IDLE;
    end else begin
      case (biufsm_state)
        IDLE: begin
          case (biucmd)
            NOP: begin
              // do nothing
            end

            READ_WAY: begin
              // read a way from main memory
              if (biu_stb_ack_i) begin
                biufsm_state <= BURST;
              end else begin
                // BIU is not ready to start a new transfer
                biufsm_state <= WAIT4BIU;
              end
            end

            WRITE_WAY: begin
              // write way back to main memory
              if (biu_stb_ack_i) begin
                biufsm_state <= BURST;
              end else begin
                // BIU is not ready to start a new transfer
                biufsm_state <= WAIT4BIU;
              end
            end
            default: begin
              biufsm_state <= IDLE;
            end
          endcase
        end

        WAIT4BIU: begin
          if (biu_stb_ack_i) begin
            // BIU acknowledged burst transfer
            biufsm_state <= BURST;
          end
        end

        BURST: begin
          if (biu_err_i || (~|burst_cnt && biu_ack_i)) begin
            // write complete
            biufsm_state <= IDLE;  // TO-DO: detect if another BURST request is pending, skip IDLE
          end
        end
        default: begin
          biufsm_state <= IDLE;
        end
      endcase
    end
  end

  // write data
  always @(posedge clk_i) begin : p_biu_buffer
    case (biufsm_state)
      IDLE: begin
        biu_buffer       <= 'h0;
        biu_buffer_valid <= 'h0;
      end
      BURST: begin
        if (biu_ack_i) begin  // latch incoming data when transfer-acknowledged
          biu_buffer[biu_adro_i[BLK_OFF_BITS-1-:DAT_OFF_BITS]*XLEN+:XLEN] <= biu_q_i;
          biu_buffer_valid[biu_adro_i[BLK_OFF_BITS-1-:DAT_OFF_BITS]]      <= 1'b1;
        end
      end
      default: begin
      end
    endcase
  end

  // acknowledge burst to memfsm
  always @(*) begin : p_biufsm_ack
    case (biufsm_state)
      BURST: begin
        biufsm_ack = (~|burst_cnt & biu_ack_i) | biu_err_i;
      end
      default: begin
        biufsm_ack = 1'b0;
      end
    endcase
  end

  // Count accepted transfers in a burst.
  always @(posedge clk_i) begin : p_burst_cnt
    case (biufsm_state)
      IDLE: begin
        case (biucmd)
          READ_WAY: begin
            burst_cnt <= {BURST_BITS{1'b1}};
          end
          WRITE_WAY: begin
            burst_cnt <= {BURST_BITS{1'b1}};
          end
          default: begin
            burst_cnt <= '0;
          end
        endcase
      end
      BURST: begin
        if (biu_ack_i) begin
          burst_cnt <= burst_cnt - 1;
        end
      end
      // Keep the loaded count until the bus accepts the request.
      default: begin
      end
    endcase
  end

  assign biufsm_err = biu_err_i;

  // output BIU signals asynchronously for speed reasons. BIU will synchronize ...
  assign biu_d_o  = 'h0;
  assign biu_we_o = 1'b0;

  // Drive the bus request strobe.
  always @(*) begin : p_biu_stb_o
    case (biufsm_state)
      IDLE: begin
        case (biucmd)
          NOP: begin
            biu_stb_o  = 1'b0;
            biu_adri_o = 'x;
          end
          READ_WAY: begin
            biu_stb_o  = 1'b1;
            biu_adri_o = {mem_padr_dly[PLEN-1 : BURST_LSB], {BURST_LSB{1'b0}}};
          end
          default: begin
            biu_stb_o  = 1'b0;
            biu_adri_o = '0;
          end
        endcase
      end
      WAIT4BIU: begin
        // stretch biu_*_o signals until BIU acknowledges strobe
        biu_stb_o  = 1'b1;
        biu_adri_o = biu_adri_hold;
      end
      BURST: begin
        biu_stb_o  = 1'b0;
        biu_adri_o = 'x;  // don't care
      end
      default: begin
        biu_stb_o  = 1'b0;
        biu_adri_o = 'x;  // don't care
      end
    endcase
  end

  // store biu_we/adri/d used when stretching biu_stb
  always @(posedge clk_i) begin : p_biu_adri_hold
    if (biufsm_state == IDLE) begin
      biu_adri_hold <= biu_adri_o;
      biu_d_hold    <= biu_d_o;
    end
  end

  // transfer size
  assign biu_size_o = XLEN == 64 ? DWORD : WORD;

  // burst length
  assign biu_type_o = BURST_SIZE == 16 ? WRAP16 : BURST_SIZE == 8 ? WRAP8 : WRAP4;
endmodule
