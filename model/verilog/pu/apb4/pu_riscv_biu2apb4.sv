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
//              BIU to APB4 adapter                                           //
//              AMBA4 APB Bus Interface                                       //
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

// Translate processor BIU requests to APB4 transfers and return completion status.
module pu_riscv_biu2apb4 #(
  // Processor word width in bits.
  parameter XLEN = 64,
  parameter PLEN = 64
) (
  // Rising bus clock and asynchronous active-low reset.
  input wire hclk,
  input wire hresetn,

  // APB4 selection and control.
  output reg               psel,
  output reg               penable,
  output reg               pwrite,
  output reg  [       2:0] pprot,
  // APB4 address, write data and byte strobes.
  output reg  [ PLEN -1:0] paddr,
  output reg  [ XLEN -1:0] pwdata,
  output reg  [XLEN/8-1:0] pstrb,
  // APB4 read data and response.
  input  wire [ XLEN -1:0] prdata,
  input  wire              pready,
  input  wire              pslverr,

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
  // hclk and hresetn provide the synchronous APB clock and active-low reset.
  // RV64 uses the project's extended 64-bit APB data path.
  localparam integer LANES = XLEN / 8;
  localparam integer OFFSET = $clog2(LANES);

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Transaction state encodings for the bus adapter.
  typedef enum logic [1:0] {
    IDLE,
    SETUP,
    ACCESS_PHASE,
    REJECT
  } state_t;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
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
  // Fixed BIU bursts become 4, 8 or 16 independent APB transfers.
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
  wire             complete = penable && pready;

  assign psel          = state == SETUP || state == ACCESS_PHASE;
  assign penable       = state == ACCESS_PHASE;
  assign paddr         = {address[PLEN-1:OFFSET], {OFFSET{1'b0}}};
  assign pstrb         = pwrite ? mask << address[OFFSET-1:0] : '0;
  assign biu_adro_o    = address;
  assign biu_q_o       = prdata;
  assign biu_stb_ack_o = hresetn && state == IDLE && biu_stb_i;
  assign biu_ack_o     = complete && !pslverr;
  assign biu_err_o     = state == REJECT || (complete && pslverr);
  assign biu_d_ack_o   = biu_ack_o && pwrite && remaining != 0;

  // Latch the entire transfer before SETUP. A stalled ACCESS cannot alter it.
  always @(posedge hclk or negedge hresetn) begin : p_apb_transfer
    if (!hresetn) begin
      state     <= IDLE;
      address   <= '0;
      pwrite    <= 1'b0;
      pwdata    <= '0;
      pprot     <= '0;
      size      <= '0;
      remaining <= '0;
      wrap_mask <= '0;
    end else begin
      case (state)
        IDLE: begin
          if (biu_stb_i) begin
            address   <= biu_adri_i;
            pwrite    <= biu_we_i;
            pwdata    <= biu_d_i;
            // Instruction, secure, privileged. Cacheability has no APB field.
            pprot     <= {~biu_prot_i[0], 1'b0, biu_prot_i[1]};
            size      <= biu_size_i;
            remaining <= extra_beats(biu_type_i);
            wrap_mask <= biu_type_i[0] ? '1 : ((PLEN'(extra_beats(biu_type_i)) + 1'b1) << biu_size_i) - 1'b1;
            // APB has no lock or exclusive access mechanism.
            if (biu_lock_i || biu_size_i > OFFSET || (biu_adri_i & (bytes_requested - 1'b1)) != 0) begin
              state <= REJECT;
            end else begin
              state <= SETUP;
            end
          end
        end
        SETUP: begin
          state <= ACCESS_PHASE;
        end
        ACCESS_PHASE: begin
          if (pready) begin
            if (pslverr || remaining == 0) begin
              state <= IDLE;
            end else begin
              remaining <= remaining - 1'b1;
              address   <= next_address;
              if (pwrite) begin
                pwdata <= biu_d_i;
              end
              state <= SETUP;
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
