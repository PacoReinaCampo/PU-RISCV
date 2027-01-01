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
//              Task-based verification                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// SPDX-License-Identifier: MIT
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   PU-RISCV contributors


////////////////////////////////////////////////////////////////////////////////
// Tasks
////////////////////////////////////////////////////////////////////////////////
// Advance one cycle and sample after nonblocking assignments have settled.
task automatic tick;
  #4;
  clk = 1;
  #5;
  clk = 0;
  #1;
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
  integer cycles;
  // Predict occupancy from the request, independent of the observed busy pin.
  integer expected_cycles;
  expected_cycles = (op[6:0] == 7'h53 && (op[31:27] == 5'd3 || op[31:27] == 5'd11)) ? 67 : 6;
  instruction     = op;
  a               = lhs;
  b               = rhs;
  c               = addend;
  integer_operand = int_value;
  frm             = rounding;
  issue           = 1;
  tick();
  issue  = 0;
  cycles = 0;
  while (busy === 1'b1 && cycles < expected_cycles) begin
    if (result !== 69'b0) begin
      $fatal(1, "Early FP result");
    end
    tick();
    cycles = cycles + 1;
  end
  if (busy !== 1'b0 || result !== {flags, expected}) begin
    $fatal(1, "PFPU64 vector %0d op=%h got %h expected %h", samples, op, result, {flags, expected});
  end
  if (cycles != expected_cycles) begin
    $fatal(1, "PFPU64 op=%h occupied %0d cycles, expected %0d", op, cycles, expected_cycles);
  end
  samples = samples + 1;
endtask
