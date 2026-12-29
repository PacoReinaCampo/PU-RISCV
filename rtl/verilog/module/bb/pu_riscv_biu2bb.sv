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
//              BIU to BackBone adapter                                       //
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
//   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_biu_verilog_pkg::*;

// Translate processor BIU requests to BackBone Extended transfers and return completion status.
module pu_riscv_biu2bb #(
  // Processor word width in bits.
  parameter XLEN = 64,
  parameter PLEN = 64
) (
  // Active-low reset for the bus interface.
  input wire HRESETn,
  // Clock for the processor and memory links.
  input wire HCLK,

  // BB-Extended Bus
  output reg               req_valid,
  output reg  [ PLEN -1:0] req_addr,
  input  wire [ XLEN -1:0] rsp_rdata,
  output reg  [ XLEN -1:0] req_wdata,
  output reg               req_write,
  output reg               rsp_ready,
  output reg  [XLEN/8-1:0] req_strb,
  input  wire              rsp_valid,
  input  wire              req_ready,
  input  wire              rsp_error,

  // BIU Bus (Core ports)
  input  wire             biu_stb_i,      // strobe
  output reg              biu_stb_ack_o,  // strobe acknowledge; can send new strobe
  output reg              biu_d_ack_o,    // data acknowledge (send new biu_d_i); for pipelined buses
  input  wire [PLEN -1:0] biu_adri_i,
  output reg  [PLEN -1:0] biu_adro_o,
  input  wire [      2:0] biu_size_i,     // transfer size
  input  wire [      2:0] biu_type_i,     // burst type
  input  wire [      2:0] biu_prot_i,     // protection
  // Lock, write direction and data for the current request.
  input  wire             biu_lock_i,
  input  wire             biu_we_i,
  input  wire [XLEN -1:0] biu_d_i,
  output reg  [XLEN -1:0] biu_q_o,
  output reg              biu_ack_o,      // transfer acknowledge
  output reg              biu_err_o       // transfer error
);

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // BBE-1.0 uses a synchronous reset, derived from the core's HRESETn.
  // The target sees an aligned address. The BIU retains the byte offset.
  wire reset = !HRESETn;

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Byte lanes per processor word.
  localparam integer LANES = XLEN / 8;
  localparam integer OFFSET = $clog2(LANES);

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Transaction state encodings for the bus adapter.
  typedef enum logic [1:0] {
    IDLE,
    SEND_REQUEST,
    WAIT_RESPONSE,
    REJECT
  } state_t;
  // Current transfer phase and captured request fields.
  state_t            state;
  // Address bits used for memory selection.
  logic   [PLEN-1:0] address;
  // Low address bits allowed to change in a wrapping burst.
  logic   [PLEN-1:0] wrap_mask;
  logic   [     2:0] size;
  logic   [     3:0] remaining;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Fixed BIU bursts become 4, 8 or 16 independent BB-Extended transfers.
  function automatic [3:0] extra_beats(input [2:0] kind);  // BIU burst encoding
    case (kind)
      WRAP4, INCR4: begin
        extra_beats = 3;
      end
      WRAP8, INCR8: begin
        extra_beats = 7;
      end
      WRAP16, INCR16: begin
        extra_beats = 15;
      end
      default: begin
        extra_beats = 0;
      end
    endcase
  endfunction

  // Number of bytes covered by the active transfer.
  wire [PLEN-1:0] bytes_requested = PLEN'(1) << biu_size_i;
  wire [PLEN-1:0] next_address;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign next_address = (address & ~wrap_mask) | ((address + (PLEN'(1) << size)) & wrap_mask);
  // Select the participating lanes.
  wire [LANES-1:0] mask = ~({LANES{1'b1}} << (1 << size));
  wire             complete = rsp_ready && rsp_valid;

  assign req_valid     = !reset && state == SEND_REQUEST;
  assign rsp_ready     = !reset && state == WAIT_RESPONSE;
  assign req_addr      = {address[PLEN-1:OFFSET], {OFFSET{1'b0}}};
  assign req_strb      = req_write ? mask << address[OFFSET-1:0] : '0;
  assign biu_adro_o    = address;
  assign biu_q_o       = rsp_rdata;
  assign biu_stb_ack_o = HRESETn && state == IDLE && biu_stb_i;
  assign biu_ack_o     = complete && !rsp_error;
  assign biu_err_o     = (!reset && state == REJECT) || (complete && rsp_error);
  assign biu_d_ack_o   = biu_ack_o && req_write && remaining != 0;

  // Issue one request per beat and wait for its response before advancing.
  always @(posedge HCLK) begin : p_bb_transfer
    if (reset) begin
      state     <= IDLE;
      address   <= '0;
      req_write <= 1'b0;
      req_wdata <= '0;
      size      <= '0;
      remaining <= '0;
      wrap_mask <= '0;
    end else begin
      case (state)
        IDLE: begin
          if (biu_stb_i) begin
            address   <= biu_adri_i;
            req_write <= biu_we_i;
            req_wdata <= biu_d_i;
            size      <= biu_size_i;
            remaining <= extra_beats(biu_type_i);
            wrap_mask <= biu_type_i[0] ? '1 : ((PLEN'(extra_beats(biu_type_i)) + 1'b1) << biu_size_i) - 1'b1;
            // BB-Extended has no lock or exclusive access mechanism.
            if (biu_lock_i || biu_size_i > OFFSET || (biu_adri_i & (bytes_requested - 1'b1)) != 0) begin
              state <= REJECT;
            end else begin
              state <= SEND_REQUEST;
            end
          end
        end
        SEND_REQUEST: begin
          if (req_ready) begin
            state <= WAIT_RESPONSE;
          end
        end
        WAIT_RESPONSE: begin
          if (rsp_valid) begin
            if (rsp_error || remaining == 0) begin
              state <= IDLE;
            end else begin
              remaining <= remaining - 1'b1;
              address   <= next_address;
              if (req_write) begin
                req_wdata <= biu_d_i;
              end
              state <= SEND_REQUEST;
            end
          end
        end
        default: begin
          state <= IDLE;
        end
      endcase
    end
  end
endmodule
