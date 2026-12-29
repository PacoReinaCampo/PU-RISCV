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
//              AXI to TileLink bridge                                        //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Individual attribution not specified in the original source.

// AXI4 single-beat to TileLink UL bridge. One downstream transfer at a time.
// Both ports use the same rising clock, active-low reset and 32/64-bit data width.
// Byte addresses select little-endian lanes. No clock or data width conversion.
// AXI supports naturally aligned INCR/FIXED singles without exclusive access.
module riscv_axi2tl #(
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
  // AXI write and read addresses with independent handshakes.
  input  logic [   AXI_ID_WIDTH-1:0] axi4_aw_id,
  input  logic [           PLEN-1:0] axi4_aw_addr,
  input  logic [              8-1:0] axi4_aw_len,
  input  logic [              3-1:0] axi4_aw_size,
  input  logic [              2-1:0] axi4_aw_burst,
  input  logic                       axi4_aw_lock,
  input  logic [              4-1:0] axi4_aw_cache,
  input  logic [              3-1:0] axi4_aw_prot,
  input  logic [              4-1:0] axi4_aw_qos,
  input  logic [              4-1:0] axi4_aw_region,
  input  logic [ AXI_USER_WIDTH-1:0] axi4_aw_user,
  input  logic                       axi4_aw_valid,
  output logic                       axi4_aw_ready,
  input  logic [   AXI_ID_WIDTH-1:0] axi4_ar_id,
  input  logic [           PLEN-1:0] axi4_ar_addr,
  input  logic [              8-1:0] axi4_ar_len,
  input  logic [              3-1:0] axi4_ar_size,
  input  logic [              2-1:0] axi4_ar_burst,
  input  logic                       axi4_ar_lock,
  input  logic [              4-1:0] axi4_ar_cache,
  input  logic [              3-1:0] axi4_ar_prot,
  input  logic [              4-1:0] axi4_ar_qos,
  input  logic [              4-1:0] axi4_ar_region,
  input  logic [ AXI_USER_WIDTH-1:0] axi4_ar_user,
  input  logic                       axi4_ar_valid,
  output logic                       axi4_ar_ready,
  // AXI write data and per-byte write strobes.
  input  logic [           XLEN-1:0] axi4_w_data,
  input  logic [         XLEN/8-1:0] axi4_w_strb,
  input  logic                       axi4_w_last,
  input  logic [ AXI_USER_WIDTH-1:0] axi4_w_user,
  input  logic                       axi4_w_valid,
  output logic                       axi4_w_ready,
  // AXI read data and write completion channels.
  output logic [   AXI_ID_WIDTH-1:0] axi4_r_id,
  output logic [           XLEN-1:0] axi4_r_data,
  output logic [              2-1:0] axi4_r_resp,
  output logic                       axi4_r_last,
  output logic [ AXI_USER_WIDTH-1:0] axi4_r_user,
  output logic                       axi4_r_valid,
  input  logic                       axi4_r_ready,
  output logic [   AXI_ID_WIDTH-1:0] axi4_b_id,
  output logic [              2-1:0] axi4_b_resp,
  output logic [ AXI_USER_WIDTH-1:0] axi4_b_user,
  output logic                       axi4_b_valid,
  input  logic                       axi4_b_ready,
  // TileLink A requests and matching D responses.
  output logic                       tl_a_valid,
  input  logic                       tl_a_ready,
  output logic [              3-1:0] tl_a_opcode,
  output logic [              3-1:0] tl_a_param,
  output logic [              3-1:0] tl_a_size,
  output logic [TL_SOURCE_WIDTH-1:0] tl_a_source,
  output logic [           PLEN-1:0] tl_a_address,
  output logic [         XLEN/8-1:0] tl_a_mask,
  output logic [           XLEN-1:0] tl_a_data,
  output logic                       tl_a_corrupt,
  input  logic                       tl_d_valid,
  output logic                       tl_d_ready,
  input  logic [              3-1:0] tl_d_opcode,
  input  logic [              2-1:0] tl_d_param,
  input  logic [              3-1:0] tl_d_size,
  input  logic [TL_SOURCE_WIDTH-1:0] tl_d_source,
  input  logic                       tl_d_sink,
  input  logic                       tl_d_denied,
  input  logic [           XLEN-1:0] tl_d_data,
  input  logic                       tl_d_corrupt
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

  // One read slot and one independently assembled write slot. A response
  // retains its slot, including its ID, through downstream backpressure.
  logic                      src_aw_full;
  logic                      src_w_full;
  logic                      src_ar_full;
  logic                      src_aw_bad;
  logic                      src_ar_bad;
  logic                      src_w_last;
  logic                      src_drain;
  logic [               7:0] src_aw_len;
  logic [               7:0] src_ar_len;
  logic [          PLEN-1:0] src_aw_addr;
  logic [          PLEN-1:0] src_ar_addr;
  logic [               2:0] src_aw_size;
  logic [               2:0] src_ar_size;
  logic [               2:0] src_aw_prot;
  logic [               2:0] src_ar_prot;
  logic [          XLEN-1:0] src_w_data;
  logic [AXI_STRB_WIDTH-1:0] src_w_strb;
  logic [         LANES-1:0] src_aw_mask;
  logic [         LANES-1:0] src_ar_mask;

  // One fixed source ID is sufficient while at most one D reply is pending.
  logic       dst_wait_reply;
  logic [2:0] dst_expected_opcode;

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

  // Complete a partially accepted write even if new admissions are disabled.
  assign axi4_aw_ready = rst_l && !src_aw_full && (accept_en || src_w_full);
  assign axi4_w_ready  = rst_l && (src_drain || (!src_w_full && (accept_en || src_aw_full)));
  assign axi4_ar_ready = rst_l && !src_ar_full && accept_en;
  assign axi4_b_user   = '0;
  assign axi4_r_user   = '0;
  assign axi4_r_last   = (src_ar_len == 0);

  // The target supports aligned single-beat FIXED and INCR requests.
  // Unsupported transactions return SLVERR without touching the peripheral.
  always_ff @(posedge clk or negedge rst_l) begin : p_src_axi
    if (!rst_l) begin
      src_aw_full  <= 1'b0;
      src_w_full   <= 1'b0;
      src_ar_full  <= 1'b0;
      src_aw_bad   <= 1'b0;
      src_ar_bad   <= 1'b0;
      src_w_last   <= 1'b0;
      src_drain    <= 1'b0;
      src_aw_len   <= '0;
      src_ar_len   <= '0;
      src_aw_addr  <= '0;
      src_ar_addr  <= '0;
      src_aw_size  <= '0;
      src_ar_size  <= '0;
      src_aw_prot  <= '0;
      src_ar_prot  <= '0;
      src_w_data   <= '0;
      src_w_strb   <= '0;
      src_aw_mask  <= '0;
      src_ar_mask  <= '0;
      axi4_b_id    <= '0;
      axi4_b_resp  <= '0;
      axi4_b_valid <= 1'b0;
      axi4_r_id    <= '0;
      axi4_r_data  <= '0;
      axi4_r_resp  <= '0;
      axi4_r_valid <= 1'b0;
      cmd_valid    <= 1'b0;
      cmd_write    <= 1'b0;
      cmd_addr     <= '0;
      cmd_wdata    <= '0;
      cmd_mask     <= '0;
      cmd_size     <= '0;
      cmd_prot     <= '0;
    end else begin
      if (axi4_aw_valid && axi4_aw_ready) begin
        src_aw_full <= 1'b1;
        src_aw_addr <= axi4_aw_addr;
        src_aw_size <= axi4_aw_size;
        src_aw_prot <= axi4_aw_prot;
        src_aw_len  <= axi4_aw_len;
        src_aw_bad  <= axi4_aw_lock || axi4_aw_burst[1];
        src_aw_mask <= lane_mask(axi4_aw_addr, axi4_aw_size);
        axi4_b_id   <= axi4_aw_id;
      end

      if (axi4_w_valid && axi4_w_ready) begin
        if (src_drain) begin
          // The first beat is buffered. AWLEN counts the remaining beats.
          if (src_aw_len == 1) begin
            src_drain    <= 1'b0;
            axi4_b_valid <= 1'b1;
            axi4_b_resp  <= 2'b10;
          end else begin
            src_aw_len <= src_aw_len - 1'b1;
          end
        end else begin
          src_w_full <= 1'b1;
          src_w_data <= axi4_w_data;
          src_w_strb <= axi4_w_strb;
          src_w_last <= axi4_w_last;
        end
      end

      if (axi4_ar_valid && axi4_ar_ready) begin
        src_ar_full <= 1'b1;
        src_ar_addr <= axi4_ar_addr;
        src_ar_size <= axi4_ar_size;
        src_ar_prot <= axi4_ar_prot;
        src_ar_len  <= axi4_ar_len;
        src_ar_bad  <= axi4_ar_lock || axi4_ar_burst[1];
        src_ar_mask <= lane_mask(axi4_ar_addr, axi4_ar_size);
        axi4_r_id   <= axi4_ar_id;
      end

      if (axi4_b_valid && axi4_b_ready) begin
        axi4_b_valid <= 1'b0;
        src_aw_full  <= 1'b0;
        src_w_full   <= 1'b0;
      end
      if (axi4_r_valid && axi4_r_ready) begin
        if (src_ar_len == 0) begin
          axi4_r_valid <= 1'b0;
          src_ar_full  <= 1'b0;
        end else begin
          // Reject a burst with exactly ARLEN + 1 error responses.
          src_ar_len <= src_ar_len - 1'b1;
        end
      end

      // Dispatch a buffered pair first. Its response blocks another write
      // until accepted, so a queued read always gets the next opportunity.
      if (cmd_valid) begin
        if (cmd_done) begin
          cmd_valid <= 1'b0;
          if (cmd_write) begin
            axi4_b_valid <= 1'b1;
            axi4_b_resp  <= {cmd_error, 1'b0};
          end else begin
            axi4_r_valid <= 1'b1;
            axi4_r_resp  <= {cmd_error, 1'b0};
            axi4_r_data  <= cmd_error ? '0 : cmd_rdata;
          end
        end
      end else if (src_aw_full && src_w_full && !src_drain && !axi4_b_valid) begin
        if (src_aw_len != 0) begin
          src_drain <= 1'b1;
        end else if (src_aw_bad || !src_w_last || src_aw_mask == NO_LANES ||
                     (src_w_strb & ~{{(AXI_STRB_WIDTH - LANES) {1'b0}}, src_aw_mask}) != '0) begin
          axi4_b_valid <= 1'b1;
          axi4_b_resp  <= 2'b10;
        end else if (src_w_strb == '0) begin
          axi4_b_valid <= 1'b1;
          axi4_b_resp  <= 2'b00;
        end else begin
          cmd_valid <= 1'b1;
          cmd_write <= 1'b1;
          cmd_addr  <= src_aw_addr;
          cmd_wdata <= src_w_data;
          cmd_mask  <= src_w_strb[LANES-1:0];
          cmd_size  <= src_aw_size;
          cmd_prot  <= src_aw_prot;
        end
      end else if (src_ar_full && !axi4_r_valid) begin
        if (src_ar_bad || src_ar_len != 0 || src_ar_mask == NO_LANES) begin
          axi4_r_valid <= 1'b1;
          axi4_r_resp  <= 2'b10;
          axi4_r_data  <= '0;
        end else begin
          cmd_valid <= 1'b1;
          cmd_write <= 1'b0;
          cmd_addr  <= src_ar_addr;
          cmd_wdata <= '0;
          cmd_mask  <= src_ar_mask;
          cmd_size  <= src_ar_size;
          cmd_prot  <= src_ar_prot;
        end
      end
    end
  end

  // Keep the command stable until the target accepts it, then suppress reissue.
  assign tl_a_valid   = cmd_valid && !dst_wait_reply;
  assign tl_a_address = cmd_addr;
  assign tl_a_data    = cmd_wdata;
  assign tl_a_size    = cmd_size;
  assign tl_a_mask    = cmd_mask;
  assign tl_a_param   = 3'b000;
  assign tl_a_source  = '0;
  assign tl_a_corrupt = 1'b0;
  assign tl_a_opcode  = !cmd_write ? 3'b100 : cmd_mask == lane_mask(cmd_addr, cmd_size) ? 3'b000 : 3'b001;

  // A legal response may arrive in the same cycle as the A handshake.
  assign tl_d_ready = cmd_valid;
  assign cmd_done = tl_d_ready && tl_d_valid && (dst_wait_reply || tl_a_ready);
  assign cmd_rdata = tl_d_data;
  assign dst_expected_opcode = cmd_write ? 3'b000 : 3'b001;
  assign cmd_error = tl_d_denied || tl_d_corrupt || tl_d_source != '0 || tl_d_size != cmd_size ||
    tl_d_opcode != dst_expected_opcode || tl_d_param != 2'b00;

  // Completion takes priority when the target has zero response latency.
  always @(posedge clk or negedge rst_l) begin : p_dst_tilelink
    if (!rst_l) begin
      dst_wait_reply <= 1'b0;
    end else if (cmd_done) begin
      dst_wait_reply <= 1'b0;
    end else if (tl_a_valid && tl_a_ready) begin
      dst_wait_reply <= 1'b1;
    end
  end
endmodule
