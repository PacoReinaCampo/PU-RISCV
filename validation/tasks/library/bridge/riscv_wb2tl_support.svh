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
//              WB to TL bridge support                                       //
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

// Include inside the testbench module so each instance uses its own XLEN and pins.
////////////////////////////////////////////////////////////////////////////////
// Tasks
////////////////////////////////////////////////////////////////////////////////
// Drive requests while the clock is low and sample after all registered updates.
task automatic tick;
  #5 clk = 1'b1;
  #5 clk = 1'b0;
endtask

// One outstanding request, a stalled destination and exactly one response.
task automatic transfer(input logic write_en,  // Set for writes and clear for reads.
                        input logic failed,  // Inject a downstream error response.
                        input logic partial);  // Select just the most significant byte lane.
  // Derive enabled bytes independently of the outgoing bus mask.
  logic [LANES - 1:0] mask;
  logic [ XLEN - 1:0] address;
  logic [        2:0] size_code;
  mask      = ALL_LANES;
  address   = TEST_ADDR;
  size_code = FULL_SIZE;
  if (partial) begin
    mask      = LAST_LANE;
    address   = LAST_ADDR;
    size_code = 3'd0;
  end
  // Issue the upstream request with a nonzero tag where supported.
  wb_adr_i = TEST_ADDR;
  wb_cyc_i = 1'b1;
  wb_stb_i = 1'b1;
  wb_we_i  = write_en;
  wb_sel_i = mask;
  wb_dat_i = WRITE_DATA;
  tick();
  // Check payload and control on consecutive cycles under backpressure.
  repeat (2) begin
    if (wb_ack_o !== 1'b0) begin
      $fatal(1, "riscv_wb2tl mismatch on wb_ack_o");
    end
    if (wb_err_o !== 1'b0) begin
      $fatal(1, "riscv_wb2tl mismatch on wb_err_o");
    end
    if (tl_a_valid !== 1'b1) begin
      $fatal(1, "riscv_wb2tl mismatch on tl_a_valid");
    end
    if (tl_a_address !== address) begin
      $fatal(1, "riscv_wb2tl mismatch on tl_a_address");
    end
    if (tl_a_size !== size_code) begin
      $fatal(1, "riscv_wb2tl mismatch on tl_a_size");
    end
    if (tl_a_opcode !== (write_en ? TL_PUT_FULL : TL_GET)) begin
      $fatal(1, "riscv_wb2tl mismatch on tl_a_opcode");
    end
    if (tl_a_mask !== mask) begin
      $fatal(1, "riscv_wb2tl mismatch on tl_a_mask");
    end
    if (tl_a_source !== 10'd0) begin
      $fatal(1, "riscv_wb2tl mismatch on tl_a_source");
    end
    if (write_en) begin
      if (tl_a_data !== WRITE_DATA) begin
        $fatal(1, "riscv_wb2tl mismatch on tl_a_data");
      end
    end
    tick();
  end
  tl_a_ready = 1'b1;
  tick();
  tl_a_ready = 1'b0;
  if (tl_a_valid !== 1'b0) begin
    $fatal(1, "riscv_wb2tl mismatch on tl_a_valid");
  end
  if (tl_d_ready !== 1'b1) begin
    $fatal(1, "riscv_wb2tl mismatch on tl_d_ready");
  end
  tl_d_valid   = 1'b1;
  tl_d_data    = READ_DATA;
  tl_d_opcode  = (write_en ? TL_ACCESS_ACK : TL_ACCESS_ACK_DATA);
  tl_d_size    = size_code;
  tl_d_denied  = failed;
  tl_d_corrupt = failed && !write_en;
  tick();
  tl_d_valid = 1'b0;
  // Check response identity, data and error propagation before consuming it.
  if (wb_ack_o !== !failed) begin
    $fatal(1, "riscv_wb2tl mismatch on wb_ack_o");
  end
  if (wb_err_o !== failed) begin
    $fatal(1, "riscv_wb2tl mismatch on wb_err_o");
  end
  if (wb_rty_o !== 3'd0) begin
    $fatal(1, "riscv_wb2tl mismatch on wb_rty_o");
  end
  if (!write_en && !failed) begin
    if (wb_dat_o !== READ_DATA) begin
      $fatal(1, "riscv_wb2tl mismatch on wb_dat_o");
    end
  end
  tick();
  wb_cyc_i = 1'b0;
  wb_stb_i = 1'b0;
  if (wb_ack_o !== 1'b0) begin
    $fatal(1, "riscv_wb2tl mismatch on wb_ack_o");
  end
  if (wb_err_o !== 1'b0) begin
    $fatal(1, "riscv_wb2tl mismatch on wb_err_o");
  end
  if (tl_a_valid !== 1'b0) begin
    $fatal(1, "riscv_wb2tl mismatch on tl_a_valid");
  end
  checked_scenarios[{write_en, failed, partial}] = 1'b1;
  completed_transfers                            = completed_transfers + 1;
endtask
