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
//              UVM verification                                              //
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
  // Number of instruction bits transferred by each aligned memory response.
  parameter integer        FETCH_BITS   = 32,
  // Optional recovery tests. The first rising edge out of reset is cycle one.
  parameter integer        P12_HALT_AT  = 0,
  parameter integer        P12_NMI_AT   = 0,
  // The byte offset is relative to BASE. A zero value disables fault injection.
  parameter integer        P12_IF_PAGE  = 0,
  // Enable the directed tag reuse and precise recovery program.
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
  logic            data_misaligned;
  // Optional fault addresses select a deterministic failing transaction.
  logic            data_error;
  logic            data_page_fault;
  bit              inject_error;
  bit              inject_page;
  logic [XLEN-1:0] error_address;
  logic [XLEN-1:0] page_address;

  // One serial instruction may access a complete 64-byte block in RV32.
  logic            [XLEN-1:0] transfer_address    [0:15];
  logic            [XLEN-1:0] transfer_value      [0:15];
  logic            [     2:0] transfer_size       [0:15];
  logic            [    15:0] transfer_write;
  integer unsigned            transfer_count;
  logic                       transfer_pending;
  integer unsigned            response_delay;
  logic            [XLEN-1:0] expected_word;
  logic            [     2:0] response_fault;
  logic                       reservation_seen;
  logic            [XLEN-1:0] reservation_address;
  logic            [     2:0] reservation_size;
  integer unsigned            load_checks;
  integer unsigned            store_checks;
  integer unsigned            atomic_checks;
  integer unsigned            fault_checks;

  // Keep the accepted transactions in program order during memory waits.
  logic [MEM_LATENCY:0] pending;
  logic [     XLEN-1:0] addresses[0:MEM_LATENCY];
  logic [     XLEN-1:0] payloads [0:MEM_LATENCY];
  logic [          2:0] sizes    [0:MEM_LATENCY];
  logic [MEM_LATENCY:0] writes;

  // Coverage and termination status for the current reset epoch.
  integer        cycles;
  integer        retired;
  integer        reads;
  integer        stores;
  logic   [31:0] status;
  logic          host_done;
  // Continue clocking passive subscribers after the last architectural transfer.
  logic          observer_clk;
  // Recovery inputs are armed only by an explicit simulation argument.
  logic          halt_request;
  logic          nmi_request;
  logic          fetch_page_fault;
  logic          debug_write;
  // The processor acknowledges each accepted debug write.
  wire           debug_ack;
  // Record recovery, cancellation and dual-return events independently.
  integer        debug_responses;
  integer        halt_samples;
  integer        interrupt_samples;
  integer        page_traps;
  integer        split_traps;
  integer        split_commits;
  integer        recovery_events;
  integer        dual_returns;
  integer        occupied_flushes;
  integer        cancelled_tags;
  integer        debug_replays;

  // Sample the translation root and privilege, never the translated fetch address.
  wire  [63:0] mon_vm_satp;
  wire  [ 1:0] mon_vm_prv;
  wire         mon_vm_ex_stall;
  wire         mon_vm_wb_stall;
  // Track the privilege and translation context across pipeline stalls.
  logic [65:0] ex_vm;
  logic [65:0] mem_vm;
  logic [65:0] wb_vm;
  logic [65:0] commit_vm;

  // The mixed-language adapter keeps its original PC and instruction port names.
  // Sample architectural retirement and asynchronous redirection at the core boundary.
  wire           mon_wb_valid;
  wire    [63:0] mon_wb_pc;
  wire    [31:0] mon_wb_instr;
  wire    [63:0] mon_commit_order;
  wire           mon_commit_trap;
  wire           mon_commit_interrupt;
  wire           mon_commit_we;
  wire    [ 4:0] mon_commit_rd;
  wire    [63:0] mon_commit_data;
  wire    [15:0] mon_commit_exception;
  // Preserve the original primary parcel and the complete younger commit tuple.
  wire    [31:0] mon_commit_raw;
  wire           mon_commit2_valid;
  wire    [63:0] mon_commit2_pc;
  wire    [31:0] mon_commit2_instr;
  wire    [31:0] mon_commit2_raw;
  wire           mon_commit2_we;
  wire    [ 4:0] mon_commit2_rd;
  wire    [63:0] mon_commit2_data;
  wire    [63:0] mon_commit2_order;
  // Independent counters for the directed recovery program.
  integer        p1_compact;
  integer        p1_sums;
  integer        p1_traps;
  integer        p1_transfers;
  logic   [ 8:0] p1_events;
`ifndef PU_RISCV_XSIM_TAPS
  // Count complete tag-space traversals during recovery.
  integer p1_wraps;
`endif
  // Count legal pairs, compressed pairs and reverse dependencies independently.
  integer unsigned            pair_checks;
  integer unsigned            compact_pairs;
  integer unsigned            war_pairs;
  integer unsigned            second_result_checks;
  // This checker counts accepted samples independently of the observer.
  logic            [    63:0] expected_commit_order;
  bit                         commit_reset_seen;
  // The committed register history is independent of bypass and rename state.
  logic            [XLEN-1:0] flow_registers        [0:31];
  logic            [    31:0] flow_known;
  logic            [XLEN-1:0] flow_pc;
  logic            [    65:0] flow_context;
  logic                       flow_valid;
  integer unsigned            flow_checks;
  integer unsigned            result_checks;
  // Count comparisons with a fully predicted destination.
  integer unsigned            multiply_checks;
  integer unsigned            division_checks;
  integer unsigned            fence_checks;


  // Values are known only after a committed load or integer move, including f0.
  logic            [63:0] fp_registers    [0:31];
  logic            [31:0] fp_known;
  integer unsigned        fp_load_checks;
  integer unsigned        fp_store_checks;
  integer unsigned        fp_move_checks;
  integer unsigned        fp_class_checks;
  integer unsigned        fp_fault_checks;

  // Source provenance follows each committed register version until its next write.
  logic            [31:0] older_source;
  logic            [31:0] younger_source;
  // Count comparisons of base shifts and Zbb counts and their paired producers.
  integer unsigned        shift_checks;
  integer unsigned        count_checks;
  integer unsigned        older_checks;
  integer unsigned        younger_checks;

  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////
  // Check addressability before indexing the shared instruction/data memory.
  function automatic integer word_index(
  // Byte address within the program image.
                                        input logic [XLEN-1:0] addr);
    if (^addr === 1'bx || addr < BASE || addr - BASE >= MEM_BYTES) begin
      $fatal(1, "Core access outside RAM at %h", addr);
    end
    word_index = (addr - BASE) / WORD_BYTES;
  endfunction

  // Consume digits explicitly because simulators differ on scanf field widths.
  function automatic logic [3:0] read_hex_digit(
  // Open Intel HEX input stream.
                                                input integer file_id);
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
  function automatic logic [7:0] read_hex_byte(
  // Open Intel HEX input stream.
                                               input integer file_id);
    // Hold the first nibble while reading the second digit.
    logic [3:0] high_digit;
    high_digit    = read_hex_digit(file_id);
    read_hex_byte = {high_digit, read_hex_digit(file_id)};
  endfunction

  // Predict M results from committed source versions, independently of issue,
  // completion order and the DUT's iterative divider or multiply pipeline.
  function automatic logic [XLEN-1:0] expected_m(
    // Use the decoded operation and both committed operands to select signed or unsigned arithmetic.
    input logic [31:0] insn,  // Operation and result width.
    input logic [XLEN-1:0] lhs,  // First factor or dividend.
    input logic [XLEN-1:0] rhs);
    // Word operations truncate both sources before selecting signedness.
    logic [  XLEN-1:0] dividend;
    logic [  XLEN-1:0] divisor;
    logic [2*XLEN-1:0] product;
    logic [  XLEN-1:0] value;
    logic [  XLEN-1:0] magnitude_a;
    logic [  XLEN-1:0] magnitude_b;
    logic              negative_a;
    logic              negative_b;
    dividend = lhs;
    divisor  = rhs;
    if (insn[6:0] == 7'h3b) begin
      dividend = {{XLEN - 32{!insn[12] && lhs[31]}}, lhs[31:0]};
      divisor  = {{XLEN - 32{!insn[12] && rhs[31]}}, rhs[31:0]};
    end
    if (!insn[14]) begin
      // Extend the multiplicands separately for MULH, MULHSU and MULHU.
      negative_a = lhs[XLEN-1] && insn[13:12] != 3;
      negative_b = rhs[XLEN-1] && insn[13:12] == 1;
      product    = {{XLEN{negative_a}}, lhs} * {{XLEN{negative_b}}, rhs};
      value      = insn[13:12] == 0 ? product[XLEN-1:0] : product[2*XLEN-1:XLEN];
    end else if (divisor == 0) begin
      value = insn[13] ? dividend : '1;
    end else begin
      // Unsigned magnitudes preserve the most negative signed dividend.
      negative_a  = !insn[12] && dividend[XLEN-1];
      negative_b  = !insn[12] && divisor[XLEN-1];
      magnitude_a = negative_a ? -dividend : dividend;
      magnitude_b = negative_b ? -divisor : divisor;
      if (insn[13]) begin
        value = magnitude_a % magnitude_b;
        if (negative_a) begin
          value = -value;
        end
      end else begin
        value = magnitude_a / magnitude_b;
        if (negative_a != negative_b) begin
          value = -value;
        end
      end
    end
    expected_m = insn[6:0] == 7'h3b ? {{XLEN - 32{value[31]}}, value[31:0]} : value;
  endfunction

  // Keep the low bytes of a transfer, independently of its bus lane.
  function automatic logic [XLEN-1:0] transfer_mask(
  // Logarithm base two of the byte count for the sampled beat.
                                                    input logic [2:0] size);
    transfer_mask = {XLEN{1'b1}} >> (XLEN - (8 << size));
  endfunction

  // Model an architectural read-modify-write on a sign-extended word or XLEN.
  function automatic logic [XLEN-1:0] atomic_value(
    // Function code, original RAM value and source operand of the confirmed AMO.
    input logic [4:0] operation,  // Architectural AMO function.
    input logic [XLEN-1:0] old_value,  // RAM value before the atomic update.
    input logic [XLEN-1:0] source);
    case (operation)
      5'h00: begin
        atomic_value = old_value + source;
      end
      5'h01: begin
        atomic_value = source;
      end
      5'h04: begin
        atomic_value = old_value ^ source;
      end
      5'h08: begin
        atomic_value = old_value | source;
      end
      5'h0c: begin
        atomic_value = old_value & source;
      end
      5'h10: begin
        atomic_value = $signed(old_value) < $signed(source) ? old_value : source;
      end
      5'h14: begin
        atomic_value = $signed(old_value) > $signed(source) ? old_value : source;
      end
      5'h18: begin
        atomic_value = old_value < source ? old_value : source;
      end
      5'h1c: begin
        atomic_value = old_value > source ? old_value : source;
      end
      default: begin
        atomic_value = 'x;
      end
    endcase
  endfunction


  // Count architectural bits in a linear scan independent of the DUT reduction tree.
  // An all-zero operand has as many leading or trailing zeros as its effective width.
  function automatic logic [XLEN-1:0] expected_count(
    // Use the immediate to distinguish leading, trailing and population counts.
    input logic [31:0] instruction,
    // Source value at the last committed version.
    input logic [XLEN-1:0] source);
    // Word operations ignore the high half, even when the source sign is set.
    integer unsigned span;
    integer unsigned total;
    integer unsigned position;
    logic            searching;
    span      = instruction[3] ? 32 : XLEN;
    total     = 0;
    searching = 1'b1;
    for (integer index = 0; index < span; index = index + 1) begin
      position = instruction[20] ? index : span - 1 - index;
      if (instruction[21]) begin
        total = total + integer'(source[index]);
      end else if (searching) begin
        if (source[position]) begin
          searching = 1'b0;
        end else begin
          total = total + 1;
        end
      end
    end
    expected_count = XLEN'(total);
  endfunction

  // Model only the base shifts. Decode word width before masking the amount.
  function automatic logic [XLEN-1:0] expected_shift(
    // The operation selects the direction and the arithmetic sign fill.
    input logic [31:0] instruction,
    // Value to shift before word truncation.
    input logic [XLEN-1:0] source,
    // Register or immediate value before masking.
    input logic [XLEN-1:0] distance);
    // The common word writeback below sign extends the low 32 bits.
    integer unsigned            amount;
    logic            [XLEN-1:0] operand;
    amount  = integer'(distance) & (instruction[3] ? 31 : XLEN - 1);
    operand = source;
    if (instruction[3]) begin
      operand = XLEN'(source[31:0]);
      if (instruction[30]) begin
        operand = XLEN'($signed(source[31:0]));
      end
    end
    if (!instruction[14]) begin
      expected_shift = operand << amount;
    end else if (instruction[30]) begin
      expected_shift = $signed(operand) >>> amount;
    end else begin
      expected_shift = operand >> amount;
    end
  endfunction

  // Both slots must be ordinary register-producing ALU instructions.
  // The immediate format has no rs2, even if its low bits match an older rd.
  function automatic logic pair_alu(
  // Expanded encoding from the image.
                                    input logic [31:0] instruction);
    // Restrict register-register operations to the base ALU encodings.
    logic register_form;
    register_form = instruction[6:0] == 7'h33 &&
      (instruction[31:25] == 0 || (instruction[31:25] == 7'h20 && instruction[14:12] == 0));
    pair_alu = (instruction[6:0] == 7'h13 || register_form) && instruction[11:7] != 0 && instruction[14:12] != 1 &&
      instruction[14:12] != 5;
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

`ifdef PU_RISCV_VHDL
  // Vivado exposes these observations as ports on a temporary mixed-language wrapper.
  // ModelSim can sample the same signals directly through the VHDL hierarchy.
  wire [31:0] mon_fetch_word;
  wire [ 1:0] mon_fetch_valid;
  wire        mon_fetch_is_word;

`ifndef PU_RISCV_XSIM_TAPS
  assign mon_vm_satp          = 64'(u_dut.vm_context_o[XLEN+4:5]);
  assign mon_vm_prv           = u_dut.st_prv_sgn;
  assign mon_vm_ex_stall      = u_dut.ex_stall;
  assign mon_vm_wb_stall      = u_dut.wb_stall;
  assign mon_fetch_word       = u_dut.u_if_unit.active_parcel[31:0];
  assign mon_fetch_valid      = u_dut.u_if_unit.parcel_sr_valid[1:0];
  assign mon_fetch_is_word    = u_dut.u_if_unit.is_32bit_instruction;
  assign mon_wb_valid         = u_dut.commit_valid;
  assign mon_wb_pc            = 64'(u_dut.commit_pc);
  assign mon_wb_instr         = u_dut.commit_instr;
  assign mon_commit_order     = u_dut.commit_order;
  assign mon_commit_trap      = u_dut.commit_trap;
  assign mon_commit_interrupt = u_dut.commit_interrupt;
  assign mon_commit_we        = u_dut.commit_we;
  assign mon_commit_rd        = u_dut.commit_rd;
  assign mon_commit_data      = 64'(u_dut.commit_data);
  assign mon_commit_exception = u_dut.commit_exception;
  assign mon_commit_raw       = u_dut.commit_raw;
  assign mon_commit2_valid    = u_dut.commit2_valid;
  assign mon_commit2_pc       = 64'(u_dut.commit2_pc);
  assign mon_commit2_instr    = u_dut.commit2_instr;
  assign mon_commit2_raw      = u_dut.commit2_raw;
  assign mon_commit2_we       = u_dut.commit2_we;
  assign mon_commit2_rd       = u_dut.commit2_rd;
  assign mon_commit2_data     = 64'(u_dut.commit2_data);
  assign mon_commit2_order    = u_dut.commit2_order;
`endif
`else
  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////
  assign mon_vm_satp          = 64'(u_dut.vm_context_o[XLEN+4:5]);
  assign mon_vm_prv           = u_dut.st_prv;
  assign mon_vm_ex_stall      = u_dut.ex_stall;
  assign mon_vm_wb_stall      = u_dut.wb_stall;
  assign mon_wb_valid         = u_dut.commit_valid;
  assign mon_wb_pc            = 64'(u_dut.commit_pc);
  assign mon_wb_instr         = u_dut.commit_instr;
  assign mon_commit_order     = u_dut.commit_order;
  assign mon_commit_trap      = u_dut.commit_trap;
  assign mon_commit_interrupt = u_dut.commit_interrupt;
  assign mon_commit_we        = u_dut.commit_we;
  assign mon_commit_rd        = u_dut.commit_rd;
  assign mon_commit_data      = 64'(u_dut.commit_data);
  assign mon_commit_exception = u_dut.commit_exception;
  assign mon_commit_raw       = u_dut.commit_raw;
  assign mon_commit2_valid    = u_dut.commit2_valid;
  assign mon_commit2_pc       = 64'(u_dut.commit2_pc);
  assign mon_commit2_instr    = u_dut.commit2_instr;
  assign mon_commit2_raw      = u_dut.commit2_raw;
  assign mon_commit2_we       = u_dut.commit2_we;
  assign mon_commit2_rd       = u_dut.commit2_rd;
  assign mon_commit2_data     = 64'(u_dut.commit2_data);
  assign mon_commit2_order    = u_dut.commit2_order;
`endif

  //////////////////////////////////////////////////////////////////////////////
  // Instances
  //////////////////////////////////////////////////////////////////////////////
  // Drive native controls directly, independent of the external bus wrappers.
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
    .mon_commit_order    (mon_commit_order),
    .mon_commit_trap     (mon_commit_trap),
    .mon_commit_interrupt(mon_commit_interrupt),
    .mon_commit_we       (mon_commit_we),
    .mon_commit_rd       (mon_commit_rd),
    .mon_commit_data     (mon_commit_data),
    .mon_commit_exception(mon_commit_exception),
    .mon_commit_raw      (mon_commit_raw),
    .mon_commit2_valid   (mon_commit2_valid),
    .mon_commit2_pc      (mon_commit2_pc),
    .mon_commit2_instr   (mon_commit2_instr),
    .mon_commit2_raw     (mon_commit2_raw),
    .mon_commit2_we      (mon_commit2_we),
    .mon_commit2_rd      (mon_commit2_rd),
    .mon_commit2_data    (mon_commit2_data),
    .mon_commit2_order   (mon_commit2_order),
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
    .if_parcel_page_fault(fetch_page_fault),
    .dmem_adr            (data_addr),
    .dmem_d              (data_write),
    .dmem_q              (data_read),
    .dmem_we             (data_we),
    .dmem_size           (data_size),
    .dmem_req            (data_req),
    .dmem_ack            (data_ack),
    .dmem_err            (data_error),
    .dmem_misaligned     (data_misaligned),
    .dmem_page_fault     (data_page_fault),
    .st_prv              (),
    .st_pmpcfg           (),
    .st_pmpaddr          (),
    .bu_cacheflush       (),
    .ext_nmi             (nmi_request),
    .ext_tint            (1'b0),
    .ext_sint            (1'b0),
    .ext_int             (4'b0),
    .dbg_stall           (halt_request),
    .dbg_strb            (debug_write),
    .dbg_we              (debug_write),
    .dbg_addr            (PLEN'(16'h1000)),
    .dbg_dati            ({XLEN{1'b0}}),
    .dbg_dato            (),
    .dbg_ack             (debug_ack),
    .dbg_bp              ()
  );

  // Present a parcel only after the previous pipeline edge has settled.
  task automatic fetch_instruction;
    parcel_valid     = '0;
    fetch_page_fault = 1'b0;
    if (rst_n && !stall && !flush && !host_done) begin
      if ((^next_pc) === 1'bx || (next_pc & XLEN'(FETCH_BITS / 8 - 1)) != 0) begin
        $fatal(1, "* FAILED: unaligned or unknown fetch PC %h for %0d bits", next_pc, FETCH_BITS);
      end
      parcel_pc        = next_pc;
      fetch_page_fault = P12_IF_PAGE != 0 && next_pc == BASE + XLEN'(P12_IF_PAGE);
      // Assemble all valid bytes even when a parcel crosses a memory word.
      for (int lane = 0; lane < FETCH_BITS / 8; lane++) begin
        parcel[lane*8+:8] = mem_array[word_index(next_pc+lane)][8*((next_pc+lane)%WORD_BYTES)+:8];
      end
      parcel_valid = '1;
    end
  endtask

  // Stimulate an interrupt and a bounded debug halt on falling edges.
  // The watchdog bounds both the request and its acknowledgement.
  initial begin : p_recovery_inputs
    halt_request = 1'b0;
    nmi_request  = 1'b0;
    debug_write  = 1'b0;
    wait (rst_n === 1'b1);
    // The debug request and NMI can overlap in one reset epoch.
    fork : blk_recovery_inputs
      begin : blk_halt
        if (P12_HALT_AT > 0) begin
          repeat (P12_HALT_AT - 1) begin
            @(negedge clk);
          end
          halt_request = 1'b1;
          @(negedge clk);
          debug_write = 1'b1;
          do begin
            @(posedge clk);
          end while (debug_ack !== 1'b1);
          @(negedge clk);
          debug_write = 1'b0;
          @(negedge clk);
          halt_request = 1'b0;
        end
      end
      begin : blk_nmi
        if (P12_NMI_AT > 0) begin
          repeat (P12_NMI_AT - 1) begin
            @(negedge clk);
          end
          nmi_request = 1'b1;
          @(negedge clk);
          nmi_request = 1'b0;
        end
      end
    join
  end

  // Fault injection is disabled for ordinary software images.
  initial begin : p_fault_addresses
    inject_error = $value$plusargs("P5_ERROR_ADDR=%h", error_address);
    inject_page  = $value$plusargs("P5_PAGE_ADDR=%h", page_address);
    if (inject_error && inject_page && error_address == page_address) begin
      $fatal(1, "* FAILED: conflicting memory fault addresses");
    end
  end

  // Snapshot the pre-access RAM word and the actual byte enables.
  task automatic observe_request;
    // Capture the addressed word and the shifted byte mask before the model updates RAM.
    logic   [XLEN-1:0] word;
    logic   [XLEN-1:0] mask;
    integer            shift;
    if (transfer_pending || transfer_count >= 16 || response_fault != 0 ||
        (^{data_addr, data_size, data_we}) === 1'bx || (1 << data_size) > WORD_BYTES) begin
      $fatal(1, "* FAILED: invalid or overlapping native request at %h", data_addr);
    end
    word  = mem_array[word_index(data_addr)];
    shift = 8 * (data_addr % WORD_BYTES);
    mask  = transfer_mask(data_size) << shift;
    if (data_we && (^(data_write & mask)) === 1'bx) begin
      $fatal(1, "* FAILED: unknown active store lanes at %h", data_addr);
    end
    transfer_address[transfer_count] <= data_addr;
    transfer_write[transfer_count]   <= data_we;
    transfer_size[transfer_count]    <= data_size;
    transfer_value[transfer_count]   <= ((data_we ? data_write : word) & mask) >> shift;
    expected_word                    <= word;
    transfer_pending                 <= 1'b1;
    response_delay                   <= MEM_LATENCY + 1;
  endtask

  // Compare the single response with the request snapshot before retirement.
  task automatic observe_response;
    // Reconstruct the acknowledged value using the original address and active lanes.
    logic   [XLEN-1:0] address;
    logic   [XLEN-1:0] mask;
    logic   [XLEN-1:0] updated_word;
    logic   [     2:0] fault;
    integer            shift;
    address      = transfer_address[transfer_count];
    shift        = 8 * (address % WORD_BYTES);
    mask         = transfer_mask(transfer_size[transfer_count]) << shift;
    updated_word = expected_word;
    fault        = '0;
    if (inject_error && address == error_address) begin
      fault = 3'b100;
    end else if (inject_page && address == page_address) begin
      fault = 3'b010;
    end else if ((address & ((XLEN'(1) << transfer_size[transfer_count]) - 1)) != 0) begin
      fault = 3'b001;
    end
    if ({data_error, data_page_fault, data_misaligned, data_ack} !== {fault, fault == 0}) begin
      $fatal(1, "* FAILED: missing or incorrect native response at %h", address);
    end
    if (data_ack && transfer_write[transfer_count]) begin
      updated_word = (expected_word & ~mask) | (transfer_value[transfer_count] << shift);
    end else if (data_ack && data_read !== expected_word) begin
      $fatal(1, "* FAILED: native load response mismatch at %h", address);
    end
    if (mem_array[word_index(address)] !== updated_word) begin
      $fatal(1, "* FAILED: unexpected RAM effect at %h", address);
    end
    response_fault   <= fault;
    transfer_count   <= transfer_count + 1;
    transfer_pending <= 1'b0;
  endtask


  // Classify raw IEEE encodings, preserving signed zeros and signaling NaNs.
  function automatic logic [XLEN-1:0] expected_fp_class(
    // The FPR image includes NaN boxing above the active precision.
    input logic [63:0] payload,
    // RISC-V format selector in the OP-FP instruction.
    input logic [1:0] precision_code);
    // Align the fields without using host floating-point conversions.
    logic negative;
    logic zero_exponent;
    logic max_exponent;
    logic fraction;
    logic quiet;
    logic boxed;
    case (precision_code)
      2'b10: begin
        negative      = payload[15];
        zero_exponent = ~|payload[14:10];
        max_exponent  = &payload[14:10];
        fraction      = |payload[9:0];
        quiet         = payload[9];
        boxed         = &payload[63:16];
      end
      2'b00: begin
        negative      = payload[31];
        zero_exponent = ~|payload[30:23];
        max_exponent  = &payload[30:23];
        fraction      = |payload[22:0];
        quiet         = payload[22];
        boxed         = &payload[63:32];
      end
      default: begin
        negative      = payload[63];
        zero_exponent = ~|payload[62:52];
        max_exponent  = &payload[62:52];
        fraction      = |payload[51:0];
        quiet         = payload[51];
        boxed         = 1'b1;
      end
    endcase
    if (!boxed || (max_exponent && fraction)) begin
      expected_fp_class = (!boxed || quiet) ? XLEN'(512) : XLEN'(256);
    end else if (max_exponent) begin
      expected_fp_class = negative ? XLEN'(1) : XLEN'(128);
    end else if (zero_exponent && !fraction) begin
      expected_fp_class = negative ? XLEN'(8) : XLEN'(16);
    end else if (zero_exponent) begin
      expected_fp_class = negative ? XLEN'(4) : XLEN'(32);
    end else begin
      expected_fp_class = negative ? XLEN'(2) : XLEN'(64);
    end
  endfunction

  // Update only on retirement. A fault or redirect leaves the old FPR available
  // to the handler and the resumed instruction regardless of response latency.
  task automatic check_fp_retirement(
  // Expanded instruction after native memory ordering has been checked.
                                     input logic [31:0] insn);
    // Reassemble little-endian transfers independently of DUT floating-point logic.
    logic [     4:0] destination;
    logic [     4:0] source;
    logic [    63:0] payload;
    logic [XLEN-1:0] expected;
    destination = insn[11:7];
    source      = insn[19:15];
    case (insn[6:0])
      7'h07: begin
        case (insn[14:12])
          3'd1: begin
            payload = {48'hffffffffffff, transfer_value[0][15:0]};
          end
          3'd2: begin
            payload = {32'hffffffff, transfer_value[0][31:0]};
          end
          default: begin
            payload = XLEN == 32 ? {transfer_value[1][31:0], transfer_value[0][31:0]} : 64'(transfer_value[0]);
          end
        endcase
        if ((^payload) === 1'bx) begin
          $fatal(1, "* FAILED: unknown FP load at PC %h", mon_wb_pc);
        end
        fp_registers[destination] <= payload;
        fp_known[destination]     <= 1'b1;
        fp_load_checks            <= fp_load_checks + 1;
      end
      7'h27: begin
        if (fp_known[insn[24:20]]) begin
          payload = fp_registers[insn[24:20]];
          for (int beat = 0; beat < transfer_count; beat++) begin
            expected = XLEN'(payload >> (beat * XLEN)) & transfer_mask(transfer_size[beat]);
            if (transfer_value[beat] !== expected) begin
              $fatal(1, "* FAILED: FP store beat %0d at PC %h expected %h observed %h", beat, mon_wb_pc, expected,
                     transfer_value[beat]);
            end
          end
          fp_store_checks <= fp_store_checks + 1;
        end
      end
      7'h53: begin
        case (insn[31:27])
          5'b11110: begin
            // FMV from the committed integer version, with architectural NaN boxing.
            case (insn[26:25])
              2'b10: begin
                payload = {48'hffffffffffff, flow_registers[source][15:0]};
              end
              2'b00: begin
                payload = {32'hffffffff, flow_registers[source][31:0]};
              end
              default: begin
                payload = 64'(flow_registers[source]);
              end
            endcase
            fp_registers[destination] <= payload;
            fp_known[destination]     <= flow_known[source];
          end
          5'b11100: begin
            if (fp_known[source] && destination != 0) begin
              payload = fp_registers[source];
              if (insn[14:12] == 3'd1) begin
                expected = expected_fp_class(payload, insn[26:25]);
                fp_class_checks <= fp_class_checks + 1;
              end else begin
                case (insn[26:25])
                  2'b10: begin
                    expected = XLEN'($signed(payload[15:0]));
                  end
                  2'b00: begin
                    expected = XLEN'($signed(payload[31:0]));
                  end
                  default: begin
                    expected = XLEN'(payload);
                  end
                endcase
                fp_move_checks <= fp_move_checks + 1;
              end
              if (!mon_commit_we || mon_commit_rd !== destination || mon_commit_data[XLEN-1:0] !== expected) begin
                $fatal(1, "* FAILED: FP consumer at PC %h expected %h observed %h", mon_wb_pc, expected,
                       mon_commit_data);
              end
            end
          end
          // Comparisons and conversions to integer do not overwrite an FPR.
          5'b10100, 5'b11000: begin
          end
          default: begin
            fp_known[destination] <= 1'b0;
          end
        endcase
      end
      // An unmodeled fused producer supersedes the last known destination.
      7'h43, 7'h47, 7'h4b, 7'h4f: begin
        fp_known[destination] <= 1'b0;
      end
      default: begin
      end
    endcase
  endtask

  // Match native beats to the committing instruction, using the architectural
  // source versions that preceded this retirement, including rd equal to rs1.
  task automatic check_memory_retirement;
    // Resolve addresses and expected data from the producer versions visible at commit.
    logic   [    31:0] insn;
    logic   [XLEN-1:0] address;
    logic   [XLEN-1:0] value;
    logic   [XLEN-1:0] source;
    logic   [     2:0] size;
    logic   [     4:0] operation;
    logic              is_load;
    logic              is_store;
    logic              is_atomic;
    logic              zero_block;
    logic              split_fp;
    logic              address_known;
    logic              source_known;
    logic              check_result;
    logic              write_beat;
    integer            beats;
    integer            shift;
    insn          = mon_wb_instr;
    operation     = insn[31:27];
    address       = flow_registers[insn[19:15]];
    address_known = flow_known[insn[19:15]];
    source        = flow_registers[insn[24:20]];
    source_known  = flow_known[insn[24:20]];
    is_load       = insn[6:0] == 7'h03 || insn[6:0] == 7'h07;
    is_store      = insn[6:0] == 7'h23 || insn[6:0] == 7'h27;
    is_atomic     = insn[6:0] == 7'h2f;
    zero_block    = insn[31:20] == 12'h004 && insn[14:0] == 15'h200f;
    split_fp      = XLEN == 32 && (insn[6:0] == 7'h07 || insn[6:0] == 7'h27) && insn[14:12] == 3;
    size          = {1'b0, insn[13:12]};
    beats         = 0;
    check_result  = 1'b0;
    value         = '0;
    if (is_load || is_store) begin
      beats = split_fp ? 2 : 1;
      if (split_fp) begin
        size = 2;
      end
      if (is_store) begin
        address = address + XLEN'($signed({insn[31:25], insn[11:7]}));
        reservation_seen <= 1'b0;
        store_checks     <= store_checks + 1;
      end else begin
        address = address + XLEN'($signed(insn[31:20]));
        load_checks <= load_checks + 1;
      end
    end else if (zero_block) begin
      beats   = 64 / WORD_BYTES;
      size    = XLEN == 32 ? 2 : 3;
      address = address & ~XLEN'(63);
      reservation_seen <= 1'b0;
    end else if (is_atomic) begin
      beats = operation == 5'h02 ? 1 : 2;
      if (operation == 5'h03) begin
        // SC may fail spuriously but a failed SC must not issue a store.
        beats = transfer_count == 0 ? 0 : 1;
      end
      atomic_checks <= atomic_checks + 1;
    end
    if (transfer_count != beats || response_fault != 0) begin
      $fatal(1, "* FAILED: memory order at PC %h expected %0d beats observed %0d", mon_wb_pc, beats, transfer_count);
    end
    for (int beat = 0; beat < beats; beat++) begin
      write_beat = is_store || zero_block || (is_atomic && (operation == 5'h03 || beat == 1));
      if (transfer_write[beat] !== write_beat || transfer_size[beat] !== size ||
          (address_known && transfer_address[beat] !== address)) begin
        $fatal(1, "* FAILED: native transfer mismatch beat %0d at PC %h", beat, mon_wb_pc);
      end
      // A host write becomes terminal only when its matching store retires.
      // Keep observing the commit stream throughout any extra memory stalls.
      if (write_beat && transfer_address[beat] == TOHOST && size >= 3'd2) begin
        if (status !== 32'd1 || transfer_value[beat][31:0] !== 32'd1) begin
          $fatal(1, "* FAILED: unacknowledged host store at PC %h", mon_wb_pc);
        end
        host_done <= 1'b1;
      end
      if (zero_block && transfer_value[beat] !== 0) begin
        $fatal(1, "* FAILED: nonzero CBO.ZERO data at %h", transfer_address[beat]);
      end
      if (!is_atomic) begin
        address = address + WORD_BYTES;
      end
    end
    if (insn[6:0] == 7'h03 || (is_atomic && operation != 5'h03)) begin
      shift = XLEN - (8 << size);
      value = transfer_value[0];
      if (!insn[14] || is_atomic) begin
        value = $signed(value << shift) >>> shift;
      end
      check_result = 1'b1;
    end
    if (insn[6:0] == 7'h23 && source_known && transfer_value[0] !== (source & transfer_mask(size))) begin
      $fatal(1, "* FAILED: store source mismatch at PC %h", mon_wb_pc);
    end
    if (is_atomic) begin
      if (size == 2) begin
        source = XLEN'($signed(source[31:0]));
      end
      reservation_seen <= operation == 5'h02;
      if (operation == 5'h02) begin
        reservation_address <= transfer_address[0];
        reservation_size    <= size;
      end else if (operation == 5'h03) begin
        if (beats == 1 && (!reservation_seen || reservation_address !== transfer_address[0] ||
                           reservation_size !== size || (source_known && transfer_value[0] !== (source & transfer_mask(
            size
          ))))) begin
          $fatal(1, "* FAILED: invalid conditional store at PC %h", mon_wb_pc);
        end
        if (insn[11:7] != 0 && (!mon_commit_we || (mon_commit_data == 0) != (beats == 1))) begin
          $fatal(1, "* FAILED: SC result disagrees with write at PC %h", mon_wb_pc);
        end
      end else if (source_known && transfer_value[1] !== (atomic_value(
          operation, value, source
        ) & transfer_mask(
          size
        ))) begin
        $fatal(1, "* FAILED: atomic write mismatch at PC %h", mon_wb_pc);
      end
    end
    if (check_result && insn[11:7] != 0 && (!mon_commit_we || mon_commit_data[XLEN-1:0] !== value)) begin
      $fatal(1, "* FAILED: memory result mismatch at PC %h", mon_wb_pc);
    end
  endtask

  // The scalar memory interface permits one outstanding native beat and
  // issues only at the ROB head. A barrier cannot retire ahead of a response.
  always @(posedge clk or negedge rst_n) begin : p_native_scoreboard
    // Keep the expected architectural cause separate from the observed response.
    integer cause;
    if (!rst_n) begin
      host_done        <= 1'b0;
      transfer_pending <= 1'b0;
      transfer_count   <= 0;
      response_fault   <= '0;
      reservation_seen <= 1'b0;
      load_checks      <= 0;
      store_checks     <= 0;
      atomic_checks    <= 0;
      fault_checks     <= 0;
      fp_known         <= '0;
      fp_load_checks   <= 0;
      fp_store_checks  <= 0;
      fp_move_checks   <= 0;
      fp_class_checks  <= 0;
      fp_fault_checks  <= 0;
    end else begin
      if ((^data_req) === 1'bx) begin
        $fatal(1, "* FAILED: unknown native request");
      end
      if (data_req) begin
        // Record request inputs before advancing the response timer.
        observe_request();
      end
      if (transfer_pending && response_delay == 0) begin
        // Consume the outstanding beat exactly once at its response deadline.
        observe_response();
      end else begin
        if ({data_error, data_page_fault, data_misaligned, data_ack} !== 4'b0) begin
          $fatal(1, "* FAILED: orphan or early native response");
        end
        if (transfer_pending) begin
          response_delay <= response_delay - 1;
        end
      end
      if (mon_wb_valid || mon_commit_trap || mon_commit_interrupt) begin
        if (transfer_pending) begin
          $fatal(1, "* FAILED: retired across an outstanding native request");
        end
        if (mon_wb_valid) begin
          // Compare all observed beats before updating the committed register model.
          check_memory_retirement();
          check_fp_retirement(mon_wb_instr);
        end else begin
          reservation_seen <= 1'b0;
          if (mon_commit_trap && (mon_wb_instr[6:0] == 7'h07 || mon_wb_instr[6:0] == 7'h27)) begin
            fp_fault_checks <= fp_fault_checks + 1;
          end
          if (transfer_count != 0) begin
            cause = response_fault[2] ? 5 : response_fault[1] ? 13 : 4;
            if (transfer_write[transfer_count-1] || (mon_wb_instr[6:0] == 7'h2f && mon_wb_instr[31:27] != 5'h02)) begin
              cause = cause + 2;
            end
            if (!mon_commit_trap || response_fault == 0 || !mon_commit_exception[cause]) begin
              $fatal(1, "* FAILED: memory fault mismatch at PC %h", mon_wb_pc);
            end
            fault_checks <= fault_checks + 1;
          end
        end
        transfer_count <= 0;
        response_fault <= '0;
      end
    end
  end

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
    if (inject_error && addr == error_address) begin
      data_error <= 1'b1;
    end else if (inject_page && addr == page_address) begin
      data_page_fault <= 1'b1;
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
    data_misaligned <= 1'b0;
    data_error      <= 1'b0;
    data_page_fault <= 1'b0;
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

  // Predict the next architectural PC using the original instruction length.
  // Read all sources before recording a new version of the destination.
  task automatic check_flow(
  // Select the younger slot of an accepted pair.
                            input bit secondary);
    // Keep write enable, destination and value from the selected retirement slot.
    logic            sampled_we;
    logic [     4:0] sampled_rd;
    logic [    63:0] sampled_data;
    // Use the original image for length and the decoded instruction for operands.
    logic [    31:0] insn;
    logic [    31:0] image;
    logic [XLEN-1:0] pc;
    logic [XLEN-1:0] sequential_pc;
    logic [XLEN-1:0] next_pc;
    logic [XLEN-1:0] lhs;
    logic [XLEN-1:0] rhs;
    logic [XLEN-1:0] imm;
    logic [XLEN-1:0] result;
    // A comparison is meaningful only if the predictor knows its required sources.
    logic            predict_pc;
    logic            predict_result;
    logic            taken;
    logic            sources_known;
    // Select the scalar operations that exercise the shared bit manipulation datapath.
    logic            count_op;
    logic            shift_op;

    insn         = secondary ? mon_commit2_instr : mon_wb_instr;
    pc           = secondary ? mon_commit2_pc[XLEN-1:0] : mon_wb_pc[XLEN-1:0];
    sampled_we   = secondary ? mon_commit2_we : mon_commit_we;
    sampled_rd   = secondary ? mon_commit2_rd : mon_commit_rd;
    sampled_data = secondary ? mon_commit2_data : mon_commit_data;
    if ((^{pc, insn}) === 1'bx || pc[0]) begin
      $fatal(1, "* FAILED: invalid flow sample at PC %h", pc);
    end
    // A transfer between privilege or translation contexts can redirect fetch.
    if (!secondary && flow_valid && flow_context == commit_vm) begin
      if (pc !== flow_pc) begin
        $fatal(1, "* FAILED: commit flow expected PC %h observed %h order %0d", flow_pc, pc, mon_commit_order);
      end
      flow_checks <= flow_checks + 1;
    end
    image = read_instruction(pc);
    if ((secondary ? mon_commit2_raw : mon_commit_raw) !== (image[1:0] == 2'b11 ? image : {16'b0, image[15:0]})) begin
      $fatal(1, "* FAILED: raw retired instruction differs from the original image at PC %h", pc);
    end
    sequential_pc  = pc + ((image[1:0] == 2'b11) ? XLEN'(4) : XLEN'(2));
    next_pc        = sequential_pc;
    predict_pc     = 1'b1;
    predict_result = 1'b0;
    taken          = 1'b0;
    result         = '0;
    lhs            = flow_registers[insn[19:15]];
    rhs            = flow_registers[insn[24:20]];
    sources_known  = flow_known[insn[19:15]] && flow_known[insn[24:20]];
    imm            = XLEN'($signed(insn[31:20]));

    // Base shifts exclude rotates, unary bit operations and B-extension register forms.
    // Bit 25 is a sixth amount bit only for RV64 non-word immediate shifts.
    count_op = (insn[6:0] == 7'h13 || (XLEN == 64 && insn[6:0] == 7'h1b)) && insn[14:12] == 3'd1 &&
      insn[31:22] == 10'h180 && insn[21:20] != 3;
    shift_op = (insn[6:0] == 7'h13 || insn[6:0] == 7'h33 || (XLEN == 64 && (insn[6:0] == 7'h1b || insn[6:0] == 7'h3b)))
      && (insn[14:12] == 3'd1 || insn[14:12] == 3'd5) && (insn[31:26] == 0 || (insn[31:26] == 6'h10 && insn[14])) &&
      (!insn[25] || (XLEN == 64 && !insn[5] && !insn[3]));
    // Bit one distinguishes compressed control transfers after expansion.
    case (insn[6:0])
      7'h6f, 7'h6d: begin
        next_pc        = pc + XLEN'($signed({insn[31], insn[19:12], insn[20], insn[30:21], 1'b0}));
        result         = sequential_pc;
        predict_result = 1'b1;
      end
      7'h67, 7'h65: begin
        next_pc        = (lhs + imm) & ~XLEN'(1);
        predict_pc     = flow_known[insn[19:15]];
        result         = sequential_pc;
        predict_result = 1'b1;
      end
      7'h63, 7'h61: begin
        predict_pc = sources_known;
        case (insn[14:12])
          3'b000: begin
            taken = lhs == rhs;
          end
          3'b001: begin
            taken = lhs != rhs;
          end
          3'b100: begin
            taken = $signed(lhs) < $signed(rhs);
          end
          3'b101: begin
            taken = $signed(lhs) >= $signed(rhs);
          end
          3'b110: begin
            taken = lhs < rhs;
          end
          3'b111: begin
            taken = lhs >= rhs;
          end
          default: begin
            predict_pc = 1'b0;
          end
        endcase
        if (taken) begin
          next_pc = pc + XLEN'($signed({insn[31], insn[7], insn[30:25], insn[11:8], 1'b0}));
        end
      end
      7'h73: begin
        // Trap return and WFI may resume at a PC selected by privileged state.
        if (insn[14:12] == 0) begin
          predict_pc = 1'b0;
        end
      end
      7'h37, 7'h17: begin
        result = XLEN'($signed({insn[31:12], 12'b0}));
        if (insn[6:0] == 7'h17) begin
          result = pc + result;
        end
        predict_result = 1'b1;
      end
      7'h13, 7'h1b: begin
        if (insn[14:12] == 0) begin
          result         = lhs + imm;
          predict_result = flow_known[insn[19:15]];
        end else if (insn[6:0] == 7'h13) begin
          predict_result = flow_known[insn[19:15]];
          case (insn[14:12])
            3'b010: begin
              result = XLEN'($signed(lhs) < $signed(imm));
            end
            3'b011: begin
              result = XLEN'(lhs < imm);
            end
            3'b100: begin
              result = lhs ^ imm;
            end
            3'b110: begin
              result = lhs | imm;
            end
            3'b111: begin
              result = lhs & imm;
            end
            default: begin
              predict_result = 1'b0;
            end
          endcase
        end
      end
      7'h33, 7'h3b: begin
        if (insn[31:25] == 7'h01) begin
          result         = expected_m(insn, lhs, rhs);
          predict_result = sources_known;
        end else if (insn[14:12] == 0 && (insn[31:25] == 0 || insn[31:25] == 7'h20)) begin
          result         = insn[30] ? lhs - rhs : lhs + rhs;
          predict_result = sources_known;
        end else if (insn[6:0] == 7'h33 && insn[31:25] == 0) begin
          predict_result = sources_known;
          case (insn[14:12])
            3'b010: begin
              result = XLEN'($signed(lhs) < $signed(rhs));
            end
            3'b011: begin
              result = XLEN'(lhs < rhs);
            end
            3'b100: begin
              result = lhs ^ rhs;
            end
            3'b110: begin
              result = lhs | rhs;
            end
            3'b111: begin
              result = lhs & rhs;
            end
            default: begin
              predict_result = 1'b0;
            end
          endcase
        end
      end
      7'h0f, 7'h23, 7'h27: begin
        // Stores and ordering instructions never publish a GPR destination.
        if (sampled_we) begin
          $fatal(1, "* FAILED: store or fence published x%0d at PC %h", sampled_rd, pc);
        end
        if (insn[6:0] == 7'h0f) begin
          fence_checks <= fence_checks + 1;
        end
      end
      default: begin
        // Loads, CSR values and long-latency results seed later dependencies.
        predict_result = 1'b0;
      end
    endcase
    // Only observed writes seed operand versions. The checker never reads the DUT register file.
    if (count_op) begin
      result         = expected_count(insn, lhs);
      predict_result = flow_known[insn[19:15]];
    end else if (shift_op) begin
      result         = expected_shift(insn, lhs, insn[5] ? rhs : imm);
      predict_result = insn[5] ? sources_known : flow_known[insn[19:15]];
    end
    if (insn[6:0] == 7'h1b || insn[6:0] == 7'h3b) begin
      result = XLEN'($signed(result[31:0]));
    end
    if (predict_result && insn[11:7] != 0) begin
      if (!sampled_we || sampled_data[XLEN-1:0] !== result) begin
        $fatal(1, "* FAILED: commit dependency PC %h x%0d expected %h observed %h we=%b", pc, insn[11:7], result,
               sampled_data, sampled_we);
      end
      // Counts and shifts retire on the primary lane, so these bins increment at most once per cycle.
      if (count_op || shift_op) begin
        if (count_op) begin
          count_checks <= count_checks + 1;
        end else begin
          shift_checks <= shift_checks + 1;
        end
        if (older_source[insn[19:15]] || (shift_op && insn[5] && older_source[insn[24:20]])) begin
          older_checks <= older_checks + 1;
        end
        if (younger_source[insn[19:15]] || (shift_op && insn[5] && younger_source[insn[24:20]])) begin
          younger_checks <= younger_checks + 1;
        end
      end
      if (secondary) begin
        second_result_checks <= second_result_checks + 1;
      end else begin
        result_checks <= result_checks + 1;
      end
      if ((insn[6:0] == 7'h33 || insn[6:0] == 7'h3b) && insn[31:25] == 7'h01) begin
        if (insn[14]) begin
          division_checks <= division_checks + 1;
        end else begin
          multiply_checks <= multiply_checks + 1;
        end
      end
    end
    if (sampled_we) begin
      flow_registers[sampled_rd] <= sampled_data[XLEN-1:0];
      flow_known[sampled_rd]     <= 1'b1;
      older_source[sampled_rd]   <= mon_commit2_valid && !secondary;
      younger_source[sampled_rd] <= secondary;
    end
    // The following cycle starts after the last accepted slot.
    if (secondary || !mon_commit2_valid) begin
      flow_pc      <= next_pc;
      flow_valid   <= predict_pc;
      flow_context <= commit_vm;
    end
  endtask

  // Reconstruct both the original parcel and its canonical decoded form.
  task automatic check_pair_image(input logic [XLEN-1:0] pc,  // Virtual address of this slot.
                                  input logic [31:0] raw,  // Original bytes, zero extended for RVC.
                                  input logic [31:0] expanded);  // Expanded instruction passed to the observer.
    logic [31:0] image;
    logic [31:0] decoded;
    image   = read_instruction(pc);
    decoded = image;
    if (image[1:0] != 2'b11) begin
      image[31:16] = '0;
      decoded      = expected_c(image[15:0]);
    end
    if (raw !== image || expanded !== decoded) begin
      $fatal(1, "* FAILED: paired image mismatch at PC %h raw=%h decoded=%h", pc, raw, expanded);
    end
  endtask

  // Compare the second event with the older instruction on this clock.
  // WAR is legal because both sources are read before any destination changes.
  task automatic check_pair;
    // The primary parcel determines the next sequential PC for this pair.
    logic            compact;
    logic [XLEN-1:0] adjacent;
    if (!mon_wb_valid || !mon_commit_we || mon_commit_trap || mon_commit_interrupt) begin
      $fatal(1, "* FAILED: younger commit without eligible primary");
    end
    if ((^{mon_wb_instr, mon_wb_pc, mon_commit_raw, mon_commit2_instr, mon_commit2_pc, mon_commit2_raw, mon_commit2_rd,
           mon_commit2_data, mon_commit2_order}) === 1'bx) begin
      $fatal(1, "* FAILED: unknown paired retirement");
    end
    if (mon_commit2_order !== expected_commit_order + 64'd1) begin
      $fatal(1, "* FAILED: younger order %h after %h", mon_commit2_order, mon_commit_order);
    end
    if (!pair_alu(mon_wb_instr) || !pair_alu(mon_commit2_instr) || mon_commit2_rd !== mon_commit2_instr[11:7]) begin
      $fatal(1, "* FAILED: ineligible paired ALU operation %h %h", mon_wb_instr, mon_commit2_instr);
    end
    if (mon_commit_rd == mon_commit2_rd || mon_commit_rd == mon_commit2_instr[19:15] ||
        (mon_commit2_instr[6:0] == 7'h33 && mon_commit_rd == mon_commit2_instr[24:20])) begin
      $fatal(1, "* FAILED: RAW or WAW hazard in paired retirement at PC %h", mon_wb_pc);
    end
    compact  = mon_commit_raw[1:0] != 2'b11;
    adjacent = mon_wb_pc[XLEN-1:0] + (compact ? XLEN'(2) : XLEN'(4));
    if (compact != (mon_commit2_raw[1:0] != 2'b11) || mon_commit2_pc !== 64'(adjacent)) begin
      $fatal(1, "* FAILED: inconsistent paired width or next PC %h after %h", mon_commit2_pc, mon_wb_pc);
    end
    check_pair_image(mon_wb_pc[XLEN-1:0], mon_commit_raw, mon_wb_instr);
    check_pair_image(adjacent, mon_commit2_raw, mon_commit2_instr);
    pair_checks <= pair_checks + 1;
    if (compact) begin
      compact_pairs <= compact_pairs + 1;
    end
    if (mon_commit2_rd == mon_wb_instr[19:15] ||
        (mon_wb_instr[6:0] == 7'h33 && mon_commit2_rd == mon_wb_instr[24:20])) begin
      war_pairs <= war_pairs + 1;
    end
  endtask

  // Validate effects and ordering on the same rising edge as instruction sampling.
  // Idle cycles and synchronous traps must leave the retirement ordinal unchanged.
  task automatic check_commit;
    if ((^{mon_wb_valid, mon_commit_trap, mon_commit_interrupt, mon_commit_we, mon_commit2_valid, mon_commit2_we}) ===
        1'bx) begin
      $fatal(1, "* FAILED: unknown commit control");
    end
    if (mon_commit2_we !== mon_commit2_valid) begin
      $fatal(1, "* FAILED: invalid secondary write qualifier");
    end
    if (mon_commit2_valid) begin
      // Validate both slots before either result updates the predictor.
      check_pair();
    end
    if (mon_commit_order !== expected_commit_order) begin
      $fatal(1, "* FAILED: commit order %h expected %h", mon_commit_order, expected_commit_order);
    end
    if (mon_commit_interrupt && (mon_wb_valid || mon_commit_trap)) begin
      $fatal(1, "* FAILED: asynchronous redirect overlaps a retirement or synchronous trap");
    end
    if (mon_commit_trap) begin
      if (mon_wb_valid || (^mon_commit_exception) === 1'bx || mon_commit_exception == 0) begin
        $fatal(1, "* FAILED: invalid commit trap %h at PC %h", mon_commit_exception, mon_wb_pc);
      end
    end
    if (mon_commit_we) begin
      if (!mon_wb_valid || (^{mon_commit_rd, mon_commit_data}) === 1'bx || mon_commit_rd == 0 ||
          mon_commit_rd !== mon_wb_instr[11:7]) begin
        $fatal(1, "* FAILED: invalid commit write x%0d at PC %h", mon_commit_rd, mon_wb_pc);
      end
    end
  endtask

  // Decode the directed program independently of rename and issue. Blocking
  // updates in this monitor consume the older lane before the younger lane.
  task automatic check_recovery_slot(input logic secondary);  // Select one of the simultaneous retirements.
    logic [XLEN-1:0] pc;
    logic [XLEN-1:0] result;
    logic [    31:0] raw;
    logic [     4:0] rd;
    logic            we;
    logic [     4:0] expected_rd;
    pc     = secondary ? mon_commit2_pc[XLEN-1:0] : mon_wb_pc[XLEN-1:0];
    result = secondary ? mon_commit2_data[XLEN-1:0] : mon_commit_data[XLEN-1:0];
    raw    = secondary ? mon_commit2_raw : mon_commit_raw;
    rd     = secondary ? mon_commit2_rd : mon_commit_rd;
    we     = secondary ? mon_commit2_we : mon_commit_we;
    if (pc >= BASE + 'h50 && pc < BASE + 'hf0) begin
      // Ten rounds increment x8 through x15. Every lane must both retire and
      // publish its own result, even after the five-bit tag has wrapped.
      expected_rd = 8 + (p1_compact % 8);
      if (pc !== BASE + 'h50 + 2 * p1_compact || raw[15:0] !== {4'b0, expected_rd, 7'h05} || we !== 1'b1 ||
          rd !== expected_rd || result !== XLEN'(1 + p1_compact / 8)) begin
        $fatal(1, "* FAILED: compressed slot %0d pc=%h rd=%0d data=%h", p1_compact, pc, rd, result);
      end
      p1_compact = p1_compact + 1;
    end
    if (pc >= BASE + 'hf0 && pc <= BASE + 'h108) begin
      // The first ADD consumes two final increments. Each later ADD reads
      // the previous x5 and the next completed accumulator.
      if (pc !== BASE + 'hf0 + 4 * p1_sums || we !== 1'b1 || rd !== 5 || result !== XLEN'(20 + 10 * p1_sums)) begin
        $fatal(1, "* FAILED: dependent sum %0d pc=%h data=%h", p1_sums, pc, result);
      end
      p1_sums = p1_sums + 1;
    end
    case (pc - BASE)
      'h110: begin
        p1_events[0] = 1'b1;
      end
      'h11c: begin
        p1_events[1] = 1'b1;
      end
      'h120: begin
        if (we !== 1'b1 || rd !== 7 || result !== BASE + 'h124) begin
          $fatal(1, "* FAILED: wrong link register");
        end
        p1_events[2] = 1'b1;
      end
      'h12c: begin
        p1_events[3] = 1'b1;
      end
      'h138, 'h13c: begin
        if (we !== 1'b1 || rd !== 28 || result !== (pc[2] ? 81 : 80)) begin
          $fatal(1, "* FAILED: stale load consumer");
        end
        p1_events[4+pc[2]] = 1'b1;
      end
      'h114, 'h118, 'h124, 'h128, 'h14c, 'h150, 'h154: begin
        $fatal(1, "* FAILED: cancelled PC retired at %h", pc);
      end
      'h158: begin
        p1_events[6] = 1'b1;
      end
      'h310: begin
        if (we !== 1'b1 || rd !== 15 || result !== BASE + 'h14c) begin
          $fatal(1, "* FAILED: incorrect mepc");
        end
        p1_events[7] = 1'b1;
      end
      'h320: begin
        if (we !== 1'b1 || rd !== 12 || result !== XLEN'(32'hc000_1073)) begin
          $fatal(1, "* FAILED: original instruction lost from mtval");
        end
        p1_events[8] = 1'b1;
      end
      default: begin
        // Remaining instructions are checked by the general commit model.
      end
    endcase
  endtask

  // Check accepted bus effects, including wrong-path stores that never
  // reach retirement. RV64 stores to offset four use the upper data lanes.
  task automatic check_recovery_transfer;
    // Select the addressed 32-bit lane on either bus width.
    logic [31:0] payload;
    payload = data_write >> (8 * (data_addr % WORD_BYTES));
    if (data_size !== 3'd2) begin
      $fatal(1, "* FAILED: incorrect recovery transfer width");
    end
    case (p1_transfers)
      0: begin
        if (data_we !== 1'b1 || data_addr !== BASE + 'h800 || payload !== 80) begin
          $fatal(1, "* FAILED: bad sum store");
        end
      end
      1: begin
        if (data_we !== 1'b0 || data_addr !== BASE + 'h800) begin
          $fatal(1, "* FAILED: bad forwarded load");
        end
      end
      2: begin
        if (data_we !== 1'b1 || data_addr !== BASE + 'h804 || payload !== 81) begin
          $fatal(1, "* FAILED: bad dependent store");
        end
      end
      3: begin
        if (data_we !== 1'b1 || data_addr !== TOHOST || payload !== 1) begin
          $fatal(1, "* FAILED: bad completion store");
        end
      end
      default: begin
        $fatal(1, "* FAILED: extra native transfer during recovery");
      end
    endcase
    p1_transfers = p1_transfers + 1;
  endtask

  // Check bus effects, the faulting instruction and both retirement slots on each recovery cycle.
  always @(posedge clk or negedge rst_n) begin : p_directed_recovery
    if (!rst_n) begin
      p1_compact   = 0;
      p1_sums      = 0;
      p1_events    = '0;
      p1_traps     = 0;
      p1_transfers = 0;
    end else if (P1_CHECK != 0) begin
      if (cycles > 4000 || P1_CHECK != 1) begin
        $fatal(1, "* FAILED: directed recovery timeout or mode");
      end
      if (data_req) begin
        check_recovery_transfer();
      end
      if (mon_commit_trap) begin
        if (mon_wb_pc[XLEN-1:0] !== BASE + 'h14c || mon_commit_raw !== 32'hc000_1073 || mon_commit_exception !== 4 ||
            mon_commit_we !== 1'b0 || mon_commit2_valid !== 1'b0) begin
          $fatal(1, "* FAILED: imprecise illegal instruction");
        end
        p1_traps = p1_traps + 1;
      end
      if (mon_wb_valid) begin
        check_recovery_slot(1'b0);
      end
      if (mon_commit2_valid) begin
        check_recovery_slot(1'b1);
      end
    end
  end

  // The trace must demonstrate recovery, not just reach a passing host store.
  task automatic finish_recovery;
    if (p1_compact != 80 || p1_sums != 7 || p1_events !== '1 || p1_traps != 1 || p1_transfers != 4 ||
        compact_pairs == 0 || second_result_checks == 0) begin
      $fatal(1, "* FAILED: recovery coverage compact=%0d pairs=%0d sums=%0d events=%h traps=%0d transfers=%0d",
             p1_compact, compact_pairs, p1_sums, p1_events, p1_traps, p1_transfers);
    end
`ifndef PU_RISCV_XSIM_TAPS
    if (p1_wraps < 3 || occupied_flushes == 0 || cancelled_tags == 0) begin
      $fatal(1, "* FAILED: incomplete tag recovery coverage");
    end
    $display("P1 ROB wraps=%0d occupied=%0d cancelled=%0d", p1_wraps, occupied_flushes, cancelled_tags);
`endif
    $display("P1 CHECK 12 compact=%0d pairs=%0d sums=%0d traps=%0d transfers=%0d cycles=%0d", p1_compact,
             compact_pairs, p1_sums, p1_traps, p1_transfers, cycles);
  endtask

  // Ignore any deasserted startup interval preceding the first reset pulse.
  always @(posedge clk or negedge rst_n) begin : p_commit_order
    if (!rst_n) begin
      commit_reset_seen     <= 1'b1;
      expected_commit_order <= '0;
      pair_checks           <= 0;
      compact_pairs         <= 0;
      war_pairs             <= 0;
      second_result_checks  <= 0;
      older_source          <= '0;
      younger_source        <= '0;
      shift_checks          <= 0;
      count_checks          <= 0;
      older_checks          <= 0;
      younger_checks        <= 0;
      flow_known            <= 32'd1;
      flow_registers[0]     <= '0;
      flow_valid            <= 1'b0;
      flow_checks           <= 0;
      result_checks         <= 0;
      multiply_checks       <= 0;
      division_checks       <= 0;
      fence_checks          <= 0;
    end else if (commit_reset_seen) begin
      // Check sequence continuity before updating the retained prediction.
      check_commit();
      if (mon_commit_trap || mon_commit_interrupt) begin
        flow_valid <= 1'b0;
      end else if (mon_wb_valid) begin
        // Advance the predictor only on accepted, nontrapping instructions.
        // Nonblocking register updates keep both source snapshots pre-commit.
        check_flow(1'b0);
        if (mon_commit2_valid) begin
          // Check the younger result before either nonblocking register update takes effect.
          check_flow(1'b1);
        end
      end
      if (mon_wb_valid) begin
        expected_commit_order <= expected_commit_order + (mon_commit2_valid ? 64'd2 : 64'd1);
      end
    end
  end

  // Record coverage at observable architectural boundaries. This block also
  // runs with mixed-language probes that expose only retirement data.
  always @(posedge clk or negedge rst_n) begin : p_recovery_coverage
    if (!rst_n) begin
      halt_samples      <= 0;
      debug_responses   <= 0;
      interrupt_samples <= 0;
      page_traps        <= 0;
      split_traps       <= 0;
      split_commits     <= 0;
    end else begin
      if (halt_request) begin
        halt_samples <= halt_samples + 1;
      end
      if (debug_write && debug_ack) begin
        debug_responses <= debug_responses + 1;
      end
      if (mon_commit_interrupt) begin
        interrupt_samples <= interrupt_samples + 1;
      end
      if (mon_commit_trap && mon_commit_exception[12]) begin
        page_traps <= page_traps + 1;
        if (mon_wb_pc[11:0] == 12'hffe) begin
          split_traps <= split_traps + 1;
        end
      end
      if (mon_wb_valid && mon_commit_raw[1:0] == 2'b11 && mon_wb_pc[11:0] == 12'hffe) begin
        split_commits <= split_commits + 1;
      end
    end
  end

`ifndef PU_RISCV_XSIM_TAPS
  // Reconstruct the ordered stream of allocations from the two RF slots.
  // Keep the generation bit so that reuse of a physical slot cannot match a
  // younger reservation. No result or readiness array from the DUT is used.
  logic [    31:0] live_tags;
  // Track issue, early execution and completion by live five-bit tag.
  logic [    31:0] issued_tags;
  logic [    31:0] quick_tags;
  logic [    31:0] ready_tags;
  logic [XLEN-1:0] live_pc     [0:31];
  logic [     4:0] oldest_tag;
  logic [     4:0] next_tag;

  // Reserve only empty physical slots and remember the architectural PC.
  task automatic reserve_tag(
    input logic [XLEN-1:0] pc  // Architectural instruction address.
      );
    if (live_tags[next_tag] || live_tags[next_tag^5'd16] || (^pc) === 1'bx) begin
      $fatal(1, "* FAILED: invalid reservation of tag %h at PC %h", next_tag, pc);
    end
    live_tags[next_tag]   = 1'b1;
    issued_tags[next_tag] = 1'b0;
    ready_tags[next_tag]  = 1'b0;
    live_pc[next_tag]     = pc;
    if (next_tag == 31) begin
      p1_wraps = p1_wraps + 1;
    end
    next_tag = next_tag + 5'd1;
  endtask

  // Each operation must use exactly one execution lane.
  task automatic issue_tag(input logic [4:0] tag,  // Physical slot including its generation bit.
                           input logic quick  // Select the fast lane.
                             );
    if (live_tags[tag] !== 1'b1 || issued_tags[tag] !== 1'b0) begin
      $fatal(1, "* FAILED: stale or duplicate issue of tag %h", tag);
    end
    issued_tags[tag] = 1'b1;
    quick_tags[tag]  = quick;
  endtask

  // Reject late responses from discarded instructions and duplicate returns.
  task automatic complete_tag(input logic [4:0] tag,  // Physical slot including its generation bit.
                              input logic quick  // Select the fast lane.
                                );
    if (live_tags[tag] !== 1'b1 || issued_tags[tag] !== 1'b1 || quick_tags[tag] !== quick ||
        ready_tags[tag] !== 1'b0) begin
      $fatal(1, "* FAILED: stale or duplicate completion of tag %h", tag);
    end
    ready_tags[tag] = 1'b1;
  endtask

  // A trap observes the oldest instruction. Its redirect invalidates the slot.
  task automatic check_oldest(input logic [XLEN-1:0] pc,  // Architectural instruction address.
                              input logic consume  // Remove the retiring instruction.
                                );
    if (live_tags[oldest_tag] !== 1'b1 || ready_tags[oldest_tag] !== 1'b1 || pc !== live_pc[oldest_tag]) begin
      $fatal(1, "* FAILED: imprecise retirement of tag %h at PC %h", oldest_tag, pc);
    end
    if (consume) begin
      live_tags[oldest_tag] = 1'b0;
      oldest_tag            = oldest_tag + 5'd1;
    end
  endtask

  // Scoreboard state belongs solely to this monitor. Apply retirement before
  // either return so that same-edge WB cannot prematurely authorize a commit.
  always @(posedge clk or negedge rst_n) begin : p_score_tags
    if (!rst_n) begin
      live_tags        = '0;
      issued_tags      = '0;
      ready_tags       = '0;
      quick_tags       = '0;
      oldest_tag       = '0;
      next_tag         = '0;
      p1_wraps         = 0;
      recovery_events  = 0;
      occupied_flushes = 0;
      cancelled_tags   = 0;
      debug_replays    = 0;
      dual_returns     = 0;
    end else begin
      if ((^{u_dut.ren_valid, u_dut.ren_pair, u_dut.sch_issue, u_dut.fast_issue, u_dut.wb_valid, u_dut.fast_publish,
             u_dut.frontend_flush, u_dut.commit_csr_we, u_dut.fp_dirty}) === 1'bx) begin
        $fatal(1, "* FAILED: unknown pipeline control");
      end
      if (u_dut.ren_tail !== next_tag || u_dut.rob_head !== oldest_tag || u_dut.rob_count > 16 || u_dut.mq_count > 4 ||
          u_dut.fetch_count > 4) begin
        $fatal(1, "* FAILED: queue identity or capacity violation");
      end
      if (data_req && (u_dut.memory_owned !== 1'b1 || u_dut.memory_tag !== oldest_tag || u_dut.mq_match !== 1'b1 ||
                       live_tags[oldest_tag] !== 1'b1)) begin
        $fatal(1, "* FAILED: memory request without a live head reservation");
      end
      if ((u_dut.commit_csr_we || u_dut.fp_dirty) && !mon_wb_valid) begin
        $fatal(1, "* FAILED: speculative architectural side effect");
      end
      if (mon_wb_valid || mon_commit_trap) begin
        check_oldest(mon_wb_pc[XLEN-1:0], mon_wb_valid);
        if (mon_commit2_valid) begin
          check_oldest(mon_commit2_pc[XLEN-1:0], 1'b1);
        end
      end
      if (u_dut.frontend_flush) begin
        if (u_dut.ren_valid || u_dut.sch_issue || u_dut.fast_issue || u_dut.fast_publish) begin
          $fatal(1, "* FAILED: issued, reserved or published during recovery");
        end
        recovery_events = recovery_events + 1;
        if (u_dut.debug_replay) begin
          debug_replays = debug_replays + 1;
        end
        if (u_dut.rob_count > 1) begin
          occupied_flushes = occupied_flushes + 1;
        end
        if (u_dut.pipeline_redirect || u_dut.du_flush) begin
          cancelled_tags = cancelled_tags + $countones(live_tags);
          live_tags      = '0;
          oldest_tag     = next_tag;
        end else begin
          // The resolving branch retains its own slot and possible link write.
          if (live_tags[oldest_tag] !== 1'b1 || u_dut.ex_pc !== live_pc[oldest_tag]) begin
            $fatal(1, "* FAILED: redirect from a non-head operation");
          end
          cancelled_tags = cancelled_tags + $countones(live_tags) - 1;
          live_tags      = 32'd1 << oldest_tag;
          next_tag       = oldest_tag + 5'd1;
        end
      end else begin
        if (u_dut.wb_valid) begin
          complete_tag(u_dut.wb_tag, 1'b0);
        end
        if (u_dut.fast_publish) begin
          complete_tag(u_dut.fast_wb_tag, 1'b1);
          if (u_dut.wb_valid) begin
            dual_returns = dual_returns + 1;
          end
        end
        if (u_dut.sch_issue) begin
          issue_tag(u_dut.sch_head, 1'b0);
        end
        if (u_dut.fast_issue) begin
          issue_tag(u_dut.fast_tag, 1'b1);
        end
        if (u_dut.ren_valid) begin
          reserve_tag(u_dut.rf_pc);
          if (u_dut.ren_pair) begin
            reserve_tag(u_dut.rf2_pc);
          end
        end
      end
    end
  end
`endif

  // Observe retirement directly at the core boundary.
`ifdef PU_RISCV_VHDL
  // Use the VHDL observation point for retired instructions.
  wire retiring = mon_wb_valid;
`else
  // Use only architectural retirement events from the selected core.
  wire retiring = u_dut.commit_valid;
`endif

`ifdef PU_RISCV_OBSERVER
  // Pass retirement and terminal software status to the local observer.
  pu_riscv_observer #(
    .P1_CHECK(P1_CHECK)
  ) u_observer (
    .valid2_i(mon_commit2_valid && !host_done),
    .pc2_i   (mon_commit2_pc),
    .instr2_i(mon_commit2_instr),
    .clk_i   (observer_clk),
    .rst_ni  (rst_n),
    // The completion sample terminates the trace before any further retirement.
    .valid_i (retiring && !(host_done)),
    .trap_i  (mon_commit_trap && !host_done),
    .irq_i   (mon_commit_interrupt && !host_done),
`ifdef PU_RISCV_VHDL
    .pc_i    (mon_wb_pc),
    .instr_i (mon_wb_instr),
`else
    .pc_i    (64'(u_dut.commit_pc)),
    .instr_i (u_dut.commit_instr),
`endif
    .done_i  (host_done),
    .status_i(status)
  );
`endif

`ifdef PU_RISCV_OBSERVER
  // Check every observer sample against the core commit record.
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
        raw_pc          = 64'(u_dut.commit_pc);
        raw_instruction = u_dut.commit_instr;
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

`ifdef PU_RISCV_OBSERVER
  // Check that no younger event was dropped between the core and its observer.
  always @(posedge clk) begin : p_check_secondary
    if (rst_n && commit_reset_seen) begin
      if (u_observer.valid2_i !== (mon_commit2_valid && !host_done) || (
          u_observer.valid2_i && {u_observer.pc2_i, u_observer.instr2_i} !== {mon_commit2_pc, mon_commit2_instr})) begin
        $fatal(1, "* FAILED: core secondary observation mismatch");
      end
    end
  end
`endif

  // Keep the final store inside the observed stream. At the following falling
  // edge, NBA updates and passive trace writers have completed for both lanes.
  always @(negedge clk) begin : p_report_alu_checks
    if (rst_n && host_done) begin
      if (P1_CHECK != 0) begin
        finish_recovery();
      end
      if (transfer_pending !== 1'b0 || transfer_count != 0 || pending !== '0 || data_req !== 1'b0 || status !== 32'd1 ||
          retired == 0) begin
        $fatal(1, "* FAILED: undrained native transaction at completion");
      end
      if ((P12_HALT_AT > 0 && (halt_samples == 0 || debug_responses != 1 || halt_request)) ||
          (P12_NMI_AT > 0 && interrupt_samples != 1) || (P12_IF_PAGE != 0 && page_traps == 0)) begin
        $fatal(1, "* FAILED: requested recovery stimulus did not reach retirement");
      end
      $display("Recovery checks halt=%0d irq=%0d page=%0d split_traps=%0d split_commits=%0d", halt_samples,
               interrupt_samples, page_traps, split_traps, split_commits);
`ifndef PU_RISCV_XSIM_TAPS
      if (P12_HALT_AT > 0 && debug_replays != 1) begin
        $fatal(1, "* FAILED: debug write did not replay the interrupted stream exactly once");
      end
      $display("ROB checks redirects=%0d occupied=%0d cancelled=%0d simultaneous=%0d debug_replays=%0d",
               recovery_events, occupied_flushes, cancelled_tags, dual_returns, debug_replays);
`endif
      $display("FP checks loads=%0d stores=%0d moves=%0d classes=%0d traps=%0d", fp_load_checks, fp_store_checks,
               fp_move_checks, fp_class_checks, fp_fault_checks);
      $display("Shift/count checks shifts=%0d counts=%0d older=%0d younger=%0d", shift_checks, count_checks,
               older_checks, younger_checks);
`ifndef PU_RISCV_OBSERVER
      $display("CORE retired=%0d reads=%0d stores=%0d cycles=%0d", retired, reads, stores, cycles);
      $display("* PASSED 1");
      $finish;
`endif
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
        retired <= retired + (mon_commit2_valid ? 2 : 1);
      end

    end
  end

  // Load before clocking the processor, then release reset between active edges.
  initial begin : p_run
    if ((XLEN != 32 && XLEN != 64) || MEM_LATENCY < 0) begin
      $fatal(1, "Unsupported XLEN or MEM_LATENCY");
    end
    $display("CORE RV%0d Test = %s", XLEN, HEX_FILE);
    if (FETCH_BITS != 32 && FETCH_BITS != 64) begin
      $fatal(1, "Unsupported FETCH_BITS");
    end
    observer_clk     = 1'b0;
    fetch_page_fault = 1'b0;
    clk              = 1'b0;
    rst_n            = 1'b0;
    parcel_valid     = '0;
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
    #1;
    // Complete the active pulse before blocking subsequent core clocks.
    if (!rst_n || !host_done || clk) begin
      clk = ~clk;
    end
    observer_clk = ~observer_clk;
  end
  // Keep the address space aligned with architectural retirement through stalls.
  always @(posedge clk) begin : p_track_context
    if (!mon_vm_ex_stall) begin
      ex_vm <= {mon_vm_prv, mon_vm_satp};
    end
    if (!mon_vm_wb_stall) begin
      mem_vm <= ex_vm;
      wb_vm  <= mem_vm;
    end
    // COMMIT observes the prior WB record even if the next operation stalls.
    commit_vm <= wb_vm;
  end

  // Independently walk the page tables held in the program RAM. A malformed
  // or non-executable mapping cannot account for a retired instruction.
  function automatic logic [XLEN-1:0] map_fetch(
  // Virtual halfword byte address.
                                                input logic [XLEN-1:0] address);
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
    if ((^commit_vm) === 1'bx) begin
      $fatal(1, "* FAILED: unknown privilege or SATP at retirement");
    end
    if (commit_vm[65:64] != 3 && commit_vm[XLEN-1]) begin
      if (XLEN == 64 && commit_vm[63:60] != 8) begin
        $fatal(1, "* FAILED: expected Sv39 translation");
      end
      vpn_bits = XLEN == 64 ? 9 : 10;
      root     = XLEN == 64 ? {8'b0, commit_vm[43:0], 12'b0} : {30'b0, commit_vm[21:0], 12'b0};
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
          if (!pte[3] || !pte[6] || ((commit_vm[65:64] == 0) != pte[4]) || (root & page_mask) != 0 ||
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
  function automatic logic [31:0] read_instruction(
  // Virtual PC at retirement.
                                                   input logic [XLEN-1:0] pc);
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
  function automatic logic [31:0] expected_c(
  // Raw instruction halfword before decompression.
                                             input logic [15:0] h);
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
