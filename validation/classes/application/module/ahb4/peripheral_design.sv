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
//              Processor testbench connections                               //
//              Class-based verification for AHB4                             //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Copyright (c) 2022-2025 by the author(s)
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

// The local harness drives the processor, bus memory and debug interface.
module peripheral_design #(
  // Register width, workload image and memory response delay.
  parameter integer XLEN        = 32,
  parameter         HEX_FILE    = "test.hex",
  parameter integer MEM_LATENCY = 1
) ();
  // Forward the workload settings to the selected processor configuration.
`ifdef PU_RISCV_MODULE
  // Instantiate the wrapper with its debug-aware observer.
  pu_riscv_module_testbench_ahb4 #(
    .XLEN       (XLEN),
    .PLEN       (XLEN),
    .ICACHE_SIZE(4),
    .DCACHE_SIZE(4),
    .MEM_LATENCY(MEM_LATENCY),
    .HEX_FILE   (HEX_FILE)
  ) u_processor ();
`else
  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Exercise the processor directly with the same cache and memory settings.
  pu_riscv_testbench_ahb4 #(
    .XLEN       (XLEN),
    .PLEN       (XLEN),
    .ICACHE_SIZE(4),
    .DCACHE_SIZE(4),
    .MEM_LATENCY(MEM_LATENCY),
    .HEX_FILE   (HEX_FILE)
  ) u_processor ();
`endif
endmodule
