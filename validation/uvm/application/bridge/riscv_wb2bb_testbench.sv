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
//              WB to BB bridge testbench                                     //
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
interface riscv_wb2bb_pins #(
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
module riscv_wb2bb_testbench #(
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
  localparam int REQUIRED = 5;  // Expected number of completed requests before draining the scoreboard.

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Input and output bundles use disjoint storage to preserve monitor independence.
  typedef struct packed {
    // Pack the signal values for one monitored clock cycle.
    logic               rst_l;
    logic [XLEN - 1:0]  wb_adr_i;
    logic [XLEN - 1:0]  wb_dat_i;
    logic [LANES - 1:0] wb_sel_i;
    logic               wb_we_i;
    logic               wb_cyc_i;
    logic               wb_stb_i;
    logic [2:0]         wb_cti_i;
    logic [1:0]         wb_bte_i;
    logic               rsp_valid;
    logic [XLEN - 1:0]  rsp_rdata;
    logic               req_ready;
    logic               rsp_error;
  } drive_t;

  typedef struct packed {
    // Pack the signal values for one monitored clock cycle.
    logic [XLEN - 1:0]  wb_dat_o;
    logic               wb_ack_o;
    logic               wb_err_o;
    logic [2:0]         wb_rty_o;
    logic               req_valid;
    logic               rsp_ready;
    logic [XLEN - 1:0]  req_addr;
    logic               req_write;
    logic [LANES - 1:0] req_strb;
    logic [XLEN - 1:0]  req_wdata;
  } sample_t;

  // Expose the local pin interface through the UVM configuration database.
  typedef virtual riscv_wb2bb_pins #($bits(drive_t), $bits(sample_t)) pins_t;

  // Attach only the local bridge classes to this instance.
  `include "riscv_wb2bb_support.svh"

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
  riscv_wb2bb_pins #(
    .DRIVE_BITS ($bits(drive_t)),
    .SAMPLE_BITS($bits(sample_t))
  ) u_pins (
    .clk(clk)
  );
  assign inputs          = u_pins.drive;
  assign u_pins.observed = outputs;

  riscv_wb2bb #(
    .PLEN(XLEN),
    .XLEN(XLEN)
  ) u_dut (
    .clk      (clk),
    .rst_l    (inputs.rst_l),
    .wb_adr_i (inputs.wb_adr_i),
    .wb_dat_i (inputs.wb_dat_i),
    .wb_sel_i (inputs.wb_sel_i),
    .wb_we_i  (inputs.wb_we_i),
    .wb_cyc_i (inputs.wb_cyc_i),
    .wb_stb_i (inputs.wb_stb_i),
    .wb_cti_i (inputs.wb_cti_i),
    .wb_bte_i (inputs.wb_bte_i),
    .wb_dat_o (outputs.wb_dat_o),
    .wb_ack_o (outputs.wb_ack_o),
    .wb_err_o (outputs.wb_err_o),
    .wb_rty_o (outputs.wb_rty_o),
    .req_valid(outputs.req_valid),
    .rsp_ready(outputs.rsp_ready),
    .req_addr (outputs.req_addr),
    .rsp_valid(inputs.rsp_valid),
    .req_write(outputs.req_write),
    .req_strb (outputs.req_strb),
    .req_wdata(outputs.req_wdata),
    .rsp_rdata(inputs.rsp_rdata),
    .req_ready(inputs.req_ready),
    .rsp_error(inputs.rsp_error)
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
    run_test("riscv_wb2bb_test");
  end

  // Detect incomplete handshakes independently of the UVM objection count.
  initial begin : p_watchdog
    #100000;
    `uvm_fatal("TIMEOUT", "Protocol replay timed out")
  end
endmodule
