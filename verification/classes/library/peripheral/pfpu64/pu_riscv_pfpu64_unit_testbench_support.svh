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
//              Floating-point result and exception checks                    //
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
  logic [31:0] op;
  logic [63:0] lhs;
  logic [63:0] rhs;
  logic [63:0] addend;
  logic [63:0] int_value;
  logic [2:0] rounding;
  logic [63:0] expected;
  logic [4:0] flags;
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
                                 input logic [31:0] op,  // Floating-point instruction.
                                 input logic [63:0] lhs,  // First operand.
                                 input logic [63:0] rhs,  // Second operand.
                                 input logic [63:0] addend,  // Fused operation addend.
                                 input logic [63:0] int_value,  // Integer register value.
                                 input logic [2:0] rounding,  // Dynamic rounding mode.
                                 input logic [63:0] expected,  // Reference value.
                                 input logic [4:0] flags  // Expected exception flags.
                                   );
    // Hold the request for the current transaction.
    fp_transaction req;
    req           = new();
    req.tag       = pending.size();
    req.op        = op;
    req.lhs       = lhs;
    req.rhs       = rhs;
    req.addend    = addend;
    req.int_value = int_value;
    req.rounding  = rounding;
    req.expected  = expected;
    req.flags     = flags;
    pending.push_back(req);
  endfunction

  // Populate the queue with precomputed reference vectors.
  function new();
    // Binary16 operations with exact IEEE bit-pattern expectations.
    // Exact addition.
    add_vector(32'h04000053, 64'hffffffffffff3c00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff4200, 5'b00000);
    // Subnormal addition.
    add_vector(32'h04000053, 64'hffffffffffff0001, 64'hffffffffffff0001, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff0002, 5'b00000);
    // Exact multiplication.
    add_vector(32'h14000053, 64'hffffffffffff3e00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff4200, 5'b00000);
    // Fused cancellation leaves the exact residual -2^(-2f).
    add_vector(32'h04000043, 64'hffffffffffff3c01, 64'hffffffffffff3bfe, 64'hffffffffffffbc00, 64'h0000000000000000,
               3'd0, 64'hffffffffffff8010, 5'b00000);
    // Invalid infinity times zero.
    add_vector(32'h14000053, 64'hffffffffffff7c00, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff7e00, 5'b10000);
    // Signaling NaN raises NV.
    add_vector(32'h04000053, 64'hffffffffffff7c01, 64'hffffffffffff3c00, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff7e00, 5'b10000);
    // Positive overflow raises OF and NX.
    add_vector(32'h14000053, 64'hffffffffffff7bff, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff7c00, 5'b00101);
    // Half of the smallest subnormal raises UF and NX.
    add_vector(32'h14000053, 64'hffffffffffff0001, 64'hffffffffffff3800, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff0000, 5'b00011);
    // Malformed NaN box becomes a quiet NaN.
    add_vector(32'h04000053, 64'h0000000000003c00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff7e00, 5'b00000);
    // Ordered less-than.
    add_vector(32'ha4001053, 64'hffffffffffffbc00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'h0000000000000001, 5'b00000);
    // Convert 1.5 to integer with RNE.
    add_vector(32'hc4000053, 64'hffffffffffff3e00, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'h0000000000000002, 5'b00001);
    // Convert signed word to floating point.
    add_vector(32'hd4000053, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h00000000fffffffe,
               3'd0, 64'hffffffffffffc000, 5'b00000);
    // RNE positive tie.
    add_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff3c00, 5'b00001);
    // RNE negative tie.
    add_vector(32'h04000053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd1, 64'hffffffffffffbc00, 5'b00001);
    // RTZ positive tie.
    add_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd1, 64'hffffffffffff3c00, 5'b00001);
    // RTZ negative tie.
    add_vector(32'h04001053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd2, 64'hffffffffffffbc00, 5'b00001);
    // RDN positive tie.
    add_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd2, 64'hffffffffffff3c00, 5'b00001);
    // RDN negative tie.
    add_vector(32'h04002053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd3, 64'hffffffffffffbc01, 5'b00001);
    // RUP positive tie.
    add_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd3, 64'hffffffffffff3c01, 5'b00001);
    // RUP negative tie.
    add_vector(32'h04003053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd4, 64'hffffffffffffbc00, 5'b00001);
    // RMM positive tie.
    add_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd4, 64'hffffffffffff3c01, 5'b00001);
    // RMM negative tie.
    add_vector(32'h04004053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffffbc01, 5'b00001);
    // Finite divide by zero raises DZ.
    add_vector(32'h1c000053, 64'hffffffffffff3c00, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff7c00, 5'b01000);
    // Iterative division.
    add_vector(32'h1c000053, 64'hffffffffffff4200, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff3e00, 5'b00000);
    // Iterative square root.
    add_vector(32'h5c000053, 64'hffffffffffff4400, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h0000000000000000,
               3'd0, 64'hffffffffffff4000, 5'b00000);

    // Binary32 operations with exact IEEE bit-pattern expectations.
    // Exact addition.
    add_vector(32'h00000053, 64'hffffffff3f800000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff40400000, 5'b00000);
    // Subnormal addition.
    add_vector(32'h00000053, 64'hffffffff00000001, 64'hffffffff00000001, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff00000002, 5'b00000);
    // Exact multiplication.
    add_vector(32'h10000053, 64'hffffffff3fc00000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff40400000, 5'b00000);
    // Fused cancellation leaves the exact residual -2^(-2f).
    add_vector(32'h00000043, 64'hffffffff3f800001, 64'hffffffff3f7ffffe, 64'hffffffffbf800000, 64'h0000000000000000,
               3'd0, 64'hffffffffa8800000, 5'b00000);
    // Invalid infinity times zero.
    add_vector(32'h10000053, 64'hffffffff7f800000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff7fc00000, 5'b10000);
    // Signaling NaN raises NV.
    add_vector(32'h00000053, 64'hffffffff7f800001, 64'hffffffff3f800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff7fc00000, 5'b10000);
    // Positive overflow raises OF and NX.
    add_vector(32'h10000053, 64'hffffffff7f7fffff, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff7f800000, 5'b00101);
    // Half of the smallest subnormal raises UF and NX.
    add_vector(32'h10000053, 64'hffffffff00000001, 64'hffffffff3f000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff00000000, 5'b00011);
    // Malformed NaN box becomes a quiet NaN.
    add_vector(32'h00000053, 64'h000000003f800000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff7fc00000, 5'b00000);
    // Ordered less-than.
    add_vector(32'ha0001053, 64'hffffffffbf800000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'h0000000000000001, 5'b00000);
    // Convert 1.5 to integer with RNE.
    add_vector(32'hc0000053, 64'hffffffff3fc00000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'h0000000000000002, 5'b00001);
    // Convert signed word to floating point.
    add_vector(32'hd0000053, 64'hffffffff00000000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h00000000fffffffe,
               3'd0, 64'hffffffffc0000000, 5'b00000);
    // RNE positive tie.
    add_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff3f800000, 5'b00001);
    // RNE negative tie.
    add_vector(32'h00000053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd1, 64'hffffffffbf800000, 5'b00001);
    // RTZ positive tie.
    add_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd1, 64'hffffffff3f800000, 5'b00001);
    // RTZ negative tie.
    add_vector(32'h00001053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd2, 64'hffffffffbf800000, 5'b00001);
    // RDN positive tie.
    add_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd2, 64'hffffffff3f800000, 5'b00001);
    // RDN negative tie.
    add_vector(32'h00002053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd3, 64'hffffffffbf800001, 5'b00001);
    // RUP positive tie.
    add_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd3, 64'hffffffff3f800001, 5'b00001);
    // RUP negative tie.
    add_vector(32'h00003053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd4, 64'hffffffffbf800000, 5'b00001);
    // RMM positive tie.
    add_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd4, 64'hffffffff3f800001, 5'b00001);
    // RMM negative tie.
    add_vector(32'h00004053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffffbf800001, 5'b00001);
    // Finite divide by zero raises DZ.
    add_vector(32'h18000053, 64'hffffffff3f800000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff7f800000, 5'b01000);
    // Iterative division.
    add_vector(32'h18000053, 64'hffffffff40400000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff3fc00000, 5'b00000);
    // Iterative square root.
    add_vector(32'h58000053, 64'hffffffff40800000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h0000000000000000,
               3'd0, 64'hffffffff40000000, 5'b00000);

    // Binary64 operations with exact IEEE bit-pattern expectations.
    // Exact addition.
    add_vector(32'h02000053, 64'h3ff0000000000000, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h4008000000000000, 5'b00000);
    // Subnormal addition.
    add_vector(32'h02000053, 64'h0000000000000001, 64'h0000000000000001, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h0000000000000002, 5'b00000);
    // Exact multiplication.
    add_vector(32'h12000053, 64'h3ff8000000000000, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h4008000000000000, 5'b00000);
    // Fused cancellation leaves the exact residual -2^(-2f).
    add_vector(32'h02000043, 64'h3ff0000000000001, 64'h3feffffffffffffe, 64'hbff0000000000000, 64'h0000000000000000,
               3'd0, 64'hb970000000000000, 5'b00000);
    // Invalid infinity times zero.
    add_vector(32'h12000053, 64'h7ff0000000000000, 64'h0000000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h7ff8000000000000, 5'b10000);
    // Signaling NaN raises NV.
    add_vector(32'h02000053, 64'h7ff0000000000001, 64'h3ff0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h7ff8000000000000, 5'b10000);
    // Positive overflow raises OF and NX.
    add_vector(32'h12000053, 64'h7fefffffffffffff, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h7ff0000000000000, 5'b00101);
    // Half of the smallest subnormal raises UF and NX.
    add_vector(32'h12000053, 64'h0000000000000001, 64'h3fe0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h0000000000000000, 5'b00011);
    // Ordered less-than.
    add_vector(32'ha2001053, 64'hbff0000000000000, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h0000000000000001, 5'b00000);
    // Convert 1.5 to integer with RNE.
    add_vector(32'hc2000053, 64'h3ff8000000000000, 64'h0000000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h0000000000000002, 5'b00001);
    // Convert signed word to floating point.
    add_vector(32'hd2000053, 64'h0000000000000000, 64'h0000000000000000, 64'h0000000000000000, 64'h00000000fffffffe,
               3'd0, 64'hc000000000000000, 5'b00000);
    // RNE positive tie.
    add_vector(32'h02007053, 64'h3ff0000000000000, 64'h3ca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h3ff0000000000000, 5'b00001);
    // RNE negative tie.
    add_vector(32'h02000053, 64'hbff0000000000000, 64'hbca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd1, 64'hbff0000000000000, 5'b00001);
    // RTZ positive tie.
    add_vector(32'h02007053, 64'h3ff0000000000000, 64'h3ca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd1, 64'h3ff0000000000000, 5'b00001);
    // RTZ negative tie.
    add_vector(32'h02001053, 64'hbff0000000000000, 64'hbca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd2, 64'hbff0000000000000, 5'b00001);
    // RDN positive tie.
    add_vector(32'h02007053, 64'h3ff0000000000000, 64'h3ca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd2, 64'h3ff0000000000000, 5'b00001);
    // RDN negative tie.
    add_vector(32'h02002053, 64'hbff0000000000000, 64'hbca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd3, 64'hbff0000000000001, 5'b00001);
    // RUP positive tie.
    add_vector(32'h02007053, 64'h3ff0000000000000, 64'h3ca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd3, 64'h3ff0000000000001, 5'b00001);
    // RUP negative tie.
    add_vector(32'h02003053, 64'hbff0000000000000, 64'hbca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd4, 64'hbff0000000000000, 5'b00001);
    // RMM positive tie.
    add_vector(32'h02007053, 64'h3ff0000000000000, 64'h3ca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd4, 64'h3ff0000000000001, 5'b00001);
    // RMM negative tie.
    add_vector(32'h02004053, 64'hbff0000000000000, 64'hbca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'hbff0000000000001, 5'b00001);
    // Finite divide by zero raises DZ.
    add_vector(32'h1a000053, 64'h3ff0000000000000, 64'h0000000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h7ff0000000000000, 5'b01000);
    // Iterative division.
    add_vector(32'h1a000053, 64'h4008000000000000, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h3ff8000000000000, 5'b00000);
    // Iterative square root.
    add_vector(32'h5a000053, 64'h4010000000000000, 64'h0000000000000000, 64'h0000000000000000, 64'h0000000000000000,
               3'd0, 64'h4000000000000000, 5'b00000);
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
  // Advance the driver and the DUT through one clock cycle.
  task tick();
    #4 clk = 1;
    #5 clk = 0;
    #1;
  endtask
  // Return control inputs to idle and release reset before issuing requests.
  task reset_unit();
    clk             = 0;
    rstn            = 0;
    issue           = 0;
    instruction     = 0;
    a               = 0;
    b               = 0;
    c               = 0;
    integer_operand = 0;
    frm             = 0;
    tick();
    if (busy !== 1'b0 || result !== 69'b0) begin
      $fatal(1, "Invalid reset response");
    end
    rstn = 1;
  endtask

  // Apply the transaction at the DUT boundary.
  virtual task drive(input fp_transaction req);
    instruction     = req.op;
    a               = req.lhs;
    b               = req.rhs;
    c               = req.addend;
    integer_operand = req.int_value;
    frm             = req.rounding;
    issue           = 1;
    tick();
    issue = 0;
  endtask
endclass

// Observe only DUT response pins, independently of expected arithmetic.
class fp_monitor;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Retain independent observations until the scoreboard consumes them.
  logic [68:0] observed;
  int unsigned cycles;

  // Sample only after the active edge and all registered updates.
  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Check whether another cycle is needed before comparing results.
  function bit pending();
    if (busy !== 1'b0 && busy !== 1'b1) begin
      $fatal(1, "Invalid busy indication");
    end
    if (busy && result !== '0) begin
      $fatal(1, "Early floating point result");
    end
    return busy;
  endfunction

  // Snapshot the observable DUT response for independent checking.
  function void capture();
    if (busy !== 1'b0) begin
      $fatal(1, "Missing floating point result");
    end
    observed = result;
  endfunction
endclass

// The checker never calls a DUT rounding or conversion helper.
class fp_scoreboard;
  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Track completed checks and scenario coverage.
  local int unsigned checked;
  local bit [2:0] formats;
  local bit [7:0] rounding_modes;
  local bit [4:0] observed_flags;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Check the observed response against the current request.
  virtual function void check_response(
  // Use the transaction and the monitor for the same operation.
                                       input fp_transaction req,  // Issued request.
                                       input fp_monitor observer  // Observed DUT response.
                                         );
    // Include all 61 digit restoration steps for division and square root.
    int unsigned expected_cycles;
    expected_cycles = (req.op[6:0] == 7'h53 && (req.op[31:27] == 5'd3 || req.op[31:27] == 5'd11)) ? 67 : 6;
    if (req.tag != checked) begin
      $fatal(1, "Unexpected FP transaction order");
    end
    if (observer.observed !== {req.flags, req.expected}) begin
      $fatal(1, "FP vector %0d op=%h got %h expected %h", checked, req.op, observer.observed, {req.flags, req.expected
             });
    end
    if (observer.cycles != expected_cycles) begin
      $fatal(1, "PFPU64 op=%h occupied %0d cycles, expected %0d", req.op, observer.cycles, expected_cycles);
    end
    formats[req.op[26:25]]                                        = 1;
    rounding_modes[req.op[14:12]==7?req.rounding : req.op[14:12]] = 1;
    observed_flags |= observer.observed[68:64];
    checked++;
  endfunction

  // Require the complete set of directed checks before declaring success.
  function void finish_checks();
    if (checked != 74 || formats != 3'b111 || rounding_modes[4:0] != 5'b11111 || observed_flags != 5'b11111) begin
      $fatal(1, "Incomplete FP scenario coverage");
    end
    $display("CLASSES pfpu64 XLEN=%0d checks=%0d", XLEN, checked);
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
    driver.reset_unit();
    repeat (74) begin
      req = generator.next_item();
      if (req == null) begin
        $fatal(1, "Missing floating point request");
      end
      driver.drive(req);
      observer.cycles = 0;
      while (observer.pending()) begin
        if (observer.cycles >= 67) begin
          $fatal(1, "FP result timeout");
        end
        driver.tick();
        observer.cycles++;
      end
      observer.capture();
      scoreboard.check_response(req, observer);
    end
    generator.drain();
    scoreboard.finish_checks();
  endtask
endclass
