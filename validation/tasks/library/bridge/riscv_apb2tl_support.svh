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
//              APB to TL bridge support                                      //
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
  psel   = 1'b1;
  paddr  = TEST_ADDR;
  pwrite = write_en;
  pstrb  = (write_en ? mask : '0);
  pwdata = WRITE_DATA;
  tick();
  penable = 1'b1;
  tick();
  // Check payload and control on consecutive cycles under backpressure.
  repeat (2) begin
    if (pready !== 1'b0) begin
      $fatal(1, "riscv_apb2tl mismatch on pready");
    end
    if (tl_a_valid !== 1'b1) begin
      $fatal(1, "riscv_apb2tl mismatch on tl_a_valid");
    end
    if (tl_a_address !== TEST_ADDR) begin
      $fatal(1, "riscv_apb2tl mismatch on tl_a_address");
    end
    if (tl_a_size !== FULL_SIZE) begin
      $fatal(1, "riscv_apb2tl mismatch on tl_a_size");
    end
    if (tl_a_opcode !== (write_en ? (partial ? TL_PUT_PARTIAL : TL_PUT_FULL) : TL_GET)) begin
      $fatal(1, "riscv_apb2tl mismatch on tl_a_opcode");
    end
    if (tl_a_mask !== mask) begin
      $fatal(1, "riscv_apb2tl mismatch on tl_a_mask");
    end
    if (tl_a_source !== 10'd0) begin
      $fatal(1, "riscv_apb2tl mismatch on tl_a_source");
    end
    if (write_en) begin
      if (tl_a_data !== WRITE_DATA) begin
        $fatal(1, "riscv_apb2tl mismatch on tl_a_data");
      end
    end
    tick();
  end
  tl_a_ready = 1'b1;
  tick();
  tl_a_ready = 1'b0;
  if (tl_a_valid !== 1'b0) begin
    $fatal(1, "riscv_apb2tl mismatch on tl_a_valid");
  end
  if (tl_d_ready !== 1'b1) begin
    $fatal(1, "riscv_apb2tl mismatch on tl_d_ready");
  end
  tl_d_valid   = 1'b1;
  tl_d_data    = READ_DATA;
  tl_d_opcode  = (write_en ? TL_ACCESS_ACK : TL_ACCESS_ACK_DATA);
  tl_d_size    = FULL_SIZE;
  tl_d_denied  = failed;
  tl_d_corrupt = failed && !write_en;
  tick();
  tl_d_valid = 1'b0;
  // Check response identity, data and error propagation before consuming it.
  if (pready !== 1'b1) begin
    $fatal(1, "riscv_apb2tl mismatch on pready");
  end
  if (pslverr !== failed) begin
    $fatal(1, "riscv_apb2tl mismatch on pslverr");
  end
  if (!write_en && !failed) begin
    if (prdata !== READ_DATA) begin
      $fatal(1, "riscv_apb2tl mismatch on prdata");
    end
  end
  tick();
  psel    = 1'b0;
  penable = 1'b0;
  if (pready !== 1'b0) begin
    $fatal(1, "riscv_apb2tl mismatch on pready");
  end
  if (tl_a_valid !== 1'b0) begin
    $fatal(1, "riscv_apb2tl mismatch on tl_a_valid");
  end
  checked_scenarios[{write_en, failed, partial}] = 1'b1;
  completed_transfers                            = completed_transfers + 1;
endtask
