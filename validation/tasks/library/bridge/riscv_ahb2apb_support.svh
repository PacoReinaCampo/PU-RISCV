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
//              AHB to APB bridge support                                     //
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
  ahb4_hsel   = 1'b1;
  ahb4_haddr  = address;
  ahb4_hwrite = write_en;
  ahb4_htrans = 2'd2;
  ahb4_hsize  = size_code;
  ahb4_hprot  = 4'd1;
  if (ahb4_hreadyout !== 1'b1) begin
    $fatal(1, "riscv_ahb2apb mismatch on ahb4_hreadyout");
  end
  tick();
  ahb4_hsel     = 1'b0;
  ahb4_htrans   = 2'd0;
  ahb4_hreadyin = 1'b0;
  if (write_en) begin
    ahb4_hwdata = WRITE_DATA;
    tick();
  end
  // Check payload and control on consecutive cycles under backpressure.
  if (psel !== 1'b1) begin
    $fatal(1, "riscv_ahb2apb mismatch on psel");
  end
  if (penable !== 1'b0) begin
    $fatal(1, "riscv_ahb2apb mismatch on penable");
  end
  if (paddr !== TEST_ADDR) begin
    $fatal(1, "riscv_ahb2apb mismatch on paddr");
  end
  if (pwrite !== write_en) begin
    $fatal(1, "riscv_ahb2apb mismatch on pwrite");
  end
  if (pstrb !== (write_en ? mask : '0)) begin
    $fatal(1, "riscv_ahb2apb mismatch on pstrb");
  end
  tick();
  repeat (2) begin
    if (ahb4_hreadyout !== 1'b0) begin
      $fatal(1, "riscv_ahb2apb mismatch on ahb4_hreadyout");
    end
    if (psel !== 1'b1) begin
      $fatal(1, "riscv_ahb2apb mismatch on psel");
    end
    if (penable !== 1'b1) begin
      $fatal(1, "riscv_ahb2apb mismatch on penable");
    end
    if (paddr !== TEST_ADDR) begin
      $fatal(1, "riscv_ahb2apb mismatch on paddr");
    end
    if (pwrite !== write_en) begin
      $fatal(1, "riscv_ahb2apb mismatch on pwrite");
    end
    if (pstrb !== (write_en ? mask : '0)) begin
      $fatal(1, "riscv_ahb2apb mismatch on pstrb");
    end
    if (write_en) begin
      if (pwdata !== WRITE_DATA) begin
        $fatal(1, "riscv_ahb2apb mismatch on pwdata");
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
  if (failed) begin
    if (ahb4_hreadyout !== 1'b0) begin
      $fatal(1, "riscv_ahb2apb mismatch on ahb4_hreadyout");
    end
    if (ahb4_hresp !== 1'b1) begin
      $fatal(1, "riscv_ahb2apb mismatch on ahb4_hresp");
    end
    tick();
  end
  if (ahb4_hreadyout !== 1'b1) begin
    $fatal(1, "riscv_ahb2apb mismatch on ahb4_hreadyout");
  end
  if (ahb4_hresp !== failed) begin
    $fatal(1, "riscv_ahb2apb mismatch on ahb4_hresp");
  end
  ahb4_hreadyin = 1'b1;
  if (!write_en && !failed) begin
    if (ahb4_hrdata !== READ_DATA) begin
      $fatal(1, "riscv_ahb2apb mismatch on ahb4_hrdata");
    end
  end
  tick();
  if (ahb4_hreadyout !== 1'b1) begin
    $fatal(1, "riscv_ahb2apb mismatch on ahb4_hreadyout");
  end
  if (ahb4_hresp !== 1'b0) begin
    $fatal(1, "riscv_ahb2apb mismatch on ahb4_hresp");
  end
  if (psel !== 1'b0) begin
    $fatal(1, "riscv_ahb2apb mismatch on psel");
  end
  checked_scenarios[{write_en, failed, partial}] = 1'b1;
  completed_transfers                            = completed_transfers + 1;
endtask
