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
//              UVM verification for BackBone                                 //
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

// Model dual-port BackBone Extended memory with configurable wait cycles for instruction and data accesses.
module pu_riscv_memory_model_bb #(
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
  parameter HEX_FILE = "test.hex",
  parameter MEM_FILE = "test.mem"
) (
  // Clock for the processor and memory links.
  input                        hclk,
  // Active-low reset for the bus interface.
  input                        hreset_n,
  input      [1:0]             req_valid,
  input      [1:0]             rsp_ready,
  input      [1:0][  PLEN-1:0] req_addr,
  output reg [1:0]             rsp_valid,
  input      [1:0]             req_write,
  input      [1:0][XLEN/8-1:0] req_strb,
  input      [1:0][  XLEN-1:0] req_wdata,
  output reg [1:0][  XLEN-1:0] rsp_rdata,
  output     [1:0]             req_ready,
  output reg [1:0]             rsp_error
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Each RAM word contains one byte per eight data bits.
  localparam integer WORD_BYTES = XLEN / 8;
`ifndef PU_RISCV_SPARSE_RAM
  // Bound the Icarus and XSim memory array to the simulated RAM window.
  localparam integer MEM_BYTES = 16 * 1024 * 1024;

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // Store full processor words indexed relative to the RAM base.
  logic [XLEN-1:0] mem_array[0:MEM_BYTES / WORD_BYTES - 1];
`else
  // Use physical addresses as keys for sparse simulation storage.
  logic [XLEN-1:0] mem_array[logic [PLEN-1:0]];
`endif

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

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // The program image survives reset. Each port cancels its pending response.
  // Read data and status remain stable until the initiator accepts them.
  for (genvar port = 0; port < 2; port++) begin : gen_bb_target
    integer wait_count;
    // Index the bytes enabled within the current data word.
    integer lane;
    // Track the request until the target returns a response.
    logic   pending;
    // Reject transfers that violate the memory model address checks.
    wire    invalid_access;
    assign invalid_access = (req_addr[port] % WORD_BYTES != 0) || (req_addr[port] < BASE) ||
      (req_addr[port] - BASE >= 32'h0100_0000) || (port == 0 && req_write[port]);
    assign req_ready[port] = hreset_n && !pending && !rsp_valid[port];

    // Apply the configured latency and commit each transfer once.
    always @(posedge hclk) begin : p_handle_request
      if (!hreset_n) begin
        pending         <= 1'b0;
        wait_count      <= 0;
        rsp_valid[port] <= 1'b0;
        rsp_error[port] <= 1'b0;
        rsp_rdata[port] <= '0;
      end else if (req_valid[port] && req_ready[port]) begin
        pending         <= MEM_LATENCY > 0;
        wait_count      <= MEM_LATENCY;
        rsp_valid[port] <= MEM_LATENCY == 0;
        rsp_error[port] <= invalid_access;
        rsp_rdata[port] <= '0;
        if (!invalid_access) begin
          if (req_write[port]) begin
            for (lane = 0; lane < WORD_BYTES; lane++) begin
              if (req_strb[port][lane]) begin
                mem_array[word_index(req_addr[port])][8*lane+:8] <= req_wdata[port][8*lane+:8];
              end
            end
          end else begin
            rsp_rdata[port] <= mem_array[word_index(req_addr[port])];
          end
        end
      end else if (pending) begin
        wait_count <= wait_count - 1;
        if (wait_count == 1) begin
          pending         <= 1'b0;
          rsp_valid[port] <= 1'b1;
        end
      end else if (rsp_valid[port] && rsp_ready[port]) begin
        rsp_valid[port] <= 1'b0;
      end
    end
  end
endmodule
