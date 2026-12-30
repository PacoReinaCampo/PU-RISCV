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
//              AXI to APB bridge support                                     //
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
  if (write_en) begin
    // Present W before AW. The bridge must buffer the data until AW arrives.
    axi4_w_valid = 1'b1;
    axi4_w_last  = 1'b1;
    axi4_w_strb  = mask;
    axi4_w_data  = WRITE_DATA;
    if (axi4_w_ready !== 1'b1) begin
      $fatal(1, "riscv_axi2apb mismatch on axi4_w_ready");
    end
    tick();
    axi4_w_valid  = 1'b0;
    axi4_aw_valid = 1'b1;
    axi4_aw_id    = 10'd25;
    axi4_aw_addr  = address;
    axi4_aw_size  = size_code;
    axi4_aw_burst = 2'd1;
    if (axi4_aw_ready !== 1'b1) begin
      $fatal(1, "riscv_axi2apb mismatch on axi4_aw_ready");
    end
    if (axi4_b_valid !== 1'b0) begin
      $fatal(1, "riscv_axi2apb mismatch on axi4_b_valid");
    end
    tick();
    axi4_aw_valid = 1'b0;
  end else begin
    axi4_ar_valid = 1'b1;
    axi4_ar_id    = 10'd37;
    axi4_ar_addr  = address;
    axi4_ar_size  = size_code;
    axi4_ar_burst = 2'd1;
    if (axi4_ar_ready !== 1'b1) begin
      $fatal(1, "riscv_axi2apb mismatch on axi4_ar_ready");
    end
    tick();
    axi4_ar_valid = 1'b0;
  end
  tick();
  // Check payload and control on consecutive cycles under backpressure.
  if (psel !== 1'b1) begin
    $fatal(1, "riscv_axi2apb mismatch on psel");
  end
  if (penable !== 1'b0) begin
    $fatal(1, "riscv_axi2apb mismatch on penable");
  end
  if (paddr !== TEST_ADDR) begin
    $fatal(1, "riscv_axi2apb mismatch on paddr");
  end
  if (pwrite !== write_en) begin
    $fatal(1, "riscv_axi2apb mismatch on pwrite");
  end
  if (pstrb !== (write_en ? mask : '0)) begin
    $fatal(1, "riscv_axi2apb mismatch on pstrb");
  end
  tick();
  repeat (2) begin
    if (axi4_b_valid !== 1'b0) begin
      $fatal(1, "riscv_axi2apb mismatch on axi4_b_valid");
    end
    if (axi4_r_valid !== 1'b0) begin
      $fatal(1, "riscv_axi2apb mismatch on axi4_r_valid");
    end
    if (psel !== 1'b1) begin
      $fatal(1, "riscv_axi2apb mismatch on psel");
    end
    if (penable !== 1'b1) begin
      $fatal(1, "riscv_axi2apb mismatch on penable");
    end
    if (paddr !== TEST_ADDR) begin
      $fatal(1, "riscv_axi2apb mismatch on paddr");
    end
    if (pwrite !== write_en) begin
      $fatal(1, "riscv_axi2apb mismatch on pwrite");
    end
    if (pstrb !== (write_en ? mask : '0)) begin
      $fatal(1, "riscv_axi2apb mismatch on pstrb");
    end
    if (write_en) begin
      if (pwdata !== WRITE_DATA) begin
        $fatal(1, "riscv_axi2apb mismatch on pwdata");
      end
    end
    tick();
  end
  pready  = 1'b1;
  pslverr = failed;
  prdata  = READ_DATA;
  tick();
  pready  = 1'b0;
  pslverr = 1'b0;
  // Check response identity, data and error propagation before consuming it.
  repeat (2) begin
    if (write_en) begin
      if (axi4_b_valid !== 1'b1) begin
        $fatal(1, "riscv_axi2apb mismatch on axi4_b_valid");
      end
      if (axi4_b_id !== 10'd25) begin
        $fatal(1, "riscv_axi2apb mismatch on axi4_b_id");
      end
      if (axi4_b_resp !== (failed ? AXI4_SLVERR : AXI4_OKAY)) begin
        $fatal(1, "riscv_axi2apb mismatch on axi4_b_resp");
      end
      if (axi4_r_valid !== 1'b0) begin
        $fatal(1, "riscv_axi2apb mismatch on axi4_r_valid");
      end
    end else begin
      if (axi4_r_valid !== 1'b1) begin
        $fatal(1, "riscv_axi2apb mismatch on axi4_r_valid");
      end
      if (axi4_r_id !== 10'd37) begin
        $fatal(1, "riscv_axi2apb mismatch on axi4_r_id");
      end
      if (axi4_r_resp !== (failed ? AXI4_SLVERR : AXI4_OKAY)) begin
        $fatal(1, "riscv_axi2apb mismatch on axi4_r_resp");
      end
      if (axi4_r_last !== 1'b1) begin
        $fatal(1, "riscv_axi2apb mismatch on axi4_r_last");
      end
      if (axi4_b_valid !== 1'b0) begin
        $fatal(1, "riscv_axi2apb mismatch on axi4_b_valid");
      end
    end
    if (!write_en && !failed) begin
      if (axi4_r_data !== READ_DATA) begin
        $fatal(1, "riscv_axi2apb mismatch on axi4_r_data");
      end
    end
    tick();
  end
  axi4_b_ready = 1'b1;
  axi4_r_ready = 1'b1;
  tick();
  axi4_b_ready = 1'b0;
  axi4_r_ready = 1'b0;
  if (axi4_b_valid !== 1'b0) begin
    $fatal(1, "riscv_axi2apb mismatch on axi4_b_valid");
  end
  if (axi4_r_valid !== 1'b0) begin
    $fatal(1, "riscv_axi2apb mismatch on axi4_r_valid");
  end
  if (psel !== 1'b0) begin
    $fatal(1, "riscv_axi2apb mismatch on psel");
  end
  checked_scenarios[{write_en, failed, partial}] = 1'b1;
  completed_transfers                            = completed_transfers + 1;
endtask
