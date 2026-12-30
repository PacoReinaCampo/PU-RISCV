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
//              Class-based verification for AHB4                             //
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

import peripheral_ahb4_verilog_pkg::*;

// Monitor completed AHB-Lite writes to the host status and UART addresses.
module pu_riscv_mmio_if_ahb4 #(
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
  input hready,

  // AHB address, control and data phases.
  input      [           1:0] htrans,
  input      [HADDR_SIZE-1:0] haddr,
  input                       hwrite,
  input      [           2:0] hsize,
  input      [           2:0] hburst,
  input      [HDATA_SIZE-1:0] hwdata,
  output reg [HDATA_SIZE-1:0] hrdata,

  // Response timing and error indication.
  output reg hreadyout,
  output     hresp
);
`ifdef PU_RISCV_OBSERVER
  // Host status occupies the complete low word, even on a 64-bit bus.
  logic [31:0] observed_status;
  // The first complete status is terminal, even while debug checks drain.
  wire         host_pending = observed_status == 0;
`else
  wire host_pending = 1'b1;  // Keep this path enabled while the host model is active.
`endif


  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Write data and host address decode flags.
  logic [HDATA_SIZE-1:0] data_reg;
  logic                  catch_test;
  logic                  catch_uart_tx;

  // Address phase captured for the following write data.
  logic [           1:0] htrans_d;
  logic [HADDR_SIZE-1:0] haddr_d;
  logic                  hwrite_d;
  logic [           2:0] hsize_d;

  // Cycles elapsed while waiting for the host status.
  integer watchdog_cnt;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////

  // Describe the exception reported by the host interface.
  function automatic string hostcode_to_string;
    // Failure code after removing the completion bit.
    input integer hostcode;

    case (hostcode)
      default: begin
        hostcode_to_string = "SOFTWARE FAILURE";
      end
      1337: begin
        hostcode_to_string = "OTHER EXCEPTION";
      end
    endcase
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Generate watchdog counter
  always @(posedge hclk, negedge hreset_n) begin : p_watchdog
    if (!hreset_n) begin
      watchdog_cnt <= 0;
    end else begin
      watchdog_cnt <= watchdog_cnt + 1;
    end
  end

  // Catch write to host address
  assign hresp = HRESP_OKAY;

  // Latch the accepted address and control phase.
  always @(posedge hclk, negedge hreset_n) begin : p_sample_address
    if (!hreset_n) begin
      htrans_d <= HTRANS_IDLE;
      hwrite_d <= 1'b0;
      hsize_d  <= '0;
      haddr_d  <= '0;
    end else if (hready) begin
      htrans_d <= htrans;
      haddr_d  <= haddr;
      hwrite_d <= hwrite;
      hsize_d  <= hsize;
    end
  end

  // Generate the host interface ready indication.
  always @(posedge hclk, negedge hreset_n) begin : p_ready_response
    if (!hreset_n) begin
      hreadyout <= 1'b1;
    end else if (htrans == HTRANS_IDLE) begin
    end
  end

  // Decode MMIO writes using the saved address phase.
  always @(posedge hclk, negedge hreset_n) begin : p_decode_host
    if (!hreset_n) begin
      catch_test    <= 1'b0;
      catch_uart_tx <= 1'b0;
    end else begin
      catch_test <= hready && htrans_d[1] && hwrite_d && haddr_d == CATCH_TEST &&
        (hsize_d == 3'd2 || (HDATA_SIZE == 64 && hsize_d == 3'd3));
      catch_uart_tx <= hready && htrans_d[1] && hwrite_d && haddr_d == CATCH_UART_TX;
      data_reg <= hwdata;
    end
  end

  // Generate output

  // Simulated UART Tx (prints characters on screen)
  always @(posedge hclk) begin : p_write_uart
    if (catch_uart_tx) begin
      $write("%0c", data_reg);
    end
  end

  // Tests ...
  always @(posedge hclk or negedge hreset_n) begin : p_report_status
    if (!hreset_n) begin
`ifdef PU_RISCV_OBSERVER
      observed_status <= '0;
`endif
    end else if (host_pending && catch_test) begin
      if (data_reg[31:0] !== 32'd1) begin
        $fatal(1, "* FAILED: code: 0x%h (%s)", data_reg[31:0] >> 1, hostcode_to_string(data_reg[31:0] >> 1));
      end
`ifdef PU_RISCV_OBSERVER
      observed_status <= data_reg[31:0];
`else
      $display("* PASSED %0d", data_reg[31:0]);
      $finish();
`endif
    end else if (watchdog_cnt > 1000_000) begin
      $fatal(1, "* FAILED: watchdog count reached (%0d) @%0t", watchdog_cnt, $time);
    end
  end
endmodule
