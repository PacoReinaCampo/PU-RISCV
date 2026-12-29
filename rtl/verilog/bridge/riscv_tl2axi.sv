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
//              TileLink to AXI bridge                                        //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Individual attribution not specified in the original source.

// TileLink UL to AXI4 single-beat bridge. One downstream transfer at a time.
// Both ports use the same rising clock, active-low reset and 32/64-bit data width.
// Byte addresses select little-endian lanes. No clock or data width conversion.
// AXI supports naturally aligned INCR/FIXED singles without exclusive access.
module riscv_tl2axi #(
  // Address and data widths are in bits. Each byte has one strobe.
  parameter integer PLEN            = 64,
  parameter integer XLEN            = 64,
  parameter integer AXI_ID_WIDTH    = 10,
  parameter integer AXI_USER_WIDTH  = 10,
  parameter integer TL_SOURCE_WIDTH = 10
) (
  // Shared rising clock and asynchronous active-low reset.
  input  logic                       clk,
  input  logic                       rst_l,
  // TileLink A requests and matching D responses.
  input  logic                       tl_a_valid,
  output logic                       tl_a_ready,
  input  logic [              3-1:0] tl_a_opcode,
  input  logic [              3-1:0] tl_a_param,
  input  logic [              3-1:0] tl_a_size,
  input  logic [TL_SOURCE_WIDTH-1:0] tl_a_source,
  input  logic [           PLEN-1:0] tl_a_address,
  input  logic [         XLEN/8-1:0] tl_a_mask,
  input  logic [           XLEN-1:0] tl_a_data,
  input  logic                       tl_a_corrupt,
  output logic                       tl_d_valid,
  input  logic                       tl_d_ready,
  output logic [              3-1:0] tl_d_opcode,
  output logic [              2-1:0] tl_d_param,
  output logic [              3-1:0] tl_d_size,
  output logic [TL_SOURCE_WIDTH-1:0] tl_d_source,
  output logic                       tl_d_sink,
  output logic                       tl_d_denied,
  output logic [           XLEN-1:0] tl_d_data,
  output logic                       tl_d_corrupt,
  // AXI write and read addresses with independent handshakes.
  output logic [   AXI_ID_WIDTH-1:0] axi4_aw_id,
  output logic [           PLEN-1:0] axi4_aw_addr,
  output logic [              8-1:0] axi4_aw_len,
  output logic [              3-1:0] axi4_aw_size,
  output logic [              2-1:0] axi4_aw_burst,
  output logic                       axi4_aw_lock,
  output logic [              4-1:0] axi4_aw_cache,
  output logic [              3-1:0] axi4_aw_prot,
  output logic [              4-1:0] axi4_aw_qos,
  output logic [              4-1:0] axi4_aw_region,
  output logic [ AXI_USER_WIDTH-1:0] axi4_aw_user,
  output logic                       axi4_aw_valid,
  input  logic                       axi4_aw_ready,
  output logic [   AXI_ID_WIDTH-1:0] axi4_ar_id,
  output logic [           PLEN-1:0] axi4_ar_addr,
  output logic [              8-1:0] axi4_ar_len,
  output logic [              3-1:0] axi4_ar_size,
  output logic [              2-1:0] axi4_ar_burst,
  output logic                       axi4_ar_lock,
  output logic [              4-1:0] axi4_ar_cache,
  output logic [              3-1:0] axi4_ar_prot,
  output logic [              4-1:0] axi4_ar_qos,
  output logic [              4-1:0] axi4_ar_region,
  output logic [ AXI_USER_WIDTH-1:0] axi4_ar_user,
  output logic                       axi4_ar_valid,
  input  logic                       axi4_ar_ready,
  // AXI write data and per-byte write strobes.
  output logic [           XLEN-1:0] axi4_w_data,
  output logic [         XLEN/8-1:0] axi4_w_strb,
  output logic                       axi4_w_last,
  output logic [ AXI_USER_WIDTH-1:0] axi4_w_user,
  output logic                       axi4_w_valid,
  input  logic                       axi4_w_ready,
  // AXI read data and write completion channels.
  input  logic [   AXI_ID_WIDTH-1:0] axi4_r_id,
  input  logic [           XLEN-1:0] axi4_r_data,
  input  logic [              2-1:0] axi4_r_resp,
  input  logic                       axi4_r_last,
  input  logic [ AXI_USER_WIDTH-1:0] axi4_r_user,
  input  logic                       axi4_r_valid,
  output logic                       axi4_r_ready,
  input  logic [   AXI_ID_WIDTH-1:0] axi4_b_id,
  input  logic [              2-1:0] axi4_b_resp,
  input  logic [ AXI_USER_WIDTH-1:0] axi4_b_user,
  input  logic                       axi4_b_valid,
  output logic                       axi4_b_ready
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

  // TileLink-UL opcodes and byte lanes for the current A-channel offer.
  localparam [2:0] OPCODE_TL_GET = 3'b100;
  localparam [2:0] OPCODE_TL_FULL = 3'b000;
  localparam [2:0] OPCODE_TL_PARTIAL = 3'b001;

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

  // Validate opcode and enabled lanes against the transfer size.
  logic [LANES-1:0] src_expected_mask;
  logic             src_request_ok;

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

  // A single outstanding transfer owns both the command and its D response.
  assign tl_a_ready = rst_l && accept_en && !cmd_valid && !tl_d_valid;
  assign tl_d_param = 2'b00;
  assign tl_d_sink  = 1'b0;
  assign cmd_prot   = 3'b000;

  // Reject unsupported opcodes, corrupt data and out-of-range byte enables.
  assign src_expected_mask = lane_mask(tl_a_address, tl_a_size);
  assign src_request_ok = !tl_a_corrupt && tl_a_param == 3'b000 && src_expected_mask != NO_LANES &&
    (((tl_a_opcode == OPCODE_TL_GET || tl_a_opcode == OPCODE_TL_FULL) && tl_a_mask == src_expected_mask) ||
     (tl_a_opcode == OPCODE_TL_PARTIAL && (tl_a_mask & ~src_expected_mask) == NO_LANES));

  // Return the original source and size even for a locally denied request.
  always @(posedge clk or negedge rst_l) begin : p_src_tilelink
    if (!rst_l) begin
      cmd_valid    <= 1'b0;
      cmd_write    <= 1'b0;
      cmd_addr     <= '0;
      cmd_wdata    <= '0;
      cmd_mask     <= NO_LANES;
      cmd_size     <= '0;
      tl_d_valid   <= 1'b0;
      tl_d_opcode  <= '0;
      tl_d_size    <= '0;
      tl_d_source  <= '0;
      tl_d_denied  <= 1'b0;
      tl_d_corrupt <= 1'b0;
      tl_d_data    <= '0;
    end else if (tl_a_valid && tl_a_ready) begin
      tl_d_opcode  <= tl_a_opcode == OPCODE_TL_GET ? 3'b001 : 3'b000;
      tl_d_size    <= tl_a_size;
      tl_d_source  <= tl_a_source;
      tl_d_data    <= '0;
      tl_d_denied  <= !src_request_ok;
      tl_d_corrupt <= !src_request_ok && tl_a_opcode == OPCODE_TL_GET;
      if (src_request_ok && tl_a_mask != NO_LANES) begin
        cmd_valid <= 1'b1;
        cmd_write <= tl_a_opcode != OPCODE_TL_GET;
        cmd_addr  <= tl_a_address;
        cmd_wdata <= tl_a_data;
        cmd_mask  <= tl_a_mask;
        cmd_size  <= tl_a_size;
      end else begin
        // An empty PutPartialData is acknowledged without a bus access.
        tl_d_valid <= 1'b1;
      end
    end else if (cmd_valid && cmd_done) begin
      cmd_valid    <= 1'b0;
      tl_d_valid   <= 1'b1;
      tl_d_denied  <= cmd_error;
      tl_d_corrupt <= cmd_error && !cmd_write;
      if (!cmd_write && !cmd_error) begin
        tl_d_data <= cmd_rdata;
      end
    end else if (tl_d_valid && tl_d_ready) begin
      tl_d_valid <= 1'b0;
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
