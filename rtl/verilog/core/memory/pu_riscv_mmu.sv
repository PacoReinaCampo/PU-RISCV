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
//              MMU                                                           //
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

module pu_riscv_mmu #(
  // Processor word size and associated interface widths.
  parameter XLEN = 64,
  parameter PLEN = 64
) (
  // Reset and clock inputs.
  input wire rst_ni,
  input wire clk_i,
  input wire clr_i,   // clear pending request


  // input  wire  [XLEN-1:0] st_satp;

  // CPU side
  input wire            vreq_i,   // Request from CPU
  input wire [PLEN-1:0] vadr_i,   // Translated physical address from the page walker
  input wire [     2:0] vsize_i,
  input wire            vlock_i,
  input wire [     2:0] vprot_i,
  input wire            vwe_i,
  input wire [XLEN-1:0] vd_i,

  // Memory system side
  output reg             preq_o,
  output reg  [PLEN-1:0] padr_o,   // Physical Memory Address
  output reg  [     2:0] psize_o,
  output reg             plock_o,
  output reg  [     2:0] pprot_o,
  output reg             pwe_o,
  output reg  [XLEN-1:0] pd_o,
  input  wire [XLEN-1:0] pq_i,
  input  wire            pack_i,

  // Translation fault status.
  output reg page_fault_o
);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Present the translated physical address.
  always @(posedge clk_i) begin : p_padr_o
    if (vreq_i) begin
      padr_o <= vadr_i;
    end
  end


  // Clearing the pipeline suppresses the forwarded request for this cycle.
  always @(posedge clk_i) begin : p_preq_o
    if (clr_i) begin
      preq_o <= 1'b0;
    end else begin
      preq_o <= vreq_i;
    end
  end

  // Forward transfer size and protection attributes.
  always @(posedge clk_i) begin : p_psize_o
    psize_o <= vsize_i;
    plock_o <= vlock_i;
    pprot_o <= vprot_i;
    pwe_o   <= vwe_i;
  end

  // MMU does not write data
  always @(posedge clk_i) begin : p_pd_o
    pd_o <= vd_i;
  end


  // The walker terminates faults before this physical pipeline register.
  assign page_fault_o = 1'b0;
endmodule

// Sv32/Sv39 translation for one outstanding request. The small translation
// cache also tags the privilege, access type, permissions and full SATP.
// A/D management is software assisted. A fault never issues the final access.
module pu_riscv_page_walk #(
  // Size the virtual and physical addresses and select the fetch or data access policy.
  parameter XLEN        = 64,
  parameter PLEN        = 64,
  parameter INSTRUCTION = 0
) (
  // The walker accepts a tagged request and issues one physical PTE read at a time.
  input  wire              clk_i,
  input  wire              rst_ni,
  input  wire              clear_i,
  input  wire              fence_i,
  input  wire [  XLEN+4:0] context_i,
  input  wire [       1:0] privilege_i,
  input  wire              request_i,
  input  wire [2*XLEN+4:0] payload_i,
  output wire              valid_o,
  output wire [2*XLEN+4:0] payload_o,
  output wire [  PLEN-1:0] address_o,
  output wire              fault_o,
  output wire              access_error_o,
  input  wire              denied_i,
  output wire              read_o,
  output wire [  PLEN-1:0] pointer_o,
  input  wire              grant_i,
  input  wire              done_i,
  input  wire              error_i,
  input  wire [  XLEN-1:0] entry_i
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Select the VPN and PTE widths for Sv32 and Sv39.
  localparam VPN_BITS = XLEN == 32 ? 10 : 9;
  localparam ROOT_LEVEL = XLEN == 32 ? 1 : 2;
  localparam PPN_BITS = XLEN == 32 ? 22 : 44;
  localparam ENTRY_SHIFT = XLEN == 32 ? 2 : 3;
  localparam STATE_IDLE = 0;
  localparam STATE_ISSUE = 1;
  localparam STATE_WAIT_DATA = 2;
  localparam STATE_REPLAY = 3;
  localparam STATE_FAULT = 4;
  localparam STATE_ACCESS_ERROR = 5;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Hold translation state and the last usable frame across memory stalls.
  logic [       2:0] phase;
  logic [       1:0] depth;
  logic [      63:0] base;
  logic [2*XLEN+4:0] saved;
  logic [  XLEN+4:0] tag;
  logic [       1:0] mode;
  logic [ PLEN-1:12] frame;
  logic              cached;
  logic              cancelled;
  // Decode the saved and current requests independently for translation replay.
  wire  [  XLEN-1:0] satp = context_i[XLEN+4:5];
  wire  [  XLEN-1:0] va = payload_i[2*XLEN+4:XLEN+5];
  wire  [  XLEN-1:0] prior_va = saved[2*XLEN+4:XLEN+5];
  wire  [       1:0] effective = !INSTRUCTION && context_i[4] ? context_i[3:2] : privilege_i;
  wire  [      63:0] extended_va = va;
  wire  [      63:0] extended_pte = entry_i;
  wire  [      63:0] root = {satp[PPN_BITS-1:0], 12'b0};
  wire  [      63:0] next_base = {entry_i[PPN_BITS+9:10], 12'b0};
  wire  [      63:0] index_mask = (64'd1 << VPN_BITS) - 1;
  wire  [      63:0] offset_mask = (64'd1 << (12 + VPN_BITS * depth)) - 1;
  wire  [      63:0] leaf = next_base | (prior_va & offset_mask);
  wire  [      63:0] pointer = base | (((prior_va >> (12 + VPN_BITS * depth)) & index_mask) << ENTRY_SHIFT);
  wire               noncanonical = XLEN == 64 && extended_va[63:39] != {25{extended_va[38]}};
  wire               bad_mode = XLEN == 64 && satp[XLEN-1-:4] != 8;
  wire               hit;
  assign hit = cached && !fence_i && tag == context_i && mode == effective && saved[XLEN] == payload_i[XLEN] &&
    prior_va[XLEN-1:12] == va[XLEN-1:12];
  // Validate the PTE encoding, user mode, access rights and dirty status before replay.
  wire invalid = !entry_i[0] || (!entry_i[1] && entry_i[2]) || |extended_pte[63:54] || |(next_base >> PLEN);
  wire readable = entry_i[1] || (tag[0] && entry_i[3]);
  wire permitted = INSTRUCTION ? entry_i[3] : saved[XLEN] ? entry_i[2] && entry_i[7] : readable;
  wire user_ok = mode == 0 ? entry_i[4] : !entry_i[4] || (!INSTRUCTION && tag[1]);
  // Unconnected legacy instances have no translation context.
  wire active = (satp[XLEN-1] === 1'b1) && effective != 3;
  assign valid_o = !clear_i && ((request_i && (!active || hit)) || phase == STATE_REPLAY);
  assign payload_o = phase == STATE_REPLAY || phase == STATE_FAULT || phase == STATE_ACCESS_ERROR ? saved : payload_i;
  assign address_o = phase == STATE_REPLAY ? {frame, prior_va[11:0]} : active ? {frame, va[11:0]} : va;
  assign access_error_o = phase == STATE_ACCESS_ERROR;
  assign fault_o = phase == STATE_FAULT && !clear_i;
  assign pointer_o = pointer[PLEN-1:0];
  assign read_o = phase == STATE_ISSUE && !clear_i && !cancelled;

  // Drain a cancelled BIU response before launching a replacement walk.
  always @(posedge clk_i or negedge rst_ni) begin : p_page_walk
    if (!rst_ni) begin
      phase     <= STATE_IDLE;
      cached    <= 0;
      cancelled <= 0;
      base      <= 0;
      depth     <= 0;
      frame     <= 0;
      saved     <= 0;
      tag       <= 0;
      mode      <= 0;
    end else begin
      if (fence_i) begin
        cached <= 0;
      end
      if (clear_i) begin
        phase <= STATE_IDLE;
        cancelled <= (cancelled || phase == STATE_WAIT_DATA || (phase == STATE_ISSUE && grant_i)) && !done_i &&
          !error_i;
      end else begin
        if (done_i || error_i) begin
          cancelled <= 0;
        end
        case (phase)
          STATE_IDLE: begin
            if (request_i && active && !hit) begin
              saved  <= payload_i;
              tag    <= context_i;
              mode   <= effective;
              base   <= root;
              cached <= 0;
              depth  <= ROOT_LEVEL;
              phase  <= noncanonical || bad_mode || |(root >> PLEN) ? STATE_FAULT : STATE_ISSUE;
            end
          end
          STATE_ISSUE: begin
            if (denied_i) begin
              phase <= STATE_ACCESS_ERROR;
            end else if (grant_i && !cancelled) begin
              phase <= STATE_WAIT_DATA;
            end
          end
          STATE_WAIT_DATA: begin
            if (done_i || error_i) begin
              if (error_i) begin
                phase <= STATE_ACCESS_ERROR;
              end else if (invalid) begin
                phase <= STATE_FAULT;
              end else if (entry_i[1] || entry_i[3]) begin
                if (!permitted || !user_ok || !entry_i[6] || |(next_base & offset_mask)) begin
                  phase <= STATE_FAULT;
                end else begin
                  frame  <= leaf[PLEN-1:12];
                  cached <= INSTRUCTION && !fence_i;
                  phase  <= STATE_REPLAY;
                end
              end else if (depth == 0 || entry_i[7] || entry_i[6] || entry_i[4]) begin
                phase <= STATE_FAULT;
              end else begin
                base  <= next_base;
                depth <= depth - 1'b1;
                phase <= STATE_ISSUE;
              end
            end
          end
          default: begin
            phase <= STATE_IDLE;
          end
        endcase
      end
    end
  end
endmodule
