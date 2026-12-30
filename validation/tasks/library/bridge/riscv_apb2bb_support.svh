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
//              APB to BB bridge support                                      //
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
      $fatal(1, "riscv_apb2bb mismatch on pready");
    end
    if (req_valid !== 1'b1) begin
      $fatal(1, "riscv_apb2bb mismatch on req_valid");
    end
    if (req_addr !== TEST_ADDR) begin
      $fatal(1, "riscv_apb2bb mismatch on req_addr");
    end
    if (req_write !== write_en) begin
      $fatal(1, "riscv_apb2bb mismatch on req_write");
    end
    if (req_strb !== (write_en ? mask : '0)) begin
      $fatal(1, "riscv_apb2bb mismatch on req_strb");
    end
    if (write_en) begin
      if (req_wdata !== WRITE_DATA) begin
        $fatal(1, "riscv_apb2bb mismatch on req_wdata");
      end
    end
    tick();
  end
  req_ready = 1'b1;
  tick();
  req_ready = 1'b0;
  if (req_valid !== 1'b0) begin
    $fatal(1, "riscv_apb2bb mismatch on req_valid");
  end
  if (rsp_ready !== 1'b1) begin
    $fatal(1, "riscv_apb2bb mismatch on rsp_ready");
  end
  rsp_valid = 1'b1;
  rsp_error = failed;
  rsp_rdata = READ_DATA;
  tick();
  rsp_valid = 1'b0;
  // Check response identity, data and error propagation before consuming it.
  if (pready !== 1'b1) begin
    $fatal(1, "riscv_apb2bb mismatch on pready");
  end
  if (pslverr !== failed) begin
    $fatal(1, "riscv_apb2bb mismatch on pslverr");
  end
  if (!write_en && !failed) begin
    if (prdata !== READ_DATA) begin
      $fatal(1, "riscv_apb2bb mismatch on prdata");
    end
  end
  tick();
  psel    = 1'b0;
  penable = 1'b0;
  if (pready !== 1'b0) begin
    $fatal(1, "riscv_apb2bb mismatch on pready");
  end
  if (req_valid !== 1'b0) begin
    $fatal(1, "riscv_apb2bb mismatch on req_valid");
  end
  checked_scenarios[{write_en, failed, partial}] = 1'b1;
  completed_transfers                            = completed_transfers + 1;
endtask
