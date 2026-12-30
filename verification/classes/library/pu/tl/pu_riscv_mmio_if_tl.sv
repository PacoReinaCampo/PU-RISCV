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
//              Class-based verification for TileLink                         //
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

// Monitor completed TileLink UL writes to the host status and UART addresses.
module pu_riscv_mmio_if_tl #(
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


  // TileLink request handshake and payload.
  input wire                    tl_a_valid,
  input wire                    tl_a_ready,
  input wire [             2:0] tl_a_opcode,
  input wire [  HADDR_SIZE-1:0] tl_a_address,
  input wire [  HDATA_SIZE-1:0] tl_a_data,
  input wire [HDATA_SIZE/8-1:0] tl_a_mask,
  // TileLink response handshake and payload.
  input wire                    tl_d_valid,
  input wire                    tl_d_ready,
  input wire                    tl_d_denied,
  input wire                    tl_d_corrupt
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

  // Preserve the accepted payload until the response arrives.
  logic [HDATA_SIZE-1:0] data;
  logic                  tohost;
  logic                  uart;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Commit a host event only when its matching write response succeeds.
  always @(posedge hclk or negedge hreset_n) begin : p_monitor
    if (!hreset_n) begin
`ifdef PU_RISCV_OBSERVER
      observed_status <= '0;
`endif
      tohost <= 1'b0;
      uart   <= 1'b0;
      data   <= '0;
    end else if (tl_a_valid && tl_a_ready) begin
      tohost <= (tl_a_opcode <= 3'd1) && tl_a_address == CATCH_TEST && &tl_a_mask[3:0];
      uart   <= (tl_a_opcode <= 3'd1) && tl_a_address == CATCH_UART_TX && tl_a_mask[0];
      for (integer lane = 0; lane < HDATA_SIZE / 8; lane = lane + 1) begin
        data[8*lane+:8] <= tl_a_mask[lane] ? tl_a_data[8*lane+:8] : 8'h00;
      end
    end else if (tl_d_valid && tl_d_ready) begin
      tohost <= 1'b0;
      uart   <= 1'b0;
      if (!tl_d_denied && !tl_d_corrupt) begin
        if (uart) begin
          $write("%c", data[7:0]);
        end
        if (host_pending && tohost) begin
          if (data[31:0] !== 32'd1) begin
            $fatal(1, "* FAILED: tohost = %h", data);
          end
`ifdef PU_RISCV_OBSERVER
          observed_status <= data[31:0];
`else
          $display("* PASSED %0d", data[31:0]);
          $finish;
`endif
        end
      end
    end
  end
endmodule
