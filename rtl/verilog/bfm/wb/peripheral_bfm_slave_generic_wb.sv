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
//              Generic BFM slave                                             //
//              WishBone B4 Bus Interface                                     //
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

// Single-outstanding Wishbone Classic memory with registered termination.
module peripheral_bfm_slave_generic_wb #(
  // Data width in bits for this transfer path.
  parameter integer XLEN         = 64,
  parameter integer PLEN         = 64,
  parameter integer MEMORY_DEPTH = 256
) (
  // Rising bus clock and asynchronous active-low reset.
  input  logic                  hclk,
  input  logic                  hreset_n,
  // WishBone control and address.
  input  logic                  wb_cyc_i,
  input  logic                  wb_stb_i,
  input  logic                  wb_we_i,
  input  logic [    PLEN - 1:0] wb_adr_i,
  input  logic [XLEN / 8 - 1:0] wb_sel_i,
  input  logic [           2:0] wb_cti_i,
  input  logic [           1:0] wb_bte_i,
  // WishBone data.
  input  logic [    XLEN - 1:0] wb_dat_i,
  output logic [    XLEN - 1:0] wb_dat_o,
  // WishBone termination and flow control.
  output logic                  wb_ack_o,
  output logic                  wb_err_o,
  output logic [           2:0] wb_rty_o
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Addresses are byte offsets. Only aligned words in this instance are mapped.
  localparam integer LANES = XLEN / 8;
  localparam integer INDEX_WIDTH = MEMORY_DEPTH > 1 ? $clog2(MEMORY_DEPTH) : 1;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Store each word separately and qualify updates with its address.
  logic [       XLEN-1:0] memory     [0:MEMORY_DEPTH-1];
  logic [INDEX_WIDTH-1:0] word_index;
  logic                   mapped;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Check all physical address bits before reducing to the storage index.
  assign word_index = INDEX_WIDTH'(wb_adr_i >> $clog2(LANES));
  assign mapped     = (wb_adr_i < MEMORY_DEPTH * LANES) && (wb_adr_i[$clog2(LANES)-1:0] == 0);

  // Reject unsupported geometries before starting a simulation.
  initial begin : p_check_geometry
    if ((XLEN != 32 && XLEN != 64) || MEMORY_DEPTH < 1 || PLEN < $clog2(LANES)) begin
      $fatal(1, "Invalid Wishbone Classic memory geometry");
    end
  end

  // CTI and BTE are informational tags for this Classic implementation.
  logic                   selected;
  logic                   pending;
  logic                   failed;
  logic [INDEX_WIDTH-1:0] pending_index;

  // Dropping either qualifier before termination aborts the operation.
  assign selected = hreset_n && wb_cyc_i && wb_stb_i;
  assign wb_ack_o = selected && pending && !failed;
  assign wb_err_o = selected && pending && failed;
  assign wb_rty_o = '0;

  // Address decoding precedes the registered completion. Commit writes only
  // on ACK, when Classic requires the data and lane selects to remain valid.
  always_ff @(posedge hclk) begin : p_cycle
    if (!hreset_n) begin
      for (int i = 0; i < MEMORY_DEPTH; i++) begin
        memory[i] <= '0;
      end
      wb_dat_o      <= '0;
      pending       <= 1'b0;
      failed        <= 1'b0;
      pending_index <= '0;
    end else if (pending) begin
      pending <= 1'b0;
      if (wb_ack_o && wb_we_i) begin
        for (int lane = 0; lane < LANES; lane++) begin
          if (wb_sel_i[lane]) begin
            memory[pending_index][8*lane+:8] <= wb_dat_i[8*lane+:8];
          end
        end
      end
    end else if (selected) begin
      pending  <= 1'b1;
      failed   <= 1'b0;
      wb_dat_o <= '0;
      if (mapped) begin
        pending_index <= word_index;
        if (!wb_we_i) begin
          wb_dat_o <= memory[word_index];
        end
      end else begin
        failed <= 1'b1;
      end
    end
  end
endmodule
