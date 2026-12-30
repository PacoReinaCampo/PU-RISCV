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
//              UVM verification for AXI4                                     //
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

// Monitor completed AXI4 writes to the host status and UART addresses.
module pu_riscv_mmio_if_axi4 #(
  // Transaction identifier width in bits.
  parameter AXI_ID_WIDTH   = 10,
  parameter AXI_ADDR_WIDTH = 64,
  parameter AXI_DATA_WIDTH = 64,
  parameter AXI_STRB_WIDTH = AXI_DATA_WIDTH / 8,
  parameter AXI_USER_WIDTH = 10,

  // Address and data widths for the compatibility interface.
  parameter AHB_ADDR_WIDTH = 64,
  parameter AHB_DATA_WIDTH = 64,

  // Host completion and UART transmit addresses.
  parameter CATCH_TEST    = 32'h80001000,
  parameter CATCH_UART_TX = 32'h80001080
) (
  // Active-low reset for the bus interface.
  input hreset_n,
  // Clock for the processor and memory links.
  input hclk,

  // AXI4 instruction
  input  wire [AXI_ID_WIDTH    -1:0] axi4_aw_id,
  input  wire [AXI_ADDR_WIDTH  -1:0] axi4_aw_addr,
  input  wire [                 7:0] axi4_aw_len,
  input  wire [                 2:0] axi4_aw_size,
  input  wire [                 1:0] axi4_aw_burst,
  input  wire                        axi4_aw_lock,
  input  wire [                 3:0] axi4_aw_cache,
  input  wire [                 2:0] axi4_aw_prot,
  input  wire [                 3:0] axi4_aw_qos,
  input  wire [                 3:0] axi4_aw_region,
  input  wire [AXI_USER_WIDTH  -1:0] axi4_aw_user,
  input  wire                        axi4_aw_valid,
  output reg                         axi4_aw_ready,

  // Read address channel.
  input  wire [AXI_ID_WIDTH    -1:0] axi4_ar_id,
  input  wire [AXI_ADDR_WIDTH  -1:0] axi4_ar_addr,
  input  wire [                 7:0] axi4_ar_len,
  input  wire [                 2:0] axi4_ar_size,
  input  wire [                 1:0] axi4_ar_burst,
  input  wire                        axi4_ar_lock,
  input  wire [                 3:0] axi4_ar_cache,
  input  wire [                 2:0] axi4_ar_prot,
  input  wire [                 3:0] axi4_ar_qos,
  input  wire [                 3:0] axi4_ar_region,
  input  wire [AXI_USER_WIDTH  -1:0] axi4_ar_user,
  input  wire                        axi4_ar_valid,
  output reg                         axi4_ar_ready,

  // Write data channel.
  input  wire [AXI_DATA_WIDTH  -1:0] axi4_w_data,
  input  wire [AXI_STRB_WIDTH  -1:0] axi4_w_strb,
  input  wire                        axi4_w_last,
  input  wire [AXI_USER_WIDTH  -1:0] axi4_w_user,
  input  wire                        axi4_w_valid,
  output reg                         axi4_w_ready,

  // Read data and response channel.
  output reg  [AXI_ID_WIDTH    -1:0] axi4_r_id,
  output reg  [AXI_DATA_WIDTH  -1:0] axi4_r_data,
  output reg  [                 1:0] axi4_r_resp,
  output reg                         axi4_r_last,
  output reg  [AXI_USER_WIDTH  -1:0] axi4_r_user,
  output reg                         axi4_r_valid,
  input  wire                        axi4_r_ready,

  // Write response channel.
  output reg  [AXI_ID_WIDTH    -1:0] axi4_b_id,
  output reg  [                 1:0] axi4_b_resp,
  output reg  [AXI_USER_WIDTH  -1:0] axi4_b_user,
  output reg                         axi4_b_valid,
  input  wire                        axi4_b_ready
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


  // The testbench supplies accepted AW and W transfers only. This passive
  // observer must never answer a request on the shared memory interface.
  logic   [AXI_ADDR_WIDTH-1:0] write_addr;
  logic   [AXI_DATA_WIDTH-1:0] write_data;
  logic   [AXI_STRB_WIDTH-1:0] write_strb;
  logic   [               2:0] write_size;
  logic                        have_address;
  logic                        have_data;
  integer                      watchdog_cnt;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign axi4_aw_ready = 1'b1;
  assign axi4_w_ready  = 1'b1;
  assign axi4_ar_ready = 1'b0;
  assign axi4_r_valid  = 1'b0;
  assign axi4_r_id     = '0;
  assign axi4_r_resp   = '0;
  assign axi4_r_data   = '0;
  assign axi4_r_last   = 1'b0;
  assign axi4_r_user   = '0;
  assign axi4_b_valid  = 1'b0;
  assign axi4_b_id     = '0;
  assign axi4_b_resp   = '0;
  assign axi4_b_user   = '0;

  always @(posedge hclk or negedge hreset_n) begin : p_monitor
    if (!hreset_n) begin
`ifdef PU_RISCV_OBSERVER
      observed_status <= '0;
`endif
      have_address <= 1'b0;
      have_data    <= 1'b0;
      watchdog_cnt <= 0;
    end else begin
      watchdog_cnt <= watchdog_cnt + 1;
      if (watchdog_cnt >= 1_000_000) begin
        $fatal(1, "* FAILED: AXI watchdog expired");
      end
      if (axi4_aw_valid) begin
        have_address <= 1'b1;
        write_addr   <= axi4_aw_addr;
        write_size   <= axi4_aw_size;
      end
      if (axi4_w_valid) begin
        have_data  <= 1'b1;
        write_strb <= axi4_w_strb;
        for (int lane = 0; lane < AXI_DATA_WIDTH / 8; lane = lane + 1) begin
          write_data[lane*8+:8] <= axi4_w_strb[lane] ? axi4_w_data[lane*8+:8] : 8'h00;
        end
      end
      if (have_address && have_data && axi4_b_ready) begin
        have_address <= 1'b0;
        have_data    <= 1'b0;
        if (write_addr == CATCH_UART_TX && write_strb[0]) begin
          $write("%c", write_data[7:0]);
        end
        if (host_pending && write_addr == CATCH_TEST && &write_strb[3:0] &&
            (write_size == 3'd2 || (AXI_DATA_WIDTH == 64 && write_size == 3'd3))) begin
          if (write_data[31:0] !== 32'd1) begin
            $fatal(1, "* FAILED: code: 0x%h", write_data[31:0] >> 1);
          end
`ifdef PU_RISCV_OBSERVER
          observed_status <= write_data[31:0];
`else
          $display("* PASSED %0d", write_data[31:0]);
          $finish;
`endif
        end
      end
    end
  end
endmodule
