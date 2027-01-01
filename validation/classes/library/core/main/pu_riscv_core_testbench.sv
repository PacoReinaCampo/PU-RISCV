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
//              Core testbench                                                //
//              Class-based verification                                      //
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

// Run the bare processor against its native instruction and data ports.
module pu_riscv_core_testbench #(
  // Processor word width, physical address width and pipeline configuration.
  parameter integer        XLEN         = 32,
  parameter integer        PLEN         = XLEN,
  parameter integer        MULT_LATENCY = 1,
  // Number of additional response wait cycles and Intel HEX program.
  parameter integer        MEM_LATENCY  = 1,
  parameter                HEX_FILE     = "test.hex",
  // Software reports completion through the address of its linked tohost symbol.
  parameter         [31:0] TOHOST       = 32'h8000_1000,
  // Directed precision profile. Zero preserves ordinary software execution.
  parameter integer        P1_CHECK     = 0
);
  // ModelSim maps integer generics to std_logic by enumeration position.
  // Positions two and three represent the driving values zero and one.
`ifdef PU_RISCV_MSIM_VHDL
  // Enumeration position of '0' in VHDL std_logic.
  localparam integer LOGIC_ZERO = 2;
`else
  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////
  // Binary zero for a directly mapped logic generic.
  localparam integer LOGIC_ZERO = 0;
`endif

  // Program images use a 16 MiB window with little-endian lanes.
  localparam integer WORD_BYTES = XLEN / 8;
  localparam integer MEM_BYTES = 16 * 1024 * 1024;
  localparam [XLEN-1:0] BASE = 32'h8000_0000;
  localparam [XLEN-1:0] UART_TX = TOHOST + 128;
  // The VHDL decoder has a 64-bit instruction port and four halfword enables.
`ifdef PU_RISCV_VHDL
  // Return four halfwords with independent validity bits.
  localparam integer FETCH_BITS = 64;
`else
  // Use one instruction per response for the Verilog fetch interface.
  localparam integer FETCH_BITS = 32;
`endif

  //////////////////////////////////////////////////////////////////////////////
  // Signals
  //////////////////////////////////////////////////////////////////////////////
  // The fetch and load/store paths share this word array.
  logic [XLEN-1:0] mem_array[0:MEM_BYTES / WORD_BYTES - 1];

  // Fetch backpressure and the returned instruction parcel.
  logic                     clk;
  logic                     rst_n;
  // Instruction address and flow control from the core.
  wire  [         XLEN-1:0] next_pc;
  wire                      stall;
  wire                      flush;
  // Return one instruction with its byte-valid mask and program counter.
  logic [   FETCH_BITS-1:0] parcel;
  logic [FETCH_BITS/16-1:0] parcel_valid;
  logic [         XLEN-1:0] parcel_pc;

  // Native load/store request and delayed response.
  wire             data_req;
  wire             data_we;
  wire  [     2:0] data_size;
  wire  [XLEN-1:0] data_addr;
  wire  [XLEN-1:0] data_write;
  // Memory response and alignment status.
  logic [XLEN-1:0] data_read;
  logic            data_ack;
  logic            data_error;
  logic            data_misaligned;

  // Keep the accepted transactions in program order during memory waits.
  logic [MEM_LATENCY:0] pending;
  logic [     XLEN-1:0] addresses[0:MEM_LATENCY];
  logic [     XLEN-1:0] payloads [0:MEM_LATENCY];
  logic [          2:0] sizes    [0:MEM_LATENCY];
  logic [MEM_LATENCY:0] writes;

  // Drive a single NMI while a request is outstanding. A twelve-cycle
  // execution wait excludes the short conversions preceding FDIV.D.
  logic         p1_nmi;
  logic         p1_fired;
  integer       p1_fp_wait;
  integer       p1_handlers;
  integer       p1_resumes;
  integer       p1_tvals;
  integer       p1_transfers;
  integer       p1_results;
  integer       p1_complete;
  // Count every native transfer, including the injected load fault.
  integer       p1_load_requests;
  integer       p1_first_load;
  integer       p1_load_span;
  integer       p1_load_errors;
  logic   [9:0] p1_load_events;

  // Coverage and termination status for the current reset epoch.
  integer        cycles;
  integer        retired;
  integer        reads;
  integer        stores;
  logic   [31:0] status;
  logic   [ 1:0] host_drain;
  logic          p1_reported;
  wire           host_done = host_drain[1];  // Qualify host completion after the final pipeline drain.

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Check addressability before indexing the shared instruction/data memory.
  function automatic integer word_index(input logic [XLEN-1:0] addr);  // Byte address within the program image.
    if (^addr === 1'bx || addr < BASE || addr - BASE >= MEM_BYTES) begin
      $fatal(1, "Core access outside RAM at %h", addr);
    end
    word_index = (addr - BASE) / WORD_BYTES;
  endfunction

  // Consume digits explicitly because simulators differ on scanf field widths.
  function automatic logic [3:0] read_hex_digit(input integer file_id);  // Open Intel HEX input stream.
    // Keep the end-of-file code distinct from byte values.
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
  function automatic logic [7:0] read_hex_byte(input integer file_id);  // Open Intel HEX input stream.
    // Hold the first nibble while reading the second digit.
    logic [3:0] high_digit;
    high_digit    = read_hex_digit(file_id);
    read_hex_byte = {high_digit, read_hex_digit(file_id)};
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Tasks
  //////////////////////////////////////////////////////////////////////////////
  // Intel HEX data is little endian within each RISC-V word.
  task automatic read_ihex;
    // Stream handle for the Intel HEX program image.
    integer            fd;
    // Index the data bytes in the current record.
    integer            idx;
    // Check for the colon that starts each Intel HEX record.
    integer            marker;
    // Number of data bytes in the record.
    logic   [     7:0] count;
    // Record offset relative to the selected address base.
    logic   [    15:0] offset;
    // Select the data, address extension or end-of-file operation.
    logic   [     7:0] kind;
    // Hold one byte decoded from two hexadecimal digits.
    logic   [     7:0] octet;
    // Accumulate the record sum modulo 256.
    logic   [     7:0] checksum;
    logic   [     7:0] payload  [0:254];  // Buffer the current Intel HEX record before checking its checksum.
    logic   [XLEN-1:0] upper;
    logic   [XLEN-1:0] addr;
    // Sparse Intel HEX images omit .bss and bytes between records. Initialize
    // all lanes before loading so a speculative fetch beyond the last record
    // or a page-table read sees the same zero-filled RAM as the VHDL model.
    for (idx = 0; idx < MEM_BYTES / WORD_BYTES; idx = idx + 1) begin
      mem_array[idx] = '0;
    end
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

  // Sample the translation root and privilege, never the translated fetch address.
  wire  [63:0] mon_vm_satp;
  wire  [ 1:0] mon_vm_prv;
  wire         mon_vm_ex_stall;
  wire         mon_vm_wb_stall;
  // Track the privilege and translation context across pipeline stalls.
  logic [65:0] ex_vm;
  logic [65:0] mem_vm;
  logic [65:0] wb_vm;

`ifdef PU_RISCV_VHDL
  // Vivado exposes these observations as ports on a temporary mixed-language wrapper.
  // ModelSim can sample the same signals directly through the VHDL hierarchy.
  wire [31:0] mon_fetch_word;
  wire [ 1:0] mon_fetch_valid;
  wire        mon_fetch_is_word;
  wire        mon_wb_valid;
  wire [63:0] mon_wb_pc;
  wire [31:0] mon_wb_instr;

`ifndef PU_RISCV_XSIM_TAPS
  assign mon_vm_satp       = 64'(u_dut.vm_context_o[XLEN+4:5]);
  assign mon_vm_prv        = u_dut.st_prv_sgn;
  assign mon_vm_ex_stall   = u_dut.ex_stall;
  assign mon_vm_wb_stall   = u_dut.wb_stall;
  assign mon_fetch_word    = u_dut.u_if_unit.active_parcel[31:0];
  assign mon_fetch_valid   = u_dut.u_if_unit.parcel_sr_valid[1:0];
  assign mon_fetch_is_word = u_dut.u_if_unit.is_32bit_instruction;
  assign mon_wb_valid      = !u_dut.wb_bubble && !u_dut.wb_stall && !(|u_dut.wb_exception);
  assign mon_wb_pc         = u_dut.wb_pc;
  assign mon_wb_instr      = u_dut.wb_instr[31:0];
`endif
`else
  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign mon_vm_satp     = 64'(u_dut.vm_context_o[XLEN+4:5]);
  assign mon_vm_prv      = u_dut.st_prv;
  assign mon_vm_ex_stall = u_dut.ex_stall;
  assign mon_vm_wb_stall = u_dut.wb_stall;
`endif

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Only directed precision tests can drive the NMI input.
  pu_riscv_core #(
    .XLEN         (XLEN),
    .PLEN         (PLEN),
`ifdef PU_RISCV_VHDL
    .PC_INIT      (64'(BASE)),
    .MTVEC_DEFAULT(64'(BASE) + 64'd4),
`else
    .PC_INIT      (BASE),
    .MTVEC_DEFAULT(BASE + 4),
`endif
    .IS_RV32E     (LOGIC_ZERO + 0),
    .PARCEL_SIZE  (FETCH_BITS),
    .MULT_LATENCY (MULT_LATENCY)
  ) u_dut (
`ifdef PU_RISCV_XSIM_TAPS
    .mon_vm_satp         (mon_vm_satp),
    .mon_vm_prv          (mon_vm_prv),
    .mon_vm_ex_stall     (mon_vm_ex_stall),
    .mon_vm_wb_stall     (mon_vm_wb_stall),
    .mon_fetch_word      (mon_fetch_word),
    .mon_fetch_valid     (mon_fetch_valid),
    .mon_fetch_is_word   (mon_fetch_is_word),
    .mon_wb_valid        (mon_wb_valid),
    .mon_wb_pc           (mon_wb_pc),
    .mon_wb_instr        (mon_wb_instr),
`endif
    .rstn                (rst_n),
    .clk                 (clk),
    .if_stall_nxt_pc     (!parcel_valid[0]),
    .if_nxt_pc           (next_pc),
    .if_stall            (stall),
    .if_flush            (flush),
    .if_parcel           (parcel),
    .if_parcel_pc        (parcel_pc),
    .if_parcel_error     (1'b0),
    .if_parcel_valid     (parcel_valid),
    .if_parcel_misaligned(1'b0),
    .if_parcel_page_fault(1'b0),
    .dmem_adr            (data_addr),
    .dmem_d              (data_write),
    .dmem_q              (data_read),
    .dmem_we             (data_we),
    .dmem_size           (data_size),
    .dmem_req            (data_req),
    .dmem_ack            (data_ack),
    .dmem_err            (data_error),
    .dmem_misaligned     (data_misaligned),
    .dmem_page_fault     (1'b0),
    .st_prv              (),
    .st_pmpcfg           (),
    .st_pmpaddr          (),
    .bu_cacheflush       (),
    .ext_nmi             (p1_nmi),
    .ext_tint            (1'b0),
    .ext_sint            (1'b0),
    .ext_int             (4'b0),
    .dbg_stall           (1'b0),
    .dbg_strb            (1'b0),
    .dbg_we              (1'b0),
    .dbg_addr            ({PLEN{1'b0}}),
    .dbg_dati            ({XLEN{1'b0}}),
    .dbg_dato            (),
    .dbg_ack             (),
    .dbg_bp              ()
  );

  // Present a parcel only after the previous pipeline edge has settled.
  task automatic fetch_instruction;
    parcel_valid = '0;
    if (rst_n && !stall && !flush) begin
      parcel_pc = next_pc;
      // Assemble all valid bytes even when a parcel crosses a memory word.
      for (int lane = 0; lane < FETCH_BITS / 8; lane++) begin
        parcel[lane*8+:8] = mem_array[word_index(next_pc+lane)][8*((next_pc+lane)%WORD_BYTES)+:8];
      end
      parcel_valid = '1;
    end
  endtask

  // Store data is already shifted to the selected byte lanes by the LSU.
  task automatic service_data(input logic [XLEN-1:0] addr,  // Byte address captured when the request was accepted.
                              input logic [2:0] size,  // Base-two logarithm of the transfer size in bytes.
                              input logic write_enable,  // Store when asserted, otherwise return the selected word.
                              input logic [XLEN-1:0] value);  // Store payload aligned to the addressed byte lanes.
    // Convert the byte address into a word index and lane range.
    integer index;
    integer width;
    integer offset;
    integer lane;
    index  = word_index(addr);
    width  = 1 << size;
    offset = addr % WORD_BYTES;
    if (^size === 1'bx || width > WORD_BYTES || (write_enable !== 1'b0 && write_enable !== 1'b1)) begin
      $fatal(1, "Invalid native request at %h", addr);
    end
    // One directed read returns an access fault instead of an acknowledgement.
    if (P1_CHECK == 3 && !write_enable && addr == BASE + 'h810) begin
      data_error <= 1'b1;
    end else if (offset % width != 0) begin
      data_misaligned <= 1'b1;
    end else begin
      data_ack <= 1'b1;
      if (write_enable) begin
        for (lane = offset; lane < offset + width; lane = lane + 1) begin
          mem_array[index][8*lane+:8] <= value[8*lane+:8];
        end
        stores <= stores + 1;
        if (addr == UART_TX) begin
          $write("%c", value[7:0]);
        end
        if (addr == TOHOST && width >= 4) begin
          if (value[31:0] !== 32'd1 || retired == 0 || status !== 0) begin
            $fatal(1, "* FAILED: core tohost %h after %0d retirements", value, retired);
          end
          status <= value[31:0];
        end
      end else begin
        data_read <= mem_array[index];
        reads     <= reads + 1;
      end
    end
  endtask

  // Capture native requests once and emit exactly one response after the delay.
  always @(posedge clk) begin : p_data_memory
    // Advance the pending transactions in memory response order.
    integer step;
    data_ack        <= 1'b0;
    data_error      <= 1'b0;
    data_misaligned <= 1'b0;
    if (!rst_n) begin
      pending <= '0;
      reads   <= 0;
      stores  <= 0;
      status  <= '0;
    end else begin
      pending[0]   <= data_req;
      addresses[0] <= data_addr;
      writes[0]    <= data_we;
      sizes[0]     <= data_size;
      payloads[0]  <= data_write;
      for (step = 1; step <= MEM_LATENCY; step = step + 1) begin
        pending[step]   <= pending[step-1];
        addresses[step] <= addresses[step-1];
        writes[step]    <= writes[step-1];
        sizes[step]     <= sizes[step-1];
        payloads[step]  <= payloads[step-1];
      end
      if (pending[MEM_LATENCY]) begin
        service_data(addresses[MEM_LATENCY], sizes[MEM_LATENCY], writes[MEM_LATENCY], payloads[MEM_LATENCY]);
      end
    end
  end

`ifdef PU_RISCV_VHDL
  // Sample settled predecode state only after two valid instruction halfwords.
  // RV32 and RV64 base instructions end in 11 and have bits 4 through 2 below 111.

  always @(negedge clk) begin : p_check_fetch_width
    if (rst_n && mon_fetch_valid === 2'b11) begin
      if ((^mon_fetch_word) === 1'bx) begin
        $fatal(1, "* FAILED: unknown instruction in a valid parcel %h", mon_fetch_word);
      end
      if (mon_fetch_word[1:0] == 2'b11 && mon_fetch_word[4:2] != 3'b111 && mon_fetch_is_word !== 1'b1) begin
        $fatal(1, "* FAILED: predecode rejected 32-bit instruction %h", mon_fetch_word);
      end
    end
  end
`endif

  // Observe retirement directly at the core boundary.
`ifdef PU_RISCV_VHDL
  // Use the VHDL observation point for retired instructions.
  wire retiring = mon_wb_valid;
`else
  // Reject stalled, speculative bubbles and exceptions at writeback.
  wire retiring = !u_dut.wb_bubble && !u_dut.wb_stall && !(|u_dut.wb_exception);
`endif

  // Drive one NMI on the falling edge while the targeted load or floating-point operation is pending.
  always @(negedge clk) begin : p_inject_nmi
    p1_nmi = 1'b0;
    if (rst_n && !p1_fired) begin
      if (P1_CHECK == 1 && pending[0] && !writes[0] && addresses[0] == BASE + 'h800) begin
        p1_nmi = 1'b1;
      end
      if (P1_CHECK == 2 && p1_fp_wait == 12) begin
        p1_nmi = 1'b1;
      end
    end
  end

  // Require the architectural destination and result at the same WB edge.
  // The restricted mixed-language wrapper checks data in software instead.
  task automatic check_writeback(input logic [4:0] destination,  // Architectural register index.
                                 input logic [XLEN-1:0] value);  // Independently calculated register value.
`ifndef PU_RISCV_XSIM_TAPS
    if (u_dut.wb_we !== 1'b1 || u_dut.wb_dst !== destination || u_dut.wb_r !== value) begin
      $fatal(1, "* FAILED: WB expected x%0d=%h observed x%0d=%h we=%b", destination, value, u_dut.wb_dst, u_dut.wb_r,
             u_dut.wb_we);
    end
`endif
  endtask

  // A single accepted request is one memory effect, regardless of wait cycles.
  task automatic check_native_request(input integer ordinal);  // Zero-based transfer index.
    // Select the addressed 32-bit lane on either bus width.
    logic [31:0] payload;
    payload = data_write >> (8 * (data_addr % WORD_BYTES));
    if (data_size !== 3'd2) begin
      $fatal(1, "* FAILED: unexpected transfer width");
    end
    case (ordinal)
      0: begin
        if (data_we !== 1'b0 || data_addr !== BASE + 'h800) begin
          $fatal(1, "* FAILED: missing source load");
        end
      end
      1: begin
        if (data_we !== 1'b1 || data_addr !== BASE + 'h804 || payload !== 43) begin
          $fatal(1, "* FAILED: incorrect dependent store");
        end
      end
      2: begin
        if (data_we !== 1'b1 || data_addr !== TOHOST || payload !== 1) begin
          $fatal(1, "* FAILED: unexpected host write");
        end
      end
      default: begin
        $fatal(1, "* FAILED: duplicate request after completion");
      end
    endcase
  endtask

  // Check register results, handler entry and return without using the
  // pipeline's internal pending-interrupt or exception arbitration state.
  task automatic check_precise_pc(input logic [XLEN-1:0] pc);  // Accepted WB address.
    if (pc == BASE + (P1_CHECK == 1 ? 'h38 : 'h50)) begin
      if (!p1_fired || p1_handlers != 0) begin
        $fatal(1, "* FAILED: missing or replayed interrupted operation");
      end
      if (P1_CHECK == 1) begin
        check_writeback(5, 19);
      end
      p1_complete <= p1_complete + 1;
    end
    if (pc == BASE + 'h200) begin
      if (!p1_fired || p1_complete != 1) begin
        $fatal(1, "* FAILED: interrupt before interrupted operation drained");
      end
      p1_handlers <= p1_handlers + 1;
    end
    if (pc == BASE + 'h214) begin
      check_writeback(17, BASE + (P1_CHECK == 1 ? 'h3c : 'h54));
    end
    if (pc == BASE + (P1_CHECK == 1 ? 'h3c : 'h54)) begin
      if (p1_handlers != 1) begin
        $fatal(1, "* FAILED: resumed before the NMI handler");
      end
      check_writeback(P1_CHECK == 1 ? 6 : 5, P1_CHECK == 1 ? 42 : 19);
      p1_resumes <= p1_resumes + 1;
    end
    if (pc == BASE + (P1_CHECK == 1 ? 'h40 : 'h5c)) begin
      check_writeback(6, 43);
      p1_results <= p1_results + 1;
    end
    if (pc == BASE + 'h310) begin
      check_writeback(15, BASE + (P1_CHECK == 1 ? 'h58 : 'h74));
    end
    if (pc == BASE + 'h320) begin
      // The scalar front end does not retain the unexpanded parcel.
      check_writeback(12, 0);
      p1_tvals <= p1_tvals + 1;
    end
  endtask

  always @(posedge clk) begin : p_precise_nmi
    if (!rst_n) begin
      p1_fired     <= 1'b0;
      p1_fp_wait   <= 0;
      p1_handlers  <= 0;
      p1_resumes   <= 0;
      p1_results   <= 0;
      p1_complete  <= 0;
      p1_tvals     <= 0;
      p1_transfers <= 0;
    end else if (P1_CHECK != 0 && P1_CHECK != 3) begin
      if (cycles > 4000 || (P1_CHECK != 1 && P1_CHECK != 2)) begin
        $fatal(1, "* FAILED: directed NMI timeout or mode");
      end
      p1_fp_wait <= mon_vm_ex_stall && !mon_vm_wb_stall ? p1_fp_wait + 1 : 0;
      if (p1_nmi) begin
        if (p1_fired || (P1_CHECK == 1 && (data_ack !== 1'b0 || pending[0] !== 1'b1)) ||
            (P1_CHECK == 2 && mon_vm_ex_stall !== 1'b1)) begin
          $fatal(1, "* FAILED: interrupt outside the busy interval");
        end
`ifndef PU_RISCV_XSIM_TAPS
        if (P1_CHECK == 2 && u_dut.u_execution_unit.fp_busy !== 1'b1) begin
          $fatal(1, "* FAILED: PFPU idle during NMI");
        end
`endif
        p1_fired <= 1'b1;
      end
      if (data_req) begin
        check_native_request(p1_transfers + (P1_CHECK == 2 ? 1 : 0));
        p1_transfers <= p1_transfers + 1;
      end
      if (retiring) begin
`ifdef PU_RISCV_VHDL
        check_precise_pc(mon_wb_pc[XLEN-1:0]);
`else
        check_precise_pc(u_dut.wb_pc);
`endif
      end
    end
  end

  // Drain before observers see host completion at the next rising edge.
  always @(negedge clk) begin : p_report_nmi
    if (rst_n && host_done && !p1_reported && P1_CHECK != 0 && P1_CHECK != 3) begin
      if (!p1_fired || p1_complete != 1 || p1_handlers != 1 || p1_resumes != 1 || p1_results != 1 || p1_tvals != 1 ||
          p1_transfers != (P1_CHECK == 1 ? 3 : 2) || pending !== '0 || data_req !== 1'b0) begin
        $fatal(1, "* FAILED: incomplete precise interrupt sequence");
      end
      if (P1_CHECK == 1) begin
        $display("P1 CHECK 5_lsu nmi=1 resume=1 mtval=0 transfers=%0d cycles=%0d", p1_transfers, cycles);
      end else begin
        $display("P1 CHECK 5_fp nmi=1 resume=1 mtval=0 transfers=%0d cycles=%0d", p1_transfers, cycles);
      end
    end
  end

  // Track loads to x0, two consecutive loads, a store-to-load dependency
  // and a load whose value supplies the base of another request.
  task automatic check_load_transfer;
    // The request ordinal selects the next reference address.
    logic [XLEN-1:0] expected;
    // Select the addressed 32-bit lane on either bus width.
    logic [    31:0] payload;
    expected = BASE;
    payload  = data_write >> (8 * (data_addr % WORD_BYTES));
    case (p1_load_requests)
      0, 1: begin
        expected = BASE + 'h800;
      end
      2, 6: begin
        expected = BASE + 'h804;
      end
      3, 4: begin
        expected = BASE + 'h808;
      end
      5: begin
        expected = BASE + 'h818;
      end
      7: begin
        expected = BASE + 'h810;
      end
      8: begin
        expected = TOHOST;
      end
      default: begin
        $fatal(1, "* FAILED: extra request after the fault");
      end
    endcase
    if (data_size !== 3'd2 || data_addr !== expected || data_we !== (p1_load_requests == 3 || p1_load_requests == 8) ||
        (p1_load_requests == 3 && payload !== 42) || (p1_load_requests == 8 && payload !== 1)) begin
      $fatal(1, "* FAILED: load sequence index %0d expected %h observed %h write=%b payload=%h", p1_load_requests,
             expected, data_addr, data_we, payload);
    end
    if (p1_load_requests == 0) begin
      p1_first_load <= cycles;
    end
    if (p1_load_requests == 2) begin
      p1_load_span <= cycles - p1_first_load;
    end
    p1_load_requests <= p1_load_requests + 1;
  endtask

  // The register file accepts a pulse on the first stalled edge. The WB PC
  // can remain visible until the next transfer finishes, so count writes
  // independently of the observer's unstalled retirement qualifier.
  task automatic check_load_value(input integer index,  // Unique write in the directed sequence.
                                  input logic [4:0] rd,  // Architectural destination.
                                  input logic [XLEN-1:0] value);  // Expected write data.
    if (p1_load_events[index] !== 1'b0) begin
      $fatal(1, "* FAILED: repeated write at load event %0d", index);
    end
    check_writeback(rd, value);
    p1_load_events[index] <= 1'b1;
  endtask

  task automatic check_load_pc(input logic [XLEN-1:0] pc,  // Stable WB address.
                               input logic writing);  // Real register file enable.
    if ((retiring || writing) && pc >= BASE + 'h5c && pc <= BASE + 'h68) begin
      $fatal(1, "* FAILED: cancelled instruction visible at %h", pc);
    end
    if (writing) begin
      case (pc - BASE)
        'h34: begin
          check_load_value(0, 5, 19);
        end
        'h38: begin
          check_load_value(1, 6, 23);
        end
        'h3c: begin
          check_load_value(2, 7, 42);
        end
        'h44: begin
          check_load_value(3, 28, 42);
        end
        'h48: begin
          check_load_value(4, 29, BASE + 'h800);
        end
        'h4c: begin
          check_load_value(5, 30, 23);
        end
        'h50: begin
          check_load_value(6, 31, 65);
        end
        'h304: begin
          check_load_value(7, 11, 5);
        end
        'h310: begin
          check_load_value(8, 11, BASE + 'h5c);
        end
        'h320: begin
          check_load_value(9, 12, BASE + 'h810);
        end
        default: begin
          // The general retirement checker covers all other instructions.
        end
      endcase
    end
  endtask

  always @(posedge clk) begin : p_precise_load
    if (!rst_n) begin
      p1_load_requests <= 0;
      p1_first_load    <= 0;
      p1_load_span     <= 0;
      p1_load_errors   <= 0;
      p1_load_events   <= '0;
    end else if (P1_CHECK == 3) begin
      if (cycles > 4000) begin
        $fatal(1, "* FAILED: directed load timeout");
      end
      if (data_req) begin
        check_load_transfer();
      end
      if (data_error) begin
        if (data_ack !== 1'b0 || p1_load_requests != 8) begin
          $fatal(1, "* FAILED: load error timing");
        end
        p1_load_errors <= p1_load_errors + 1;
      end
`ifdef PU_RISCV_XSIM_TAPS
      // Only architectural retirements are exposed on this wrapper.
      check_load_pc(mon_wb_pc[XLEN-1:0], retiring);
`else
      check_load_pc(u_dut.wb_pc, u_dut.wb_we);
`endif
    end
  end

  always @(negedge clk) begin : p_report_load
    if (rst_n && host_done && !p1_reported && P1_CHECK == 3) begin
      if (p1_load_requests != 9 || p1_load_errors != 1 || p1_load_events !== '1 || pending !== '0 ||
          data_req !== 1'b0) begin
        $fatal(1, "* FAILED: incomplete load sequence requests=%0d faults=%0d events=%h", p1_load_requests,
               p1_load_errors, p1_load_events);
      end
      $display("P1 CHECK 5_load transfers=%0d faults=%0d events=%h span=%0d cycles=%0d", p1_load_requests,
               p1_load_errors, p1_load_events, p1_load_span, cycles);
    end
  end

`ifdef PU_RISCV_OBSERVER
  // Pass retirement and terminal software status to the local observer.
  pu_riscv_observer #(
    .P1_CHECK(P1_CHECK)
  ) u_observer (
    .clk_i   (clk),
    .rst_ni  (rst_n),
    // The completion sample terminates the trace before any further retirement.
    .valid_i (retiring && !(host_done)),
`ifdef PU_RISCV_VHDL
    .pc_i    (mon_wb_pc),
    .instr_i (mon_wb_instr),
`else
    .pc_i    (64'(u_dut.wb_pc)),
    .instr_i (u_dut.wb_instr[31:0]),
`endif
    .done_i  (host_done),
    .status_i(status)
  );
`endif

`ifdef PU_RISCV_OBSERVER
  // Check every observer sample against writeback independently of its valid input.
  // Read instructions from RAM at their committed address, including RV64 lane 1.
  always @(posedge clk) begin : p_validate_observation
    // Compare against the bytes addressed by the raw PC.
    logic [31:0] image_word;
    logic [63:0] raw_pc;
    logic [31:0] raw_instruction;
    if (rst_n && !(host_done)) begin
      if (u_observer.valid_i !== retiring || (^retiring) === 1'bx) begin
        $fatal(1, "* FAILED: missing or unexpected retirement at cycle %0d", cycles);
      end
      if (retiring) begin
`ifdef PU_RISCV_VHDL
        raw_pc          = mon_wb_pc;
        raw_instruction = mon_wb_instr;
`else
        raw_pc          = 64'(u_dut.wb_pc);
        raw_instruction = u_dut.wb_instr[31:0];
`endif
        if ((^{raw_pc, raw_instruction}) === 1'bx || raw_pc[0] != 0 || u_observer.pc_i !== raw_pc ||
            u_observer.instr_i !== raw_instruction) begin
          $fatal(1, "* FAILED: retirement sample mismatch at PC %h", raw_pc);
        end
        image_word = read_instruction(XLEN'(raw_pc));
        if (image_word[1:0] != 2'b11) begin
          image_word = expected_c(image_word[15:0]);
          if (image_word == 32'hffff_ffff) begin
            $fatal(1, "* FAILED: reserved compressed instruction at PC %h", raw_pc);
          end
        end
        if (raw_instruction !== image_word) begin
          $fatal(1, "* FAILED: PC %h retired %h, RAM contains %h", raw_pc, raw_instruction, image_word);
        end
      end
    end
  end
`endif

  // UVM can retain host_done through a second falling edge while draining.
  always @(posedge clk) begin : p_mark_reported
    p1_reported <= rst_n && host_done;
  end

  // The memory response precedes writeback. Keep the final store observable.
  always @(posedge clk or negedge rst_n) begin : p_drain_host_store
    if (!rst_n) begin
      host_drain <= '0;
    end else begin
      host_drain <= {host_drain[0], |status};
    end
  end

  // Bound execution and require a real retirement before host completion.
  always @(posedge clk) begin : p_monitor
    if (!rst_n) begin
      cycles  <= 0;
      retired <= 0;
    end else begin
      cycles <= cycles + 1;
      if (cycles >= 1000000) begin
        $fatal(1, "* FAILED: core watchdog at PC %h", next_pc);
      end
      if (retiring) begin
        retired <= retired + 1;
      end
`ifndef PU_RISCV_OBSERVER
      if (host_done) begin
        $display("CORE retired=%0d reads=%0d stores=%0d cycles=%0d", retired, reads, stores, cycles);
        $display("* PASSED 1");
        $finish;
      end
`endif
    end
  end

  // Load before clocking the processor, then release reset between active edges.
  initial begin : p_run
    if ((XLEN != 32 && XLEN != 64) || MEM_LATENCY < 0) begin
      $fatal(1, "Unsupported XLEN or MEM_LATENCY");
    end
    $display("CORE RV%0d Test = %s", XLEN, HEX_FILE);
    clk          = 1'b0;
    rst_n        = 1'b0;
    parcel_valid = '0;
    read_ihex();
    repeat (5) begin
      @(negedge clk);
    end
    rst_n = 1'b1;
    forever begin
      fetch_instruction();
      @(negedge clk);
    end
  end

  // All stimulus is driven on falling edges and sampled on rising edges.
  always begin : p_clock
    #1 clk = ~clk;
  end
  // Keep the address space aligned with writeback through memory stalls.
  always @(posedge clk) begin : p_track_context
    if (!mon_vm_ex_stall) begin
      ex_vm <= {mon_vm_prv, mon_vm_satp};
    end
    if (!mon_vm_wb_stall) begin
      mem_vm <= ex_vm;
      wb_vm  <= mem_vm;
    end
  end

  // Independently walk the page tables held in the program RAM. A malformed
  // or non-executable mapping cannot account for a retired instruction.
  function automatic logic [XLEN-1:0] map_fetch(input logic [XLEN-1:0] address);  // Virtual halfword byte address.
    // Traverse page-table entries independently of the processor translation cache.
    logic   [63:0] root;
    // Track the current page table entry and the offset mask of its leaf.
    logic   [63:0] pointer;
    logic   [63:0] pte;
    logic   [63:0] page_mask;
    logic          leaf;
    integer        level;
    integer        vpn_bits;
    integer        shift;
    integer        slot;
    map_fetch = address;
    if ((^wb_vm) === 1'bx) begin
      $fatal(1, "* FAILED: unknown privilege or SATP at retirement");
    end
    if (wb_vm[65:64] != 3 && wb_vm[XLEN-1]) begin
      if (XLEN == 64 && wb_vm[63:60] != 8) begin
        $fatal(1, "* FAILED: expected Sv39 translation");
      end
      vpn_bits = XLEN == 64 ? 9 : 10;
      root     = XLEN == 64 ? {8'b0, wb_vm[43:0], 12'b0} : {30'b0, wb_vm[21:0], 12'b0};
      leaf     = 0;
      for (level = XLEN == 64 ? 2 : 1; level >= 0 && !leaf; level--) begin
        shift   = 12 + level * vpn_bits;
        slot    = (address >> shift) & ((1 << vpn_bits) - 1);
        pointer = root + slot * (XLEN / 8);
        if ((pointer >> PLEN) != 0) begin
          $fatal(1, "* FAILED: page table outside physical width");
        end
        pte = mem_array[word_index(PLEN'(pointer))];
        if ((^pte) === 1'bx || !pte[0] || pte[2:1] == 2'b10 || |pte[63:54]) begin
          $fatal(1, "* FAILED: invalid instruction PTE for %h", address);
        end
        root = (pte >> 10) << 12;
        leaf = pte[1] || pte[3];
        if (leaf) begin
          page_mask = (64'd1 << shift) - 1;
          if (!pte[3] || !pte[6] || ((wb_vm[65:64] == 0) != pte[4]) || (root & page_mask) != 0 ||
              (root >> PLEN) != 0) begin
            $fatal(1, "* FAILED: invalid executable mapping for %h", address);
          end
          map_fetch = root | (address & page_mask);
        end
      end
      if (!leaf) begin
        $fatal(1, "* FAILED: missing instruction page for %h", address);
      end
    end
  endfunction

  // A 32-bit instruction can straddle two unrelated virtual pages.
  function automatic logic [31:0] read_instruction(input logic [XLEN-1:0] pc);  // Virtual PC at retirement.
    // Translated byte address used to read the instruction from program RAM.
    logic [XLEN-1:0] physical;
    logic [    31:0] code;
    physical   = map_fetch(pc);
    code[15:0] = mem_array[word_index(physical)][8*(physical%(XLEN/8))+:16];
    if (code[1:0] == 2'b11) begin
      physical    = map_fetch(pc + 2);
      code[31:16] = mem_array[word_index(physical)][8*(physical%(XLEN/8))+:16];
    end else begin
      code[31:16] = 0;
    end
    read_instruction = code;
  endfunction

  // Recreate the expected pipeline word from the compressed program bytes.
  // Control-transfer suffix 01 represents a two-byte return address increment.
  function automatic logic [31:0] expected_c(input logic [15:0] h);  // Raw instruction halfword before decompression.
    // Assemble the expected operation from compressed register and immediate fields.
    logic [31:0] want;
    logic [ 4:0] src;
    logic [ 4:0] dst;
    logic [ 4:0] cr;
    logic [11:0] imm_ci;
    logic [20:0] jump_disp;
    logic [12:0] branch_disp;
    logic [11:0] word_off;
    logic [11:0] wide_off;
    logic [11:0] stack_word;
    logic [11:0] stack_wide;
    want        = 32'b11111111111111111111111111111111;
    src         = {2'b01, h[9:7]};
    dst         = {2'b01, h[4:2]};
    cr          = h[11:7];
    imm_ci      = {{6{h[12]}}, h[12], h[6:2]};
    jump_disp   = {{10{h[12]}}, h[8], h[10:9], h[6], h[7], h[2], h[11], h[5:3], 1'b0};
    branch_disp = {{5{h[12]}}, h[6:5], h[2], h[11:10], h[4:3], 1'b0};
    word_off    = {5'b00000, h[5], h[12:10], h[6], 2'b00};
    wide_off    = {4'b0000, h[6:5], h[12:10], 3'b000};
    stack_word  = {4'b0000, h[8:7], h[12:9], 2'b00};
    stack_wide  = {3'b000, h[9:7], h[12:10], 3'b000};
    // FLD and FSD use the doubleword offset on both integer widths.
    if (h[15:13] == 3'b001 && h[1:0] == 2'b00) begin
      want = {wide_off, src, 3'b011, dst, 7'b0000111};
    end
    if (h[15:13] == 3'b101 && h[1:0] == 2'b00) begin
      want = {wide_off[11:5], dst, src, 3'b011, wide_off[4:0], 7'b0100111};
    end
    // Stack-relative floating loads may use f0 as the destination.
    if (h[15:13] == 3'b001 && h[1:0] == 2'b10) begin
      want = {3'b000, h[4:2], h[12], h[6:5], 3'b000, 5'b00010, 3'b011, cr, 7'b0000111};
    end
    if (h[15:13] == 3'b101 && h[1:0] == 2'b10) begin
      want = {stack_wide[11:5], h[6:2], 5'b00010, 3'b011, stack_wide[4:0], 7'b0100111};
    end
    // Only RV32 maps the LD and SD encodings to single-precision transfers.
    if (h[15:13] == 3'b011 && h[1:0] == 2'b00 && XLEN == 32) begin
      want = {word_off, src, 3'b010, dst, 7'b0000111};
    end
    if (h[15:13] == 3'b111 && h[1:0] == 2'b00 && XLEN == 32) begin
      want = {word_off[11:5], dst, src, 3'b010, word_off[4:0], 7'b0100111};
    end
    if (h[15:13] == 3'b011 && h[1:0] == 2'b10 && XLEN == 32) begin
      want = {4'b0000, h[3:2], h[12], h[6:4], 2'b00, 5'b00010, 3'b010, cr, 7'b0000111};
    end
    if (h[15:13] == 3'b111 && h[1:0] == 2'b10 && XLEN == 32) begin
      want = {stack_word[11:5], h[6:2], 5'b00010, 3'b010, stack_word[4:0], 7'b0100111};
    end
    // ADDI4SPN
    if (h[15:13] == 3'b000 && h[1:0] == 2'b00 && h[12:5] != 8'b00000000) begin
      want = {2'b00, h[10:7], h[12:11], h[5], h[6], 10'b0000010000, dst, 7'b0010011};
    end
    // ADDI / NOP
    if (h[15:13] == 3'b000 && h[1:0] == 2'b01) begin
      want = {imm_ci, cr, 3'b000, cr, 7'b0010011};
    end
    // SLLI
    if (h[15:13] == 3'b000 && h[1:0] == 2'b10 && XLEN == 32 && h[12] == 1'b0) begin
      want = {6'b000000, imm_ci[5:0], cr, 3'b001, cr, 7'b0010011};
    end
    // SLLI
    if (h[15:13] == 3'b000 && h[1:0] == 2'b10 && XLEN == 64) begin
      want = {6'b000000, imm_ci[5:0], cr, 3'b001, cr, 7'b0010011};
    end
    // JAL
    if (h[15:13] == 3'b001 && h[1:0] == 2'b01 && XLEN == 32) begin
      want = {jump_disp[20], jump_disp[10:1], jump_disp[11], jump_disp[19:12], 5'b00001, 7'b1101101};
    end
    // J
    if (h[15:13] == 3'b101 && h[1:0] == 2'b01) begin
      want = {jump_disp[20], jump_disp[10:1], jump_disp[11], jump_disp[19:12], 5'b00000, 7'b1101101};
    end
    // ADDIW
    if (h[15:13] == 3'b001 && h[1:0] == 2'b01 && XLEN == 64 && cr != 5'b00000) begin
      want = {imm_ci, cr, 3'b000, cr, 7'b0011011};
    end
    // LW
    if (h[15:13] == 3'b010 && h[1:0] == 2'b00) begin
      want = {word_off, src, 3'b010, dst, 7'b0000011};
    end
    // LI
    if (h[15:13] == 3'b010 && h[1:0] == 2'b01) begin
      want = {imm_ci, 8'b00000000, cr, 7'b0010011};
    end
    // LWSP
    if (h[15:13] == 3'b010 && h[1:0] == 2'b10 && cr != 5'b00000) begin
      want = {4'b0000, h[3:2], h[12], h[6:4], 10'b0000010010, cr, 7'b0000011};
    end
    // LD
    if (h[15:13] == 3'b011 && h[1:0] == 2'b00 && XLEN == 64) begin
      want = {wide_off, src, 3'b011, dst, 7'b0000011};
    end
    // ADDI16SP
    if (h[15:13] == 3'b011 && h[1:0] == 2'b01 && cr == 5'b00010 && imm_ci != 12'b000000000000) begin
      want = {{3{h[12]}}, h[4:3], h[5], h[2], h[6], 24'b000000010000000100010011};
    end
    // LUI
    if (h[15:13] == 3'b011 && h[1:0] == 2'b01 && cr != 5'b00010 && imm_ci != 12'b000000000000) begin
      want = {{8{h[12]}}, imm_ci, cr, 7'b0110111};
    end
    // LDSP
    if (h[15:13] == 3'b011 && h[1:0] == 2'b10 && XLEN == 64 && cr != 5'b00000) begin
      want = {3'b000, h[4:2], h[12], h[6:5], 11'b00000010011, cr, 7'b0000011};
    end
    // SRLI or SRAI
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11] == 1'b0 && XLEN == 32 && h[12] == 1'b0) begin
      want = {1'b0, h[10], 4'b0000, imm_ci[5:0], src, 3'b101, src, 7'b0010011};
    end
    // SRLI or SRAI
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11] == 1'b0 && XLEN == 64) begin
      want = {1'b0, h[10], 4'b0000, imm_ci[5:0], src, 3'b101, src, 7'b0010011};
    end
    // ANDI
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b10) begin
      want = {imm_ci, src, 3'b111, src, 7'b0010011};
    end
    // SUB
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b0 && h[6:5] == 2'b00) begin
      want = {7'b0100000, dst, src, 3'b000, src, 3'b011, h[12], 3'b011};
    end
    // XOR
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b0 && h[6:5] == 2'b01) begin
      want = {7'b0000000, dst, src, 3'b100, src, 3'b011, h[12], 3'b011};
    end
    // OR
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b0 && h[6:5] == 2'b10) begin
      want = {7'b0000000, dst, src, 3'b110, src, 3'b011, h[12], 3'b011};
    end
    // AND
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b0 && h[6:5] == 2'b11) begin
      want = {7'b0000000, dst, src, 3'b111, src, 3'b011, h[12], 3'b011};
    end
    // SUBW
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b1 && h[6:5] == 2'b00 &&
        XLEN == 64) begin
      want = {7'b0100000, dst, src, 3'b000, src, 3'b011, h[12], 3'b011};
    end
    // ADDW
    if (h[15:13] == 3'b100 && h[1:0] == 2'b01 && h[11:10] == 2'b11 && h[12] == 1'b1 && h[6:5] == 2'b01 &&
        XLEN == 64) begin
      want = {7'b0000000, dst, src, 3'b000, src, 3'b011, h[12], 3'b011};
    end
    // JR
    if (h[15:13] == 3'b100 && h[1:0] == 2'b10 && h[12] == 1'b0 && h[6:2] == 5'b00000 && cr != 5'b00000) begin
      want = {12'b000000000000, cr, 15'b000000001100101};
    end
    // JALR
    if (h[15:13] == 3'b100 && h[1:0] == 2'b10 && h[12] == 1'b1 && h[6:2] == 5'b00000 && cr != 5'b00000) begin
      want = {12'b000000000000, cr, 15'b000000011100101};
    end
    // MV
    if (h[15:13] == 3'b100 && h[1:0] == 2'b10 && h[12] == 1'b0 && h[6:2] != 5'b00000) begin
      want = {7'b0000000, h[6:2], 8'b00000000, cr, 7'b0110011};
    end
    // ADD
    if (h[15:13] == 3'b100 && h[1:0] == 2'b10 && h[12] == 1'b1 && h[6:2] != 5'b00000) begin
      want = {7'b0000000, h[6:2], cr, 3'b000, cr, 7'b0110011};
    end
    // EBREAK
    if (h[15:13] == 3'b100 && h[1:0] == 2'b10 && h[12:2] == 11'b10000000000) begin
      want = 32'b00000000000100000000000001110011;
    end
    // SW
    if (h[15:13] == 3'b110 && h[1:0] == 2'b00) begin
      want = {word_off[11:5], dst, src, 3'b010, word_off[4:0], 7'b0100011};
    end
    // SD
    if (h[15:13] == 3'b111 && h[1:0] == 2'b00 && XLEN == 64) begin
      want = {wide_off[11:5], dst, src, 3'b011, wide_off[4:0], 7'b0100011};
    end
    // SWSP
    if (h[15:13] == 3'b110 && h[1:0] == 2'b10) begin
      want = {stack_word[11:5], h[6:2], 5'b00010, 3'b010, stack_word[4:0], 7'b0100011};
    end
    // SDSP
    if (h[15:13] == 3'b111 && h[1:0] == 2'b10 && XLEN == 64) begin
      want = {stack_wide[11:5], h[6:2], 5'b00010, 3'b011, stack_wide[4:0], 7'b0100011};
    end
    // BEQZ / BNEZ
    if (h[15:13] == 3'b110 && h[1:0] == 2'b01) begin
      want = {
        branch_disp[12], branch_disp[10:5], 5'b00000, src, 2'b00, h[13], branch_disp[4:1], branch_disp[11], 7'b1100001
      };
    end
    // BEQZ / BNEZ
    if (h[15:13] == 3'b111 && h[1:0] == 2'b01) begin
      want = {
        branch_disp[12], branch_disp[10:5], 5'b00000, src, 2'b00, h[13], branch_disp[4:1], branch_disp[11], 7'b1100001
      };
    end
    expected_c = want;
  endfunction
endmodule
