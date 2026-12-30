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
//              TileLink Bus Interface                                        //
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

// Issue one aligned word command at a time and hold the result until accepted.
module peripheral_bfm_master_tl #(
  // Data width in bits for this transfer path.
  parameter integer XLEN         = 64,
  parameter integer PLEN         = 64,
  parameter integer AXI_ID_WIDTH = 10
) (
  // Rising bus clock and asynchronous active-low reset.
  input  wire                       hclk,
  input  wire                       hreset_n,
  input  wire                       cmd_valid,
  output logic                      cmd_ready,
  input  wire                       cmd_write,
  input  wire  [        PLEN - 1:0] cmd_addr,
  input  wire  [        XLEN - 1:0] cmd_wdata,
  input  wire  [    XLEN / 8 - 1:0] cmd_strb,
  output logic                      result_valid,
  input  wire                       result_ready,
  output logic [        XLEN - 1:0] result_rdata,
  output logic                      result_error,
  // TileLink request a.
  output logic                      tl_a_valid,
  input  wire                       tl_a_ready,
  output logic [               2:0] tl_a_opcode,
  output logic [               2:0] tl_a_param,
  output logic [               2:0] tl_a_size,
  output logic [AXI_ID_WIDTH - 1:0] tl_a_source,
  output logic [        PLEN - 1:0] tl_a_address,
  output logic [    XLEN / 8 - 1:0] tl_a_mask,
  output logic [        XLEN - 1:0] tl_a_data,
  output logic                      tl_a_corrupt,
  // TileLink response d.
  input  wire                       tl_d_valid,
  output logic                      tl_d_ready,
  input  wire  [               2:0] tl_d_opcode,
  input  wire  [               1:0] tl_d_param,
  input  wire  [               2:0] tl_d_size,
  input  wire  [AXI_ID_WIDTH - 1:0] tl_d_source,
  input  wire                       tl_d_sink,
  input  wire                       tl_d_denied,
  input  wire  [        XLEN - 1:0] tl_d_data,
  input  wire                       tl_d_corrupt
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // The source tag remains zero while this single outstanding operation is active.
  localparam logic [2:0] WORD_SIZE = XLEN == 64 ? 3'd3 : 3'd2;

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Track one command from acceptance to result delivery.
  typedef enum logic [1:0] {
    STATE_IDLE,
    STATE_REQUEST,
    STATE_RESPONSE,
    STATE_DELIVER
  } state_t;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Retain the current phase until its handshake completes.
  state_t state;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign cmd_ready    = hreset_n && state == STATE_IDLE;
  assign result_valid = hreset_n && state == STATE_DELIVER;
  assign tl_a_valid   = hreset_n && state == STATE_REQUEST;
  assign tl_a_param   = '0;
  assign tl_a_source  = '0;
  assign tl_a_size    = WORD_SIZE;
  assign tl_a_corrupt = 1'b0;
  assign tl_d_ready   = hreset_n && state == STATE_RESPONSE;

  // Separate request, response and result ownership on independent ready/valid channels.
  always @(posedge hclk or negedge hreset_n) begin : p_transfer
    if (!hreset_n) begin
      state        <= STATE_IDLE;
      tl_a_address <= '0;
      tl_a_data    <= '0;
      tl_a_mask    <= '0;
      tl_a_opcode  <= '0;
      result_error <= 1'b0;
      result_rdata <= '0;
    end else begin
      case (state)
        STATE_IDLE: begin
          if (cmd_valid) begin
            tl_a_address <= cmd_addr;
            tl_a_data    <= cmd_write ? cmd_wdata : '0;
            tl_a_mask    <= cmd_write ? cmd_strb : '1;
            tl_a_opcode  <= !cmd_write ? 3'b100 : (&cmd_strb ? 3'b000 : 3'b001);
            result_rdata <= '0;
            result_error <= 1'b0;
            if (cmd_addr[WORD_SIZE-1:0] != 0) begin
              state        <= STATE_DELIVER;
              result_error <= 1'b1;
            end else begin
              state <= STATE_REQUEST;
            end
          end
        end
        STATE_REQUEST: begin
          if (tl_a_ready) begin
            state <= STATE_RESPONSE;
          end
        end
        STATE_RESPONSE: begin
          if (tl_d_valid) begin
            result_error <= tl_d_denied || tl_d_corrupt || tl_d_size != WORD_SIZE || tl_d_source != 0 ||
              tl_d_param != 0 || tl_d_sink || tl_d_opcode != (tl_a_opcode == 3'b100 ? 3'b001 : 3'b000);
            result_rdata <= tl_a_opcode == 3'b100 ? tl_d_data : '0;
            state <= STATE_DELIVER;
          end
        end
        STATE_DELIVER: begin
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
