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
//              Branch predictor                                              //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2017-2018 by the author(s)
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

module pu_riscv_bp #(
  // Processor word size and associated interface widths.
  parameter XLEN = 64,

  // Branch predictor configuration.
  parameter HAS_BPU = 1,

  // Branch history and predictor table geometry.
  parameter BP_GLOBAL_BITS    = 2,
  parameter BP_LOCAL_BITS     = 10,
  parameter BP_LOCAL_BITS_LSB = 2,

  // Memory implementation and target technology.
  parameter TECHNOLOGY = "GENERIC",

  // Control propagation of unknown prediction bits.
  parameter AVOID_X = 0,

  // Initial program counter and trap vector addresses.
  parameter [XLEN-1:0] PC_INIT  = 'h8000_0000,
  // Integrated predictors attach the synchronous RAM index to each prediction.
  parameter            KEY_BITS = 0
) (
  // Reset and clock inputs.
  input rst_ni,
  input clk_i,

  // Read side
  input                 id_stall_i,
  input  [    XLEN-1:0] if_parcel_pc_i,
  output [KEY_BITS+1:0] bp_bp_predict_o,

  // Write side
  input [XLEN          -1:0] ex_pc_i,
  input [BP_GLOBAL_BITS-1:0] bu_bp_history_i,  // branch history
  input [      KEY_BITS+1:0] bu_bp_predict_i,  // prediction bits for branch
  input                      bu_bp_btaken_i,
  input                      bu_bp_update_i
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Address width for the prediction table.
  localparam ADR_BITS = BP_GLOBAL_BITS + BP_LOCAL_BITS;
  localparam MEMORY_DEPTH = 1 << ADR_BITS;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Register or table read addresses.
  logic [ADR_BITS-1:0] radr;
  logic [ADR_BITS-1:0] wadr;

  // Fetch address aligned with predictor read data.
  logic [XLEN    -1:0] if_parcel_pc_dly;

  // Updated branch prediction state.
  logic [1:0] new_prediction;
  bit   [1:0] old_prediction;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Delay the parcel address for predictor lookup.
  always @(posedge clk_i, negedge rst_ni) begin : p_if_parcel_pc_dly
    if (!rst_ni) begin
      if_parcel_pc_dly <= PC_INIT;
    end else if (!id_stall_i) begin
      if_parcel_pc_dly <= if_parcel_pc_i;
    end
  end

  assign radr = id_stall_i ? {bu_bp_history_i, if_parcel_pc_dly[BP_LOCAL_BITS_LSB+:BP_LOCAL_BITS]} :
    {bu_bp_history_i, if_parcel_pc_i[BP_LOCAL_BITS_LSB+:BP_LOCAL_BITS]};
  // Train the exact entry read for this branch, even after history advances.
  generate
    // The integrated path returns the lookup index alongside the counter bits.
    if (KEY_BITS == ADR_BITS) begin : gen_tagged_prediction
      // Align the tag with the synchronous prediction RAM output.
      logic [ADR_BITS-1:0] lookup_key;
      // Sample the address on the same rising edge as the RAM.
      always @(posedge clk_i) begin : p_prediction_key
        lookup_key <= radr;
      end
      assign bp_bp_predict_o[KEY_BITS+1:2] = lookup_key;
      assign wadr                          = bu_bp_predict_i[KEY_BITS+1:2];
    end else begin : gen_standalone_prediction  // Untagged callers reconstruct the write index.
      assign wadr = {bu_bp_history_i, ex_pc_i[BP_LOCAL_BITS_LSB+:BP_LOCAL_BITS]};
    end
  endgenerate

  //  Calculate new prediction bits
  //
  //  00<-->01<-->11<-->10

  assign new_prediction[0] = bu_bp_predict_i[1] ^ bu_bp_btaken_i;
  assign new_prediction[1] = (bu_bp_predict_i[1] & ~bu_bp_predict_i[0]) | (bu_bp_btaken_i & bu_bp_predict_i[0]);

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Hookup 1R1W memory
  pu_riscv_ram_1r1w #(
    .ABITS     (ADR_BITS),
    .DBITS     (2),
    .TECHNOLOGY(TECHNOLOGY)
  ) u_ram_1r1w (
    .rst_ni(rst_ni),
    .clk_i (clk_i),

    // Write side
    .waddr_i(wadr),
    .din_i  (new_prediction),
    .we_i   (bu_bp_update_i),
    .be_i   (1'b1),

    // Read side
    .raddr_i(radr),
    .re_i   (1'b1),
    .dout_o (old_prediction)
  );

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  generate
    // Guard the predictor output against unknown values.
    if (AVOID_X) begin : gen_known_prediction
      assign bp_bp_predict_o[1:0] = (old_prediction == 2'bxx) ? $random : old_prediction;
    end else begin : gen_raw_prediction  // Forward the prediction without filtering.
      assign bp_bp_predict_o[1:0] = old_prediction;
    end
  endgenerate
endmodule
