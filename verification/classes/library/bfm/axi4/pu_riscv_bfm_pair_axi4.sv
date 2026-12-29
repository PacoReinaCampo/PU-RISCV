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
//              BFM pair                                                      //
//              Class-based verification for AXI4                             //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2018-2019 by the author(s)
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
//
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

// End-to-end test of the command initiator, bus responder and storage model.
module pu_riscv_bfm_pair_axi4 #(
  // Select a 32-bit or 64-bit command interface.
  parameter integer XLEN = 32
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // The address width follows the selected data width for this replay.
  localparam integer PLEN = XLEN;
  localparam integer AXI_ID_WIDTH = 10;
  localparam integer AXI_USER_WIDTH = 10;
  localparam integer MEMORY_DEPTH = 16;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Sample transfers on the rising clock edge.
  logic        hclk = 0;
  logic        hreset_n = 0;
  logic        cmd_valid = 0;
  logic        cmd_write = 0;
  logic [63:0] cmd_addr = 0;
  logic [63:0] cmd_wdata = 0;
  logic [ 7:0] cmd_strb = 0;
  // Observe command acceptance and the returned data and status.
  wire         cmd_ready;
  wire         result_valid;
  wire  [63:0] result_rdata;
  wire         result_error;
  // Delay acceptance to check that the response remains stable.
  logic        result_ready = 0;

  // Connect each bus channel directly and preserve its specified width.
  wire [  AXI_ID_WIDTH - 1:0] axi4_aw_id;
  wire [          PLEN - 1:0] axi4_aw_addr;
  wire [                 7:0] axi4_aw_len;
  wire [                 2:0] axi4_aw_size;
  wire [                 1:0] axi4_aw_burst;
  wire                        axi4_aw_lock;
  wire [                 3:0] axi4_aw_cache;
  wire [                 2:0] axi4_aw_prot;
  wire [                 3:0] axi4_aw_qos;
  wire [                 3:0] axi4_aw_region;
  wire [AXI_USER_WIDTH - 1:0] axi4_aw_user;
  wire                        axi4_aw_valid;
  wire                        axi4_aw_ready;
  wire [          XLEN - 1:0] axi4_w_data;
  wire [      XLEN / 8 - 1:0] axi4_w_strb;
  wire                        axi4_w_last;
  wire [AXI_USER_WIDTH - 1:0] axi4_w_user;
  wire                        axi4_w_valid;
  wire                        axi4_w_ready;
  wire [  AXI_ID_WIDTH - 1:0] axi4_b_id;
  wire [                 1:0] axi4_b_resp;
  wire [AXI_USER_WIDTH - 1:0] axi4_b_user;
  wire                        axi4_b_valid;
  wire                        axi4_b_ready;
  wire [  AXI_ID_WIDTH - 1:0] axi4_ar_id;
  wire [          PLEN - 1:0] axi4_ar_addr;
  wire [                 7:0] axi4_ar_len;
  wire [                 2:0] axi4_ar_size;
  wire [                 1:0] axi4_ar_burst;
  wire                        axi4_ar_lock;
  wire [                 3:0] axi4_ar_cache;
  wire [                 2:0] axi4_ar_prot;
  wire [                 3:0] axi4_ar_qos;
  wire [                 3:0] axi4_ar_region;
  wire [AXI_USER_WIDTH - 1:0] axi4_ar_user;
  wire                        axi4_ar_valid;
  wire                        axi4_ar_ready;
  wire [  AXI_ID_WIDTH - 1:0] axi4_r_id;
  wire [          XLEN - 1:0] axi4_r_data;
  wire [                 1:0] axi4_r_resp;
  wire                        axi4_r_last;
  wire [AXI_USER_WIDTH - 1:0] axi4_r_user;
  wire                        axi4_r_valid;
  wire                        axi4_r_ready;

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Reset only between completed commands. A stale response must never survive.
  task automatic reset_bus;
    @(negedge hclk);
    hreset_n = 0;
    repeat (3) begin
      @(posedge hclk);
    end
    if (result_valid !== 0 || cmd_ready !== 0) begin
      $fatal(1, "BFM active during reset");
    end
    @(negedge hclk);
    hreset_n = 1;
  endtask

  // Drive on falling edges and sample only on rising edges. Change the
  // payload after acceptance so a late capture cannot read the original pins.
  task automatic transfer(input logic wr,  // High for a write.
                          input logic [63:0] address,  // Byte address on the bus.
                          input logic [63:0] data,  // Payload in active byte lanes.
                          input logic [7:0] mask  // One bit per byte lane.
                            );
    // Remember the stalled payload for comparison on every subsequent edge.
    logic [63:0] held_data;
    logic        held_error;
    @(negedge hclk);
    cmd_valid = 1;
    cmd_write = wr;
    cmd_addr  = address;
    cmd_wdata = data;
    cmd_strb  = mask;
    do begin
      @(posedge hclk);
    end while (cmd_ready !== 1);
    @(negedge hclk);
    cmd_valid = 0;
    cmd_write = !wr;
    cmd_addr  = '1;
    cmd_wdata = ~data;
    cmd_strb  = 0;
    do begin
      @(posedge hclk);
    end while (result_valid !== 1);
    held_data  = result_rdata;
    held_error = result_error;
    repeat (2) begin
      @(posedge hclk);
      if (result_valid !== 1 || result_rdata !== held_data || result_error !== held_error) begin
        $fatal(1, "BFM changed a stalled response");
      end
    end
    @(negedge hclk);
    result_ready = 1;
    @(posedge hclk);
    if (result_valid !== 1 || result_rdata !== held_data || result_error !== held_error) begin
      $fatal(1, "BFM changed a retiring response");
    end
    @(negedge hclk);
    result_ready = 0;
    @(posedge hclk);
    if (result_valid !== 0) begin
      $fatal(1, "BFM repeated a response");
    end
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Convert local command handshakes into bus transactions.
  peripheral_bfm_master_axi4 #(
    .XLEN          (XLEN),
    .PLEN          (PLEN),
    .AXI_ID_WIDTH  (AXI_ID_WIDTH),
    .AXI_USER_WIDTH(AXI_USER_WIDTH)
  ) u_master (
    .hreset_n      (hreset_n),
    .hclk          (hclk),
    .cmd_valid     (cmd_valid),
    .cmd_ready     (cmd_ready),
    .cmd_write     (cmd_write),
    .cmd_addr      (cmd_addr[PLEN-1:0]),
    .cmd_wdata     (cmd_wdata[XLEN-1:0]),
    .cmd_strb      (cmd_strb[XLEN/8-1:0]),
    .result_valid  (result_valid),
    .result_ready  (result_ready),
    .result_rdata  (result_rdata[XLEN-1:0]),
    .result_error  (result_error),
    .axi4_aw_id    (axi4_aw_id),
    .axi4_aw_addr  (axi4_aw_addr),
    .axi4_aw_len   (axi4_aw_len),
    .axi4_aw_size  (axi4_aw_size),
    .axi4_aw_burst (axi4_aw_burst),
    .axi4_aw_lock  (axi4_aw_lock),
    .axi4_aw_cache (axi4_aw_cache),
    .axi4_aw_prot  (axi4_aw_prot),
    .axi4_aw_qos   (axi4_aw_qos),
    .axi4_aw_region(axi4_aw_region),
    .axi4_aw_user  (axi4_aw_user),
    .axi4_aw_valid (axi4_aw_valid),
    .axi4_aw_ready (axi4_aw_ready),
    .axi4_ar_id    (axi4_ar_id),
    .axi4_ar_addr  (axi4_ar_addr),
    .axi4_ar_len   (axi4_ar_len),
    .axi4_ar_size  (axi4_ar_size),
    .axi4_ar_burst (axi4_ar_burst),
    .axi4_ar_lock  (axi4_ar_lock),
    .axi4_ar_cache (axi4_ar_cache),
    .axi4_ar_prot  (axi4_ar_prot),
    .axi4_ar_qos   (axi4_ar_qos),
    .axi4_ar_region(axi4_ar_region),
    .axi4_ar_user  (axi4_ar_user),
    .axi4_ar_valid (axi4_ar_valid),
    .axi4_ar_ready (axi4_ar_ready),
    .axi4_w_data   (axi4_w_data),
    .axi4_w_strb   (axi4_w_strb),
    .axi4_w_last   (axi4_w_last),
    .axi4_w_user   (axi4_w_user),
    .axi4_w_valid  (axi4_w_valid),
    .axi4_w_ready  (axi4_w_ready),
    .axi4_r_id     (axi4_r_id),
    .axi4_r_data   (axi4_r_data),
    .axi4_r_resp   (axi4_r_resp),
    .axi4_r_last   (axi4_r_last),
    .axi4_r_user   (axi4_r_user),
    .axi4_r_valid  (axi4_r_valid),
    .axi4_r_ready  (axi4_r_ready),
    .axi4_b_id     (axi4_b_id),
    .axi4_b_resp   (axi4_b_resp),
    .axi4_b_user   (axi4_b_user),
    .axi4_b_valid  (axi4_b_valid),
    .axi4_b_ready  (axi4_b_ready)
  );

  // Return status and data through the selected bus protocol.
  peripheral_bfm_slave_axi4 #(
    .XLEN          (XLEN),
    .PLEN          (PLEN),
    .AXI_ID_WIDTH  (AXI_ID_WIDTH),
    .AXI_USER_WIDTH(AXI_USER_WIDTH),
    .MEMORY_DEPTH  (MEMORY_DEPTH)
  ) u_slave (
    .hreset_n      (hreset_n),
    .hclk          (hclk),
    .axi4_aw_id    (axi4_aw_id),
    .axi4_aw_addr  (axi4_aw_addr),
    .axi4_aw_len   (axi4_aw_len),
    .axi4_aw_size  (axi4_aw_size),
    .axi4_aw_burst (axi4_aw_burst),
    .axi4_aw_lock  (axi4_aw_lock),
    .axi4_aw_cache (axi4_aw_cache),
    .axi4_aw_prot  (axi4_aw_prot),
    .axi4_aw_qos   (axi4_aw_qos),
    .axi4_aw_region(axi4_aw_region),
    .axi4_aw_user  (axi4_aw_user),
    .axi4_aw_valid (axi4_aw_valid),
    .axi4_aw_ready (axi4_aw_ready),
    .axi4_ar_id    (axi4_ar_id),
    .axi4_ar_addr  (axi4_ar_addr),
    .axi4_ar_len   (axi4_ar_len),
    .axi4_ar_size  (axi4_ar_size),
    .axi4_ar_burst (axi4_ar_burst),
    .axi4_ar_lock  (axi4_ar_lock),
    .axi4_ar_cache (axi4_ar_cache),
    .axi4_ar_prot  (axi4_ar_prot),
    .axi4_ar_qos   (axi4_ar_qos),
    .axi4_ar_region(axi4_ar_region),
    .axi4_ar_user  (axi4_ar_user),
    .axi4_ar_valid (axi4_ar_valid),
    .axi4_ar_ready (axi4_ar_ready),
    .axi4_w_data   (axi4_w_data),
    .axi4_w_strb   (axi4_w_strb),
    .axi4_w_last   (axi4_w_last),
    .axi4_w_user   (axi4_w_user),
    .axi4_w_valid  (axi4_w_valid),
    .axi4_w_ready  (axi4_w_ready),
    .axi4_r_id     (axi4_r_id),
    .axi4_r_data   (axi4_r_data),
    .axi4_r_resp   (axi4_r_resp),
    .axi4_r_last   (axi4_r_last),
    .axi4_r_user   (axi4_r_user),
    .axi4_r_valid  (axi4_r_valid),
    .axi4_r_ready  (axi4_r_ready),
    .axi4_b_id     (axi4_b_id),
    .axi4_b_resp   (axi4_b_resp),
    .axi4_b_user   (axi4_b_user),
    .axi4_b_valid  (axi4_b_valid),
    .axi4_b_ready  (axi4_b_ready)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Toggle the clock every five simulation time units.
  always begin : p_clock
    #5 hclk = !hclk;
  end

  // Bound missing command acceptance, missing responses and stalled test phases.
  initial begin : p_watchdog
    #100000;
    $fatal(1, "BFM pair timeout");
  end

  //////////////////////////////////////////////////////////////////////////////
  // Classes
  //////////////////////////////////////////////////////////////////////////////
  // Keep timed pin access in the module so native classes also run in Icarus.
  class pair_transaction;

    ////////////////////////////////////////////////////////////////////////////
    // Variables
    ////////////////////////////////////////////////////////////////////////////
    // Direction, byte address, write data and byte enables.
    logic wr;
    logic [63:0] address;
    logic [63:0] data;
    logic [7:0] mask;
  endclass

  // Prepare the word and byte accesses for each replay step.
  class pair_generator extends pair_transaction;

    ////////////////////////////////////////////////////////////////////////////
    // Functions
    ////////////////////////////////////////////////////////////////////////////
    // Select one command using its position in the test sequence.
    function automatic void generate_step(input integer step,  // Position in the replay.
                                          input integer lanes  // Bytes per aligned word.
                                            );
      // Word zero and the last word contain complementary patterns.
      wr      = 0;
      address = 0;
      data    = 0;
      mask    = '1;
      case (step)
        0: begin
          wr   = 1;
          data = 64'h0123456789abcdef;
        end
        1: begin
          wr      = 1;
          address = 15 * lanes;
          data    = 64'hfedcba9876543210;
        end
        2, 4, 8, 11: begin
          address = 0;
        end
        3: begin
          wr   = 1;
          data = 64'hfedcba9876543210;
          mask = 8'h02;
        end
        5, 9: begin
          address = 15 * lanes;
        end
        6, 7: begin
          wr      = step == 6;
          address = 16 * lanes;
          data    = 64'hffaadd0033445566;
        end
        10: begin
          wr   = 1;
          data = 64'hcafef00d76543210;
        end
        default: begin
          $fatal(1, "Unknown BFM test step");
        end
      endcase

    endfunction
  endclass

  // Convert a generic request into an active-width command.
  class pair_driver;
    // Direction, byte address, write data and byte enables.
    logic wr;
    logic [63:0] address;
    logic [63:0] data;
    logic [7:0] mask;

    // Limit the write strobes to the configured transfer width.
    function automatic void prepare(input logic write_enable,  // Transfer direction.
                                    input logic [63:0] addr,  // Target byte address.
                                    input logic [63:0] value,  // Bus data word.
                                    input logic [7:0] enables,  // Requested byte lanes.
                                    input integer width  // Active data width in bits.
                                      );
      wr      = write_enable;
      address = addr;
      data    = value;
      mask    = enables & (width == 32 ? 8'h0f : 8'hff);
    endfunction
  endclass

  // Count only commands and responses accepted at the pins.
  class pair_monitor;
    // Track handshakes, checked results and response stalls.
    integer accepted = 0;
    integer retired = 0;
    integer stalled = 0;
    logic error;
    logic [63:0] data;

    // Count requests and return true only for accepted results.
    function automatic bit sample (input logic issue,  // Command accepted this cycle.
                                   input logic valid,  // Pending result indication.
                                   input logic ready,  // Permission to retire the result.
                                   input logic status,  // Error bit sampled with the data.
                                   input logic [63:0] value  // Bus data word.
                                     );
      if (issue) begin
        accepted = accepted + 1;
      end
      if (valid !== 0) begin
        if (valid !== 1 || accepted != retired + 1) begin
          $fatal(1, "Unexpected BFM result");
        end
        if (ready) begin
          error   = status;
          data    = value;
          retired = retired + 1;
        end else begin
          stalled = stalled + 1;
        end
      end
      return valid && ready;
    endfunction
  endclass

  // Validate ordered results independently of the bus encoding.
  class pair_scoreboard;
    // Count completed checks and expected out-of-range errors.
    integer checked = 0;
    integer errors_seen = 0;

    // Check the result against the independent read and error expectations.
    function automatic void check_result(input integer index,  // Zero-based response position.
                                         input integer width,  // Active data width in bits.
                                         input logic error,  // Observed response status.
                                         input logic [63:0] data  // Payload in active byte lanes.
                                           );
      // Expected read values are independent of bus encoding and DUT storage.
      // The second byte changes from CD to 32. Out-of-range writes must not wrap.
      logic [63:0] expected;
      logic [63:0] valid_bits;
      logic        expected_error;
      valid_bits     = width == 32 ? 64'h00000000ffffffff : '1;
      expected_error = index == 6 || index == 7;
      case (index)
        2: begin
          expected = 64'h0123456789abcdef;
        end
        4, 8: begin
          expected = 64'h0123456789ab32ef;
        end
        5, 9: begin
          expected = 64'hfedcba9876543210;
        end
        11: begin
          expected = 64'hcafef00d76543210;
        end
        default: begin
          expected = 0;
        end
      endcase
      if (error !== expected_error || (data & valid_bits) !== (expected & valid_bits)) begin
        $fatal(1, "BFM step %0d got error=%b data=%h expected error=%b data=%h", index, error, data & valid_bits,
               expected_error, expected & valid_bits);
      end

      checked = checked + 1;
      if (error) begin
        errors_seen = errors_seen + 1;
      end
    endfunction
  endclass

  // Require the expected operation, error and stall counts.
  class pair_environment;
    // Require matching transfer counts before reporting success.
    function automatic void report(input integer accepted,  // Commands issued.
                                   input integer checked,  // Results retired.
                                   input integer errors_seen,  // Observed address faults.
                                   input integer stalled  // Cycles of backpressure.
                                     );
      if (accepted != 12 || checked != accepted || errors_seen != 2 || stalled != 36) begin
        $fatal(1, "Incomplete BFM coverage");
      end
      $display("BFM PAIR PASSED checked=%0d errors_seen=%0d stalled=%0d", checked, errors_seen, stalled);
      $display("* PASSED 1");
    endfunction
  endclass

  // Retain handles to the test components throughout the replay.
  pair_environment env;
  pair_driver      driver;
  pair_generator   generator;
  pair_monitor     monitor;
  pair_scoreboard  scoreboard;

  // Count accepted commands and check each response exactly once.
  always @(posedge hclk) begin : p_monitor
    if (hreset_n) begin
      if (monitor.sample(cmd_valid && cmd_ready, result_valid, result_ready, result_error, result_rdata)) begin
        scoreboard.check_result(scoreboard.checked, XLEN, monitor.error,
                                monitor.data);  // Check before incrementing the index.
      end
    end
  end

  initial begin : p_test
    env        = new();
    driver     = new();
    generator  = new();
    monitor    = new();
    scoreboard = new();
    for (integer step = 0; step < 12; step = step + 1) begin
      if (step == 0 || step == 10) begin
        reset_bus();  // No response is pending at this step.
      end
      generator.generate_step(step, XLEN / 8);
      driver.prepare(generator.wr, generator.address, generator.data, generator.mask, XLEN);
      transfer(driver.wr, driver.address, driver.data, driver.mask);
    end
    env.report(monitor.accepted, scoreboard.checked, scoreboard.errors_seen, monitor.stalled);
    $finish;
  end
endmodule
