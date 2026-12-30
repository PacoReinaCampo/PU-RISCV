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
//              BB to APB bridge support                                      //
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
    $fatal(1, "riscv_bb2apb mismatch on req_ready");
  end
  tick();
  req_valid = 1'b0;
  // Check payload and control on consecutive cycles under backpressure.
  if (psel !== 1'b1) begin
    $fatal(1, "riscv_bb2apb mismatch on psel");
  end
  if (penable !== 1'b0) begin
    $fatal(1, "riscv_bb2apb mismatch on penable");
  end
  if (paddr !== TEST_ADDR) begin
    $fatal(1, "riscv_bb2apb mismatch on paddr");
  end
  if (pwrite !== write_en) begin
    $fatal(1, "riscv_bb2apb mismatch on pwrite");
  end
  if (pstrb !== (write_en ? mask : '0)) begin
    $fatal(1, "riscv_bb2apb mismatch on pstrb");
  end
  tick();
  repeat (2) begin
    if (rsp_valid !== 1'b0) begin
      $fatal(1, "riscv_bb2apb mismatch on rsp_valid");
    end
    if (psel !== 1'b1) begin
      $fatal(1, "riscv_bb2apb mismatch on psel");
    end
    if (penable !== 1'b1) begin
      $fatal(1, "riscv_bb2apb mismatch on penable");
    end
    if (paddr !== TEST_ADDR) begin
      $fatal(1, "riscv_bb2apb mismatch on paddr");
    end
    if (pwrite !== write_en) begin
      $fatal(1, "riscv_bb2apb mismatch on pwrite");
    end
    if (pstrb !== (write_en ? mask : '0)) begin
      $fatal(1, "riscv_bb2apb mismatch on pstrb");
    end
    if (write_en) begin
      if (pwdata !== WRITE_DATA) begin
        $fatal(1, "riscv_bb2apb mismatch on pwdata");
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
    if (rsp_valid !== 1'b1) begin
      $fatal(1, "riscv_bb2apb mismatch on rsp_valid");
    end
    if (rsp_error !== failed) begin
      $fatal(1, "riscv_bb2apb mismatch on rsp_error");
    end
    if (!write_en && !failed) begin
      if (rsp_rdata !== READ_DATA) begin
        $fatal(1, "riscv_bb2apb mismatch on rsp_rdata");
      end
    end
    tick();
  end
  rsp_ready = 1'b1;
  tick();
  rsp_ready = 1'b0;
  if (rsp_valid !== 1'b0) begin
    $fatal(1, "riscv_bb2apb mismatch on rsp_valid");
  end
  if (psel !== 1'b0) begin
    $fatal(1, "riscv_bb2apb mismatch on psel");
  end
  checked_scenarios[{write_en, failed, partial}] = 1'b1;
  completed_transfers                            = completed_transfers + 1;
endtask
