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
//              Class-based verification for TileLink                         //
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

// Model dual-port TileLink UL memory with configurable wait cycles for instruction and data accesses.
module pu_riscv_memory_model_tl #(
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
  parameter HEX_FILE     = "test.hex",
  parameter MEM_FILE     = "test.mem",
  // Transaction identifier width in bits.
  parameter AXI_ID_WIDTH = 10
) (
  // Clock for the processor and memory links.
  input hclk,
  // Active-low reset for the bus interface.
  input hreset_n,

  input  wire [1:0]                   tl_a_valid,    // TileLink request channel.
  output wire [1:0]                   tl_a_ready,
  input  wire [1:0][             2:0] tl_a_opcode,
  input  wire [1:0][             2:0] tl_a_param,
  input  wire [1:0][             2:0] tl_a_size,
  input  wire [1:0][AXI_ID_WIDTH-1:0] tl_a_source,
  input  wire [1:0][        PLEN-1:0] tl_a_address,
  input  wire [1:0][      XLEN/8-1:0] tl_a_mask,
  input  wire [1:0][        XLEN-1:0] tl_a_data,
  input  wire [1:0]                   tl_a_corrupt,
  output wire [1:0]                   tl_d_valid,    // TileLink response channel.
  input  wire [1:0]                   tl_d_ready,
  output wire [1:0][             2:0] tl_d_opcode,
  output wire [1:0][             1:0] tl_d_param,
  output wire [1:0][             2:0] tl_d_size,
  output wire [1:0][AXI_ID_WIDTH-1:0] tl_d_source,
  output wire [1:0]                   tl_d_sink,
  output wire [1:0]                   tl_d_denied,
  output wire [1:0][        XLEN-1:0] tl_d_data,
  output wire [1:0]                   tl_d_corrupt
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
  // Unpack each 128-bit input row into processor words.
  task automatic read_elf2hex;
    // Track the image position while unpacking each line into words.
    integer            i;
    integer            fd;
    logic   [PLEN-1:0] addr;
    logic   [   127:0] line;
    addr = BASE;
    fd   = $fopen(HEX_FILE, "r");
    if (fd == 0) begin
      $fatal(1, "Cannot open %s", HEX_FILE);
    end
    while ($fscanf(
      fd, "%32h", line
    ) == 1) begin
      // Processor word width in bits.
      for (i = 0; i < 128 / XLEN; i = i + 1) begin
        mem_array[word_index(addr)] = line[i*XLEN+:XLEN];
        addr                        = addr + WORD_BYTES;
      end
    end
    if (!$feof(fd)) begin
      $fatal(1, "Malformed ELF hex in %s", HEX_FILE);
    end
    $fclose(fd);
  endtask

  task automatic read_mem;
    $readmemh(MEM_FILE, mem_array);
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Each CPU link has a private response slot and shares the same RAM.
  // Concurrent reads see the word before any writes on the same edge.
  for (genvar p = 0; p < 2; p = p + 1) begin : gen_link
    logic pending;
    integer delay_count;  // Count outstanding wait cycles in the memory model.
    logic [2:0] size;
    logic [AXI_ID_WIDTH-1:0] source;
    logic [XLEN-1:0] data;
    logic denied;
    logic reading;
    // Address presented on this TileLink request channel.
    wire [PLEN-1:0] addr = tl_a_address[p];
    // Convert the logarithmic request size to a byte count.
    wire [PLEN-1:0] bytes = PLEN'(1) << tl_a_size[p];
    // Byte enables associated with this transfer.
    wire [WORD_BYTES-1:0] lanes = ~({WORD_BYTES{1'b1}} << bytes) << (addr % WORD_BYTES);
    wire is_read = tl_a_opcode[p] == 3'd4;  // Select the read response for this transfer.
    wire is_partial = tl_a_opcode[p] == 3'd1;  // Distinguish a masked write from a full-word write.
    wire legal;
    assign
      legal = (is_read || is_partial || tl_a_opcode[p] == 3'd0) && !tl_a_corrupt[p] && tl_a_param[p] == 0 && bytes <=
      WORD_BYTES && (addr & (bytes - 1'b1)) == 0 && (is_partial ? (tl_a_mask[p] & ~lanes) == 0 : tl_a_mask[p] == lanes);

    assign tl_a_ready[p]   = hreset_n && !pending;
    assign tl_d_valid[p]   = pending && delay_count == 0;
    assign tl_d_opcode[p]  = reading ? 3'd1 : 3'd0;
    assign tl_d_param[p]   = '0;
    assign tl_d_size[p]    = size;
    assign tl_d_source[p]  = source;
    assign tl_d_sink[p]    = 1'b0;
    assign tl_d_denied[p]  = denied;
    assign tl_d_corrupt[p] = denied && reading;
    assign tl_d_data[p]    = data;

    // Track the TileLink response until the initiator accepts it.
    always @(posedge hclk or negedge hreset_n) begin : p_respond
      if (!hreset_n) begin
        pending     <= 1'b0;
        delay_count <= 0;
        denied      <= 1'b0;
        reading     <= 1'b0;
        source      <= '0;
        size        <= '0;
        data        <= '0;
      end else if (tl_a_valid[p] && tl_a_ready[p]) begin
        pending     <= 1'b1;
        delay_count <= MEM_LATENCY;
        source      <= tl_a_source[p];
        size        <= tl_a_size[p];
        reading     <= is_read;
        denied      <= !legal;
        if (legal && is_read) begin
          data <= mem_array[word_index(addr)];
        end else begin
          data <= '0;
        end
        if (legal && !is_read) begin
          for (integer lane = 0; lane < WORD_BYTES; lane = lane + 1) begin
            if (tl_a_mask[p][lane]) begin
              mem_array[word_index(addr)][8*lane+:8] <= tl_a_data[p][8*lane+:8];
            end
          end
        end
      end else if (delay_count > 0) begin
        delay_count <= delay_count - 1;
      end else if (tl_d_valid[p] && tl_d_ready[p]) begin
        pending <= 1'b0;
      end
    end
  end
endmodule
