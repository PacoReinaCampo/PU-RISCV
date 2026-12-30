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
//              PU-RISCV CPU                                                  //
//              Single and half precision operand checks                      //
//              Native class verification                                     //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors


////////////////////////////////////////////////////////////////////////////////
// Classes
////////////////////////////////////////////////////////////////////////////////
// Keep the stimulus and its precomputed reference immutable during execution.
class fp_transaction;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Keep the request identifier, inputs and expected result together.
  int unsigned tag;
  logic [1:0] source_format;
  logic [1:0] instruction_format;
  logic [63:0] raw_a;
  logic [63:0] raw_b;
  logic [63:0] raw_c;
  logic [63:0] expected_a;
  logic [63:0] expected_b;
  logic [63:0] expected_c;
endclass

// Build a deterministic stream of independent reference vectors.
class fp_generator;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Keep the directed stimulus state private to the generator.
  local fp_transaction pending[$];

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Store the inputs and expected outputs together in issue order.
  local function void add_vector(
  // Preserve the operand bit patterns and their independent expected values.
                                 input logic [1:0] source_format,  // Source precision.
                                 input logic [1:0] instruction_format,  // Target precision.
                                 input logic [63:0] raw_a,  // Boxed first operand.
                                 input logic [63:0] raw_b,  // Boxed second operand.
                                 input logic [63:0] raw_c,  // Boxed third operand.
                                 input logic [63:0] expected_a,  // Unboxed first operand.
                                 input logic [63:0] expected_b,  // Unboxed second operand.
                                 input logic [63:0] expected_c  // Unboxed third operand.
                                   );
    // Hold the request for the current transaction.
    fp_transaction req;
    req                    = new();
    req.tag                = pending.size();
    req.source_format      = source_format;
    req.instruction_format = instruction_format;
    req.raw_a              = raw_a;
    req.raw_b              = raw_b;
    req.raw_c              = raw_c;
    req.expected_a         = expected_a;
    req.expected_b         = expected_b;
    req.expected_c         = expected_c;
    pending.push_back(req);
  endfunction

  // Populate the queue with precomputed reference vectors.
  function new();
    add_vector(2'd2, 2'd2, 64'hffffffffffff8000, 64'hffffffffffff0001, 64'hffffffffffffbc00, 64'h0000000000008000,
               64'h0000000000000001, 64'h000000000000bc00);
    add_vector(2'd2, 2'd2, 64'h7fffffffffff8000, 64'hfffffffffffe0001, 64'h7fffffffffffbc00, 64'h0000000000007e00,
               64'h0000000000007e00, 64'h0000000000007e00);
    add_vector(2'd2, 2'd0, 64'hffffffffffff8000, 64'hffffffff00000001, 64'hffffffffbf800000, 64'h0000000000008000,
               64'h0000000000000001, 64'h00000000bf800000);
    add_vector(2'd2, 2'd0, 64'h7fffffffffff8000, 64'hfffffffe00000001, 64'h7fffffffbf800000, 64'h0000000000007e00,
               64'h000000007fc00000, 64'h000000007fc00000);
    add_vector(2'd2, 2'd1, 64'hffffffffffff8000, 64'h0000000000000001, 64'hbff0000000000000, 64'h0000000000008000,
               64'h0000000000000001, 64'hbff0000000000000);
    add_vector(2'd2, 2'd1, 64'h7fffffffffff8000, 64'h0000000000000001, 64'h3ff0000000000000, 64'h0000000000007e00,
               64'h0000000000000001, 64'h3ff0000000000000);
    add_vector(2'd0, 2'd2, 64'hffffffff80000000, 64'hffffffffffff0001, 64'hffffffffffffbc00, 64'h0000000080000000,
               64'h0000000000000001, 64'h000000000000bc00);
    add_vector(2'd0, 2'd2, 64'h7fffffff80000000, 64'hfffffffffffe0001, 64'h7fffffffffffbc00, 64'h000000007fc00000,
               64'h0000000000007e00, 64'h0000000000007e00);
    add_vector(2'd0, 2'd0, 64'hffffffff80000000, 64'hffffffff00000001, 64'hffffffffbf800000, 64'h0000000080000000,
               64'h0000000000000001, 64'h00000000bf800000);
    add_vector(2'd0, 2'd0, 64'h7fffffff80000000, 64'hfffffffe00000001, 64'h7fffffffbf800000, 64'h000000007fc00000,
               64'h000000007fc00000, 64'h000000007fc00000);
    add_vector(2'd0, 2'd1, 64'hffffffff80000000, 64'h0000000000000001, 64'hbff0000000000000, 64'h0000000080000000,
               64'h0000000000000001, 64'hbff0000000000000);
    add_vector(2'd0, 2'd1, 64'h7fffffff80000000, 64'h0000000000000001, 64'h3ff0000000000000, 64'h000000007fc00000,
               64'h0000000000000001, 64'h3ff0000000000000);
    add_vector(2'd1, 2'd2, 64'h8000000000000000, 64'hffffffffffff0001, 64'hffffffffffffbc00, 64'h8000000000000000,
               64'h0000000000000001, 64'h000000000000bc00);
    add_vector(2'd1, 2'd2, 64'h0000000000000000, 64'hfffffffffffe0001, 64'h7fffffffffffbc00, 64'h0000000000000000,
               64'h0000000000007e00, 64'h0000000000007e00);
    add_vector(2'd1, 2'd0, 64'h8000000000000000, 64'hffffffff00000001, 64'hffffffffbf800000, 64'h8000000000000000,
               64'h0000000000000001, 64'h00000000bf800000);
    add_vector(2'd1, 2'd0, 64'h0000000000000000, 64'hfffffffe00000001, 64'h7fffffffbf800000, 64'h0000000000000000,
               64'h000000007fc00000, 64'h000000007fc00000);
    add_vector(2'd1, 2'd1, 64'h8000000000000000, 64'h0000000000000001, 64'hbff0000000000000, 64'h8000000000000000,
               64'h0000000000000001, 64'hbff0000000000000);
    add_vector(2'd1, 2'd1, 64'h0000000000000000, 64'h0000000000000001, 64'h3ff0000000000000, 64'h0000000000000000,
               64'h0000000000000001, 64'h3ff0000000000000);
  endfunction

  // Return the next directed request and reject excess traffic.
  virtual function fp_transaction next_item();
    if (!pending.size()) begin
      $fatal(1, "Missing floating point request");
    end
    return pending.pop_front();
  endfunction

  // Reject entries left over at the transaction boundary.
  function void drain();
    if (pending.size() != 0) begin
      $fatal(1, "Unissued floating point request");
    end
  endfunction
endclass

// Adapt each stimulus to the DUT operand pins.
class fp_driver;

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Apply the transaction at the DUT boundary.
  virtual task drive(input fp_transaction req);
    source_fmt = req.source_format;
    fmt        = req.instruction_format;
    a          = req.raw_a;
    b          = req.raw_b;
    c          = req.raw_c;
    #1;
  endtask
endclass

// Observe only DUT response pins, independently of expected arithmetic.
class fp_monitor;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Retain independent observations until the scoreboard consumes them.
  logic [191:0] observed;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Snapshot the observable DUT response for independent checking.
  function void capture();
    observed = {unboxed_a, unboxed_b, unboxed_c};
  endfunction
endclass

// The checker never calls a DUT rounding or conversion helper.
class fp_scoreboard;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Track completed checks and scenario coverage.
  local int unsigned checked;
  local bit [8:0] formats;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Check the observed response against the current request.
  virtual function void check_response(
  // Use the transaction and the monitor for the same operation.
                                       input fp_transaction req,  // Issued request.
                                       input fp_monitor observer  // Observed DUT response.
                                         );
    if (req.tag != checked) begin
      $fatal(1, "Unexpected FP transaction order");
    end
    if (observer.observed !== {req.expected_a, req.expected_b, req.expected_c}) begin
      $fatal(1, "Operand vector %0d got %h expected %h", checked, observer.observed, {req.expected_a, req.expected_b,
                                                                                      req.expected_c});
    end
    formats[req.source_format*3+req.instruction_format] = 1;
    checked++;
  endfunction

  // Require the complete set of directed checks before declaring success.
  function void finish_checks();
    if (checked != 18 || formats != 9'h1ff) begin
      $fatal(1, "Incomplete FP scenario coverage");
    end
    $display("CLASSES pfpu32 XLEN=%0d checks=%0d", XLEN, checked);
  endfunction
endclass

// Execute one request at a time until the queue and scoreboard drain.
class fp_environment;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Own one set of cooperating agents for this test.
  local fp_generator generator;
  local fp_driver driver;
  local fp_monitor observer;
  local fp_scoreboard scoreboard;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the driver, generator, monitor and scoreboard.
  function new();
    generator  = new();
    driver     = new();
    observer   = new();
    scoreboard = new();
    if (generator == null || driver == null || observer == null || scoreboard == null) begin
      $fatal(1, "Invalid floating point environment");
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Drive the directed stream and verify every completed transaction.
  task run();
    // Hold the request for the current transaction.
    fp_transaction req;
    repeat (18) begin
      req = generator.next_item();
      if (req == null) begin
        $fatal(1, "Missing floating point request");
      end
      driver.drive(req);
      observer.capture();
      scoreboard.check_response(req, observer);
    end
    generator.drain();
    scoreboard.finish_checks();
  endtask
endclass
