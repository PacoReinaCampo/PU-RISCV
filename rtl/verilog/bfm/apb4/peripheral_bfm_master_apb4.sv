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
//              AMBA4 APB Bus Interface                                       //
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
module peripheral_bfm_master_apb4 #(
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
  // APB4 selection and control.
  output logic                  psel,
  output logic                  penable,
  output logic                  pwrite,
  output logic [       3 - 1:0] pprot,
  // APB4 address, write data and byte strobes.
  output logic [    PLEN - 1:0] paddr,
  output logic [    XLEN - 1:0] pwdata,
  output logic [XLEN / 8 - 1:0] pstrb,
  // APB4 read data and response.
  input  logic [    XLEN - 1:0] prdata,
  input  logic                  pready,
  input  logic                  pslverr
);

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // One transaction occupies the initiator through result acceptance.
  typedef enum logic [1:0] {
    STATE_IDLE,
    STATE_SETUP_PHASE,
    STATE_ACCESS_PHASE,
    STATE_RESPONSE
  } state_t;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Retain the current phase until its handshake completes.
  state_t state;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Peripheral access is unprivileged data. PSEL remains asserted during wait states.
  assign pprot   = 3'b000;
  assign psel    = state == STATE_SETUP_PHASE || state == STATE_ACCESS_PHASE;
  assign penable = state == STATE_ACCESS_PHASE;

  assign cmd_ready    = hreset_n && state == STATE_IDLE;
  assign result_valid = state == STATE_RESPONSE;

  // Capture payload once, then retain it through waits and result backpressure.
  always @(posedge hclk or negedge hreset_n) begin : p_transfer
    if (!hreset_n) begin
      state        <= STATE_IDLE;
      result_error <= 1'b0;
      result_rdata <= '0;
      paddr        <= '0;
      pwrite       <= '0;
      pwdata       <= '0;
      pstrb        <= '0;
    end else begin
      case (state)
        STATE_IDLE: begin
          if (cmd_valid) begin
            paddr  <= cmd_addr;
            pwrite <= cmd_write;
            pwdata <= cmd_wdata;
            pstrb  <= cmd_write ? cmd_strb : '0;
            state  <= STATE_SETUP_PHASE;
          end
        end
        STATE_SETUP_PHASE: begin
          state <= STATE_ACCESS_PHASE;
        end
        STATE_ACCESS_PHASE: begin
          if (pready) begin
            result_error <= pslverr;
            result_rdata <= (pwrite || pslverr) ? '0 : prdata;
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
