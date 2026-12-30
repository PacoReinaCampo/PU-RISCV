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
//              BackBone Bus Interface                                        //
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

// Single-outstanding BackBone initiator with buffered command and response.
module peripheral_bfm_master_bb #(
  // Data width in bits for this transfer path.
  parameter integer XLEN = 64,
  parameter integer PLEN = 64
) (
  // Rising bus clock and asynchronous active-low reset.
  input  logic                  hclk,
  input  logic                  hreset_n,
  input  logic                  cmd_valid,
  input  logic                  cmd_write,
  input  logic [    PLEN - 1:0] cmd_addr,
  input  logic [    XLEN - 1:0] cmd_wdata,
  input  logic [XLEN / 8 - 1:0] cmd_strb,
  output logic                  cmd_ready,
  output logic                  result_valid,
  output logic [    XLEN - 1:0] result_rdata,
  output logic                  result_error,
  input  logic                  result_ready,
  // BackBone request.
  output logic                  req_valid,
  input  logic                  req_ready,
  output logic                  req_write,
  output logic [    PLEN - 1:0] req_addr,
  output logic [    XLEN - 1:0] req_wdata,
  output logic [XLEN / 8 - 1:0] req_strb,
  // BackBone response.
  input  logic                  rsp_valid,
  output logic                  rsp_ready,
  input  logic [    XLEN - 1:0] rsp_rdata,
  input  logic                  rsp_error
);

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Keep the bus idle until reset releases and a command is captured.
  typedef enum logic [1:0] {
    STATE_IDLE,
    STATE_ISSUE,
    STATE_RECEIVE_DATA,
    STATE_PRESENT_RESULT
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
  assign result_valid = hreset_n && state == STATE_PRESENT_RESULT;
  assign req_valid    = hreset_n && state == STATE_ISSUE;
  assign rsp_ready    = hreset_n && state == STATE_RECEIVE_DATA;

  // Preserve the request across wait states and the result across stalls.
  always_ff @(posedge hclk) begin : p_control
    if (!hreset_n) begin
      state        <= STATE_IDLE;
      req_write    <= '0;
      req_addr     <= '0;
      req_wdata    <= '0;
      req_strb     <= '0;
      result_rdata <= '0;
      result_error <= '0;
    end else begin
      case (state)
        STATE_IDLE: begin
          if (cmd_valid) begin
            req_write <= cmd_write;
            req_addr  <= cmd_addr;
            req_wdata <= cmd_wdata;
            req_strb  <= cmd_strb;
            state     <= STATE_ISSUE;
          end
        end
        STATE_ISSUE: begin
          if (req_ready) begin
            state <= STATE_RECEIVE_DATA;
          end
        end
        STATE_RECEIVE_DATA: begin
          if (rsp_valid) begin
            result_rdata <= rsp_rdata;
            result_error <= rsp_error;
            state        <= STATE_PRESENT_RESULT;
          end
        end
        STATE_PRESENT_RESULT: begin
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
