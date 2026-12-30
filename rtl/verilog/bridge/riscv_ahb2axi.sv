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
//              AHB to AXI bridge                                             //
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

// AHB-Lite to AXI4 single-beat bridge. One downstream transfer at a time.
// Both ports use the same rising clock, active-low reset and 32/64-bit data width.
// Byte addresses select little-endian lanes. No clock or data width conversion.
// AXI supports naturally aligned INCR/FIXED singles without exclusive access.
// Enables gate AXI launch only. AHB address and data phases remain active.
module riscv_ahb2axi #(
  // Address and data widths are in bits. Each byte has one strobe.
  parameter integer AXI_ID_WIDTH   = 10,
  parameter integer AXI_ADDR_WIDTH = 64,
  parameter integer AXI_DATA_WIDTH = 64,
  parameter integer AXI_STRB_WIDTH = AXI_DATA_WIDTH / 8,
  parameter integer AXI_USER_WIDTH = 10,
  parameter integer AHB_ADDR_WIDTH = 64,
  parameter integer AHB_DATA_WIDTH = 64
) (
  // Shared rising clock and asynchronous active-low reset.
  input  logic                      clk,
  input  logic                      rst_l,
  input  logic                      scan_mode,
  input  logic                      bus_clk_en,
  // AXI write and read addresses with independent handshakes.
  output logic [  AXI_ID_WIDTH-1:0] axi4_aw_id,
  output logic [AXI_ADDR_WIDTH-1:0] axi4_aw_addr,
  output logic [             8-1:0] axi4_aw_len,
  output logic [             3-1:0] axi4_aw_size,
  output logic [             2-1:0] axi4_aw_burst,
  output logic                      axi4_aw_lock,
  output logic [             4-1:0] axi4_aw_cache,
  output logic [             3-1:0] axi4_aw_prot,
  output logic [             4-1:0] axi4_aw_qos,
  output logic [             4-1:0] axi4_aw_region,
  output logic [AXI_USER_WIDTH-1:0] axi4_aw_user,
  output logic                      axi4_aw_valid,
  input  logic                      axi4_aw_ready,
  output logic [  AXI_ID_WIDTH-1:0] axi4_ar_id,
  output logic [AXI_ADDR_WIDTH-1:0] axi4_ar_addr,
  output logic [             8-1:0] axi4_ar_len,
  output logic [             3-1:0] axi4_ar_size,
  output logic [             2-1:0] axi4_ar_burst,
  output logic                      axi4_ar_lock,
  output logic [             4-1:0] axi4_ar_cache,
  output logic [             3-1:0] axi4_ar_prot,
  output logic [             4-1:0] axi4_ar_qos,
  output logic [             4-1:0] axi4_ar_region,
  output logic [AXI_USER_WIDTH-1:0] axi4_ar_user,
  output logic                      axi4_ar_valid,
  input  logic                      axi4_ar_ready,
  // AXI write data and per-byte write strobes.
  output logic [AXI_DATA_WIDTH-1:0] axi4_w_data,
  output logic [AXI_STRB_WIDTH-1:0] axi4_w_strb,
  output logic                      axi4_w_last,
  output logic [AXI_USER_WIDTH-1:0] axi4_w_user,
  output logic                      axi4_w_valid,
  input  logic                      axi4_w_ready,
  // AXI read data and write completion channels.
  input  logic [  AXI_ID_WIDTH-1:0] axi4_r_id,
  input  logic [AXI_DATA_WIDTH-1:0] axi4_r_data,
  input  logic [             2-1:0] axi4_r_resp,
  input  logic                      axi4_r_last,
  input  logic [AXI_USER_WIDTH-1:0] axi4_r_user,
  input  logic                      axi4_r_valid,
  output logic                      axi4_r_ready,
  input  logic [  AXI_ID_WIDTH-1:0] axi4_b_id,
  input  logic [             2-1:0] axi4_b_resp,
  input  logic [AXI_USER_WIDTH-1:0] axi4_b_user,
  input  logic                      axi4_b_valid,
  output logic                      axi4_b_ready,
  // AHB address phase and pipelined data phase.
  input  logic                      ahb4_hsel,
  input  logic [AHB_ADDR_WIDTH-1:0] ahb4_haddr,
  input  logic [AHB_DATA_WIDTH-1:0] ahb4_hwdata,
  output logic [AHB_DATA_WIDTH-1:0] ahb4_hrdata,
  input  logic                      ahb4_hwrite,
  input  logic [             3-1:0] ahb4_hsize,
  input  logic [             3-1:0] ahb4_hburst,
  input  logic [             4-1:0] ahb4_hprot,
  input  logic [             2-1:0] ahb4_htrans,
  input  logic                      ahb4_hmastlock,
  input  logic                      ahb4_hreadyin,
  output logic                      ahb4_hreadyout,
  output logic                      ahb4_hresp
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // The legacy interfaces use independent generic names for equal widths.
  localparam integer PLEN = AXI_ADDR_WIDTH;
  localparam integer XLEN = AXI_DATA_WIDTH;
  // Lane geometry for a naturally aligned, single-beat command.
  localparam integer LANES = XLEN / 8;
  localparam integer LSB = 2 + XLEN / 64;
  localparam [2:0] FULL_SIZE = LSB[2:0];
  localparam [LANES-1:0] ALL_LANES = '1;
  localparam [LANES-1:0] NO_LANES = '0;

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Preserve the address phase until the corresponding data phase completes.
  typedef enum logic [2:0] {
    STATE_IDLE,
    STATE_WDATA,
    STATE_HOLD,
    STATE_WAIT,
    STATE_OK,
    STATE_ERROR_FIRST,
    STATE_ERROR_LAST
  } src_state_t;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // The source holds all command fields through the completion edge.
  logic             accept_en;
  logic             cmd_valid;
  logic             cmd_write;
  logic [ PLEN-1:0] cmd_addr;
  logic [ XLEN-1:0] cmd_wdata;
  logic [LANES-1:0] cmd_mask;
  logic [      2:0] cmd_size;
  logic [      2:0] cmd_prot;
  logic             cmd_done;
  logic             cmd_error;
  logic [ XLEN-1:0] cmd_rdata;

  // Current phase of the accepted AHB transfer.
  src_state_t src_state;

  // Track each command channel separately until the response is consumed.
  logic dst_aw_sent;
  logic dst_w_sent;
  logic dst_ar_sent;
  logic dst_extra_read;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Return an empty mask for a misaligned transfer or a size larger than a word.
  function automatic [LANES-1:0] lane_mask;
    input [PLEN-1:0] addr;  // Byte address of the transfer.
    input [2:0] size;  // Base-two logarithm of the transfer size in bytes.
    // Byte offset and exponent of the candidate transfer length.
    integer offset;
    integer power;
    begin
      offset    = {{(32 - LSB) {1'b0}}, addr[LSB-1:0]};
      lane_mask = NO_LANES;
      for (power = 0; power <= LSB; power = power + 1) begin
        if ((size == power[2:0]) && ((offset % (1 << power)) == 0)) begin
          lane_mask = (ALL_LANES >> (LANES - (1 << power))) << offset;
        end
      end
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
`ifndef SYNTHESIS
  // Reject unsupported geometries during elaboration.
  initial begin : p_geometry
    if (!((XLEN == 32 || XLEN == 64) && PLEN >= LSB && AHB_DATA_WIDTH == XLEN && AHB_ADDR_WIDTH == PLEN &&
          AXI_STRB_WIDTH >= LANES)) begin
      $fatal(1, "Unsupported bridge geometry");
    end
  end
`endif
  assign accept_en = rst_l && (scan_mode || bus_clk_en);

  // AHB-Lite terminates an ERROR with a low-ready cycle and a high-ready cycle.
  assign ahb4_hresp = (src_state == STATE_ERROR_FIRST) || (src_state == STATE_ERROR_LAST);
  assign
    ahb4_hreadyout = !rst_l || (src_state == STATE_IDLE) || (src_state == STATE_OK) || (src_state == STATE_ERROR_LAST);

  // The last cycle of any response may also accept the next address.
  // Each NONSEQ or SEQ beat becomes one independent downstream command.
  always_ff @(posedge clk or negedge rst_l) begin : p_src_ahb_transfer
    if (!rst_l) begin
      src_state   <= STATE_IDLE;
      cmd_valid   <= 1'b0;
      cmd_write   <= 1'b0;
      cmd_addr    <= '0;
      cmd_wdata   <= '0;
      cmd_mask    <= NO_LANES;
      cmd_size    <= '0;
      cmd_prot    <= '0;
      ahb4_hrdata <= '0;
    end else begin
      case (src_state)
        STATE_IDLE, STATE_OK, STATE_ERROR_LAST: begin
          if (ahb4_hreadyin) begin
            src_state <= STATE_IDLE;
            if (ahb4_hsel && ahb4_htrans[1]) begin
              cmd_addr  <= ahb4_haddr;
              cmd_write <= ahb4_hwrite;
              cmd_size  <= ahb4_hsize;
              cmd_mask  <= lane_mask(ahb4_haddr, ahb4_hsize);
              cmd_prot  <= {~ahb4_hprot[0], 1'b0, ahb4_hprot[1]};
              // Locks cannot be guaranteed across an independent bus.
              if (ahb4_hmastlock || (lane_mask(ahb4_haddr, ahb4_hsize) == NO_LANES)) begin
                src_state <= STATE_ERROR_FIRST;
              end else if (ahb4_hwrite) begin
                src_state <= STATE_WDATA;
              end else if (accept_en) begin
                cmd_valid <= 1'b1;
                src_state <= STATE_WAIT;
              end else begin
                src_state <= STATE_HOLD;
              end
            end
          end
        end
        STATE_WDATA, STATE_HOLD: begin
          // Sample write data exactly once, even when AXI launch is disabled.
          if (src_state == STATE_WDATA) begin
            cmd_wdata <= ahb4_hwdata;
          end
          if (accept_en) begin
            cmd_valid <= 1'b1;
            src_state <= STATE_WAIT;
          end else begin
            src_state <= STATE_HOLD;
          end
        end
        STATE_WAIT: begin
          if (cmd_done) begin
            cmd_valid <= 1'b0;
            if (cmd_error) begin
              src_state <= STATE_ERROR_FIRST;
            end else begin
              if (!cmd_write) begin
                ahb4_hrdata <= cmd_rdata;
              end
              src_state <= STATE_OK;
            end
          end
        end
        STATE_ERROR_FIRST: begin
          src_state <= STATE_ERROR_LAST;
        end
        default: begin
          cmd_valid <= 1'b0;
          src_state <= STATE_IDLE;
        end
      endcase
    end
  end

  // Issue one naturally aligned AXI transfer. ID zero identifies the only
  // outstanding transaction. Protection follows the accepted request.
  assign axi4_aw_id     = '0;
  assign axi4_aw_addr   = cmd_addr;
  assign axi4_aw_len    = '0;
  assign axi4_aw_size   = cmd_size;
  assign axi4_aw_burst  = 2'b01;
  assign axi4_aw_lock   = 1'b0;
  assign axi4_aw_cache  = '0;
  assign axi4_aw_prot   = cmd_prot;
  assign axi4_aw_qos    = '0;
  assign axi4_aw_region = '0;
  assign axi4_aw_user   = '0;
  assign axi4_aw_valid  = cmd_valid && cmd_write && !dst_aw_sent;

  assign axi4_w_data  = cmd_wdata;
  assign axi4_w_strb  = cmd_mask;
  assign axi4_w_last  = 1'b1;
  assign axi4_w_user  = '0;
  assign axi4_w_valid = cmd_valid && cmd_write && !dst_w_sent;
  assign axi4_b_ready = dst_aw_sent && dst_w_sent;

  assign axi4_ar_id     = '0;
  assign axi4_ar_addr   = cmd_addr;
  assign axi4_ar_len    = '0;
  assign axi4_ar_size   = cmd_size;
  assign axi4_ar_burst  = 2'b01;
  assign axi4_ar_lock   = 1'b0;
  assign axi4_ar_cache  = '0;
  assign axi4_ar_prot   = cmd_prot;
  assign axi4_ar_qos    = '0;
  assign axi4_ar_region = '0;
  assign axi4_ar_user   = '0;
  assign axi4_ar_valid  = cmd_valid && !cmd_write && !dst_ar_sent;
  assign axi4_r_ready   = dst_ar_sent;

  assign cmd_done = (axi4_b_ready && axi4_b_valid) || (axi4_r_ready && axi4_r_valid && axi4_r_last);
  assign cmd_error = cmd_write ?
    (axi4_b_resp != 2'b00 || axi4_b_id != '0) : (axi4_r_resp != 2'b00 || axi4_r_id != '0 || dst_extra_read);
  assign cmd_rdata = axi4_r_data;

  // Deassert each VALID only after its own handshake. Drain excess R beats
  // through RLAST and flag a malformed single-beat response.
  always_ff @(posedge clk or negedge rst_l) begin : p_dst_axi
    if (!rst_l) begin
      dst_aw_sent    <= 1'b0;
      dst_w_sent     <= 1'b0;
      dst_ar_sent    <= 1'b0;
      dst_extra_read <= 1'b0;
    end else if (cmd_done) begin
      dst_aw_sent    <= 1'b0;
      dst_w_sent     <= 1'b0;
      dst_ar_sent    <= 1'b0;
      dst_extra_read <= 1'b0;
    end else begin
      if (axi4_aw_valid && axi4_aw_ready) begin
        dst_aw_sent <= 1'b1;
      end
      if (axi4_w_valid && axi4_w_ready) begin
        dst_w_sent <= 1'b1;
      end
      if (axi4_ar_valid && axi4_ar_ready) begin
        dst_ar_sent <= 1'b1;
      end
      if (axi4_r_valid && axi4_r_ready) begin
        dst_extra_read <= 1'b1;
      end
    end
  end
endmodule
