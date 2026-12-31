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
//              BIU unit tasks                                                //
//              Task-based verification                                       //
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

////////////////////////////////////////////////////////////////////////////////
// Tasks
////////////////////////////////////////////////////////////////////////////////
// Check responses and drive directed scenarios for biu in the testbench scope.
// Reject unknowns even when the expected value is also unknown.
task automatic check_value(input logic [63:0] actual,  // Four-state DUT observation.
                           input logic [63:0] expected);  // Predicted value for this response.
  if ((^actual === 1'bx) || actual !== expected) begin
    $fatal(1, "biu sample %0d got %h expected %h", samples + 1, actual, expected);
  end
  samples = samples + 1;
endtask

// Initialize the interface, release reset and exercise the selected scenarios.
task automatic run_scenarios;
  // Track the single expected boot store and its delayed AHB data phase.
  logic   store_seen;
  logic   data_pending;
  // Bound progress even when a grant is withheld.
  integer wait_cycles;
  samples      = 0;
  hreset_n     = '0;
  hclk         = '0;
  pma_cfg_i    = '0;
  pma_adr_i    = '0;
  ibiu_stb_ack = '0;
  ibiu_d_ack   = '0;
  ibiu_adro    = '0;
  ibiu_q       = '0;
  ibiu_ack     = '0;
  ibiu_err     = '0;
  dbiu_stb_ack = '0;
  dbiu_d_ack   = '0;
  dbiu_adro    = '0;
  dbiu_q       = '0;
  dbiu_ack     = '0;
  dbiu_err     = '0;
  ext_nmi      = '0;
  ext_tint     = '0;
  ext_sint     = '0;
  ext_int      = '0;
  dbg_stall    = '0;
  dbg_strb     = '0;
  dbg_we       = '0;
  dbg_addr     = '0;
  dbg_dati     = '0;
  tick();
  tick();
  hreset_n = 1;
  #1;

  // A low I/O window makes the data store uncached. Boot code is cacheable.
  pma_cfg_i[0] = 14'b10_1100_0000_0001;
  pma_adr_i[0] = 'h400;
  pma_cfg_i[1] = 14'b01_1111_1000_0001;
  pma_adr_i[1] = 32'h2400_0000;
  check_value(dbiu_stb, 0);

  // The boot request crosses the fetch and protection stages before issuing a read.
  tick();
  check_value(ibiu_stb, 0);
  tick();
  check_value(ibiu_stb, 0);
  tick();
`ifdef PU_RISCV_VHDL
  // The AHB address phase follows request acceptance at the bridge.
  ibiu_stb_ack = 1'b1;
  tick();
`endif
  check_value(ibiu_stb, 1);
  check_value(ibiu_adri, PC_INIT);
  check_value(ibiu_we, 0);
  check_value(dbiu_stb, 0);
  check_value(ibiu_size, (XLEN == 64 ? 3 : 2));
  check_value(ibiu_type, (XLEN == 64 ? 4 : 6));
  check_value(ibiu_lock, 0);
  check_value(ibiu_prot, 6);
  check_value(dbg_ack, 0);
  check_value(dbg_bp, 0);
  check_value(dbg_dato, 0);

  // Stretch the address phase, including the native AHB bridge in VHDL.
  ibiu_stb_ack = 1'b0;
  repeat (2) begin
    tick();
    check_value(ibiu_adri, PC_INIT);
    check_value({ibiu_stb, ibiu_we, ibiu_size, ibiu_type, ibiu_lock, ibiu_prot, dbiu_stb},
                (XLEN == 64) ? 13'b1_0_011_100_0_110_0 : 13'b1_0_010_110_0_110_0);
  end

  // Accept the request and withhold the response to check for duplicate reads.
  ibiu_stb_ack = 1'b1;
  tick();
  check_value(ibiu_stb, 0);
  check_value(ibiu_d, 0);
  ibiu_stb_ack = 1'b0;
  tick();
  check_value(ibiu_stb, 0);
  check_value(dbiu_stb, 0);

  // Fill one instruction line with SW x0,320(x0) followed by NOPs.
  wait_cycles  = 0;
  store_seen   = 1'b0;
  data_pending = 1'b0;
  ibiu_stb_ack = 1'b1;
  dbiu_stb_ack = 1'b1;
  ibiu_ack     = 1'b1;
  // The number of line beats depends on XLEN, but the store crosses the same
  // pipeline. Require the store within one depth and reject late duplicates
  // during a second depth, without inventing any extra instruction beats.
  for (int beat = 0; beat < ICACHE_BLOCK_SIZE / (XLEN / 8) + 24; beat++) begin
    if (beat < ICACHE_BLOCK_SIZE / (XLEN / 8)) begin
      ibiu_adro = PC_INIT + beat * (XLEN / 8);
      ibiu_q    = beat == 0 ? XLEN'(64'h0000_0013_1400_2023) : XLEN'(64'h0000_0013_0000_0013);
    end else begin
      ibiu_ack     = 1'b0;
      ibiu_stb_ack = 1'b0;
    end
    tick();
    if ((^dbiu_stb) === 1'bx) begin
      $fatal(1, "Unknown data transfer during boot");
    end
    // Delay the first write acceptance by two cycles, keeping instruction
    // responses independent of the stretched data address phase.
    if (wait_cycles != 0 && wait_cycles < 3 && !dbiu_stb) begin
      $fatal(1, "* FAILED: store vanished before the BIU accepted it");
    end
    if (dbiu_stb && wait_cycles < 2) begin
      dbiu_stb_ack = 1'b0;
      wait_cycles  = wait_cycles + 1;
      check_value(dbiu_adri, 16'h140);
      check_value({dbiu_we, dbiu_size, dbiu_type, dbiu_prot, dbiu_lock}, 11'b1_010_000_011_0);
    end else if (dbiu_stb) begin
      dbiu_stb_ack = 1'b1;
      wait_cycles  = 3;
      if (store_seen) begin
        $fatal(1, "Duplicate boot store");
      end
      store_seen = 1'b1;
      check_value(dbiu_adri, 16'h140);
      check_value(dbiu_we, 1);
      check_value(dbiu_size, 2);
      check_value(dbiu_type, 0);
      check_value(dbiu_prot, 3);
      check_value(dbiu_lock, 0);
    end
    // AHB presents the data one cycle after its address, unlike the native BIU.
`ifdef PU_RISCV_VHDL
    if (data_pending) begin
      check_value(dbiu_d, 0);
    end
    data_pending = dbiu_stb && dbiu_stb_ack;
`else
    if (dbiu_stb && dbiu_stb_ack) begin
      check_value(dbiu_d, 0);
    end
`endif
`ifndef PU_RISCV_VHDL
    // Accept native write data and complete the request one cycle later.
    dbiu_ack   = dbiu_d_ack;
    dbiu_d_ack = dbiu_stb && dbiu_stb_ack;
    if (dbiu_stb) begin
      dbiu_adro = dbiu_adri;
    end
`endif
    if (beat + 1 == ICACHE_BLOCK_SIZE / (XLEN / 8) + 12 && (!store_seen || data_pending)) begin
      $fatal(1, "Boot store did not complete its data phase");
    end
  end
  if (dbiu_stb !== 1'b0 || dbiu_d_ack !== 1'b0 || dbiu_ack !== 1'b0) begin
    $fatal(1, "* FAILED: incomplete BIU write response");
  end
  ibiu_ack = 1'b0;
endtask
