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
//              TL to WB bridge testbench                                     //
//              UVM verification                                              //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

`timescale 1ns / 1ps
`include "uvm_macros.svh"

// The monitor sees only the physical pins and the free-running clock.
interface riscv_tl2wb_pins #(
  // Size the driven and observed vectors independently.
  parameter int DRIVE_BITS  = 1,
  parameter int SAMPLE_BITS = 1
) (
  input logic clk  // Reference clock for drive and sample timing.
);  // Sample DUT outputs at the rising edge.
  // Keep the driven and observed vectors separate.
  logic [ DRIVE_BITS-1:0] drive;
  wire  [SAMPLE_BITS-1:0] observed;  // Pin values captured independently of the predicted response.
endinterface

// Run the directed protocol replay through a private, component-local UVM environment.
module riscv_tl2wb_testbench #(
  // Set the processor word width in bits.
  parameter integer XLEN = 32
);
  import uvm_pkg::*;

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  localparam integer LANES = XLEN / 8;  // Addressable byte lanes in one data word.
  localparam logic [XLEN - 1:0] TEST_ADDR = XLEN'(32'h81a5_1030);  // Aligned address for the full-width transfer.
  // Known payload sent to the target on a write.
  localparam logic [XLEN - 1:0] WRITE_DATA = XLEN'(64'h893d_27fc_140b_56a9);
  // Data returned by the independent target model.
  localparam logic [XLEN - 1:0] READ_DATA = XLEN'(64'he0c5_a23d_1b96_874f);
  localparam logic [LANES - 1:0] ALL_LANES = '1;  // Select all bytes of the data word.
  localparam logic [LANES - 1:0] LAST_LANE = LANES'(1) << (LANES - 1);  // Select only the most significant byte.
  // Encode one complete data word as a power of two bytes.
  localparam logic [2:0] FULL_SIZE = XLEN == 32 ? 3'd2 : 3'd3;
  // Address of the highest byte of the transfer.
  localparam logic [XLEN - 1:0] LAST_ADDR = TEST_ADDR + XLEN'(LANES - 1);
  localparam logic [2:0] TL_GET = 3'd4;  // TileLink read request opcode.
  localparam logic [2:0] TL_PUT_FULL = 3'd0;  // TileLink full write request opcode.
  localparam logic [2:0] TL_ACCESS_ACK = 3'd0;  // TileLink acknowledgement without a data payload.
  localparam logic [2:0] TL_ACCESS_ACK_DATA = 3'd1;  // TileLink acknowledgement carrying the read data.
  localparam int REQUIRED = 5;  // Expected number of completed requests before draining the scoreboard.

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Input and output bundles use disjoint storage to preserve monitor independence.
  typedef struct packed {
    // Pack the signal values for one monitored clock cycle.
    logic               rst_l;
    logic               tl_a_valid;
    logic [2:0]         tl_a_opcode;
    logic [2:0]         tl_a_param;
    logic [2:0]         tl_a_size;
    logic [9:0]         tl_a_source;
    logic [XLEN - 1:0]  tl_a_address;
    logic [LANES - 1:0] tl_a_mask;
    logic [XLEN - 1:0]  tl_a_data;
    logic               tl_a_corrupt;
    logic               tl_d_ready;
    logic [XLEN - 1:0]  wb_dat_i;
    logic               wb_ack_i;
    logic               wb_err_i;
    logic [2:0]         wb_rty_i;
  } drive_t;

  typedef struct packed {
    // Pack the signal values for one monitored clock cycle.
    logic               tl_a_ready;
    logic               tl_d_valid;
    logic [2:0]         tl_d_opcode;
    logic [1:0]         tl_d_param;
    logic [2:0]         tl_d_size;
    logic [9:0]         tl_d_source;
    logic               tl_d_sink;
    logic               tl_d_denied;
    logic [XLEN - 1:0]  tl_d_data;
    logic               tl_d_corrupt;
    logic [XLEN - 1:0]  wb_adr_o;
    logic [XLEN - 1:0]  wb_dat_o;
    logic [LANES - 1:0] wb_sel_o;
    logic               wb_we_o;
    logic               wb_cyc_o;
    logic               wb_stb_o;
    logic [2:0]         wb_cti_o;
    logic [1:0]         wb_bte_o;
  } sample_t;

  // Expose the local pin interface through the UVM configuration database.
  typedef virtual riscv_tl2wb_pins #($bits(drive_t), $bits(sample_t)) pins_t;

  // Attach only the local bridge classes to this instance.
  `include "riscv_tl2wb_support.svh"

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Clock both the pin interface and the monitored device.
  logic         clk = 1'b0;
  wire drive_t  inputs;  // Pack only the pins driven by the initiator and responder.
  wire sample_t outputs;  // Sample the DUT outputs independently of the drive vector.

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Match each interface vector to the packed transaction width.
  riscv_tl2wb_pins #(
    .DRIVE_BITS ($bits(drive_t)),
    .SAMPLE_BITS($bits(sample_t))
  ) u_pins (
    .clk(clk)
  );
  assign inputs          = u_pins.drive;
  assign u_pins.observed = outputs;

  riscv_tl2wb #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk         (clk),
    .rst_l       (inputs.rst_l),
    .tl_a_valid  (inputs.tl_a_valid),
    .tl_a_ready  (outputs.tl_a_ready),
    .tl_a_opcode (inputs.tl_a_opcode),
    .tl_a_param  (inputs.tl_a_param),
    .tl_a_size   (inputs.tl_a_size),
    .tl_a_source (inputs.tl_a_source),
    .tl_a_address(inputs.tl_a_address),
    .tl_a_mask   (inputs.tl_a_mask),
    .tl_a_data   (inputs.tl_a_data),
    .tl_a_corrupt(inputs.tl_a_corrupt),
    .tl_d_valid  (outputs.tl_d_valid),
    .tl_d_ready  (inputs.tl_d_ready),
    .tl_d_opcode (outputs.tl_d_opcode),
    .tl_d_param  (outputs.tl_d_param),
    .tl_d_size   (outputs.tl_d_size),
    .tl_d_source (outputs.tl_d_source),
    .tl_d_sink   (outputs.tl_d_sink),
    .tl_d_denied (outputs.tl_d_denied),
    .tl_d_data   (outputs.tl_d_data),
    .tl_d_corrupt(outputs.tl_d_corrupt),
    .wb_adr_o    (outputs.wb_adr_o),
    .wb_dat_o    (outputs.wb_dat_o),
    .wb_sel_o    (outputs.wb_sel_o),
    .wb_we_o     (outputs.wb_we_o),
    .wb_cyc_o    (outputs.wb_cyc_o),
    .wb_stb_o    (outputs.wb_stb_o),
    .wb_cti_o    (outputs.wb_cti_o),
    .wb_bte_o    (outputs.wb_bte_o),
    .wb_dat_i    (inputs.wb_dat_i),
    .wb_ack_i    (inputs.wb_ack_i),
    .wb_err_i    (inputs.wb_err_i),
    .wb_rty_i    (inputs.wb_rty_i)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // The independent clock continues even if a driver or sequence blocks.
  always begin : p_clock
    #5 clk = ~clk;
  end

  // Start one registered test with a typed binding for its agent.
  initial begin : p_run
    if (XLEN != 32 && XLEN != 64) begin
      $fatal(1, "Unsupported XLEN");
    end
    uvm_config_db#(pins_t)::set(null, "uvm_test_top.env.agent.*", "pins", u_pins);
    run_test("riscv_tl2wb_test");
  end

  // Detect incomplete handshakes independently of the UVM objection count.
  initial begin : p_watchdog
    #100000;
    `uvm_fatal("TIMEOUT", "Protocol replay timed out")
  end
endmodule
