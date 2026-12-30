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
//              UVM verification for APB4                                     //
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

// Monitor completed APB4 writes to the host status and UART addresses.
module pu_riscv_mmio_if_apb4 #(
  // Data and address widths in bits.
  parameter HDATA_SIZE    = 32,
  // Address width in bits.
  parameter HADDR_SIZE    = 32,
  // Host completion and UART transmit addresses.
  parameter CATCH_TEST    = 32'h80001000,
  parameter CATCH_UART_TX = 32'h80001080
) (
  // Active-low reset for the bus interface.
  input                    hreset_n,
  // Clock for the processor and memory links.
  input                    hclk,
  input                    psel,
  input                    penable,
  input                    pwrite,
  input                    pready,
  input                    pslverr,
  input [  HADDR_SIZE-1:0] paddr,
  input [  HDATA_SIZE-1:0] pwdata,
  input [HDATA_SIZE/8-1:0] pstrb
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


  // Timeout counter for the active workload.
  integer watchdog;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Only successful writes to the low word can signal completion.
  always @(posedge hclk or negedge hreset_n) begin : p_monitor_completion
    if (!hreset_n) begin
`ifdef PU_RISCV_OBSERVER
      observed_status <= '0;
`endif
      watchdog <= 0;
    end else begin
      watchdog <= watchdog + 1;
      if (watchdog > 1000_000) begin
        $fatal(1, "* FAILED: watchdog timeout");
      end
      if (psel && penable && pready && !pslverr && pwrite) begin
        if (paddr == CATCH_UART_TX && pstrb[0]) begin
          $write("%c", pwdata[7:0]);
        end
        if (host_pending && paddr == CATCH_TEST && &pstrb[3:0]) begin
          if (pwdata[31:0] !== 32'd1) begin
            $fatal(1, "* FAILED: code: 0x%h", pwdata[31:1]);
          end
`ifdef PU_RISCV_OBSERVER
          observed_status <= pwdata[31:0];
`else
          $display("* PASSED 1");
          $finish;
`endif
        end
      end
    end
  end
endmodule
