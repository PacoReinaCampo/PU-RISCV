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
//              BFM master                                                    //
//              AMBA4 AHB-Lite Bus Interface                                  //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2022-2025 by the author(s)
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

// Single outstanding command initiator.
module peripheral_bfm_master_ahb4 #(
  // Widths in bits.
  parameter integer XLEN = 64,
  parameter integer PLEN = 64
) (
  // Rising bus clock and asynchronous active-low reset.
  input  logic                  hclk,
  input  logic                  hreset_n,
  // Hold the request or response until both valid and ready are asserted.
  input  logic                  cmd_valid,
  output logic                  cmd_ready,
  input  logic [    PLEN - 1:0] cmd_addr,
  input  logic                  cmd_write,
  input  logic [    XLEN - 1:0] cmd_wdata,
  input  logic [XLEN / 8 - 1:0] cmd_strb,
  output logic                  result_valid,
  input  logic                  result_ready,
  output logic [    XLEN - 1:0] result_rdata,
  output logic                  result_error,
  // AHB4 address and control.
  output logic [    PLEN - 1:0] haddr,
  output logic [       2 - 1:0] htrans,
  output logic                  hwrite,
  output logic [       3 - 1:0] hsize,
  output logic [       3 - 1:0] hburst,
  input  logic                  hready,
  // AHB4 write data.
  output logic [    XLEN - 1:0] hwdata,
  // AHB4 read data and response.
  input  logic [    XLEN - 1:0] hrdata,
  input  logic                  hresp
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // One transaction occupies the initiator through result acceptance.
  localparam integer LANES = XLEN / 8;
  localparam integer OFF_BITS = $clog2(LANES);  // Byte offset width for a single data word.

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Track one command from acceptance to result delivery.
  typedef enum logic [1:0] {
    STATE_IDLE,
    STATE_ADDRESS_PHASE,
    STATE_DATA_PHASE,
    STATE_RESPONSE
  } state_t;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Retain the current phase until its handshake completes.
  state_t state;

  // Convert a naturally aligned run of active byte strobes into one HSIZE and HADDR.
  // Read commands access a complete word. Zero or sparse write masks are rejected.
  logic [PLEN-1:0] transfer_address;
  logic [     2:0] transfer_size;
  logic            legal_command;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Determine the transfer address, size and mask legality.
  always @* begin : p_decode_command
    transfer_address = cmd_addr;
    transfer_size    = 3'(OFF_BITS);
    legal_command    = !cmd_write && (cmd_addr[OFF_BITS-1:0] == 0);
    if (cmd_write) begin
      for (integer size = 0; size <= OFF_BITS; size = size + 1) begin
        for (integer lane = 0; lane < LANES; lane = lane + 1) begin
          if (((lane & ((1 << size) - 1)) == 0) && (cmd_strb == LANES'(((1 << (1 << size)) - 1) << lane)) &&
              (cmd_addr[OFF_BITS-1:0] == 0 || cmd_addr[OFF_BITS-1:0] == OFF_BITS'(lane))) begin
            transfer_address[OFF_BITS-1:0] = OFF_BITS'(lane);
            transfer_size                  = 3'(size);
            legal_command                  = 1'b1;
          end
        end
      end
    end
  end

  // Each transaction is a SINGLE transfer with one NONSEQ address phase.
  assign htrans = state == STATE_ADDRESS_PHASE ? 2'b10 : 2'b00;
  assign hburst = 3'b000;

  assign cmd_ready    = hreset_n && state == STATE_IDLE;
  assign result_valid = state == STATE_RESPONSE;

  // Capture payload once, then retain it through waits and result backpressure.
  always @(posedge hclk or negedge hreset_n) begin : p_transfer
    if (!hreset_n) begin
      state        <= STATE_IDLE;
      result_error <= 1'b0;
      result_rdata <= '0;
      haddr        <= '0;
      hwrite       <= '0;
      hwdata       <= '0;
      hsize        <= '0;
    end else begin
      case (state)
        STATE_IDLE: begin
          if (cmd_valid) begin
            haddr  <= transfer_address;
            hwrite <= cmd_write;
            hwdata <= cmd_wdata;
            hsize  <= transfer_size;
            if (legal_command) begin
              state <= STATE_ADDRESS_PHASE;
            end else begin
              state        <= STATE_RESPONSE;
              result_error <= 1'b1;
              result_rdata <= '0;
            end
          end
        end
        STATE_ADDRESS_PHASE: begin
          if (hready) begin
            state <= STATE_DATA_PHASE;
          end
        end
        STATE_DATA_PHASE: begin
          if (hready) begin
            result_error <= hresp;
            result_rdata <= (hwrite || hresp) ? '0 : hrdata;
            state        <= STATE_RESPONSE;
          end
        end
        STATE_RESPONSE: begin
          if (result_ready) begin
            state <= STATE_IDLE;
          end
        end
        default: begin
          state <= STATE_IDLE;
        end
      endcase
    end
  end
endmodule
