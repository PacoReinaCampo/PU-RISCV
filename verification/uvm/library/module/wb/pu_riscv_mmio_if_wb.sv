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
//              MMIO interface                                                //
//              UVM verification for Wishbone                                 //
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

import peripheral_wb_verilog_pkg::*;

// Monitor completed Wishbone Classic writes to the host status and UART addresses.
module pu_riscv_mmio_if_wb #(
  // Data and address widths in bits.
  parameter HDATA_SIZE    = 32,
  // Address width in bits.
  parameter HADDR_SIZE    = 32,
  // Host completion and UART transmit addresses.
  parameter CATCH_TEST    = 32'h80001000,
  parameter CATCH_UART_TX = 32'h80001080
) (
  // Active-low reset for the bus interface.
  input hreset_n,
  // Clock for the processor and memory links.
  input hclk,

  // Observe Wishbone request fields and the matching acknowledgement.
  input [  HADDR_SIZE-1:0] wb_adr_i,
  input [  HDATA_SIZE-1:0] wb_dat_i,
  input [HDATA_SIZE/8-1:0] wb_sel_i,
  input                    wb_ack_i,
  input                    wb_we_i,
  input                    wb_cyc_i,
  input                    wb_stb_i,
  input [             2:0] wb_cti_i,
  input [             1:0] wb_bte_i,

  // Inactive response outputs of the passive monitor.
  output reg [HDATA_SIZE-1:0] wb_dat_o,
  output reg                  wb_ack_o,
  output                      wb_err_o,
  output     [           2:0] wb_rty_o
);
`ifdef PU_RISCV_OBSERVER
  // Host status occupies the complete low word, even on a 64-bit bus.
  logic [31:0] observed_status;
  // The first complete status is terminal, even while debug checks drain.
  wire         host_pending = observed_status == 0;
`else
  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  wire host_pending = 1'b1;  // Keep this path enabled while the host model is active.
`endif

  // Cycles elapsed while waiting for the host status.
  integer watchdog_cnt;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Passive monitor. Only the memory model terminates the Wishbone cycle.
  assign wb_dat_o = '0;
  assign wb_ack_o = 1'b0;
  assign wb_err_o = 1'b0;
  assign wb_rty_o = '0;

  always @(posedge hclk or negedge hreset_n) begin : p_monitor_host
    if (!hreset_n) begin
`ifdef PU_RISCV_OBSERVER
      observed_status <= '0;
`endif
      watchdog_cnt <= 0;
    end else begin
      watchdog_cnt <= watchdog_cnt + 1;
      if (watchdog_cnt > 1000_000) begin
        $fatal(1, "* FAILED: watchdog timeout");
      end
      if (wb_cyc_i && wb_stb_i && wb_ack_i && wb_we_i && wb_sel_i[0]) begin
        if (wb_adr_i == CATCH_UART_TX) begin
          $write("%c", wb_dat_i[7:0]);
        end
        if (host_pending && wb_adr_i == CATCH_TEST && &wb_sel_i[3:0]) begin
          if (wb_dat_i[31:0] !== 32'd1) begin
            $fatal(1, "* FAILED: code: 0x%h", wb_dat_i[31:0] >> 1);
          end
`ifdef PU_RISCV_OBSERVER
          observed_status <= wb_dat_i[31:0];
`else
          $display("* PASSED 1");
          $finish();
`endif
        end
      end
    end
  end
endmodule
