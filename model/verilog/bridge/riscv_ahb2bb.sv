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
//              AHB to BackBone bridge                                        //
//              AHB4 to BackBone Bridge                                       //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Individual attribution not specified in the original source.

// AHB-Lite to BackBone Extended bridge. One downstream transfer at a time.
// Both ports use the same rising clock, active-low reset and 32/64-bit data width.
// Byte addresses select little-endian lanes. No clock or data width conversion.
// APB and BackBone use aligned words. Narrow reads require word-readable targets.
module riscv_ahb2bb #(
  // Address and data widths are in bits. Each byte has one strobe.
  parameter integer PLEN = 64,
  parameter integer XLEN = 64
) (
  // Shared rising clock and asynchronous active-low reset.
  input  logic              clk,
  input  logic              rst_l,
  // AHB4 address and control.
  input  logic              ahb4_hsel,
  input  logic [  PLEN-1:0] ahb4_haddr,
  input  logic [     2-1:0] ahb4_htrans,
  input  logic              ahb4_hwrite,
  input  logic [     3-1:0] ahb4_hsize,
  input  logic [     3-1:0] ahb4_hburst,
  input  logic [     4-1:0] ahb4_hprot,
  input  logic              ahb4_hmastlock,
  input  logic              ahb4_hreadyin,
  // AHB4 write data.
  input  logic [  XLEN-1:0] ahb4_hwdata,
  // AHB4 read data and response.
  output logic [  XLEN-1:0] ahb4_hrdata,
  output logic              ahb4_hreadyout,
  output logic              ahb4_hresp,
  // BackBone request.
  output logic              req_valid,
  input  logic              req_ready,
  output logic              req_write,
  output logic [  PLEN-1:0] req_addr,
  output logic [  XLEN-1:0] req_wdata,
  output logic [XLEN/8-1:0] req_strb,
  // BackBone response.
  input  logic              rsp_valid,
  output logic              rsp_ready,
  input  logic [  XLEN-1:0] rsp_rdata,
  input  logic              rsp_error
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

  // Separate request acceptance from the registered BackBone response.
  logic dst_wait_reply;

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

  // Byte enables retain their lane positions relative to the aligned word.
  assign req_addr  = (cmd_addr >> LSB) << LSB;
  assign req_valid = cmd_valid && !dst_wait_reply;
  assign req_write = cmd_write;
  assign req_wdata = cmd_wdata;
  assign req_strb  = cmd_write ? cmd_mask : NO_LANES;
  assign rsp_ready = dst_wait_reply;
  assign cmd_done  = dst_wait_reply && rsp_valid;
  assign cmd_error = rsp_error;
  assign cmd_rdata = rsp_rdata;

  // Suppress duplicate requests until the accepted command completes.
  always_ff @(posedge clk or negedge rst_l) begin : p_dst_backbone
    if (!rst_l) begin
      dst_wait_reply <= 1'b0;
    end else if (cmd_done) begin
      dst_wait_reply <= 1'b0;
    end else if (req_valid && req_ready) begin
      dst_wait_reply <= 1'b1;
    end
  end
endmodule
