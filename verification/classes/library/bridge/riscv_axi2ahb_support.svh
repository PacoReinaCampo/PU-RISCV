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
//              AXI to AHB bridge support                                     //
//              Native class verification                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors

// Include inside the testbench module so each instance uses its own XLEN and pins.
////////////////////////////////////////////////////////////////////////////////
// Classes
////////////////////////////////////////////////////////////////////////////////
// A directed request records intent only. No DUT output feeds the predictor.
class bridge_transaction;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Keep the request identifier, inputs and expected result together.
  int unsigned tag;
  bit write_en;
  bit failed;
  bit partial;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Initialize the request from the directed scenario.
  function new(input int unsigned number);  // Index of the directed request.
    tag      = number;
    write_en = number == 1 || number == 2 || number == 4;
    failed   = number == 3 || number == 4;
    partial  = number == 2;
  endfunction

  // Select all lanes or the high byte lane.
  function logic [LANES-1:0] mask();
    return partial ? LAST_LANE : ALL_LANES;
  endfunction

  // Address the requested byte within the test word.
  function logic [XLEN-1:0] address();
    return partial ? LAST_ADDR : TEST_ADDR;
  endfunction

  // Encode the transfer width in bytes as a base-two logarithm.
  function logic [2:0] size_code();
    return partial ? 3'd0 : FULL_SIZE;
  endfunction
endclass

// Keep the five legal scenarios deterministic and reproducible across simulators.
class bridge_generator;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Keep the directed stimulus state private to the generator.
  local int unsigned issued;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Return the next directed request and reject excess traffic.
  virtual function bridge_transaction next_item();
    // Hold the request for the current transaction.
    bridge_transaction req;
    if (issued >= 5) begin
      $fatal(1, "Excess bridge request");
    end
    req = new(issued);
    issued++;
    return req;
  endfunction
endclass

// The driver is the only owner of the source and downstream response pins.
class bridge_driver;
  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Advance the driver and the DUT through one clock cycle.
  task tick();
    #5 clk = 1'b1;
    #5 clk = 1'b0;
  endtask

  // Keep reset asserted through two rising edges before release.
  task reset_bus();
    tick();
    tick();
    rst_l = 1'b1;
    tick();
  endtask

  // Apply the transaction at the DUT boundary.
  virtual task drive(input bridge_transaction req);
    if (req.write_en) begin
      axi4_w_valid = 1'b1;
      axi4_w_last  = 1'b1;
      axi4_w_strb  = req.mask();
      axi4_w_data  = WRITE_DATA;
      tick();
      axi4_w_valid  = 1'b0;
      axi4_aw_valid = 1'b1;
      axi4_aw_id    = 10'd25;
      axi4_aw_addr  = req.address();
      axi4_aw_size  = req.size_code();
      axi4_aw_burst = 2'd1;
      tick();
      axi4_aw_valid = 1'b0;
    end else begin
      axi4_ar_valid = 1'b1;
      axi4_ar_id    = 10'd37;
      axi4_ar_addr  = req.address();
      axi4_ar_size  = req.size_code();
      axi4_ar_burst = 2'd1;
      tick();
      axi4_ar_valid = 1'b0;
    end
    tick();
    repeat (2) begin
      tick();
    end
    ahb4_hreadyout = 1'b1;
    tick();
    ahb4_hreadyout = 1'b0;
    ahb4_hresp     = req.failed;
    ahb4_hrdata    = READ_DATA;
    tick();
    ahb4_hreadyout = 1'b1;
    tick();
    ahb4_hreadyout = 1'b0;
    ahb4_hresp     = 1'b0;
    repeat (2) begin
      tick();
    end
    axi4_b_ready = 1'b1;
    axi4_r_ready = 1'b1;
    tick();
    axi4_b_ready = 1'b0;
    axi4_r_ready = 1'b0;
  endtask
endclass

// Observe raw pin values before the DUT updates its state. Each transaction
// has at most sixteen samples, including the final idle observation.
class bridge_monitor;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Retain independent observations until the scoreboard consumes them.
  local pin_sample_t history[$];

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Snapshot the observable DUT response for independent checking.
  function void capture();
    // Keep the sampled bus signals from a single cycle together.
    pin_sample_t pins;
    pins.axi4_w_ready  = axi4_w_ready;
    pins.axi4_aw_ready = axi4_aw_ready;
    pins.axi4_b_valid  = axi4_b_valid;
    pins.axi4_ar_ready = axi4_ar_ready;
    pins.axi4_r_valid  = axi4_r_valid;
    pins.ahb4_hsel     = ahb4_hsel;
    pins.ahb4_htrans   = ahb4_htrans;
    pins.ahb4_haddr    = ahb4_haddr;
    pins.ahb4_hwrite   = ahb4_hwrite;
    pins.ahb4_hsize    = ahb4_hsize;
    pins.ahb4_hwdata   = ahb4_hwdata;
    pins.axi4_b_id     = axi4_b_id;
    pins.axi4_b_resp   = axi4_b_resp;
    pins.axi4_r_id     = axi4_r_id;
    pins.axi4_r_resp   = axi4_r_resp;
    pins.axi4_r_last   = axi4_r_last;
    pins.axi4_r_data   = axi4_r_data;
    if (history.size() >= 16) begin
      $fatal(1, "Unexpected bridge activity");
    end
    history.push_back(pins);
  endfunction

  // Consume exactly one recorded pin sample.
  function pin_sample_t pop();
    if (history.size() == 0) begin
      $fatal(1, "Missing bridge sample");
    end
    return history.pop_front();
  endfunction

  // Reject entries left over at the transaction boundary.
  function void drain();
    if (history.size() != 0) begin
      $fatal(1, "Extra bridge samples");
    end
  endfunction
endclass

// Replay observed cycles independently of the driver, including repeated
// wait states and response hold time. Four-state comparison rejects X and Z.
class bridge_scoreboard;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Track completed checks and scenario coverage.
  local int unsigned completed;
  local int unsigned comparisons;
  local bit [4:0] covered;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Count each comparison and reject unknown or high-impedance pin values.
  function void compare_pin(
  // Identify the pin and compare sampled and predicted values.
                            input string pin_name,  // Signal name for diagnostics.
                            input logic [XLEN-1:0] observed,  // Actual four-state sample.
                            input logic [XLEN-1:0] expected  // Reference value.
                              );
    if (observed !== expected) begin
      $fatal(1, "riscv_axi2ahb_testbench transaction %0d %s got %h expected %h", completed, pin_name, observed,
             expected);
    end
    comparisons++;
  endfunction

  // Check the observed response against the current request.
  virtual function void check_response(
  // Use the transaction and the monitor for the same operation.
                                       input bridge_transaction req,  // Issued request.
                                       input bridge_monitor observer  // Observed DUT response.
                                         );
    // Keep the sampled bus signals from a single cycle together.
    pin_sample_t pins;
    if (req.tag != completed || completed >= 5) begin
      $fatal(1, "Unexpected transaction order");
    end
    pins = observer.pop();
    if (req.write_en) begin
      compare_pin("axi4_w_ready", pins.axi4_w_ready, 1'b1);
      pins = observer.pop();
      compare_pin("axi4_aw_ready", pins.axi4_aw_ready, 1'b1);
      compare_pin("axi4_b_valid", pins.axi4_b_valid, 1'b0);
      pins = observer.pop();
    end else begin
      compare_pin("axi4_ar_ready", pins.axi4_ar_ready, 1'b1);
      pins = observer.pop();
    end
    pins = observer.pop();
    repeat (2) begin
      compare_pin("axi4_b_valid", pins.axi4_b_valid, 1'b0);
      compare_pin("axi4_r_valid", pins.axi4_r_valid, 1'b0);
      compare_pin("ahb4_hsel", pins.ahb4_hsel, 1'b1);
      compare_pin("ahb4_htrans", pins.ahb4_htrans, 2'd2);
      compare_pin("ahb4_haddr", pins.ahb4_haddr, req.address());
      compare_pin("ahb4_hwrite", pins.ahb4_hwrite, req.write_en);
      compare_pin("ahb4_hsize", pins.ahb4_hsize, req.size_code());
      pins = observer.pop();
    end
    pins = observer.pop();
    compare_pin("ahb4_hsel", pins.ahb4_hsel, 1'b0);
    if (req.write_en) begin
      compare_pin("ahb4_hwdata", pins.ahb4_hwdata, WRITE_DATA);
    end
    pins = observer.pop();
    compare_pin("axi4_b_valid", pins.axi4_b_valid, 1'b0);
    compare_pin("axi4_r_valid", pins.axi4_r_valid, 1'b0);
    pins = observer.pop();
    repeat (2) begin
      if (req.write_en) begin
        compare_pin("axi4_b_valid", pins.axi4_b_valid, 1'b1);
        compare_pin("axi4_b_id", pins.axi4_b_id, 10'd25);
        compare_pin("axi4_b_resp", pins.axi4_b_resp, (req.failed ? AXI4_SLVERR : AXI4_OKAY));
        compare_pin("axi4_r_valid", pins.axi4_r_valid, 1'b0);
      end else begin
        compare_pin("axi4_r_valid", pins.axi4_r_valid, 1'b1);
        compare_pin("axi4_r_id", pins.axi4_r_id, 10'd37);
        compare_pin("axi4_r_resp", pins.axi4_r_resp, (req.failed ? AXI4_SLVERR : AXI4_OKAY));
        compare_pin("axi4_r_last", pins.axi4_r_last, 1'b1);
        compare_pin("axi4_b_valid", pins.axi4_b_valid, 1'b0);
      end
      if (!req.write_en && !req.failed) begin
        compare_pin("axi4_r_data", pins.axi4_r_data, READ_DATA);
      end
      pins = observer.pop();
    end
    pins = observer.pop();
    compare_pin("axi4_b_valid", pins.axi4_b_valid, 1'b0);
    compare_pin("axi4_r_valid", pins.axi4_r_valid, 1'b0);
    compare_pin("ahb4_hsel", pins.ahb4_hsel, 1'b0);
    observer.drain();
    case ({
      req.write_en, req.failed, req.partial
    })
      3'b000: begin
        covered[0] = 1;
      end
      3'b100: begin
        covered[1] = 1;
      end
      3'b101: begin
        covered[2] = 1;
      end
      3'b010: begin
        covered[3] = 1;
      end
      3'b110: begin
        covered[4] = 1;
      end
      default: begin
        $fatal(1, "Invalid stimulus");
      end
    endcase
    completed++;
  endfunction

  // Require the complete set of directed checks before declaring success.
  function void finish_checks();
    if (completed != 5 || covered != 5'b11111 || !comparisons) begin
      $fatal(1, "Incomplete transfer coverage");
    end
    $display("CLASSES checks=%0d scenarios=%b", comparisons, covered);
  endfunction
endclass

// Compose one bus agent for the lifetime of the testbench.
class bridge_environment;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Own one set of cooperating agents for this test.
  local bridge_generator generator;
  local bridge_driver driver;
  local bridge_scoreboard scoreboard;
  local bridge_monitor observer;
  local bit active;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the driver, generator, monitor and scoreboard.
  function new();
    generator  = new();
    driver     = new();
    scoreboard = new();
    observer   = new();
    if (generator == null || driver == null || scoreboard == null || observer == null) begin
      $fatal(1, "Invalid bridge environment");
    end
  endfunction

  // Collect only the edges belonging to the active transaction.
  function void sample ();
    if (active) begin
      observer.capture();
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Drive the directed stream and verify every completed transaction.
  task run();
    // Hold the request for the current transaction.
    bridge_transaction req;
    driver.reset_bus();
    repeat (5) begin
      req = generator.next_item();
      if (req == null) begin
        $fatal(1, "Missing bridge request");
      end
      active = 1;
      driver.drive(req);
      active = 0;
      #1;
      observer.capture();
      scoreboard.check_response(req, observer);
    end
    driver.tick();
    observer.drain();
    scoreboard.finish_checks();
  endtask
endclass
