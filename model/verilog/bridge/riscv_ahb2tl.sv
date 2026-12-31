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
//              AHB to TileLink bridge                                        //
//              AHB4 to TileLink Bridge                                       //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Individual attribution not specified in the original source.

// AHB-Lite to TileLink UL bridge. One downstream transfer at a time.
// Both ports use the same rising clock, active-low reset and 32/64-bit data width.
// Byte addresses select little-endian lanes. No clock or data width conversion.
module riscv_ahb2tl #(
  // Address and data widths are in bits. Each byte has one strobe.
  parameter integer PLEN            = 64,
  parameter integer XLEN            = 64,
  parameter integer TL_SOURCE_WIDTH = 10
) (
  // Shared rising clock and asynchronous active-low reset.
  input  logic                       clk,
  input  logic                       rst_l,
  // AHB4 address and control.
  input  logic                       ahb4_hsel,
  input  logic [           PLEN-1:0] ahb4_haddr,
  input  logic [              2-1:0] ahb4_htrans,
  input  logic                       ahb4_hwrite,
  input  logic [              3-1:0] ahb4_hsize,
  input  logic [              3-1:0] ahb4_hburst,
  input  logic [              4-1:0] ahb4_hprot,
  input  logic                       ahb4_hmastlock,
  input  logic                       ahb4_hreadyin,
  // AHB4 write data.
  input  logic [           XLEN-1:0] ahb4_hwdata,
  // AHB4 read data and response.
  output logic [           XLEN-1:0] ahb4_hrdata,
  output logic                       ahb4_hreadyout,
  output logic                       ahb4_hresp,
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
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Preserve the address phase until the corresponding data phase completes.
  typedef enum logic [2:0] {
    STATE_IDLE,
    STATE_WDATA,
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

  // AHB-Lite terminates an ERROR with a low-ready cycle and a high-ready cycle.
  assign ahb4_hresp = (src_state == STATE_ERROR_FIRST) || (src_state == STATE_ERROR_LAST);
  assign ahb4_hreadyout = !rst_l || ((src_state == STATE_IDLE) && accept_en) || (src_state == STATE_OK) ||
    (src_state == STATE_ERROR_LAST);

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
          if (ahb4_hreadyin && ahb4_hreadyout) begin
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
              end else begin
                cmd_valid <= 1'b1;
                src_state <= STATE_WAIT;
              end
            end
          end
        end
        STATE_WDATA: begin
          cmd_wdata <= ahb4_hwdata;
          cmd_valid <= 1'b1;
          src_state <= STATE_WAIT;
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
