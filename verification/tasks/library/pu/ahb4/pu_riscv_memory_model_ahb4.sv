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
//              Memory model                                                  //
//              Task-based verification for AHB4                              //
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

import peripheral_ahb4_verilog_pkg::*;

// Model dual-port AHB-Lite memory with configurable wait cycles for instruction and data accesses.
module pu_riscv_memory_model_ahb4 #(
  // Processor word width in bits.
  parameter XLEN = 64,
  parameter PLEN = 64,

  // Byte address of the start of the memory image.
  parameter BASE = 'h0,

  // Response delay in clock cycles.
  parameter MEM_LATENCY = 1,

  // Legacy latency and burst settings for the memory model.
  parameter LATENCY = 1,
  parameter BURST   = 8,

  // Program image and memory initialization file names.
  parameter HEX_FILE   = "test.hex",
  parameter MEM_FILE   = "test.mem",
  // Set to one for a repeating zero-to-MEM_LATENCY response profile.
  parameter MEM_JITTER = 0
) (
  // Clock for the processor and memory links.
  input hclk,
  // Active-low reset for the bus interface.
  input hreset_n,

  // Transfer status for the instruction and data ports.
  input  [1:0][1:0] htrans,
  output [1:0]      hready,
  output [1:0]      hresp,

  // Address-phase controls and data-phase payloads.
  input      [1:0][PLEN   -1:0] haddr,
  input      [1:0]              hwrite,
  input      [1:0][        2:0] hsize,
  input      [1:0][        2:0] hburst,
  input      [1:0][XLEN   -1:0] hwdata,
  output reg [1:0][XLEN   -1:0] hrdata
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Each RAM word contains one byte per eight data bits.
  localparam integer WORD_BYTES = XLEN / 8;
`ifndef PU_RISCV_SPARSE_RAM
  // Bound the Icarus and XSim memory array to the simulated RAM window.
  localparam integer MEM_BYTES = 16 * 1024 * 1024;
`endif
  // Highest address bit in the offset within a burst.
  localparam RADRCNT_MSB = $clog2(BURST) + $clog2(XLEN / 8) - 1;

  //////////////////////////////////////////////////////////////////////////////
  // Types
  //////////////////////////////////////////////////////////////////////////////
  // Physical byte address for a memory access.
  typedef logic [PLEN-1:0] addr_t;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Generate independent ports for instruction fetches and data requests.
  genvar u;

  // Per-port addresses and burst offsets.
  logic [PLEN         -1:0] iaddr  [2];
  logic [PLEN         -1:0] raddr  [2];
  logic [PLEN         -1:0] waddr  [2];
  logic [  RADRCNT_MSB : 0] radrcnt[2];

  // Pending writes and byte enables.
  logic                     wreq[2];
  logic [XLEN/8       -1:0] dbe [2];

  // Delay the ready response when wait cycles are configured.
  logic [MEM_LATENCY : 1] ack_latency[2];

  // Keep the address-phase controls for the following data phase.
  logic [1:0] htrans_d[2];
  logic       hwrite_d[2];
  logic [2:0] hsize_d [2];
  logic [2:0] hburst_d[2];

`ifndef PU_RISCV_SPARSE_RAM
  // Store full processor words indexed relative to the RAM base.
  logic [XLEN-1:0] mem_array[0:MEM_BYTES / WORD_BYTES - 1];
`else
  // Use physical addresses as keys for sparse simulation storage.
  logic [XLEN-1:0] mem_array[logic [PLEN-1:0]];
`endif

  //////////////////////////////////////////////////////////////////////////////
  // Image loader functions and tasks
  //////////////////////////////////////////////////////////////////////////////

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Map a byte address to the containing simulated word.
  function automatic logic [PLEN-1:0] word_index(input logic [PLEN-1:0] addr);  // Byte address on the bus.
`ifndef PU_RISCV_SPARSE_RAM
    if (addr < BASE || (addr - BASE) >= MEM_BYTES) begin
      $fatal(1, "Memory address %h outside simulation RAM at %h", addr, BASE);
    end
    word_index = (addr - BASE) / WORD_BYTES;
`else
    word_index = addr & ~(PLEN'(WORD_BYTES) - 1);
`endif
  endfunction

  // Consume digits explicitly because simulators differ on scanf field widths.
  function automatic logic [3:0] read_hex_digit(input integer file_id);  // Open image file.
    // Character returned by the text file reader.
    integer ch;
    ch = $fgetc(file_id);
    if (ch >= "0" && ch <= "9") begin
      read_hex_digit = ch - "0";
    end else if (ch >= "A" && ch <= "F") begin
      read_hex_digit = ch - "A" + 10;
    end else if (ch >= "a" && ch <= "f") begin
      read_hex_digit = ch - "a" + 10;
    end else begin
      $fatal(1, "Invalid Intel HEX digit in %s", HEX_FILE);
    end
  endfunction

  // Read the most significant digit before the least significant digit.
  function automatic logic [7:0] read_hex_byte(input integer file_id);  // Open image file.
    // Hold the first nibble while consuming the second digit.
    logic [3:0] high_digit;
    high_digit    = read_hex_digit(file_id);
    read_hex_byte = {high_digit, read_hex_digit(file_id)};
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Intel HEX data is little endian within each RISC-V word.
  task automatic read_ihex;
    // Decode the record header, byte payload and checksum before writing RAM.
    integer            fd;
    integer            idx;
    integer            marker;
    logic   [     7:0] count;
    logic   [    15:0] offset;
    logic   [     7:0] kind;
    logic   [     7:0] octet;
    logic   [     7:0] checksum;
    logic   [     7:0] payload  [0:254];
    logic   [PLEN-1:0] upper;
    logic   [PLEN-1:0] addr;
`ifdef PU_RISCV_VM_IMAGE
    // Intel HEX omits .bss. Clear RAM before applying the program records
    // so unallocated virtual page tables start with invalid, zero PTEs.
`ifdef PU_RISCV_SPARSE_RAM
    for (idx = 0; idx < 16 * 1024 * 1024 / WORD_BYTES; idx = idx + 1) begin
      mem_array[word_index(BASE+idx*WORD_BYTES)] = '0;
    end
`else
    for (idx = 0; idx < MEM_BYTES / WORD_BYTES; idx = idx + 1) begin
      mem_array[idx] = '0;
    end
`endif
`endif
    upper = BASE;
    fd    = $fopen(HEX_FILE, "r");
    if (fd == 0) begin
      $fatal(1, "Cannot open %s", HEX_FILE);
    end
    do begin
      marker = $fgetc(fd);
      while (marker == 13 || marker == 10 || marker == 32 || marker == 9) begin
        marker = $fgetc(fd);
      end
      if (marker != ":") begin
        $fatal(1, "Invalid Intel HEX header in %s", HEX_FILE);
      end
      count        = read_hex_byte(fd);
      // The record offset is encoded high byte first, independent of CPU byte order.
      offset[15:8] = read_hex_byte(fd);
      offset[7:0]  = read_hex_byte(fd);
      kind         = read_hex_byte(fd);
      checksum     = count + offset[15:8] + offset[7:0] + kind;
      for (idx = 0; idx < count; idx = idx + 1) begin
        octet        = read_hex_byte(fd);
        payload[idx] = octet;
        checksum     = checksum + octet;
      end
      octet    = read_hex_byte(fd);
      checksum = checksum + octet;
      // The eight-bit sum includes the checksum byte and must wrap to zero.
      if (checksum !== 8'h00) begin
        $fatal(1, "Bad checksum in %s", HEX_FILE);
      end
      case (kind)
        0: begin
          for (idx = 0; idx < count; idx = idx + 1) begin
            addr                                                = upper + offset + idx;
            mem_array[word_index(addr)][8*(addr%WORD_BYTES)+:8] = payload[idx];
          end
        end
        1: begin
          if (count != 0) begin
            $fatal(1, "Invalid EOF in %s", HEX_FILE);
          end
        end
        // Segment records shift the base by four bits and linear records by sixteen.
        2, 4: begin
          if (count != 2) begin
            $fatal(1, "Invalid extended address in %s", HEX_FILE);
          end
          upper = {payload[0], payload[1]} << ((kind == 2) ? 4 : 16);
        end
        3, 5: begin
          // The CPU reset vector supplies the entry point.
        end
        default: begin
          $fatal(1, "Unknown Intel HEX record in %s", HEX_FILE);
        end
      endcase
    end while (kind != 1);
    $fclose(fd);
  endtask

  // Read HEX generated by RISC-V elf2hex
  task automatic read_elf2hex;
    // Track the image position while unpacking each line into words.
    integer fd;
    integer m;
    integer line = 0;

    // Each elf2hex line contains one 128-bit chunk to unpack into processor words.
    reg [127:0] data;

    // Start loading the image at the configured physical base.
    logic [PLEN-1:0] base_addr = BASE;

    fd = $fopen(HEX_FILE, "r");  // open file
    if (fd < 32'h8000_0000) begin
      $display("ERROR  : Skip reading file %s. File not found", HEX_FILE);
      $finish();
    end else begin
      $display("INFO   : Reading %s", HEX_FILE);
    end

    // Read data from file
    while (!$feof(
      fd
    )) begin
      line = line + 1;
      if ($fscanf(fd, "%32h", data) != 1) begin
        $display("ERROR  : Read error while processing %s (line %0d)", HEX_FILE, line);
      end

      for (m = 0; m < 128 / XLEN; m = m + 1) begin
        mem_array[word_index(base_addr)] = data[m*XLEN+:XLEN];
        base_addr                        = base_addr + (XLEN / 8);
      end
    end

    // close file
    $fclose(fd);
  endtask

  // Read Memory
  task automatic read_mem;
    $readmemh(MEM_FILE, mem_array);
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  //////////////////////////////////////////////////////////////////////////////
  // Generate
  //////////////////////////////////////////////////////////////////////////////
  generate
    for (u = 0; u < 2; u = u + 1) begin : gen_ports

      // Generate ACK

      // The first accepted beat has no delay. Rotate through the full range
      // independently on each port, including sequential burst beats.
      if (MEM_JITTER != 0) begin : gen_variable_wait
        // Keep the next beat delay separate from the current countdown.
        integer next_wait;
        integer remaining;

        // Only a completed transfer can accept a new address phase.
        always @(posedge hclk or negedge hreset_n) begin : p_variable_wait
          if (!hreset_n) begin
            next_wait <= 0;
            remaining <= 0;
          end else if (remaining > 0) begin
            remaining <= remaining - 1;
          end else if (htrans[u][1]) begin
            remaining <= next_wait;
            next_wait <= next_wait == MEM_LATENCY ? 0 : next_wait + 1;
          end
        end
        assign hready[u] = remaining == 0;
      end else if (MEM_LATENCY > 0) begin : gen_wait_cycles  // Fixed peripheral latency.
        // Delay completion by the configured number of clock edges.
        always @(posedge hclk, negedge hreset_n) begin : p_wait_cycles
          if (!hreset_n) begin
            ack_latency[u] <= {MEM_LATENCY{1'b1}};
          end else if (hready[u]) begin
            if (htrans[u] == HTRANS_IDLE) begin
              ack_latency[u] <= {MEM_LATENCY{1'b1}};
            end else if (htrans[u] == HTRANS_NONSEQ) begin
              ack_latency[u] <= 'h0;
            end
          end else begin
            ack_latency[u] <= {ack_latency[u], 1'b1};
          end
        end
        assign hready[u] = ack_latency[u][MEM_LATENCY];
        // Keep the slave ready when the model inserts no wait cycles.
      end else begin : gen_zero_wait
        assign hready[u] = 1'b1;
      end

      assign hresp[u] = HRESP_OKAY;

      // Write Section

      // delay control signals
      always @(posedge hclk) begin : p_sample_control
        if (hready[u]) begin
          htrans_d[u] <= htrans[u];
          hwrite_d[u] <= hwrite[u];
          hsize_d[u]  <= hsize[u];
          hburst_d[u] <= hburst[u];
        end
      end

      // Commit enabled bytes at the active clock edge.
      always @(posedge hclk) begin : p_write_lanes
        if (hready[u] && htrans[u] != HTRANS_BUSY) begin
          waddr[u] <= haddr[u] & ({PLEN{1'b1}} << $clog2(XLEN / 8));

          case (hsize[u])
            HSIZE_BYTE: begin
              dbe[u] <= 1'h1 << haddr[u][$clog2(XLEN/8)-1:0];
            end
            HSIZE_HWORD: begin
              dbe[u] <= 2'h3 << haddr[u][$clog2(XLEN/8)-1:0];
            end
            HSIZE_WORD: begin
              dbe[u] <= 4'hf << haddr[u][$clog2(XLEN/8)-1:0];
            end
            HSIZE_DWORD: begin
              dbe[u] <= 8'hff << haddr[u][$clog2(XLEN/8)-1:0];
            end
          endcase
        end
      end

      // Keep the write request until the data phase can complete.
      always @(posedge hclk, negedge hreset_n) begin : p_write_pending
        if (!hreset_n) begin
          wreq[u] <= 1'b0;
        end else if (hready[u]) begin
          wreq[u] <= (htrans[u] != HTRANS_IDLE & htrans[u] != HTRANS_BUSY) & hwrite[u];
        end
      end

      // Update only the selected byte lanes on a completed write.
      always @(posedge hclk) begin : p_commit_write
        if (hreset_n && hready[u] && wreq[u]) begin
          for (integer m = 0; m < XLEN / 8; m = m + 1) begin
            if (dbe[u][m]) begin
              mem_array[word_index(waddr[u])][m*8+:8] = hwdata[u][m*8+:8];
            end
          end
        end
      end

      // Read Section
      assign iaddr[u] = haddr[u] & ({PLEN{1'b1}} << $clog2(XLEN / 8));

      always @(posedge hclk) begin : p_read_response
        if (hreset_n && hready[u] && (htrans[u] != HTRANS_IDLE) && (htrans[u] != HTRANS_BUSY) && !hwrite[u]) begin
          if (iaddr[u] == waddr[u] && wreq[u]) begin
            for (integer n = 0; n < XLEN / 8; n++) begin
              if (dbe[u][n]) begin
                hrdata[u][n*8+:8] <= hwdata[u][n*8+:8];
              end else begin
                hrdata[u][n*8+:8] <= mem_array[word_index(iaddr[u])][n*8+:8];
              end
            end
          end else begin
            hrdata[u] <= mem_array[word_index(iaddr[u])];
          end
        end
      end
    end
  endgenerate
endmodule
