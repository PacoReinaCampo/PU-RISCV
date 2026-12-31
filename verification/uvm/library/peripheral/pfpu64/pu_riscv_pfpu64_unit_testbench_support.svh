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
//              UVM verification                                              //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors


////////////////////////////////////////////////////////////////////////////////
// Classes
////////////////////////////////////////////////////////////////////////////////
// The driver receives only pin stimulus, never reference values.
class pu_riscv_pfpu64_item extends uvm_sequence_item;
  `uvm_object_utils(pu_riscv_pfpu64_item)
  // Carry only the physical drive vector.
  drive_t stimulus;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(
  // Instance name registered with UVM.
               string name = "item");
    super.new(name);
  endfunction
endclass

// Predictions and monitor snapshots are separate objects in cycle order.
class pu_riscv_pfpu64_record extends uvm_object;
  `uvm_object_utils(pu_riscv_pfpu64_record)
  // Keep the inputs, expected output mask and cycle index together.
  drive_t inputs;
  sample_t values;
  sample_t mask;
  int unsigned cycle_id;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(
  // Instance name registered with UVM.
               string name = "record");
    super.new(name);
  endfunction
endclass

// Translate directed cases into cycle transactions and independently masked pin checks.
class pu_riscv_pfpu64_sequence extends uvm_sequence #(pu_riscv_pfpu64_item);
  `uvm_object_utils(pu_riscv_pfpu64_sequence)

  //////////////////////////////////////////////////////////////////////////////
  // Localparams
  //////////////////////////////////////////////////////////////////////////////
  // The protocol reserves six cycles starting at acceptance. FDIV and FSQRT
  // then restore one digit per cycle, including special input combinations.
  localparam int unsigned PIPELINE_CYCLES = 6;
  localparam int unsigned RESTORE_CYCLES = 61;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////
  // Publish a reference for each generated cycle.
  uvm_tlm_analysis_fifo #(pu_riscv_pfpu64_record) predictions;
  // Update individual pins and pack only complete cycles to avoid partial
  // writes to packed class properties changing adjacent pins in XSim.
  logic stimulus_rstn;
  logic stimulus_issue;
  logic [31:0] stimulus_instruction;
  logic [63:0] stimulus_a;
  logic [63:0] stimulus_b;
  logic [63:0] stimulus_c;
  logic [63:0] stimulus_integer_operand;
  logic [2:0] stimulus_frm;

  logic reference_data_busy;  // Expected pin values for the current replay cycle.
  logic [68:0] reference_data_result;

  logic compare_mask_busy;  // Mask only fields that are meaningful for this response.
  logic [68:0] compare_mask_result;
  int unsigned issued;  // Track the number of requests issued by the sequence.

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(
  // Instance name registered with UVM.
               string name = "directed");
    super.new(name);
  endfunction

  // Clear the next expectation without disturbing held input values.
  function void clear_prediction();
    {reference_data_busy, reference_data_result} = '0;
    {compare_mask_busy, compare_mask_result}     = '0;
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Publish the expected response before the driver can launch its input vector.
  task tick();
    // Keep driver inputs separate from the record sent to the scoreboard.
    pu_riscv_pfpu64_item   stimulus_item;
    pu_riscv_pfpu64_record prediction;
    stimulus_item = pu_riscv_pfpu64_item::type_id::create("stimulus_item");
    prediction    = pu_riscv_pfpu64_record::type_id::create("prediction");
    start_item(stimulus_item);
    issued++;
    prediction.cycle_id = issued;
    prediction.inputs = {
      stimulus_rstn,
      stimulus_issue,
      stimulus_instruction,
      stimulus_a,
      stimulus_b,
      stimulus_c,
      stimulus_integer_operand,
      stimulus_frm
    };
    prediction.values = {reference_data_busy, reference_data_result};
    prediction.mask = {compare_mask_busy, compare_mask_result};
    predictions.write(prediction);
    stimulus_item.stimulus = prediction.inputs;
    finish_item(stimulus_item);
    clear_prediction();
  endtask

  // Compare all five exception flags as well as the entire boxed result.
  task automatic execute_vector(input logic [31:0] op,  // Encoded floating-point instruction.
                                input logic [63:0] lhs,  // First arithmetic operand.
                                input logic [63:0] rhs,  // Second arithmetic operand.
                                input logic [63:0] addend,  // Third operand for fused operations.
                                input logic [63:0] int_value,  // Integer source for conversions.
                                input logic [2:0] rounding,  // Dynamic rounding mode selected by the test.
                                input logic [63:0] expected,  // Expected response for this test vector.
                                input logic [4:0] flags);  // Expected accrued exception bits.
    // Compute the entire schedule from the request before driving any pins.
    int unsigned busy_cycles;
    busy_cycles = PIPELINE_CYCLES;
    if (op[6:0] == 7'h53 && (op[31:27] == 5'd3 || op[31:27] == 5'd11)) begin
      busy_cycles += RESTORE_CYCLES;
    end
    stimulus_instruction     = op;
    stimulus_a               = lhs;
    stimulus_b               = rhs;
    stimulus_c               = addend;
    stimulus_integer_operand = int_value;
    stimulus_frm             = rounding;
    stimulus_issue           = 1'b1;
    repeat (busy_cycles) begin
      // The response bus must remain clear while the request is in flight.
      reference_data_busy                      = 1'b1;
      reference_data_result                    = '0;
      {compare_mask_busy, compare_mask_result} = '1;
      tick();
      stimulus_issue = 1'b0;
    end
    // Compare the entire result and flags on the first unoccupied cycle.
    reference_data_busy                      = 1'b0;
    reference_data_result                    = {flags, expected};
    {compare_mask_busy, compare_mask_result} = '1;
    tick();
  endtask

  // All vectors are deterministic. Do not initialize predictor state from DUT outputs.
  virtual task body();  // Reset the interface before exercising each supported precision.
    {stimulus_rstn, stimulus_issue, stimulus_instruction, stimulus_a, stimulus_b, stimulus_c, stimulus_integer_operand,
     stimulus_frm} = '0;
    clear_prediction();
    {compare_mask_busy, compare_mask_result} = '1;
    tick();
    stimulus_rstn = 1;

    // Binary16 operations with exact IEEE bit-pattern expectations.
    // Exact addition.
    execute_vector(32'h04000053, 64'hffffffffffff3c00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff4200, 5'b00000);
    // Subnormal addition.
    execute_vector(32'h04000053, 64'hffffffffffff0001, 64'hffffffffffff0001, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff0002, 5'b00000);
    // Exact multiplication.
    execute_vector(32'h14000053, 64'hffffffffffff3e00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff4200, 5'b00000);
    // Fused cancellation leaves the exact residual -2^(-2f).
    execute_vector(32'h04000043, 64'hffffffffffff3c01, 64'hffffffffffff3bfe, 64'hffffffffffffbc00, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff8010, 5'b00000);
    // Invalid infinity times zero.
    execute_vector(32'h14000053, 64'hffffffffffff7c00, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff7e00, 5'b10000);
    // Signaling NaN raises NV.
    execute_vector(32'h04000053, 64'hffffffffffff7c01, 64'hffffffffffff3c00, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff7e00, 5'b10000);
    // Positive overflow raises OF and NX.
    execute_vector(32'h14000053, 64'hffffffffffff7bff, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff7c00, 5'b00101);
    // Half of the smallest subnormal raises UF and NX.
    execute_vector(32'h14000053, 64'hffffffffffff0001, 64'hffffffffffff3800, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff0000, 5'b00011);
    // Malformed NaN box becomes a quiet NaN.
    execute_vector(32'h04000053, 64'h0000000000003c00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff7e00, 5'b00000);
    // Ordered less-than.
    execute_vector(32'ha4001053, 64'hffffffffffffbc00, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'h0000000000000001, 5'b00000);
    // Convert 1.5 to integer with RNE.
    execute_vector(32'hc4000053, 64'hffffffffffff3e00, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'h0000000000000002, 5'b00001);
    // Convert signed word to floating point.
    execute_vector(32'hd4000053, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h00000000fffffffe,
                   3'd0, 64'hffffffffffffc000, 5'b00000);
    // RNE positive tie.
    execute_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff3c00, 5'b00001);
    // RNE negative tie.
    execute_vector(32'h04000053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd1, 64'hffffffffffffbc00, 5'b00001);
    // RTZ positive tie.
    execute_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd1, 64'hffffffffffff3c00, 5'b00001);
    // RTZ negative tie.
    execute_vector(32'h04001053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd2, 64'hffffffffffffbc00, 5'b00001);
    // RDN positive tie.
    execute_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd2, 64'hffffffffffff3c00, 5'b00001);
    // RDN negative tie.
    execute_vector(32'h04002053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd3, 64'hffffffffffffbc01, 5'b00001);
    // RUP positive tie.
    execute_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd3, 64'hffffffffffff3c01, 5'b00001);
    // RUP negative tie.
    execute_vector(32'h04003053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd4, 64'hffffffffffffbc00, 5'b00001);
    // RMM positive tie.
    execute_vector(32'h04007053, 64'hffffffffffff3c00, 64'hffffffffffff1000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd4, 64'hffffffffffff3c01, 5'b00001);
    // RMM negative tie.
    execute_vector(32'h04004053, 64'hffffffffffffbc00, 64'hffffffffffff9000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffffbc01, 5'b00001);
    // Finite divide by zero raises DZ.
    execute_vector(32'h1c000053, 64'hffffffffffff3c00, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff7c00, 5'b01000);
    // Iterative division.
    execute_vector(32'h1c000053, 64'hffffffffffff4200, 64'hffffffffffff4000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff3e00, 5'b00000);
    // Iterative square root.
    execute_vector(32'h5c000053, 64'hffffffffffff4400, 64'hffffffffffff0000, 64'hffffffffffff0000, 64'h0000000000000000,
                   3'd0, 64'hffffffffffff4000, 5'b00000);

    // Binary32 operations with exact IEEE bit-pattern expectations.
    // Exact addition.
    execute_vector(32'h00000053, 64'hffffffff3f800000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff40400000, 5'b00000);
    // Subnormal addition.
    execute_vector(32'h00000053, 64'hffffffff00000001, 64'hffffffff00000001, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff00000002, 5'b00000);
    // Exact multiplication.
    execute_vector(32'h10000053, 64'hffffffff3fc00000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff40400000, 5'b00000);
    // Fused cancellation leaves the exact residual -2^(-2f).
    execute_vector(32'h00000043, 64'hffffffff3f800001, 64'hffffffff3f7ffffe, 64'hffffffffbf800000, 64'h0000000000000000,
                   3'd0, 64'hffffffffa8800000, 5'b00000);
    // Invalid infinity times zero.
    execute_vector(32'h10000053, 64'hffffffff7f800000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff7fc00000, 5'b10000);
    // Signaling NaN raises NV.
    execute_vector(32'h00000053, 64'hffffffff7f800001, 64'hffffffff3f800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff7fc00000, 5'b10000);
    // Positive overflow raises OF and NX.
    execute_vector(32'h10000053, 64'hffffffff7f7fffff, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff7f800000, 5'b00101);
    // Half of the smallest subnormal raises UF and NX.
    execute_vector(32'h10000053, 64'hffffffff00000001, 64'hffffffff3f000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff00000000, 5'b00011);
    // Malformed NaN box becomes a quiet NaN.
    execute_vector(32'h00000053, 64'h000000003f800000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff7fc00000, 5'b00000);
    // Ordered less-than.
    execute_vector(32'ha0001053, 64'hffffffffbf800000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'h0000000000000001, 5'b00000);
    // Convert 1.5 to integer with RNE.
    execute_vector(32'hc0000053, 64'hffffffff3fc00000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'h0000000000000002, 5'b00001);
    // Convert signed word to floating point.
    execute_vector(32'hd0000053, 64'hffffffff00000000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h00000000fffffffe,
                   3'd0, 64'hffffffffc0000000, 5'b00000);
    // RNE positive tie.
    execute_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff3f800000, 5'b00001);
    // RNE negative tie.
    execute_vector(32'h00000053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd1, 64'hffffffffbf800000, 5'b00001);
    // RTZ positive tie.
    execute_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd1, 64'hffffffff3f800000, 5'b00001);
    // RTZ negative tie.
    execute_vector(32'h00001053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd2, 64'hffffffffbf800000, 5'b00001);
    // RDN positive tie.
    execute_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd2, 64'hffffffff3f800000, 5'b00001);
    // RDN negative tie.
    execute_vector(32'h00002053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd3, 64'hffffffffbf800001, 5'b00001);
    // RUP positive tie.
    execute_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd3, 64'hffffffff3f800001, 5'b00001);
    // RUP negative tie.
    execute_vector(32'h00003053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd4, 64'hffffffffbf800000, 5'b00001);
    // RMM positive tie.
    execute_vector(32'h00007053, 64'hffffffff3f800000, 64'hffffffff33800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd4, 64'hffffffff3f800001, 5'b00001);
    // RMM negative tie.
    execute_vector(32'h00004053, 64'hffffffffbf800000, 64'hffffffffb3800000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffffbf800001, 5'b00001);
    // Finite divide by zero raises DZ.
    execute_vector(32'h18000053, 64'hffffffff3f800000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff7f800000, 5'b01000);
    // Iterative division.
    execute_vector(32'h18000053, 64'hffffffff40400000, 64'hffffffff40000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff3fc00000, 5'b00000);
    // Iterative square root.
    execute_vector(32'h58000053, 64'hffffffff40800000, 64'hffffffff00000000, 64'hffffffff00000000, 64'h0000000000000000,
                   3'd0, 64'hffffffff40000000, 5'b00000);

    // Binary64 operations with exact IEEE bit-pattern expectations.
    // Exact addition.
    execute_vector(32'h02000053, 64'h3ff0000000000000, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h4008000000000000, 5'b00000);
    // Subnormal addition.
    execute_vector(32'h02000053, 64'h0000000000000001, 64'h0000000000000001, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h0000000000000002, 5'b00000);
    // Exact multiplication.
    execute_vector(32'h12000053, 64'h3ff8000000000000, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h4008000000000000, 5'b00000);
    // Fused cancellation leaves the exact residual -2^(-2f).
    execute_vector(32'h02000043, 64'h3ff0000000000001, 64'h3feffffffffffffe, 64'hbff0000000000000, 64'h0000000000000000,
                   3'd0, 64'hb970000000000000, 5'b00000);
    // Invalid infinity times zero.
    execute_vector(32'h12000053, 64'h7ff0000000000000, 64'h0000000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h7ff8000000000000, 5'b10000);
    // Signaling NaN raises NV.
    execute_vector(32'h02000053, 64'h7ff0000000000001, 64'h3ff0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h7ff8000000000000, 5'b10000);
    // Positive overflow raises OF and NX.
    execute_vector(32'h12000053, 64'h7fefffffffffffff, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h7ff0000000000000, 5'b00101);
    // Half of the smallest subnormal raises UF and NX.
    execute_vector(32'h12000053, 64'h0000000000000001, 64'h3fe0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h0000000000000000, 5'b00011);
    // Ordered less-than.
    execute_vector(32'ha2001053, 64'hbff0000000000000, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h0000000000000001, 5'b00000);
    // Convert 1.5 to integer with RNE.
    execute_vector(32'hc2000053, 64'h3ff8000000000000, 64'h0000000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h0000000000000002, 5'b00001);
    // Convert signed word to floating point.
    execute_vector(32'hd2000053, 64'h0000000000000000, 64'h0000000000000000, 64'h0000000000000000, 64'h00000000fffffffe,
                   3'd0, 64'hc000000000000000, 5'b00000);
    // RNE positive tie.
    execute_vector(32'h02007053, 64'h3ff0000000000000, 64'h3ca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h3ff0000000000000, 5'b00001);
    // RNE negative tie.
    execute_vector(32'h02000053, 64'hbff0000000000000, 64'hbca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd1, 64'hbff0000000000000, 5'b00001);
    // RTZ positive tie.
    execute_vector(32'h02007053, 64'h3ff0000000000000, 64'h3ca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd1, 64'h3ff0000000000000, 5'b00001);
    // RTZ negative tie.
    execute_vector(32'h02001053, 64'hbff0000000000000, 64'hbca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd2, 64'hbff0000000000000, 5'b00001);
    // RDN positive tie.
    execute_vector(32'h02007053, 64'h3ff0000000000000, 64'h3ca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd2, 64'h3ff0000000000000, 5'b00001);
    // RDN negative tie.
    execute_vector(32'h02002053, 64'hbff0000000000000, 64'hbca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd3, 64'hbff0000000000001, 5'b00001);
    // RUP positive tie.
    execute_vector(32'h02007053, 64'h3ff0000000000000, 64'h3ca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd3, 64'h3ff0000000000001, 5'b00001);
    // RUP negative tie.
    execute_vector(32'h02003053, 64'hbff0000000000000, 64'hbca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd4, 64'hbff0000000000000, 5'b00001);
    // RMM positive tie.
    execute_vector(32'h02007053, 64'h3ff0000000000000, 64'h3ca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd4, 64'h3ff0000000000001, 5'b00001);
    // RMM negative tie.
    execute_vector(32'h02004053, 64'hbff0000000000000, 64'hbca0000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'hbff0000000000001, 5'b00001);
    // Finite divide by zero raises DZ.
    execute_vector(32'h1a000053, 64'h3ff0000000000000, 64'h0000000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h7ff0000000000000, 5'b01000);
    // Iterative division.
    execute_vector(32'h1a000053, 64'h4008000000000000, 64'h4000000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h3ff8000000000000, 5'b00000);
    // Iterative square root.
    execute_vector(32'h5a000053, 64'h4010000000000000, 64'h0000000000000000, 64'h0000000000000000, 64'h0000000000000000,
                   3'd0, 64'h4000000000000000, 5'b00000);
  endtask
endclass

// Apply new inputs only while the clock is low and acknowledge after the sample edge.
class pu_riscv_pfpu64_driver extends uvm_driver #(pu_riscv_pfpu64_item);
  `uvm_component_utils(pu_riscv_pfpu64_driver)
  // Drive the virtual interface obtained during build.
  pins_t vif;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(
  // Current UVM scheduler phase.
                                    uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(pins_t)::get(this, "", "pins", vif)) begin
      `uvm_fatal("CONFIG", "Missing driver interface")
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Execute the component throughout the UVM run phase.
  virtual task run_phase(uvm_phase phase);
    pu_riscv_pfpu64_item transfer;
    forever begin
      seq_item_port.get_next_item(transfer);
      vif.drive = transfer.stimulus;
      @(negedge vif.clk);
      seq_item_port.item_done();
    end
  endtask
endclass

// Sample every active edge, including reset, idle, wait cycles and response drain.
class pu_riscv_pfpu64_monitor extends uvm_monitor;
  `uvm_component_utils(pu_riscv_pfpu64_monitor)
  // Publish sampled pin data through the analysis port.
  uvm_analysis_port #(pu_riscv_pfpu64_record) observations;
  pins_t vif;
  int unsigned observed_cycles;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
    observations = new("observations", this);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(pins_t)::get(this, "", "pins", vif)) begin
      `uvm_fatal("CONFIG", "Missing monitor interface")
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Execute the component throughout the UVM run phase.
  virtual task run_phase(uvm_phase phase);
    pu_riscv_pfpu64_record snapshot;
    forever begin
      @(posedge vif.clk);
      #1;  // Observe the registered result after the issue edge.
      snapshot = pu_riscv_pfpu64_record::type_id::create("snapshot");
      observed_cycles++;
      snapshot.cycle_id = observed_cycles;
      snapshot.inputs   = vif.drive;
      snapshot.values   = vif.observed;
      observations.write(snapshot);
    end
  endtask
endclass

// Consume each prediction once. A missing, extra or reordered cycle cannot pass.
class pu_riscv_pfpu64_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(pu_riscv_pfpu64_scoreboard)
  // Compare observed cycles against the predicted transaction stream.
  uvm_analysis_imp #(pu_riscv_pfpu64_record, pu_riscv_pfpu64_scoreboard) observed;
  uvm_tlm_analysis_fifo #(pu_riscv_pfpu64_record) predictions;
  int unsigned checked_cycles;
  int unsigned completed;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
    observed    = new("observed", this);
    predictions = new("predictions", this);
  endfunction

  // Consume the next expected cycle and compare the selected outputs.
  virtual function void write(pu_riscv_pfpu64_record snap);
    pu_riscv_pfpu64_record prediction;
    if (!predictions.try_get(prediction)) begin
      `uvm_fatal("EXTRA", "Unexpected pin sample")
      return;
    end
    checked_cycles++;
    if (prediction.cycle_id != snap.cycle_id || snap.inputs !== prediction.inputs || $isunknown(snap.inputs)) begin
      `uvm_fatal("REPLAY", $sformatf("Input mismatch on cycle %0d", snap.cycle_id))
    end
    if ((snap.values & prediction.mask) !== (prediction.values & prediction.mask)) begin
      `uvm_fatal("PINS", $sformatf("Cycle %0d observed=%h expected=%h mask=%h", snap.cycle_id, snap.values,
                                   prediction.values, prediction.mask))
    end
    // Count only matched terminal predictions. Reset and pipeline waits
    // are fully checked samples but never complete an instruction.
    if (prediction.inputs.rstn && !prediction.values.busy) begin
      completed++;
    end
  endfunction
endclass

// A passive agent contains no sequencer or pin driver.
class pu_riscv_pfpu64_agent extends uvm_agent;
  `uvm_component_utils(pu_riscv_pfpu64_agent)
  // Keep the driver and sequencer optional in passive mode.
  pu_riscv_pfpu64_driver driver;
  pu_riscv_pfpu64_monitor observer;
  uvm_sequencer #(pu_riscv_pfpu64_item) sequencer;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    observer = pu_riscv_pfpu64_monitor::type_id::create("observer", this);
    if (get_is_active() == UVM_ACTIVE) begin
      driver    = pu_riscv_pfpu64_driver::type_id::create("driver", this);
      sequencer = uvm_sequencer#(pu_riscv_pfpu64_item)::type_id::create("sequencer", this);
    end
  endfunction

  // Connect the transaction paths after building the child components.
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (get_is_active() == UVM_ACTIVE) begin
      driver.seq_item_port.connect(sequencer.seq_item_export);
    end
  endfunction
endclass

// Route the monitor's analysis stream directly into the scoreboard.
class pu_riscv_pfpu64_env extends uvm_env;
  `uvm_component_utils(pu_riscv_pfpu64_env)
  // Connect the local agent to its scoreboard.
  pu_riscv_pfpu64_agent agent;
  pu_riscv_pfpu64_scoreboard scoreboard;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    agent      = pu_riscv_pfpu64_agent::type_id::create("agent", this);
    scoreboard = pu_riscv_pfpu64_scoreboard::type_id::create("scoreboard", this);
  endfunction

  // Connect the transaction paths after building the child components.
  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    agent.observer.observations.connect(scoreboard.observed);
  endfunction
endclass

// Hold the objection until all accepted observations have been compared.
class pu_riscv_pfpu64_test extends uvm_test;
  `uvm_component_utils(pu_riscv_pfpu64_test)
  // Own the component environment for this test.
  pu_riscv_pfpu64_env env;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Construct the UVM object using its factory name.
  function new(input string name,  // Factory instance name.
               input uvm_component parent  // Hierarchy owner.
                 );
    super.new(name, parent);
  endfunction

  // Resolve component bindings during the UVM build phase.
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env = pu_riscv_pfpu64_env::type_id::create("env", this);
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Execute the component throughout the UVM run phase.
  virtual task run_phase(uvm_phase phase);
    pu_riscv_pfpu64_sequence directed;
    phase.raise_objection(this);
    directed             = pu_riscv_pfpu64_sequence::type_id::create("directed");
    directed.predictions = env.scoreboard.predictions;
    directed.start(env.agent.sequencer);
    if (!env.scoreboard.predictions.is_empty() || env.scoreboard.checked_cycles != directed.issued ||
        env.scoreboard.completed != REQUIRED || directed.issued == 0) begin
      `uvm_fatal("DRAIN", $sformatf("Checked %0d of %0d cycles, completed %0d of %0d cases",
                                    env.scoreboard.checked_cycles, directed.issued, env.scoreboard.completed, REQUIRED))
    end
    phase.drop_objection(this);
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Report the final comparison count after traffic has stopped.
  virtual function void report_phase(uvm_phase phase);
    uvm_report_server reports;
    super.report_phase(phase);
    reports = uvm_report_server::get_server();
    if (reports.get_severity_count(
        UVM_ERROR
      ) == 0 && reports.get_severity_count(
        UVM_FATAL
      ) == 0 && env.scoreboard.completed == REQUIRED) begin
      $display("UVM pu_riscv_pfpu64 XLEN=%0d checks=%0d cycles=%0d", XLEN, env.scoreboard.completed,
               env.scoreboard.checked_cycles);
      $display("* PASSED 1");
    end
  endfunction
endclass
