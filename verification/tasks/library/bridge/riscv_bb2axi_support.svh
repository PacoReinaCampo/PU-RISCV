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
//              BB to AXI bridge support                                      //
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
  mask = ALL_LANES;
  if (partial) begin
    mask = LAST_LANE;
  end
  // Issue the upstream request with a nonzero tag where supported.
  req_addr  = TEST_ADDR;
  req_valid = 1'b1;
  req_write = write_en;
  req_strb  = (write_en ? mask : '0);
  req_wdata = WRITE_DATA;
  if (req_ready !== 1'b1) begin
    $fatal(1, "riscv_bb2axi mismatch on req_ready");
  end
  tick();
  req_valid = 1'b0;
  // Check payload and control on consecutive cycles under backpressure.
  if (write_en) begin
    repeat (2) begin
      if (rsp_valid !== 1'b0) begin
        $fatal(1, "riscv_bb2axi mismatch on rsp_valid");
      end
      if (axi4_aw_valid !== 1'b1) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_aw_valid");
      end
      if (axi4_aw_id !== 10'd0) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_aw_id");
      end
      if (axi4_aw_len !== 8'd0) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_aw_len");
      end
      if (axi4_aw_addr !== TEST_ADDR) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_aw_addr");
      end
      if (axi4_aw_size !== FULL_SIZE) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_aw_size");
      end
      if (axi4_w_valid !== 1'b1) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_w_valid");
      end
      if (axi4_w_data !== WRITE_DATA) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_w_data");
      end
      if (axi4_w_strb !== mask) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_w_strb");
      end
      if (axi4_w_last !== 1'b1) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_w_last");
      end
      if (axi4_b_ready !== 1'b0) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_b_ready");
      end
      tick();
    end
    axi4_aw_ready = 1'b1;
    tick();
    axi4_aw_ready = 1'b0;
    if (axi4_aw_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_aw_valid");
    end
    if (axi4_w_valid !== 1'b1) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_w_valid");
    end
    if (axi4_w_data !== WRITE_DATA) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_w_data");
    end
    if (axi4_w_strb !== mask) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_w_strb");
    end
    if (axi4_b_ready !== 1'b0) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_b_ready");
    end
    axi4_w_ready = 1'b1;
    tick();
    axi4_w_ready = 1'b0;
    if (axi4_w_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_w_valid");
    end
    if (axi4_b_ready !== 1'b1) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_b_ready");
    end
    axi4_b_valid = 1'b1;
    axi4_b_resp  = (failed ? AXI4_DECERR : AXI4_OKAY);
    tick();
    axi4_b_valid = 1'b0;
  end else begin
    repeat (2) begin
      if (rsp_valid !== 1'b0) begin
        $fatal(1, "riscv_bb2axi mismatch on rsp_valid");
      end
      if (axi4_ar_valid !== 1'b1) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_ar_valid");
      end
      if (axi4_ar_addr !== TEST_ADDR) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_ar_addr");
      end
      if (axi4_ar_size !== FULL_SIZE) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_ar_size");
      end
      if (axi4_ar_id !== 10'd0) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_ar_id");
      end
      if (axi4_ar_len !== 8'd0) begin
        $fatal(1, "riscv_bb2axi mismatch on axi4_ar_len");
      end
      tick();
    end
    axi4_ar_ready = 1'b1;
    tick();
    axi4_ar_ready = 1'b0;
    if (axi4_ar_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_ar_valid");
    end
    if (axi4_r_ready !== 1'b1) begin
      $fatal(1, "riscv_bb2axi mismatch on axi4_r_ready");
    end
    axi4_r_valid = 1'b1;
    axi4_r_data  = READ_DATA;
    axi4_r_last  = 1'b1;
    axi4_r_resp  = (failed ? AXI4_DECERR : AXI4_OKAY);
    tick();
    axi4_r_valid = 1'b0;
  end
  // Check response identity, data and error propagation before consuming it.
  repeat (2) begin
    if (rsp_valid !== 1'b1) begin
      $fatal(1, "riscv_bb2axi mismatch on rsp_valid");
    end
    if (rsp_error !== failed) begin
      $fatal(1, "riscv_bb2axi mismatch on rsp_error");
    end
    if (!write_en && !failed) begin
      if (rsp_rdata !== READ_DATA) begin
        $fatal(1, "riscv_bb2axi mismatch on rsp_rdata");
      end
    end
    tick();
  end
  rsp_ready = 1'b1;
  tick();
  rsp_ready = 1'b0;
  if (rsp_valid !== 1'b0) begin
    $fatal(1, "riscv_bb2axi mismatch on rsp_valid");
  end
  if (axi4_aw_valid !== 1'b0) begin
    $fatal(1, "riscv_bb2axi mismatch on axi4_aw_valid");
  end
  if (axi4_w_valid !== 1'b0) begin
    $fatal(1, "riscv_bb2axi mismatch on axi4_w_valid");
  end
  if (axi4_ar_valid !== 1'b0) begin
    $fatal(1, "riscv_bb2axi mismatch on axi4_ar_valid");
  end
  checked_scenarios[{write_en, failed, partial}] = 1'b1;
  completed_transfers                            = completed_transfers + 1;
endtask
