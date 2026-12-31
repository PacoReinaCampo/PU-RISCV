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
//              TileLink to AHB bridge                                        //
//              TileLink to AHB4 Bridge                                       //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Individual attribution not specified in the original source.

// TileLink UL to AHB-Lite bridge. One downstream transfer at a time.
// Both ports use the same rising clock, active-low reset and 32/64-bit data width.
// Byte addresses select little-endian lanes. No clock or data width conversion.
module riscv_tl2ahb #(
  // Address and data widths are in bits. Each byte has one strobe.
  parameter integer PLEN            = 64,
  parameter integer XLEN            = 64,
  parameter integer TL_SOURCE_WIDTH = 10
) (
  // Shared rising clock and asynchronous active-low reset.
  input  logic                       clk,
  input  logic                       rst_l,
  // TileLink request a.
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
  // TileLink response d.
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
  // AHB4 address and control.
  output logic                       ahb4_hsel,
  output logic [           PLEN-1:0] ahb4_haddr,
  output logic [              2-1:0] ahb4_htrans,
  output logic                       ahb4_hwrite,
  output logic [              3-1:0] ahb4_hsize,
  output logic [              3-1:0] ahb4_hburst,
  output logic [              4-1:0] ahb4_hprot,
  output logic                       ahb4_hmastlock,
  output logic                       ahb4_hreadyin,
  // AHB4 write data.
  output logic [           XLEN-1:0] ahb4_hwdata,
  // AHB4 read data and response.
  input  logic [           XLEN-1:0] ahb4_hrdata,
  input  logic                       ahb4_hreadyout,
  input  logic                       ahb4_hresp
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

  // Only an aligned power-of-two group of lanes fits a single AHB transfer.
  logic dst_data_phase;
  logic dst_supported;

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

  // Narrow masked writes without shifting the data or touching unselected lanes.
  // Reject sparse masks locally to avoid multiple accesses to a peripheral.
  always @* begin : p_dst_ahb_lanes
    ahb4_haddr    = cmd_addr;
    ahb4_hsize    = cmd_size;
    dst_supported = !cmd_write;
    if (cmd_write) begin
      for (integer size_index = 0; size_index <= LSB; size_index = size_index + 1) begin
        for (integer lane = 0; lane < LANES; lane = lane + 1) begin
          if (((lane % (1 << size_index)) == 0) &&
              (cmd_mask == ((ALL_LANES >> (LANES - (1 << size_index))) << lane))) begin
            ahb4_haddr[LSB-1:0] = lane[LSB-1:0];
            ahb4_hsize          = size_index[2:0];
            dst_supported       = 1'b1;
          end
        end
      end
    end
  end

  // Single-target AHB-Lite connection with the slave driving global HREADY.
  assign ahb4_hreadyin  = ahb4_hreadyout;
  assign ahb4_hsel      = cmd_valid && !dst_data_phase && dst_supported;
  assign ahb4_htrans    = ahb4_hsel ? 2'b10 : 2'b00;
  assign ahb4_hburst    = 3'b000;
  assign ahb4_hmastlock = 1'b0;
  assign ahb4_hprot     = {2'b00, cmd_prot[0], ~cmd_prot[2]};
  assign ahb4_hwrite    = cmd_write;
  assign ahb4_hwdata    = cmd_wdata;
  assign cmd_rdata      = ahb4_hrdata;
  assign cmd_done       = cmd_valid && (!dst_supported || (dst_data_phase && ahb4_hreadyout));
  assign cmd_error      = cmd_done && (!dst_supported || ahb4_hresp);

  // The pending command holds its payload throughout both phases and all waits.
  always_ff @(posedge clk or negedge rst_l) begin : p_dst_ahb_transfer
    if (!rst_l) begin
      dst_data_phase <= 1'b0;
    end else if (ahb4_hreadyout) begin
      dst_data_phase <= ahb4_hsel;
    end
  end
endmodule
