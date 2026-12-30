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
// Check the source and instruction operand tags.
// Only operand A follows the conversion source format.
task automatic check_operands(input logic [1:0] source_format,  // Encoding of the conversion input format.
                              input logic [1:0] instruction_format,  // Precision encoded in the instruction.
                              input logic [63:0] raw_a,  // First boxed operand before unpacking.
                              input logic [63:0] raw_b,  // Second boxed operand before unpacking.
                              input logic [63:0] raw_c,  // Third boxed operand before unpacking.
                              input logic [63:0] expected_a,  // Expected first operand after NaN-box validation.
                              input logic [63:0] expected_b,  // Expected second operand after NaN-box validation.
                              input logic [63:0] expected_c);  // Expected third operand after NaN-box validation.
  source_fmt = source_format;
  fmt        = instruction_format;
  a          = raw_a;
  b          = raw_b;
  c          = raw_c;
  #1;
  if ({unboxed_a, unboxed_b, unboxed_c} !== {expected_a, expected_b, expected_c}) begin
    $fatal(1, "PFPU32 vector %0d got %h %h %h", samples, unboxed_a, unboxed_b, unboxed_c);
  end
  samples = samples + 1;
endtask
