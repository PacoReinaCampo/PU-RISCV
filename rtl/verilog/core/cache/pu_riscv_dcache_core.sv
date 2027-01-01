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
//              Data cache core                                               //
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

// Maintain the data cache tags, fill buffers and write-through path to the BIU.
module pu_riscv_dcache_core #(
  // Processor word width in bits.
  parameter XLEN = 64,
  parameter PLEN = 64,

  // Data cache capacity in KiB.
  parameter DCACHE_SIZE        = 64,
  parameter DCACHE_BLOCK_SIZE  = 64,
  parameter DCACHE_WAYS        = 2,
  parameter DCACHE_REPLACE_ALG = 0,

  // Memory implementation selected by the platform.
  parameter TECHNOLOGY = "GENERIC"
) (
  // Active-low reset and rising-edge clock.
  input wire rst_ni,
  input wire clk_i,

  // CPU side
  input  wire            mem_vreq_i,
  input  wire            mem_preq_i,
  input  wire [XLEN-1:0] mem_vadr_i,
  input  wire [PLEN-1:0] mem_padr_i,
  input  wire [     2:0] mem_size_i,
  input                  mem_lock_i,
  input  wire [     2:0] mem_prot_i,
  input  wire [XLEN-1:0] mem_d_i,
  input  wire            mem_we_i,
  output reg  [XLEN-1:0] mem_q_o,
  output reg             mem_ack_o,
  output reg             mem_err_o,
  input  wire            flush_i,
  output reg             flushrdy_o,

  // To BIU
  output reg             biu_stb_o,      // access request
  input  wire            biu_stb_ack_i,  // access acknowledge
  input  wire            biu_d_ack_i,    // BIU needs new data (biu_d_o)
  output reg  [PLEN-1:0] biu_adri_o,     // access start address
  input  wire [PLEN-1:0] biu_adro_i,
  output reg  [     2:0] biu_size_o,     // transfer size
  output reg  [     2:0] biu_type_o,     // burst type
  output reg             biu_lock_o,     // locked transfer
  output reg  [     2:0] biu_prot_o,     // protection bits
  output reg             biu_we_o,       // write enable
  output reg  [XLEN-1:0] biu_d_o,        // write data
  input  wire [XLEN-1:0] biu_q_i,        // read data
  input  wire            biu_ack_i,      // transfer acknowledge
  input  wire            biu_err_i       // transfer error
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // A read miss returns its critical beat immediately. Keep the filling line
  // separate from the next physical request until the last beat is committed.
  localparam SETS = DCACHE_SIZE * 1024 / DCACHE_BLOCK_SIZE / DCACHE_WAYS;
  localparam WORDS = DCACHE_BLOCK_SIZE * 8 / XLEN;
  localparam LANE_BITS = $clog2(XLEN / 8);
  // Split physical addresses into tag, set and block offset fields.
  localparam LINE_BITS = $clog2(DCACHE_BLOCK_SIZE);
  // The set index selects a line within each way. The remaining bits form the tag.
  localparam SET_BITS = $clog2(SETS);
  // Only the high physical bits participate in a tag match.
  localparam TAG_BITS = PLEN - LINE_BITS - SET_BITS;
  // Pack all replacement pointers so reset is a single register assignment.
  localparam integer WAY_BITS = DCACHE_WAYS > 1 ? $clog2(DCACHE_WAYS) : 1;
  // Separate command acceptance from the completion of a refill or a write.
  localparam STATE_IDLE = 2'b00;
  localparam STATE_REQUEST = 2'b01;
  localparam STATE_RECEIVE = 2'b10;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Tags, replacement pointers and lines are indexed by physical set.
  wire  [TAG_BITS-1:0]               way_tag [0:DCACHE_WAYS-1];
  // Only valid entries participate in the lookup. The tag memories need no reset.
  logic [    SETS-1:0]               valid   [0:DCACHE_WAYS-1];
  // Each way reads the same physical set in parallel with the tag comparison.
  wire  [    XLEN-1:0]               way_data[0:DCACHE_WAYS-1];
  // Remember the next replacement way independently for each set.
  logic [    SETS-1:0][WAY_BITS-1:0] victim;

  // Payload captured one cycle before PMA qualifies the address.
  logic [         2:0] saved_size;
  logic [         2:0] saved_prot;
  logic [    XLEN-1:0] saved_data;
  logic                saved_we;
  logic                saved_lock;
  logic                pending;
  logic [    PLEN-1:0] pending_address;
  // Hold the request across refill beats and extract the physical lookup fields.
  wire  [    PLEN-1:0] address = pending ? pending_address : mem_padr_i;
  wire  [TAG_BITS-1:0] tag = address[PLEN-1:LINE_BITS+SET_BITS];
  wire  [        31:0] set_index = 32'((address >> LINE_BITS) % PLEN'(SETS));
  wire  [        31:0] word_index = 32'(address[LINE_BITS-1:LANE_BITS]);

  // Only a fully received line may become valid.
  logic   [     1:0] state;
  logic   [PLEN-1:0] transfer_address;
  logic   [XLEN-1:0] transfer_data;
  logic   [XLEN-1:0] first_beat;
  logic   [     2:0] transfer_size;
  logic   [     2:0] transfer_prot;
  logic              transfer_lock;
  logic              transfer_write;
  logic              flush_pending;
  integer            transfer_way;
  integer            beat_count;
  integer            hit_way;
  // Select the pending refill set and the word returned on the current beat.
  wire    [    31:0] transfer_set = 32'((transfer_address >> LINE_BITS) % PLEN'(SETS));
  wire    [    31:0] beat = 32'(biu_adro_i[LINE_BITS-1:LANE_BITS]);
  wire               lookup = state == STATE_IDLE && (pending || mem_preq_i);
  wire               read_hit = lookup && !saved_we && hit_way >= 0;
  wire               critical = transfer_address[PLEN-1:LANE_BITS] == biu_adro_i[PLEN-1:LANE_BITS];

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Share the write port between acknowledged refills and write-through hits.
  // Invalid lines need no reset. Separate byte enables preserve narrow stores.
  wire [31:0] read_index = set_index * WORDS + word_index;
  wire [31:0] write_index;
  assign write_index = transfer_set * WORDS + (transfer_write ? 32'(transfer_address[LINE_BITS-1:LANE_BITS]) : beat);
  // Acknowledge one beat at a time and suppress writes on errors.
  wire [XLEN-1:0] write_data = transfer_write ? transfer_data : biu_q_i;
  wire            write_valid = rst_ni && state == STATE_RECEIVE && biu_ack_i && !biu_err_i;

  generate
    // An independent memory per way avoids selecting the read address through the tag path.
    for (genvar bank = 0; bank < DCACHE_WAYS; bank = bank + 1) begin : gen_data_way
      // A single write address per way keeps the tag array in distributed RAM.
      logic [TAG_BITS-1:0] line_tag[0:SETS-1];
      // Publish the tag only with the final successful refill beat.
      always @(posedge clk_i) begin : p_write_tag
        if (write_valid && !transfer_write && beat_count == WORDS - 1 && transfer_way == bank) begin
          line_tag[transfer_set] <= transfer_address[PLEN-1:LINE_BITS+SET_BITS];
        end
      end
      assign way_tag[bank] = line_tag[set_index];

      // Store hits update only the addressed lanes. Refills replace all lanes.
      for (genvar lane = 0; lane < XLEN / 8; lane = lane + 1) begin : gen_data_lane
        // The unregistered read preserves the hit response cycle.
        logic [7:0] bytes    [0:SETS*WORDS-1];
        // Writes affect only lanes within the addressed transfer.
        wire        selected;
        assign selected = !transfer_write ||
          (lane >> transfer_size) == (32'(transfer_address[LANE_BITS-1:0]) >> transfer_size);

        // Bus errors and stores that missed the cache leave the array unchanged.
        always @(posedge clk_i) begin : p_write_lane
          if (write_valid && transfer_way == bank && selected) begin
            bytes[write_index] <= write_data[lane*8+:8];
          end
        end
        assign way_data[bank][lane*8+:8] = bytes[read_index];
      end
    end
  endgenerate

  // Compare all ways against the requested physical page and line.
  always @(*) begin : p_lookup
    hit_way = -1;
    for (integer way = 0; way < DCACHE_WAYS; way = way + 1) begin
      if (valid[way][set_index] && way_tag[way] == tag) begin
        hit_way = way;
      end
    end
  end

  assign biu_stb_o  = state == STATE_REQUEST;
  assign biu_adri_o = transfer_write ? transfer_address : (transfer_address >> LANE_BITS) << LANE_BITS;
  assign biu_size_o = transfer_write ? transfer_size : (XLEN == 64 ? DWORD : WORD);
  assign biu_type_o = transfer_write ? SINGLE : (WORDS == 16 ? WRAP16 : WORDS == 8 ? WRAP8 : WRAP4);
  assign biu_lock_o = transfer_lock;
  assign biu_prot_o = transfer_prot | PROT_CACHEABLE;
  assign biu_we_o   = transfer_write;
  assign biu_d_o    = transfer_write ? transfer_data : first_beat;
  assign mem_q_o    = read_hit ? way_data[hit_way] : biu_q_i;
  assign mem_ack_o  = read_hit || (state == STATE_RECEIVE && biu_ack_i && !biu_err_i && (transfer_write || critical));
  assign mem_err_o  = state != STATE_IDLE && biu_err_i;
  assign flushrdy_o = !(flush_i || flush_pending);

  // Write through to memory, updating hit bytes only after a successful store.
  // This also keeps page tables and self-modifying code visible to other ports.
  always @(posedge clk_i or negedge rst_ni) begin : p_cache
    if (!rst_ni) begin
      state          <= STATE_IDLE;
      pending        <= 1'b0;
      flush_pending  <= 1'b0;
      transfer_write <= 1'b0;
      transfer_lock  <= 1'b0;
      transfer_prot  <= '0;
      first_beat     <= '0;
      for (integer way = 0; way < DCACHE_WAYS; way = way + 1) begin
        valid[way] <= '0;
      end
      victim <= '0;
    end else begin
      if (mem_vreq_i) begin
        saved_size <= mem_size_i;
        saved_prot <= mem_prot_i;
        saved_lock <= mem_lock_i;
        saved_we   <= mem_we_i;
        saved_data <= mem_d_i;
      end
      if (mem_preq_i && state != STATE_IDLE) begin
        pending         <= 1'b1;
        pending_address <= mem_padr_i;
      end
      if (flush_i) begin
        flush_pending <= 1'b1;
      end
      case (state)
        STATE_IDLE: begin
          if (flush_i || flush_pending) begin
            for (integer way = 0; way < DCACHE_WAYS; way = way + 1) begin
              valid[way] <= '0;
            end
            flush_pending <= 1'b0;
          end
          if (lookup) begin
            pending <= 1'b0;
            if (!read_hit) begin
              transfer_address <= address;
              transfer_data    <= saved_data;
              transfer_lock    <= saved_lock;
              transfer_size    <= saved_size;
              transfer_prot    <= saved_prot;
              transfer_write   <= saved_we;
              beat_count       <= 0;
              state            <= STATE_REQUEST;
              if (saved_we) begin
                transfer_way <= hit_way;
              end else begin
                transfer_way                        <= 32'(victim[set_index]);
                valid[victim[set_index]][set_index] <= 1'b0;
              end
            end
          end
        end
        STATE_REQUEST: begin
          if (biu_err_i) begin
            state <= STATE_IDLE;
          end else if (biu_stb_ack_i) begin
            state <= STATE_RECEIVE;
          end
        end
        STATE_RECEIVE: begin
          if (biu_err_i) begin
            state <= STATE_IDLE;
          end else if (biu_ack_i) begin
            if (transfer_write) begin
              state <= STATE_IDLE;
            end else begin
              if (beat_count == 0) begin
                first_beat <= biu_q_i;
              end
              if (beat_count == WORDS - 1) begin
                valid[transfer_way][transfer_set] <= 1'b1;
                victim[transfer_set]              <= WAY_BITS'((transfer_way + 1) % DCACHE_WAYS);
                state                             <= STATE_IDLE;
              end else begin
                beat_count <= beat_count + 1;
              end
            end
          end
        end
        default: begin
          state <= STATE_IDLE;
        end
      endcase
    end
  end
endmodule
