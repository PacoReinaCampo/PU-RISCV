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
//              BIU to Wishbone adapter                                       //
//              WishBone B4 Bus Interface                                     //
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

import peripheral_wb_verilog_pkg::*;
import peripheral_biu_verilog_pkg::*;

// Translate processor BIU requests to Wishbone Classic transfers and return completion status.
module pu_riscv_biu2wb #(
  // Processor word width in bits.
  parameter XLEN = 64,
  parameter PLEN = 64
) (
  // Rising bus clock and asynchronous active-low reset.
  input wire hclk,
  input wire hresetn,

  // WishBone control and address.
  output reg               wb_cyc_o,
  output reg               wb_stb_o,
  output reg               wb_we_o,
  output reg  [ PLEN -1:0] wb_adr_o,
  output reg  [XLEN/8-1:0] wb_sel_o,
  output reg  [       2:0] wb_cti_o,
  output reg  [       1:0] wb_bte_o,
  // WishBone data.
  input  wire [ XLEN -1:0] wb_dat_i,
  output reg  [ XLEN -1:0] wb_dat_o,
  // WishBone termination and flow control.
  input  wire              wb_ack_i,
  input  wire              wb_err_i,
  input  wire [       2:0] wb_rty_i,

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
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // The byte-addressed port uses one Wishbone Classic cycle per BIU beat.
  // CYC and STB remain high until termination. Each retry has an idle gap.
  localparam integer LANES = XLEN / 8;
  localparam integer OFFSET = $clog2(LANES);

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Transaction state encodings for the bus adapter.
  typedef enum logic [1:0] {
    IDLE,
    TRANSFER,
    GAP,
    REJECT
  } state_t;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Current transfer phase and captured request fields.
  state_t            state;
  // Low address bits allowed to change in a wrapping burst.
  logic   [PLEN-1:0] wrap_mask;
  logic   [     2:0] size;
  logic   [     3:0] remaining;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Count the beats remaining after the first transfer.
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

  // Keep the legacy three-bit retry input. Any asserted bit requests replay.
  wire             retry = |wb_rty_i;
  wire [ PLEN-1:0] transfer_bytes = PLEN'(1) << biu_size_i;
  wire [LANES-1:0] mask = ~({LANES{1'b1}} << (1 << size));
  wire [ PLEN-1:0] next_address;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign next_address = (wb_adr_o & ~wrap_mask) | ((wb_adr_o + (PLEN'(1) << size)) & wrap_mask);

  assign wb_stb_o      = state == TRANSFER;
  assign wb_cyc_o      = wb_stb_o;
  assign wb_cti_o      = WB_CTI_CLASSIC;
  assign wb_bte_o      = WB_BTE_LINEAR;
  assign wb_sel_o      = mask << wb_adr_o[OFFSET-1:0];
  assign biu_stb_ack_o = hresetn && state == IDLE && biu_stb_i;
  assign biu_adro_o    = wb_adr_o;
  assign biu_q_o       = wb_dat_i;
  assign biu_err_o     = state == REJECT || (wb_stb_o && wb_err_i);
  assign biu_ack_o     = wb_stb_o && wb_ack_i && !wb_err_i && !retry;
  assign biu_d_ack_o   = biu_ack_o && wb_we_o && remaining != 0;

  // Hold the Wishbone cycle through the transfer handshake.
  always @(posedge hclk or negedge hresetn) begin : p_wishbone_cycle
    if (!hresetn) begin
      state     <= IDLE;
      wb_adr_o  <= '0;
      wb_dat_o  <= '0;
      wb_we_o   <= 1'b0;
      size      <= '0;
      remaining <= '0;
      wrap_mask <= '0;
    end else begin
      case (state)
        IDLE: begin
          if (biu_stb_i) begin
            wb_adr_o  <= biu_adri_i;
            wb_dat_o  <= biu_d_i;
            wb_we_o   <= biu_we_i;
            size      <= biu_size_i;
            remaining <= extra_beats(biu_type_i);
            wrap_mask <= biu_type_i[0] ? '1 : ((PLEN'(extra_beats(biu_type_i)) + 1'b1) << biu_size_i) - 1'b1;
            // This port exposes no LOCK or protection tags.
            if (biu_lock_i || biu_size_i > OFFSET || (biu_adri_i & (transfer_bytes - 1'b1)) != 0) begin
              state <= REJECT;
            end else begin
              state <= TRANSFER;
            end
          end
        end
        TRANSFER: begin
          if (wb_err_i) begin
            state <= IDLE;
          end else if (retry) begin
            state <= GAP;
          end else if (wb_ack_i) begin
            if (remaining == 0) begin
              state <= IDLE;
            end else begin
              remaining <= remaining - 1'b1;
              wb_adr_o  <= next_address;
              if (wb_we_o) begin
                wb_dat_o <= biu_d_i;
              end
              state <= GAP;
            end
          end
        end
        GAP: begin
          state <= TRANSFER;
        end
        default: begin
          state <= IDLE;
        end
      endcase
    end
  end
endmodule
