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
//              Task-based verification for AXI4                              //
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

// Model dual-port AXI4 memory with configurable wait cycles for instruction and data accesses.
module pu_riscv_memory_model_axi4 #(
  // Transaction identifier width in bits.
  parameter AXI_ID_WIDTH   = 10,
  parameter AXI_ADDR_WIDTH = 64,
  parameter AXI_DATA_WIDTH = 64,
  parameter AXI_STRB_WIDTH = AXI_DATA_WIDTH / 8,
  parameter AXI_USER_WIDTH = 10,

  // Address and data widths retained for compatibility.
  parameter AHB_ADDR_WIDTH = 64,
  parameter AHB_DATA_WIDTH = 64,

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
  // Active-low reset for the bus interface.
  input hreset_n,
  // Clock for the processor and memory links.
  input hclk,

  // AXI4 instruction
  input  wire [1:0][AXI_ID_WIDTH    -1:0] axi4_aw_id,
  input  wire [1:0][AXI_ADDR_WIDTH  -1:0] axi4_aw_addr,
  input  wire [1:0][                 7:0] axi4_aw_len,
  input  wire [1:0][                 2:0] axi4_aw_size,
  input  wire [1:0][                 1:0] axi4_aw_burst,
  input  wire [1:0]                       axi4_aw_lock,
  input  wire [1:0][                 3:0] axi4_aw_cache,
  input  wire [1:0][                 2:0] axi4_aw_prot,
  input  wire [1:0][                 3:0] axi4_aw_qos,
  input  wire [1:0][                 3:0] axi4_aw_region,
  input  wire [1:0][AXI_USER_WIDTH  -1:0] axi4_aw_user,
  input  wire [1:0]                       axi4_aw_valid,
  output reg  [1:0]                       axi4_aw_ready,

  input  wire [1:0][AXI_ID_WIDTH    -1:0] axi4_ar_id,      // AXI read address and request attributes.
  input  wire [1:0][AXI_ADDR_WIDTH  -1:0] axi4_ar_addr,
  input  wire [1:0][                 7:0] axi4_ar_len,
  input  wire [1:0][                 2:0] axi4_ar_size,
  input  wire [1:0][                 1:0] axi4_ar_burst,
  input  wire [1:0]                       axi4_ar_lock,
  input  wire [1:0][                 3:0] axi4_ar_cache,
  input  wire [1:0][                 2:0] axi4_ar_prot,
  input  wire [1:0][                 3:0] axi4_ar_qos,
  input  wire [1:0][                 3:0] axi4_ar_region,
  input  wire [1:0][AXI_USER_WIDTH  -1:0] axi4_ar_user,
  input  wire [1:0]                       axi4_ar_valid,
  output reg  [1:0]                       axi4_ar_ready,

  input  wire [1:0][AXI_DATA_WIDTH  -1:0] axi4_w_data,   // AXI write data and byte enables.
  input  wire [1:0][AXI_STRB_WIDTH  -1:0] axi4_w_strb,
  input  wire [1:0]                       axi4_w_last,
  input  wire [1:0][AXI_USER_WIDTH  -1:0] axi4_w_user,
  input  wire [1:0]                       axi4_w_valid,
  output reg  [1:0]                       axi4_w_ready,

  output reg  [1:0][AXI_ID_WIDTH    -1:0] axi4_r_id,     // AXI read responses and returned data.
  output reg  [1:0][AXI_DATA_WIDTH  -1:0] axi4_r_data,
  output reg  [1:0][                 1:0] axi4_r_resp,
  output reg  [1:0]                       axi4_r_last,
  output reg  [1:0][AXI_USER_WIDTH  -1:0] axi4_r_user,
  output reg  [1:0]                       axi4_r_valid,
  input  wire [1:0]                       axi4_r_ready,

  output reg  [1:0][AXI_ID_WIDTH    -1:0] axi4_b_id,     // AXI write responses.
  output reg  [1:0][                 1:0] axi4_b_resp,
  output reg  [1:0][AXI_USER_WIDTH  -1:0] axi4_b_user,
  output reg  [1:0]                       axi4_b_valid,
  input  wire [1:0]                       axi4_b_ready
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
    integer            fd;
    integer            m;
    logic   [   127:0] data;
    logic   [PLEN-1:0] addr;
    addr = BASE;
    fd   = $fopen(HEX_FILE, "r");
    if (fd == 0) begin
      $fatal(1, "Cannot open %s", HEX_FILE);
    end
    while ($fscanf(
      fd, "%32h", data
    ) == 1) begin
      // Processor word width in bits.
      for (m = 0; m < 128 / XLEN; m = m + 1) begin
        mem_array[word_index(addr)] = data[m*XLEN+:XLEN];
        addr                        = addr + WORD_BYTES;
      end
    end
    if (!$feof(fd)) begin
      $fatal(1, "Invalid elf2hex input in %s", HEX_FILE);
    end
    $fclose(fd);
  endtask

  task automatic read_mem;
    $readmemh(MEM_FILE, mem_array);
  endtask

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  // Model the two independent single-beat ports over shared RAM. A response
  // occupies its slot until accepted, even when the initiator stalls.
  for (genvar u = 0; u < 2; u = u + 1) begin : gen_memory_port
    logic                    have_address;
    // Record acceptance of the write payload independently of the address.
    logic                    have_data;
    logic   [      PLEN-1:0] write_addr;  // Retain the destination address of the pending write.
    logic   [      XLEN-1:0] write_data;  // Retain the data until the write completes.
    logic   [WORD_BYTES-1:0] write_mask;  // Select the bytes enabled by the pending write.
    integer                  read_delay;  // Delay read completion by the configured number of cycles.
    integer                  write_delay;  // Delay write completion by the configured number of cycles.

    assign axi4_aw_ready[u] = hreset_n && !have_address && !axi4_b_valid[u] && write_delay == 0;
    assign axi4_w_ready[u]  = hreset_n && !have_data && !axi4_b_valid[u] && write_delay == 0;
    assign axi4_ar_ready[u] = hreset_n && !axi4_r_valid[u] && read_delay == 0;
    assign axi4_b_resp[u]   = 2'b00;
    assign axi4_b_user[u]   = '0;
    assign axi4_r_resp[u]   = 2'b00;
    assign axi4_r_user[u]   = '0;
    assign axi4_r_last[u]   = 1'b1;

    // Hold the read response until the processor accepts it.
    always @(posedge hclk or negedge hreset_n) begin : p_read_channel
      if (!hreset_n) begin
        read_delay      <= 0;
        axi4_r_valid[u] <= 1'b0;
        axi4_r_id[u]    <= '0;
        axi4_r_data[u]  <= '0;
      end else if (axi4_ar_valid[u] && axi4_ar_ready[u]) begin
        if (axi4_ar_len[u] !== 0 || axi4_ar_size[u] > $clog2(WORD_BYTES)) begin
          $fatal(1, "Invalid single-beat AXI read");
        end
        axi4_r_id[u]    <= axi4_ar_id[u];
        axi4_r_data[u]  <= mem_array[word_index(axi4_ar_addr[u])];
        read_delay      <= MEM_LATENCY;
        axi4_r_valid[u] <= MEM_LATENCY == 0;
      end else if (read_delay > 0) begin
        read_delay      <= read_delay - 1;
        axi4_r_valid[u] <= read_delay == 1;
      end else if (axi4_r_ready[u]) begin
        axi4_r_valid[u] <= 1'b0;
      end
    end

    // Capture address and data independently before committing a write.
    always @(posedge hclk or negedge hreset_n) begin : p_write_channel
      if (!hreset_n) begin
        have_address    <= 1'b0;
        have_data       <= 1'b0;
        write_delay     <= 0;
        axi4_b_valid[u] <= 1'b0;
        axi4_b_id[u]    <= '0;
      end else begin
        if (axi4_aw_valid[u] && axi4_aw_ready[u]) begin
          if (axi4_aw_len[u] !== 0 || axi4_aw_size[u] > $clog2(WORD_BYTES)) begin
            $fatal(1, "Invalid single-beat AXI write");
          end
          have_address <= 1'b1;
          write_addr   <= axi4_aw_addr[u];
          axi4_b_id[u] <= axi4_aw_id[u];
        end
        if (axi4_w_valid[u] && axi4_w_ready[u]) begin
          if (axi4_w_last[u] !== 1'b1) begin
            $fatal(1, "Missing AXI WLAST");
          end
          have_data  <= 1'b1;
          write_data <= axi4_w_data[u];
          write_mask <= axi4_w_strb[u];
        end
        if (have_address && have_data) begin
          for (int lane = 0; lane < WORD_BYTES; lane = lane + 1) begin
            if (write_mask[lane]) begin
              mem_array[word_index(write_addr)][lane*8+:8] <= write_data[lane*8+:8];
            end
          end
          have_address    <= 1'b0;
          have_data       <= 1'b0;
          write_delay     <= MEM_LATENCY;
          axi4_b_valid[u] <= MEM_LATENCY == 0;
        end else if (write_delay > 0) begin
          write_delay     <= write_delay - 1;
          axi4_b_valid[u] <= write_delay == 1;
        end else if (axi4_b_ready[u]) begin
          axi4_b_valid[u] <= 1'b0;
        end
      end
    end
  end
endmodule
