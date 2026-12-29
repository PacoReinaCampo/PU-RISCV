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
//              APB to AXI bridge                                             //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Individual attribution not specified in the original source.

// APB4 to AXI4 single-beat bridge. One downstream transfer at a time.
// Both ports use the same rising clock, active-low reset and 32/64-bit data width.
// Byte addresses select little-endian lanes. No clock or data width conversion.
// APB and BackBone use aligned words. Narrow reads require word-readable targets.
// AXI supports naturally aligned INCR/FIXED singles without exclusive access.
module riscv_apb2axi #(
  // Address and data widths are in bits. Each byte has one strobe.
  parameter integer PLEN           = 64,
  parameter integer XLEN           = 64,
  parameter integer AXI_ID_WIDTH   = 10,
  parameter integer AXI_USER_WIDTH = 10
) (
  // Shared rising clock and asynchronous active-low reset.
  input  logic                      clk,
  input  logic                      rst_l,
  // APB setup, access and selected byte lanes.
  input  logic                      psel,
  input  logic                      penable,
  input  logic [          PLEN-1:0] paddr,
  input  logic [             3-1:0] pprot,
  input  logic                      pwrite,
  input  logic [        XLEN/8-1:0] pstrb,
  input  logic [          XLEN-1:0] pwdata,
  output logic [          XLEN-1:0] prdata,
  output logic                      pready,
  output logic                      pslverr,
  // AXI write and read addresses with independent handshakes.
  output logic [  AXI_ID_WIDTH-1:0] axi4_aw_id,
  output logic [          PLEN-1:0] axi4_aw_addr,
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
  output logic [          PLEN-1:0] axi4_ar_addr,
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
  output logic [          XLEN-1:0] axi4_w_data,
  output logic [        XLEN/8-1:0] axi4_w_strb,
  output logic                      axi4_w_last,
  output logic [AXI_USER_WIDTH-1:0] axi4_w_user,
  output logic                      axi4_w_valid,
  input  logic                      axi4_w_ready,
  // AXI read data and write completion channels.
  input  logic [  AXI_ID_WIDTH-1:0] axi4_r_id,
  input  logic [          XLEN-1:0] axi4_r_data,
  input  logic [             2-1:0] axi4_r_resp,
  input  logic                      axi4_r_last,
  input  logic [AXI_USER_WIDTH-1:0] axi4_r_user,
  input  logic                      axi4_r_valid,
  output logic                      axi4_r_ready,
  input  logic [  AXI_ID_WIDTH-1:0] axi4_b_id,
  input  logic [             2-1:0] axi4_b_resp,
  input  logic [AXI_USER_WIDTH-1:0] axi4_b_user,
  input  logic                      axi4_b_valid,
  output logic                      axi4_b_ready
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Only physical byte lanes require strobes.
  localparam integer AXI_STRB_WIDTH = XLEN / 8;
  // Lane geometry for a naturally aligned, single-beat command.
  localparam integer LANES = XLEN / 8;
  localparam integer LSB = 2 + XLEN / 64;
  localparam [2:0] FULL_SIZE = LSB[2:0];
  localparam [LANES-1:0] ALL_LANES = '1;
  localparam [LANES-1:0] NO_LANES = '0;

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

  // Track the selected SETUP and retain the result until ACCESS completes.
  logic src_setup;
  logic src_response;
  logic src_error;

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
  // Reject unsupported geometries during elaboration.
  initial begin : p_geometry
    if (!((XLEN == 32 || XLEN == 64) && PLEN >= LSB)) begin
      $fatal(1, "Unsupported bridge geometry");
    end
  end
  assign accept_en = rst_l;

  // Only a selected ACCESS can observe a terminal response.
  assign pready   = psel && penable && src_response;
  assign pslverr  = pready && src_error;
  assign cmd_size = FULL_SIZE;

  // Preserve PPROT for destinations supporting AMBA protection attributes.
  // Never start an external transfer before ACCESS or issue it twice on waits.
  always_ff @(posedge clk or negedge rst_l) begin : p_src_apb
    if (!rst_l) begin
      src_setup    <= 1'b0;
      src_response <= 1'b0;
      src_error    <= 1'b0;
      cmd_valid    <= 1'b0;
      cmd_write    <= 1'b0;
      cmd_addr     <= '0;
      cmd_wdata    <= '0;
      cmd_mask     <= NO_LANES;
      cmd_prot     <= '0;
      prdata       <= '0;
    end else if (cmd_valid) begin
      if (cmd_done) begin
        cmd_valid    <= 1'b0;
        src_response <= 1'b1;
        src_error    <= cmd_error;
        if (!cmd_write && !cmd_error) begin
          prdata <= cmd_rdata;
        end
      end
    end else if (src_response) begin
      if (pready) begin
        src_response <= 1'b0;
      end
    end else if (psel && !penable) begin
      src_setup <= 1'b1;
      cmd_write <= pwrite;
      cmd_addr  <= paddr;
      cmd_wdata <= pwdata;
      cmd_mask  <= pwrite ? pstrb : ALL_LANES;
      cmd_prot  <= pprot;
      prdata    <= '0;
      src_error <= (lane_mask(paddr, FULL_SIZE) == NO_LANES) || (!pwrite && pstrb != NO_LANES);
    end else if (!psel) begin
      src_setup <= 1'b0;
    end else if (src_setup && accept_en) begin
      src_setup <= 1'b0;
      // Misalignment and illegal read strobes fail. Empty writes are no-ops.
      if (src_error || cmd_mask == NO_LANES) begin
        src_response <= 1'b1;
      end else begin
        cmd_valid <= 1'b1;
      end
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
  assign axi4_w_strb  = {{(AXI_STRB_WIDTH - LANES) {1'b0}}, cmd_mask};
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
