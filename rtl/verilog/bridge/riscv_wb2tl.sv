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
//              Wishbone to TileLink bridge                                   //
//              WishBone to TileLink Bridge                                   //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Individual attribution not specified in the original source.

// Wishbone Classic to TileLink UL bridge. One downstream transfer at a time.
// Both ports use the same rising clock, active-low reset and 32/64-bit data width.
// Byte addresses select little-endian lanes. No clock or data width conversion.
module riscv_wb2tl #(
  // Address and data widths are in bits. Each byte has one strobe.
  parameter integer PLEN            = 64,
  parameter integer XLEN            = 64,
  parameter integer TL_SOURCE_WIDTH = 10
) (
  // Shared rising clock and asynchronous active-low reset.
  input  logic                       clk,
  input  logic                       rst_l,
  // WishBone control and address.
  input  logic                       wb_cyc_i,
  input  logic                       wb_stb_i,
  input  logic                       wb_we_i,
  input  logic [           PLEN-1:0] wb_adr_i,
  input  logic [         XLEN/8-1:0] wb_sel_i,
  input  logic [              3-1:0] wb_cti_i,
  input  logic [              2-1:0] wb_bte_i,
  // WishBone data.
  input  logic [           XLEN-1:0] wb_dat_i,
  output logic [           XLEN-1:0] wb_dat_o,
  // WishBone termination and flow control.
  output logic                       wb_ack_o,
  output logic                       wb_err_o,
  output logic [              3-1:0] wb_rty_o,
  // TileLink request a.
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
  // TileLink response d.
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

  // Classic permits a single outstanding request. Discard abandoned responses.
  logic            src_selected;
  logic            src_aborted;
  logic            src_response;
  logic            src_failed;
  logic            src_supported;
  logic [PLEN-1:0] src_address;
  logic [     2:0] src_size;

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

  // CTI and BTE are informational on this non-pipelined Classic port.
  assign src_selected = rst_l && wb_cyc_i && wb_stb_i;
  assign wb_ack_o     = src_selected && src_response && !src_failed;
  assign wb_err_o     = src_selected && src_response && src_failed;
  assign wb_rty_o     = 3'b000;
  assign cmd_prot     = 3'b000;

  // Accept word addresses with SEL or matching byte addresses from the BIU.
  // Never widen sparse reads. Aligned sparse writes use the original mask.
  always @* begin : p_src_wb_lanes
    src_address   = wb_adr_i;
    src_size      = FULL_SIZE;
    src_supported = wb_we_i && wb_adr_i[LSB-1:0] == '0;
    for (integer size_index = 0; size_index <= LSB; size_index = size_index + 1) begin
      for (integer lane = 0; lane < LANES; lane = lane + 1) begin
        if ((lane % (1 << size_index)) == 0 && (wb_adr_i[LSB-1:0] == '0 || wb_adr_i[LSB-1:0] == lane[LSB-1:0]) &&
            wb_sel_i == ((ALL_LANES >> (LANES - (1 << size_index))) << lane)) begin
          src_address[LSB-1:0] = lane[LSB-1:0];
          src_size             = size_index[2:0];
          src_supported        = 1'b1;
        end
      end
    end
  end

  // Drain any issued command on abort. Never return it to a later cycle.
  always_ff @(posedge clk or negedge rst_l) begin : p_src_wb_cycle
    if (!rst_l) begin
      src_response <= 1'b0;
      src_failed   <= 1'b0;
      src_aborted  <= 1'b0;
      cmd_valid    <= 1'b0;
      cmd_write    <= 1'b0;
      cmd_addr     <= '0;
      cmd_wdata    <= '0;
      cmd_mask     <= NO_LANES;
      cmd_size     <= '0;
      wb_dat_o     <= '0;
    end else if (cmd_valid) begin
      if (!src_selected) begin
        src_aborted <= 1'b1;
      end
      if (cmd_done) begin
        cmd_valid    <= 1'b0;
        src_response <= src_selected && !src_aborted;
        src_failed   <= cmd_error;
        wb_dat_o     <= cmd_error || cmd_write ? '0 : cmd_rdata;
      end
    end else if (src_response) begin
      src_response <= 1'b0;
    end else if (src_selected && accept_en) begin
      src_aborted <= 1'b0;
      if (!src_supported || wb_sel_i == NO_LANES) begin
        src_response <= 1'b1;
        src_failed   <= !src_supported;
        wb_dat_o     <= '0;
      end else begin
        cmd_valid <= 1'b1;
        cmd_addr  <= src_address;
        cmd_size  <= src_size;
        cmd_mask  <= wb_sel_i;
        cmd_write <= wb_we_i;
        cmd_wdata <= wb_dat_i;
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
