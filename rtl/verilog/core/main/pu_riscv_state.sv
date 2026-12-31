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
//              Privileged state and control registers                        //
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

import pu_riscv_verilog_pkg::*;

// Maintain privilege state, control registers and trap handling.
module pu_riscv_state #(
  // Processor word size and associated interface widths.
  parameter            XLEN           = 64,
  parameter            FLEN           = 64,
  parameter            ILEN           = 64,
  parameter            EXCEPTION_SIZE = 16,
  parameter [XLEN-1:0] PC_INIT        = 'h200,

  // Register file and ISA configuration.
  parameter IS_RV32E = 0,
  parameter HAS_RVN  = 0,
  parameter HAS_RVC  = 1,
  parameter HAS_FPU  = 1,
  parameter HAS_MMU  = 1,
  parameter HAS_RVM  = 1,
  parameter HAS_RVA  = 1,
  parameter HAS_RVB  = 1,
  parameter HAS_RVT  = 0,
  parameter HAS_RVP  = 0,
  parameter HAS_EXT  = 0,

  // Privilege levels available to software.
  parameter HAS_USER  = 1,
  parameter HAS_SUPER = 1,
  parameter HAS_HYPER = 0,

  // Reset values for interrupt and trap vectors.
  parameter MNMIVEC_DEFAULT = PC_INIT - 'h004,
  parameter MTVEC_DEFAULT   = PC_INIT - 'h040,
  parameter HTVEC_DEFAULT   = PC_INIT - 'h080,
  parameter STVEC_DEFAULT   = PC_INIT - 'h0C0,
  parameter UTVEC_DEFAULT   = PC_INIT - 'h100,

  // Processor identification fields.
  parameter JEDEC_BANK            = 9,
  parameter JEDEC_MANUFACTURER_ID = 'h8a,

  parameter PMP_CNT = 16,  // number of PMP CSR blocks (max.16)
  parameter HARTID  = 0    // hardware thread-id
) (
  // Reset and clock inputs.
  input rstn,
  input clk,

  // Address and instruction entering execution.
  input [XLEN-1:0] id_pc,
  input            id_bubble,
  input [ILEN-1:0] id_instr,
  input            id_stall,

  // Branch resolution and pipeline redirection.
  input                 bu_flush,
  input      [XLEN-1:0] bu_nxt_pc,
  output reg            st_flush,
  output reg [XLEN-1:0] st_nxt_pc,

  // Writeback address and retirement metadata.
  input [XLEN          -1:0] wb_pc,
  input                      wb_bubble,
  input [ILEN          -1:0] wb_instr,
  input [EXCEPTION_SIZE-1:0] wb_exception,
  input [XLEN          -1:0] wb_badaddr,

  // Pending interrupt and privilege information.
  output reg                         st_interrupt,
  output reg [        1:0]           st_prv,         // Privilege level
  output reg [        1:0]           st_xlen,        // Active Architecture
  output                             st_tvm,         // trap on satp access or SFENCE.VMA
  output                             st_tw,          // trap on WFI (after time >=0)
  output                             st_tsr,         // trap SRET
  output     [XLEN   -1:0]           st_mcounteren,
  output     [XLEN   -1:0]           st_scounteren,
  output     [PMP_CNT-1:0][     7:0] st_pmpcfg,
  output     [PMP_CNT-1:0][XLEN-1:0] st_pmpaddr,

  // interrupts (3=M-mode, 0=U-mode)
  input [3:0] ext_int,   // external interrupt (per privilege mode; determined by PIC)
  input       ext_tint,  // machine timer interrupt
  input       ext_sint,  // machine software interrupt (for ipi)
  input       ext_nmi,   // non-maskable interrupt

  // CSR interface
  input      [              11:0] ex_csr_reg,
  input                           ex_csr_we,
  input      [XLEN          -1:0] ex_csr_wval,
  output reg [XLEN          -1:0] st_csr_rval,

  // Debug interface
  input                  du_stall,
  input                  du_flush,
  input                  du_we_csr,
  input       [XLEN-1:0] du_dato,         // output from debug unit
  input       [    11:0] du_addr,
  input       [    31:0] du_ie,
  output      [    31:0] du_exceptions,
  output wire [XLEN+4:0] vm_context_o,
  input       [     4:0] fp_flags,
  input                  fp_dirty,
  output      [     4:0] fp_control,
  output wire            irq_hold,
  output wire            trigger_enable,
  // Optional second integer retirement for a dual-issue core.
  input  wire            wb_second
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  // Width of the extension field above the base word.
  localparam EXT_XLEN = (XLEN > 32) ? XLEN - 32 : 32;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  // Floating Point registers
  logic [2 : 0] csr_fcsr_rm;
  logic [4 : 0] csr_fcsr_flags;

  // Floating-point control and status fields.
  logic [7 : 0] csr_fcsr;

  // User trap setup
  logic [XLEN -1:0] csr_utvec;

  // User trap handler
  logic [XLEN -1:0] csr_uscratch;  // scratch register
  logic [XLEN -1:0] csr_uepc;  // exception program counter
  logic [XLEN -1:0] csr_ucause;  // trap cause
  logic [XLEN -1:0] csr_utval;  // bad address

  // Supervisor

  // Supervisor trap setup
  logic [XLEN -1:0] csr_stvec;  // trap handler base address
  logic [XLEN -1:0] csr_scounteren;  // Enable performance counters for lower privilege level
  logic [XLEN -1:0] csr_sedeleg;  // trap delegation register

  // Supervisor trap handler
  logic [XLEN -1:0] csr_sscratch;  // scratch register
  logic [XLEN -1:0] csr_sepc;  // exception program counter
  logic [XLEN -1:0] csr_scause;  // trap cause
  logic [XLEN -1:0] csr_stval;  // bad address

  // Supervisor protection and Translation
  logic [XLEN -1:0] csr_satp;  // Address translation & protection

  // Hypervisor
  // Hypervisor Trap Setup
  logic [XLEN-1:0] csr_htvec;  // trap handler base address

  // Hypervisor trap handler
  logic [XLEN-1:0] csr_hepc;  // exception program counter
  logic [XLEN-1:0] csr_hcause;  // trap cause
  logic [XLEN-1:0] csr_htval;  // bad address

  // Hypervisor protection and Translation
  // TBD per spec v1.7, somewhat defined in 1.9, removed in 1.10

  // Machine
  logic [7 : 0] csr_mvendorid_bank;  // Vendor-ID
  logic [6 : 0] csr_mvendorid_offset;  // Vendor-ID

  logic [14 : 0] csr_mvendorid;

  logic [XLEN -1:0] csr_marchid;  // Architecture ID
  logic [   31 : 0] csr_mimpid;  // Revision number
  logic [XLEN -1:0] csr_mhartid;  // Hardware Thread ID

  // Machine Trap Setup
  logic         csr_mstatus_sd;
  logic [1 : 0] csr_mstatus_sxl;  // S-Mode XLEN
  logic [1 : 0] csr_mstatus_uxl;  // U-Mode XLEN
  logic [4 : 0] csr_mstatus_vm;  // virtualisation management
  logic         csr_mstatus_tsr;
  logic         csr_mstatus_tw;
  logic         csr_mstatus_tvm;
  logic         csr_mstatus_mxr;
  logic         csr_mstatus_sum;
  logic         csr_mstatus_mprv;  // memory privilege

  logic [1 : 0] csr_mstatus_xs;  // user extension status
  logic [1 : 0] csr_mstatus_fs;  // floating point status

  logic [1 : 0] csr_mstatus_mpp;
  logic [1 : 0] csr_mstatus_hpp;  // previous privilege levels
  logic         csr_mstatus_spp;  // supervisor previous privilege level
  logic         csr_mstatus_mpie;
  logic         csr_mstatus_hpie;
  logic         csr_mstatus_spie;
  logic         csr_mstatus_upie;  // previous interrupt enable bits
  logic         csr_mstatus_mie;
  logic         csr_mstatus_hie;
  logic         csr_mstatus_sie;
  logic         csr_mstatus_uie;  // interrupt enable bits (per privilege level)

  logic [ 1 : 0] csr_misa_base;  // Machine ISA
  logic [25 : 0] csr_misa_extensions;

  // Machine ISA and extension fields.
  logic [27 : 0] csr_misa;

  logic [XLEN -1:0] csr_mnmivec;  // ROALOGIC NMI handler base address
  logic [XLEN -1:0] csr_mtvec;  // trap handler base address
  logic [XLEN -1:0] csr_mcounteren;  // Enable performance counters for lower level
  logic [XLEN -1:0] csr_medeleg;  // Exception delegation
  logic [XLEN -1:0] csr_mideleg;  // Interrupt delegation

  logic [11 : 0] csr_mie;  // interrupt enable

  // Machine trap handler
  logic [XLEN -1:0] csr_mscratch;  // scratch register
  logic [XLEN -1:0] csr_mepc;  // exception program counter
  logic [XLEN -1:0] csr_mcause;  // trap cause
  logic [XLEN -1:0] csr_mtval;  // bad address

  logic [11 : 0] csr_mip;  // interrupt pending

  // Machine protection and Translation
  // Reserve every CSR slot so a reduced PMP_CNT still reads zeros in absent lanes.
  wire [ 15:0][     7:0] csr_pmpcfg;
  wire [ 15:0][XLEN-1:0] csr_pmpaddr;
  wire [127:0]           packed_pmpcfg = csr_pmpcfg;

  // Machine counters/Timers

  logic [63 : 0] csr_mcycle;
  logic [63 : 0] rtc_ticks;

  // Count instructions that retire without an exception.
  logic [63 : 0] csr_minstret;

  // Select register width for CSR accesses.
  logic is_rv32;
  logic is_rv32e;
  logic is_rv64;
  logic is_rv128;
  logic has_rvc;
  logic has_fpu;
  logic has_fpud;
  logic has_fpuq;
  logic has_decfpu;
  logic has_mmu;
  logic has_muldiv;
  logic has_amo;
  logic has_bm;
  logic has_tmem;
  logic has_simd;
  logic has_n;
  logic has_u;
  logic has_s;
  logic has_h;
  logic has_ext;

  logic [127:0] mstatus;  // mstatus is special (can be larger than 32bits)

  logic soft_seip;  // software supervisor-external-interrupt
  logic soft_ueip;  // software user-external-interrupt

  logic take_interrupt;
  logic nmi_sample;
  logic nmi_pending;
  // Preserve rising edges blocked by debug until the core can take the NMI.
  wire  nmi_request = nmi_pending || (ext_nmi && !nmi_sample);
  // The core supplies the next unissued PC and inhibits entry until older work drains.
  wire  entry_ready;
  assign entry_ready = !id_stall && !id_bubble && !bu_flush && !st_flush && !du_stall && !du_flush && !(|wb_exception);
  // Dispatch a retained non-maskable request at the next clean boundary.
  wire         take_nmi = nmi_request && entry_ready;
  // The machine trap stack saves the trigger gate independently of MIE.
  logic        trigger_mte;
  logic        trigger_mpte;
  // CY and IR suspend automatic counter updates independently.
  logic [ 2:0] csr_mcountinhibit;
  // Debug writes select their own address even if the CSR read port is busy.
  wire  [11:0] write_address = du_we_csr ? du_addr : ex_csr_reg;

  // Pending interrupt and privilege information.
  logic [11:0] st_int;
  logic [ 3:0] interrupt_cause;
  logic [ 3:0] trap_cause;

  // Mux for debug-unit
  logic [     11:0] csr_raddr;  // CSR read address
  logic [XLEN -1:0] csr_wval;  // CSR write value

  genvar idx;  // a-z are used by 'misa'

  // Environment controls authorize block zero in less privileged modes.
  logic m_cbze;
  logic s_cbze;
  // Explicit floating-point CSR writes mark the floating-point state dirty.
  wire  fp_csr_we;
  assign fp_csr_we = has_fpu && (ex_csr_we || du_we_csr) &&
    (write_address == FFLAGS || write_address == FRM || write_address == FCSR);
  // Global interrupt enable is determined by the target privilege, not the source.
  wire        machine_enabled = st_prv < PRV_M || (st_prv == PRV_M && csr_mstatus_mie);
  wire        supervisor_enabled = st_prv < PRV_S || (st_prv == PRV_S && csr_mstatus_sie);
  // Suppress interrupts intercepted by the debug unit.
  wire [11:0] pending_irq = st_int & ~du_ie[27:16];
  //////////////////////////////////////////////////////////////////////////////
  // Functions
  //////////////////////////////////////////////////////////////////////////////

  // Select a trap cause from the exception vector.
  function [3:0] get_trap_cause;
    // Candidates for trap selection.
    input [EXCEPTION_SIZE-1:0] exception;
    // Fetch address triggers precede fetch faults. Data alignment is checked before translation.
    begin
      if (exception[3]) begin
        get_trap_cause = 4'd3;
      end else if (exception[12]) begin
        get_trap_cause = 4'd12;
      end else if (exception[1]) begin
        get_trap_cause = 4'd1;
      end else if (exception[2]) begin
        get_trap_cause = 4'd2;
      end else if (exception[0]) begin
        get_trap_cause = 4'd0;
      end else if (exception[8]) begin
        get_trap_cause = 4'd8;
      end else if (exception[9]) begin
        get_trap_cause = 4'd9;
      end else if (exception[10]) begin
        get_trap_cause = 4'd10;
      end else if (exception[11]) begin
        get_trap_cause = 4'd11;
      end else if (exception[4]) begin
        get_trap_cause = 4'd4;
      end else if (exception[6]) begin
        get_trap_cause = 4'd6;
      end else if (exception[13]) begin
        get_trap_cause = 4'd13;
      end else if (exception[15]) begin
        get_trap_cause = 4'd15;
      end else if (exception[5]) begin
        get_trap_cause = 4'd5;
      end else if (exception[7]) begin
        get_trap_cause = 4'd7;
      end else begin
        get_trap_cause = 4'd0;
      end
    end
  endfunction

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  assign fp_control = {
    st_prv == PRV_M || (m_cbze && (st_prv == PRV_S || !has_s || s_cbze)), has_fpu && |csr_mstatus_fs, csr_fcsr_rm
  };

  // Accrue exceptions until an explicit write replaces the selected field.
  always @(posedge clk or negedge rstn) begin : p_fp_environment
    if (!rstn) begin
      csr_fcsr_rm    <= '0;
      csr_fcsr_flags <= '0;
      m_cbze         <= 1'b0;
      s_cbze         <= 1'b0;
    end else begin
      if (has_fpu && fp_dirty) begin
        csr_fcsr_flags <= csr_fcsr_flags | fp_flags;
      end
      if (ex_csr_we || du_we_csr) begin
        case (write_address)
          FFLAGS: begin
            if (has_fpu) begin
              csr_fcsr_flags <= csr_wval[4:0];
            end
          end
          FRM: begin
            if (has_fpu) begin
              csr_fcsr_rm <= csr_wval[2:0];
            end
          end
          FCSR: begin
            if (has_fpu) begin
              csr_fcsr_flags <= csr_wval[4:0];
              csr_fcsr_rm    <= csr_wval[7:5];
            end
          end
          12'h30a: begin
            if (du_we_csr || st_prv == PRV_M) begin
              m_cbze <= csr_wval[7];
            end
          end
          12'h10a: begin
            if (has_s && (du_we_csr || st_prv >= PRV_S)) begin
              s_cbze <= csr_wval[7];
            end
          end
          default: begin
          end
        endcase
      end
    end
  end

  assign csr_fcsr      = {csr_fcsr_rm, csr_fcsr_flags};
  assign csr_mvendorid = {csr_mvendorid_bank, csr_mvendorid_offset};
  assign csr_misa      = {csr_misa_base, csr_misa_extensions};

  assign is_rv32   = (XLEN == 32);
  assign is_rv64   = (XLEN == 64);
  assign is_rv128  = (XLEN == 128);
  assign is_rv32e  = (IS_RV32E != 0) & is_rv32;
  assign has_n     = 1'b0;  // No corresponding execution or interrupt hardware.
  assign has_u     = (HAS_USER != 0);
  assign has_s     = (HAS_SUPER != 0) & has_u;
  // The disabled hypervisor has no writable trap vector.
  assign csr_htvec = '0;
  assign has_h     = 1'b0;  // (HAS_HYPER  !=   0) & has_s;   // No Hypervisor

  assign has_rvc    = (HAS_RVC != 0);
  assign has_fpu    = HAS_FPU != 0;
  assign has_fpuq   = (FLEN == 128) & has_fpu;
  assign has_fpud   = ((FLEN == 64) & has_fpu) | has_fpuq;
  assign has_decfpu = 1'b0;
  assign has_mmu    = (HAS_MMU != 0) & has_s;
  assign has_muldiv = (HAS_RVM != 0);
  assign has_amo    = (HAS_RVA != 0);
  assign has_bm     = (HAS_RVB != 0);
  assign has_tmem   = 1'b0;  // No corresponding execution or interrupt hardware.
  assign has_simd   = 1'b0;  // No corresponding execution or interrupt hardware.
  assign has_ext    = 1'b0;  // No corresponding execution or interrupt hardware.

  // The on-core timebase runs at the input clock, independent of MCYCLE writes.
  always @(posedge clk, negedge rstn) begin : p_timebase
    if (!rstn) begin
      rtc_ticks <= 64'd0;
    end else begin
      rtc_ticks <= rtc_ticks + 64'd1;
    end
  end

  // Mux address/data for Debug-Unit access
  assign csr_raddr = du_stall ? du_addr : ex_csr_reg;
  assign csr_wval  = du_we_csr ? du_dato : ex_csr_wval;

  // Priviliged Control Registers

  // mstatus has different values for RV32 and RV64/RV128
  // treat it here as though it is a 128bit register
  assign mstatus = {
    csr_mstatus_sd,
    {128 - 37{1'b0}},
    csr_mstatus_sxl,
    csr_mstatus_uxl,
    {9{1'b0}},
    csr_mstatus_tsr,
    csr_mstatus_tw,
    csr_mstatus_tvm,
    csr_mstatus_mxr,
    csr_mstatus_sum,
    csr_mstatus_mprv,
    csr_mstatus_xs,
    csr_mstatus_fs,
    csr_mstatus_mpp,
    2'b00,
    csr_mstatus_spp,
    csr_mstatus_mpie,
    1'b0,
    csr_mstatus_spie,
    csr_mstatus_upie,
    csr_mstatus_mie,
    1'b0,
    csr_mstatus_sie,
    csr_mstatus_uie
  };

  // Select the value read from the addressed CSR.
  always @(*) begin : p_st_csr_rval
    case (csr_raddr)
      MSTATUSH, MENVCFGH, MCONFIGPTR: begin
        st_csr_rval = '0;
      end
      MCOUNTINHIBIT: begin
        st_csr_rval = XLEN'(csr_mcountinhibit);
      end
      TCONTROL: begin
        st_csr_rval = XLEN'({trigger_mpte, 3'b000, trigger_mte, 3'b000});
      end
      // User
      USTATUS: begin
        st_csr_rval = {mstatus[127], mstatus[XLEN-2:0]} & 'h11;
      end
      UIE: begin
        st_csr_rval = has_n ? csr_mie & 12'h111 : 'h0;
      end
      UTVEC: begin
        st_csr_rval = has_n ? csr_utvec : 'h0;
      end
      USCRATCH: begin
        st_csr_rval = has_n ? csr_uscratch : 'h0;
      end
      UEPC: begin
        st_csr_rval = has_n ? csr_uepc : 'h0;
      end
      UCAUSE: begin
        st_csr_rval = has_n ? csr_ucause : 'h0;
      end
      UTVAL: begin
        st_csr_rval = has_n ? csr_utval : 'h0;
      end
      UIP: begin
        st_csr_rval = has_n ? csr_mip & csr_mideleg & 12'h111 : 'h0;
      end

      12'h30a: begin
        st_csr_rval = {{XLEN - 8{1'b0}}, m_cbze, 7'b0};
      end
      12'h10a: begin
        st_csr_rval = {{XLEN - 8{1'b0}}, s_cbze, 7'b0};
      end
      FFLAGS: begin
        st_csr_rval = has_fpu ? {{XLEN - $bits(csr_fcsr_flags) {1'b0}}, csr_fcsr_flags} : 'h0;
      end
      FRM: begin
        st_csr_rval = has_fpu ? {{XLEN - $bits(csr_fcsr_rm) {1'b0}}, csr_fcsr_rm} : 'h0;
      end
      FCSR: begin
        st_csr_rval = has_fpu ? {{XLEN - $bits(csr_fcsr) {1'b0}}, csr_fcsr} : 'h0;
      end
      CYCLE: begin
        st_csr_rval = csr_mcycle[XLEN-1:0];
      end
      TIMEX: begin
        st_csr_rval = rtc_ticks[XLEN-1:0];
      end
      INSTRET: begin
        st_csr_rval = csr_minstret[XLEN-1:0];
      end
      CYCLEH: begin
        st_csr_rval = is_rv32 ? csr_mcycle[63:32] : 'h0;
      end
      TIMEH: begin
        st_csr_rval = is_rv32 ? rtc_ticks[63:32] : '0;
      end
      INSTRETH: begin
        st_csr_rval = is_rv32 ? csr_minstret[63:32] : 'h0;
      end

      // Supervisor
      SSTATUS: begin
        st_csr_rval = {mstatus[127], mstatus[XLEN-2:0]} & (1 << XLEN - 1 | 2'b11 << 32 | 'hde133);
      end
      STVEC: begin
        st_csr_rval = has_s ? csr_stvec : 'h0;
      end
      SCOUNTEREN: begin
        st_csr_rval = has_s ? csr_scounteren : 'h0;
      end
      SIE: begin
        st_csr_rval = has_s ? csr_mie & csr_mideleg & 12'h222 : 'h0;
      end
      SEDELEG: begin
        st_csr_rval = has_n ? csr_sedeleg : 'h0;
      end
      SIDELEG: begin
        st_csr_rval = has_n ? csr_mideleg & 12'h111 : 'h0;
      end
      SSCRATCH: begin
        st_csr_rval = has_s ? csr_sscratch : 'h0;
      end
      SEPC: begin
        st_csr_rval = has_s ? csr_sepc : 'h0;
      end
      SCAUSE: begin
        st_csr_rval = has_s ? csr_scause : 'h0;
      end
      STVAL: begin
        st_csr_rval = has_s ? csr_stval : 'h0;
      end
      SIP: begin
        st_csr_rval = has_s ? csr_mip & csr_mideleg & 12'h333 : 'h0;
      end
      SATP: begin
        st_csr_rval = has_s && has_mmu ? csr_satp : 'h0;
      end

      // Hypervisor
      HSTATUS: begin
        st_csr_rval = {mstatus[127], mstatus[XLEN-2:0]} & (1 << XLEN - 1 | 2'b11 << 32 | 'hde133);
      end
      HTVEC: begin
        st_csr_rval = has_h ? csr_htvec : 'h0;
      end
      HIE: begin
        st_csr_rval = has_h ? csr_mie & 12'h777 : 'h0;
      end
      HEDELEG: begin
        st_csr_rval = '0;  // Hypervisor delegation is unsupported.
      end
      HIDELEG: begin
        st_csr_rval = has_h ? csr_mideleg & 12'h333 : 'h0;
      end
      HSCRATCH: begin
        st_csr_rval = '0;  // Hypervisor scratch is unsupported.
      end
      HEPC: begin
        st_csr_rval = has_h ? csr_hepc : 'h0;
      end
      HCAUSE: begin
        st_csr_rval = has_h ? csr_hcause : 'h0;
      end
      HTVAL: begin
        st_csr_rval = has_h ? csr_htval : 'h0;
      end
      HIP: begin
        st_csr_rval = has_h ? csr_mip & csr_mideleg & 12'h777 : 'h0;
      end

      // Machine
      MISA: begin
        st_csr_rval = {csr_misa_base, {XLEN - $bits(csr_misa) {1'b0}}, csr_misa_extensions};
      end
      MVENDORID: begin
        st_csr_rval = {{XLEN - $bits(csr_mvendorid) {1'b0}}, csr_mvendorid};
      end
      MARCHID: begin
        st_csr_rval = csr_marchid;
      end
      MIMPID: begin
        // Four revision bytes occupy the low word on both architectural widths.
        st_csr_rval = XLEN'(csr_mimpid);
      end
      MHARTID: begin
        st_csr_rval = csr_mhartid;
      end
      MSTATUS: begin
        st_csr_rval = {mstatus[127], mstatus[XLEN-2:0]};
      end
      MTVEC: begin
        st_csr_rval = csr_mtvec;
      end
      MCOUNTEREN: begin
        st_csr_rval = csr_mcounteren;
      end
      MNMIVEC: begin
        st_csr_rval = csr_mnmivec;
      end
      MEDELEG: begin
        st_csr_rval = csr_medeleg;
      end
      MIDELEG: begin
        st_csr_rval = csr_mideleg;
      end
      MIE: begin
        st_csr_rval = csr_mie & 12'hFFF;
      end
      MSCRATCH: begin
        st_csr_rval = csr_mscratch;
      end
      MEPC: begin
        st_csr_rval = csr_mepc;
      end
      MCAUSE: begin
        st_csr_rval = csr_mcause;
      end
      MTVAL: begin
        st_csr_rval = csr_mtval;
      end
      MIP: begin
        st_csr_rval = csr_mip;
      end
      // Configuration CSRs are spaced by four bytes, even on RV64.
      PMPCFG0: begin
        st_csr_rval = packed_pmpcfg[XLEN-1:0];
      end
      PMPCFG1: begin
        st_csr_rval = is_rv32 ? XLEN'(packed_pmpcfg[63:32]) : '0;
      end
      PMPCFG2: begin
        st_csr_rval = is_rv128 ? '0 : XLEN'(packed_pmpcfg[127:64]);
      end
      PMPCFG3: begin
        st_csr_rval = is_rv32 ? XLEN'(packed_pmpcfg[127:96]) : '0;
      end
      PMPADDR0: begin
        st_csr_rval = csr_pmpaddr[00];
      end
      PMPADDR1: begin
        st_csr_rval = csr_pmpaddr[01];
      end
      PMPADDR2: begin
        st_csr_rval = csr_pmpaddr[02];
      end
      PMPADDR3: begin
        st_csr_rval = csr_pmpaddr[03];
      end
      PMPADDR4: begin
        st_csr_rval = csr_pmpaddr[04];
      end
      PMPADDR5: begin
        st_csr_rval = csr_pmpaddr[05];
      end
      PMPADDR6: begin
        st_csr_rval = csr_pmpaddr[06];
      end
      PMPADDR7: begin
        st_csr_rval = csr_pmpaddr[07];
      end
      PMPADDR8: begin
        st_csr_rval = csr_pmpaddr[08];
      end
      PMPADDR9: begin
        st_csr_rval = csr_pmpaddr[09];
      end
      PMPADDR10: begin
        st_csr_rval = csr_pmpaddr[10];
      end
      PMPADDR11: begin
        st_csr_rval = csr_pmpaddr[11];
      end
      PMPADDR12: begin
        st_csr_rval = csr_pmpaddr[12];
      end
      PMPADDR13: begin
        st_csr_rval = csr_pmpaddr[13];
      end
      PMPADDR14: begin
        st_csr_rval = csr_pmpaddr[14];
      end
      PMPADDR15: begin
        st_csr_rval = csr_pmpaddr[15];
      end
      MCYCLE: begin
        st_csr_rval = csr_mcycle[XLEN-1:0];
      end
      MINSTRET: begin
        st_csr_rval = csr_minstret[XLEN-1:0];
      end
      MCYCLEH: begin
        st_csr_rval = is_rv32 ? csr_mcycle[63:32] : 'h0;
      end
      MINSTRETH: begin
        st_csr_rval = is_rv32 ? csr_minstret[63:32] : 'h0;
      end

      default: begin
        st_csr_rval = 32'h0;
      end
    endcase
  end

  //////////////////////////////////////////////////////////////////////////////
  // Machine registers
  //////////////////////////////////////////////////////////////////////////////
  assign csr_misa_base = is_rv128 ? RV128I : is_rv64 ? RV64I : RV32I;
  assign csr_misa_extensions = {
    1'b0,  // reserved
    1'b0,  // reserved
    has_ext,
    1'b0,  // reserved
    1'b0,  // reserved for vector extensions
    has_u,  // user mode supported
    has_tmem,
    has_s,  // supervisor mode supported
    1'b0,  // reserved
    has_fpuq,
    has_simd,
    1'b0,  // reserved
    has_n,
    has_muldiv,
    has_decfpu,
    1'b0,  // reserved
    1'b0,  // reserved for JIT
    ~is_rv32e,
    1'b0,  // reserved
    1'b0,  // additional extensions
    has_fpu,
    is_rv32e,
    has_fpud,
    has_rvc,
    has_bm,
    has_amo
  };

  assign csr_mvendorid_bank   = JEDEC_BANK - 1;
  assign csr_mvendorid_offset = JEDEC_MANUFACTURER_ID[6:0];
  assign csr_marchid          = (1 << (XLEN - 1)) | ARCHID;
  assign csr_mimpid[31:24]    = REVPRV_MAJOR;
  assign csr_mimpid[23:16]    = REVPRV_MINOR;
  assign csr_mimpid[15:8]     = REVUSR_MAJOR;
  assign csr_mimpid[7:0]      = REVUSR_MINOR;
  assign csr_mhartid          = HARTID;

  // mstatus
  assign csr_mstatus_sd = &csr_mstatus_fs | &csr_mstatus_xs;

  // SATP, MPRV, MPP, SUM and MXR form a single translation context.
  assign vm_context_o = {
    has_mmu ? csr_satp : {XLEN{1'b0}}, csr_mstatus_mprv, csr_mstatus_mpp, csr_mstatus_sum, csr_mstatus_mxr
  };

  assign st_tvm = csr_mstatus_tvm;
  assign st_tw  = csr_mstatus_tw;
  assign st_tsr = csr_mstatus_tsr;

  // Derive the effective integer register width.
  always @(*) begin : p_st_xlen
    case (st_prv)
      PRV_S: begin
        st_xlen = has_s && !is_rv32 ? csr_mstatus_sxl : csr_misa_base;
      end
      PRV_U: begin
        st_xlen = has_u && !is_rv32 ? csr_mstatus_uxl : csr_misa_base;
      end
      default: begin
        st_xlen = csr_misa_base;
      end
    endcase
  end

  // Track the active privilege level.
  always @(posedge clk, negedge rstn) begin : p_st_prv
    if (!rstn) begin
      trigger_mte  <= 1'b0;
      trigger_mpte <= 1'b0;
      st_prv       <= PRV_M;  // start in machine mode
      st_nxt_pc    <= PC_INIT;
      st_flush     <= 1'b1;

      // csr_mstatus_vm   <= VM_MBARE;
      csr_mstatus_sxl  <= has_s ? csr_misa_base : 2'b00;
      csr_mstatus_uxl  <= has_u ? csr_misa_base : 2'b00;
      csr_mstatus_tsr  <= 1'b0;
      csr_mstatus_tw   <= 1'b0;
      csr_mstatus_tvm  <= 1'b0;
      csr_mstatus_mxr  <= 1'b0;
      csr_mstatus_sum  <= 1'b0;
      csr_mstatus_mprv <= 1'b0;
      csr_mstatus_xs   <= {2{has_ext}};
      csr_mstatus_fs   <= 2'b00;

      csr_mstatus_mpp  <= 2'h3;
      csr_mstatus_hpp  <= 2'h0;  // reserved
      csr_mstatus_spp  <= has_s;
      csr_mstatus_mpie <= 1'b0;
      csr_mstatus_hpie <= 1'b0;  // reserved
      csr_mstatus_spie <= 1'b0;
      csr_mstatus_upie <= 1'b0;
      csr_mstatus_mie  <= 1'b0;
      csr_mstatus_hie  <= 1'b0;  // reserved
      csr_mstatus_sie  <= 1'b0;
      csr_mstatus_uie  <= 1'b0;
    end else begin
      st_flush <= 1'b0;
      if ((du_we_csr || (ex_csr_we && st_prv == PRV_M)) && write_address == TCONTROL) begin
        trigger_mte  <= csr_wval[3];
        trigger_mpte <= csr_wval[7];
      end

      if (has_fpu && (fp_dirty || fp_csr_we)) begin
        csr_mstatus_fs <= 2'b11;
      end
      // write from EX, Machine Mode
      if ((ex_csr_we && ex_csr_reg == MSTATUS && st_prv == PRV_M) || (du_we_csr && du_addr == MSTATUS)) begin
        //            csr_mstatus_vm    <= csr_wval[28:24];
        csr_mstatus_sxl  <= has_s && XLEN > 32 ? csr_misa_base : 2'b00;
        csr_mstatus_uxl  <= has_u && XLEN > 32 ? csr_misa_base : 2'b00;
        csr_mstatus_tsr  <= has_s ? csr_wval[22] : 1'b0;
        csr_mstatus_tw   <= has_u ? csr_wval[21] : 1'b0;
        csr_mstatus_tvm  <= has_s ? csr_wval[20] : 1'b0;
        csr_mstatus_mxr  <= has_s ? csr_wval[19] : 1'b0;
        csr_mstatus_sum  <= has_s ? csr_wval[18] : 1'b0;
        csr_mstatus_mprv <= has_u ? csr_wval[17] : 1'b0;
        csr_mstatus_xs   <= has_ext ? csr_wval[16:15] : 2'b00;  // TO-DO:
        csr_mstatus_fs   <= has_fpu ? csr_wval[14:13] : 2'b00;  // TO-DO:

        if (csr_wval[12:11] == PRV_M || (has_s && csr_wval[12:11] == PRV_S) ||
            (has_u && csr_wval[12:11] == PRV_U)) begin
          csr_mstatus_mpp <= csr_wval[12:11];
        end
        csr_mstatus_hpp  <= 2'h0;  // reserved
        csr_mstatus_spp  <= has_s ? csr_wval[8] : 1'b0;
        csr_mstatus_mpie <= csr_wval[7];
        csr_mstatus_hpie <= 1'b0;  // reserved
        csr_mstatus_spie <= has_s ? csr_wval[5] : 1'b0;
        csr_mstatus_upie <= has_n ? csr_wval[4] : 1'b0;
        csr_mstatus_mie  <= csr_wval[3];
        csr_mstatus_hie  <= 1'b0;  // reserved
        csr_mstatus_sie  <= has_s ? csr_wval[1] : 1'b0;
        csr_mstatus_uie  <= has_n ? csr_wval[0] : 1'b0;
      end

      // Supervisor Mode access
      if (has_s) begin
        if ((ex_csr_we && ex_csr_reg == SSTATUS && st_prv >= PRV_S) || (du_we_csr && du_addr == SSTATUS)) begin
          csr_mstatus_uxl <= has_u ? csr_misa_base : 2'b00;
          csr_mstatus_mxr <= csr_wval[19];
          csr_mstatus_sum <= csr_wval[18];
          csr_mstatus_xs  <= has_ext ? csr_wval[16:15] : 2'b00;  // TO-DO:
          csr_mstatus_fs  <= has_fpu ? csr_wval[14:13] : 2'b00;  // TO-DO:

          csr_mstatus_spp  <= csr_wval[8];
          csr_mstatus_spie <= csr_wval[5];
          csr_mstatus_upie <= has_n ? csr_wval[4] : 1'b0;
          csr_mstatus_sie  <= csr_wval[1];
          csr_mstatus_uie  <= has_n & csr_wval[0];
        end
      end

      // push privilege stack
      if (take_nmi) begin
        // NMI always at Machine-mode
        trigger_mpte <= trigger_mte;
        trigger_mte  <= 1'b0;
        st_prv       <= PRV_M;
        st_nxt_pc    <= csr_mnmivec;
        st_flush     <= 1'b1;

        // store current state
        csr_mstatus_mpie <= csr_mstatus_mie;
        csr_mstatus_mie  <= 1'b0;
        csr_mstatus_mpp  <= st_prv;
      end else if (take_interrupt) begin
        st_flush <= ~du_stall & ~du_flush;

        // Check if interrupts are delegated
        if (has_n && st_prv == PRV_U && (st_int & csr_mideleg & 12'h111)) begin
          st_prv    <= PRV_U;
          st_nxt_pc <= csr_utvec & ~'h3 + (csr_utvec[0] ? interrupt_cause << 2 : 0);

          csr_mstatus_upie <= csr_mstatus_uie;
          csr_mstatus_uie  <= 1'b0;
        end else if (has_s && st_prv <= PRV_S && csr_mideleg[interrupt_cause]) begin
          st_prv    <= PRV_S;
          st_nxt_pc <= (csr_stvec & ~'h3) + (csr_stvec[0] ? {interrupt_cause, 2'b00} : 0);

          csr_mstatus_spie <= csr_mstatus_sie;
          csr_mstatus_sie  <= 1'b0;
          csr_mstatus_spp  <= st_prv[0];
        end else if (has_h && st_prv >= PRV_H && (st_int & csr_mideleg & 12'h777)) begin
          st_prv    <= PRV_H;
          st_nxt_pc <= csr_htvec;

          csr_mstatus_hpie <= csr_mstatus_hie;
          csr_mstatus_hie  <= 1'b0;
          csr_mstatus_hpp  <= st_prv;
        end else begin
          trigger_mpte <= trigger_mte;
          trigger_mte  <= 1'b0;
          st_prv       <= PRV_M;
          st_nxt_pc    <= (csr_mtvec & ~'h3) + (csr_mtvec[0] ? {interrupt_cause, 2'b00} : 0);

          csr_mstatus_mpie <= csr_mstatus_mie;
          csr_mstatus_mie  <= 1'b0;
          csr_mstatus_mpp  <= st_prv;
        end
      end else if (|(wb_exception & ~du_ie[15:0])) begin
        st_flush <= 1'b1;

        if (has_n && st_prv == PRV_U && |(wb_exception & csr_medeleg)) begin
          st_prv    <= PRV_U;
          st_nxt_pc <= csr_utvec;

          csr_mstatus_upie <= csr_mstatus_uie;
          csr_mstatus_uie  <= 1'b0;
        end else if (has_s && st_prv <= PRV_S && csr_medeleg[trap_cause]) begin
          st_prv    <= PRV_S;
          st_nxt_pc <= csr_stvec & ~'h3;

          csr_mstatus_spie <= csr_mstatus_sie;
          csr_mstatus_sie  <= 1'b0;
          csr_mstatus_spp  <= st_prv[0];

        end else if (has_h && st_prv >= PRV_H && |(wb_exception & csr_medeleg)) begin
          st_prv    <= PRV_H;
          st_nxt_pc <= csr_htvec;

          csr_mstatus_hpie <= csr_mstatus_hie;
          csr_mstatus_hie  <= 1'b0;
          csr_mstatus_hpp  <= st_prv;
        end else begin
          trigger_mpte <= trigger_mte;
          trigger_mte  <= 1'b0;
          st_prv       <= PRV_M;
          st_nxt_pc    <= csr_mtvec & ~'h3;

          csr_mstatus_mpie <= csr_mstatus_mie;
          csr_mstatus_mie  <= 1'b0;
          csr_mstatus_mpp  <= st_prv;
        end
      end else
        if (entry_ready && ((id_instr == MRET && st_prv == PRV_M) ||
                            (has_s && id_instr == SRET && (st_prv == PRV_M || (st_prv == PRV_S && !st_tsr))))) begin
        case (id_instr)
          // pop privilege stack
          MRET: begin
            trigger_mte <= trigger_mpte;
            // set privilege level
            st_prv      <= csr_mstatus_mpp;
            if (csr_mstatus_mpp != PRV_M) begin
              csr_mstatus_mprv <= 1'b0;
            end
            st_nxt_pc <= csr_mepc;
            st_flush  <= 1'b1;

            // set MIE
            csr_mstatus_mie  <= csr_mstatus_mpie;
            csr_mstatus_mpie <= 1'b1;
            csr_mstatus_mpp  <= has_u ? PRV_U : PRV_M;
          end
          HRET: begin
            // set privilege level
            st_prv    <= csr_mstatus_hpp;
            st_nxt_pc <= csr_hepc;
            st_flush  <= 1'b1;

            // set HIE
            csr_mstatus_hie  <= csr_mstatus_hpie;
            csr_mstatus_hpie <= 1'b1;
            csr_mstatus_hpp  <= has_u ? PRV_U : PRV_M;
          end
          SRET: begin
            // set privilege level
            st_prv           <= {1'b0, csr_mstatus_spp};
            csr_mstatus_mprv <= 1'b0;
            st_nxt_pc        <= csr_sepc;
            st_flush         <= 1'b1;

            // set SIE
            csr_mstatus_sie  <= csr_mstatus_spie;
            csr_mstatus_spie <= 1'b1;
            csr_mstatus_spp  <= 1'b0;  // Must have User-mode. SPP is only 1 bit
          end
          URET: begin
            // set privilege level
            st_prv    <= PRV_U;
            st_nxt_pc <= csr_uepc;
            st_flush  <= 1'b1;

            // set UIE
            csr_mstatus_uie  <= csr_mstatus_upie;
            csr_mstatus_upie <= 1'b1;
          end
        endcase
      end
    end
  end

  // Only the implemented cycle and retirement counters have writable inhibit bits.
  always @(posedge clk or negedge rstn) begin : p_count_inhibit
    if (!rstn) begin
      csr_mcountinhibit <= '0;
    end else if ((du_we_csr || (ex_csr_we && st_prv == PRV_M)) && write_address == MCOUNTINHIBIT) begin
      csr_mcountinhibit <= csr_wval[2:0] & 3'b101;
    end
  end

  // mcycle, minstret
  generate
    // Expose the low and high halves of the counters separately.
    if (XLEN == 32) begin : gen_split_counters
      // Account for elapsed cycles and retired instructions.
      always @(posedge clk, negedge rstn) begin : p_csr_mcycle
        if (!rstn) begin
          csr_mcycle   <= 'h0;
          csr_minstret <= 'h0;
        end else begin
          // Explicit writes have priority over automatic counting.
          if ((ex_csr_we && ex_csr_reg == MCYCLE && st_prv == PRV_M) || (du_we_csr && du_addr == MCYCLE)) begin
            csr_mcycle[31:0] <= csr_wval;
          end else
            if ((ex_csr_we && ex_csr_reg == MCYCLEH && st_prv == PRV_M) || (du_we_csr && du_addr == MCYCLEH)) begin
            csr_mcycle[63:32] <= csr_wval;
          end else if (!csr_mcountinhibit[0]) begin
            csr_mcycle <= csr_mcycle + 'h1;
          end

          // instruction retire counter
          if ((ex_csr_we && ex_csr_reg == MINSTRET && st_prv == PRV_M) || (du_we_csr && du_addr == MINSTRET)) begin
            csr_minstret[31:0] <= csr_wval;
          end else
            if ((ex_csr_we && ex_csr_reg == MINSTRETH && st_prv == PRV_M) || (du_we_csr && du_addr == MINSTRETH)) begin
            csr_minstret[63:32] <= csr_wval;
          end else if (!csr_mcountinhibit[2] && !wb_bubble && !(|wb_exception)) begin
            csr_minstret <= csr_minstret + ((wb_second === 1'b1) ? 64'd2 : 64'd1);
          end
        end
      end
    end else begin : gen_native_counters  // (XLEN > 32) begin
      always @(posedge clk, negedge rstn) begin : p_csr_mcycle
        if (!rstn) begin
          csr_mcycle   <= 'h0;
          csr_minstret <= 'h0;
        end else begin
          // Explicit writes have priority over automatic counting.
          if ((ex_csr_we && ex_csr_reg == MCYCLE && st_prv == PRV_M) || (du_we_csr && du_addr == MCYCLE)) begin
            csr_mcycle <= csr_wval[63:0];
          end else if (!csr_mcountinhibit[0]) begin
            csr_mcycle <= csr_mcycle + 'h1;
          end

          // instruction retire counter
          if ((ex_csr_we && ex_csr_reg == MINSTRET && st_prv == PRV_M) || (du_we_csr && du_addr == MINSTRET)) begin
            csr_minstret <= csr_wval[63:0];
          end else if (!csr_mcountinhibit[2] && !wb_bubble && !(|wb_exception)) begin
            csr_minstret <= csr_minstret + ((wb_second === 1'b1) ? 64'd2 : 64'd1);
          end
        end
      end
    end
  endgenerate

  // mnmivec - RoaLogic Extension
  always @(posedge clk, negedge rstn) begin : p_csr_mnmivec
    if (!rstn) begin
      csr_mnmivec <= MNMIVEC_DEFAULT;
    end else if ((ex_csr_we && ex_csr_reg == MNMIVEC && st_prv == PRV_M) || (du_we_csr && du_addr == MNMIVEC)) begin
      csr_mnmivec <= {csr_wval[XLEN-1:2], 2'b00};
    end
  end

  // Handle updates to the MTVEC control register.
  always @(posedge clk, negedge rstn) begin : p_csr_mtvec
    if (!rstn) begin
      csr_mtvec <= MTVEC_DEFAULT;
    end else if ((ex_csr_we && ex_csr_reg == MTVEC && st_prv == PRV_M) || (du_we_csr && du_addr == MTVEC)) begin
      csr_mtvec <= csr_wval & ~'h2;
    end
  end

  // Handle updates to the MCOUNTEREN control register.
  always @(posedge clk, negedge rstn) begin : p_csr_mcounteren
    if (!rstn) begin
      csr_mcounteren <= 'h0;
    end else
      if ((ex_csr_we && ex_csr_reg == MCOUNTEREN && st_prv == PRV_M) || (du_we_csr && du_addr == MCOUNTEREN)) begin
      csr_mcounteren <= csr_wval & 'h7;
    end
  end

  assign st_mcounteren = csr_mcounteren;

  // medeleg, mideleg
  generate
    // Keep trap handling in machine mode.
    if (!HAS_HYPER && !HAS_SUPER && !HAS_USER) begin : gen_machine_traps
      assign csr_medeleg = 0;
      assign csr_mideleg = 0;
    end else begin : gen_delegate_traps  // Implement trap delegation registers.
      // Handle updates to the MEDELEG control register.
      always @(posedge clk, negedge rstn) begin : p_csr_medeleg
        if (!rstn) begin
          csr_medeleg <= 'h0;
        end else if ((ex_csr_we && ex_csr_reg == MEDELEG && st_prv == PRV_M) || (du_we_csr && du_addr == MEDELEG)) begin
          csr_medeleg <= csr_wval & XLEN'(16'hb3ff);
        end
      end

      // Handle updates to the MIDELEG control register.
      always @(posedge clk, negedge rstn) begin : p_csr_mideleg
        if (!rstn) begin
          csr_mideleg <= 'h0;
        end else if ((ex_csr_we && ex_csr_reg == MIDELEG && st_prv == PRV_M) || (du_we_csr && du_addr == MIDELEG)) begin
          csr_mideleg[SEI] <= has_s & csr_wval[SEI];
          csr_mideleg[STI] <= has_s & csr_wval[STI];
          csr_mideleg[SSI] <= has_s & csr_wval[SSI];
          csr_mideleg[USI] <= has_n & csr_wval[USI];
        end else if (has_h) begin
          if ((ex_csr_we && ex_csr_reg == HIDELEG && st_prv >= PRV_H) || (du_we_csr && du_addr == HIDELEG)) begin
            csr_mideleg[SSI] <= has_s & csr_wval[SSI];
            csr_mideleg[USI] <= has_n & csr_wval[USI];
          end
        end else if (has_s) begin
          if ((ex_csr_we && ex_csr_reg == SIDELEG && st_prv >= PRV_S) || (du_we_csr && du_addr == SIDELEG)) begin
            csr_mideleg[USI] <= has_n & csr_wval[USI];
          end
        end
      end
    end
  endgenerate

  // Update pending interrupt fields.
  always @(posedge clk, negedge rstn) begin : p_csr_mip
    if (!rstn) begin
      csr_mip   <= 'h0;
      soft_seip <= 1'b0;
      soft_ueip <= 1'b0;
    end else begin
      // external interrupts
      csr_mip[MEI] <= ext_int[PRV_M];
      csr_mip[HEI] <= has_h & ext_int[PRV_H];
      csr_mip[SEI] <= has_s & (ext_int[PRV_S] | soft_seip);
      csr_mip[UEI] <= has_n & (ext_int[PRV_U] | soft_ueip);

      // may only be written by M-mode
      if ((ex_csr_we & ex_csr_reg == MIP & st_prv == PRV_M) || (du_we_csr & du_addr == MIP)) begin
        soft_seip <= csr_wval[SEI] & has_s;
        soft_ueip <= csr_wval[UEI] & has_n;
      end

      // timer interrupts
      csr_mip[MTI] <= ext_tint;

      // may only be written by M-mode
      if ((ex_csr_we & ex_csr_reg == MIP & st_prv == PRV_M) || (du_we_csr & du_addr == MIP)) begin
        csr_mip[HTI] <= csr_wval[HTI] & has_h;
        csr_mip[STI] <= csr_wval[STI] & has_s;
        csr_mip[UTI] <= csr_wval[UTI] & has_n;
      end

      // software interrupts
      csr_mip[MSI] <= ext_sint;
      // Machine Mode write
      if ((ex_csr_we && ex_csr_reg == MIP && st_prv == PRV_M) || (du_we_csr && du_addr == MIP)) begin
        csr_mip[HSI] <= csr_wval[HSI] & has_h;
        csr_mip[SSI] <= csr_wval[SSI] & has_s;
        csr_mip[USI] <= csr_wval[USI] & has_n;
      end else if (has_h) begin
        // Hypervisor Mode write
        if ((ex_csr_we && ex_csr_reg == HIP && st_prv >= PRV_H) || (du_we_csr && du_addr == HIP)) begin
          csr_mip[HSI] <= csr_wval[HSI] & csr_mideleg[HSI];
          csr_mip[SSI] <= csr_wval[SSI] & csr_mideleg[SSI] & has_s;
          csr_mip[USI] <= csr_wval[USI] & csr_mideleg[USI] & has_n;
        end
      end else if (has_s) begin
        // Supervisor Mode write
        if ((ex_csr_we && ex_csr_reg == SIP && st_prv >= PRV_S) || (du_we_csr && du_addr == SIP)) begin
          csr_mip[SSI] <= csr_wval[SSI] & csr_mideleg[SSI];
          csr_mip[USI] <= csr_wval[USI] & csr_mideleg[USI] & has_n;
        end
      end else if (has_n) begin
        // User Mode write
        if ((ex_csr_we && ex_csr_reg == UIP) || (du_we_csr && du_addr == UIP)) begin
          csr_mip[USI] <= csr_wval[USI] & csr_mideleg[USI];
        end
      end
    end
  end

  // Maintain interrupt source enables.
  always @(posedge clk, negedge rstn) begin : p_csr_mie
    if (!rstn) begin
      csr_mie <= 'h0;
    end else if ((ex_csr_we && ex_csr_reg == MIE && st_prv == PRV_M) || (du_we_csr && du_addr == MIE)) begin
      csr_mie[MEI] <= csr_wval[MEI];
      csr_mie[HEI] <= csr_wval[HEI] & has_h;
      csr_mie[SEI] <= csr_wval[SEI] & has_s;
      csr_mie[UEI] <= csr_wval[UEI] & has_n;
      csr_mie[MTI] <= csr_wval[MTI];
      csr_mie[HTI] <= csr_wval[HTI] & has_h;
      csr_mie[STI] <= csr_wval[STI] & has_s;
      csr_mie[UTI] <= csr_wval[UTI] & has_n;
      csr_mie[MSI] <= csr_wval[MSI];
      csr_mie[HSI] <= csr_wval[HSI] & has_h;
      csr_mie[SSI] <= csr_wval[SSI] & has_s;
      csr_mie[USI] <= csr_wval[USI] & has_n;
    end else if (has_h) begin
      if ((ex_csr_we && ex_csr_reg == HIE && st_prv >= PRV_H) || (du_we_csr && du_addr == HIE)) begin
        csr_mie[HEI] <= csr_wval[HEI];
        csr_mie[SEI] <= csr_wval[SEI] & has_s;
        csr_mie[UEI] <= csr_wval[UEI] & has_n;
        csr_mie[HTI] <= csr_wval[HTI];
        csr_mie[STI] <= csr_wval[STI] & has_s;
        csr_mie[UTI] <= csr_wval[UTI] & has_n;
        csr_mie[HSI] <= csr_wval[HSI];
        csr_mie[SSI] <= csr_wval[SSI] & has_s;
        csr_mie[USI] <= csr_wval[USI] & has_n;
      end
    end else if (has_s) begin
      if ((ex_csr_we && ex_csr_reg == SIE && st_prv >= PRV_S) || (du_we_csr && du_addr == SIE)) begin
        // SIE is a masked view of MIE. Hidden bits retain their M-mode values.
        if (csr_mideleg[SEI]) begin
          csr_mie[SEI] <= csr_wval[SEI];
        end
        if (csr_mideleg[STI]) begin
          csr_mie[STI] <= csr_wval[STI];
        end
        if (csr_mideleg[SSI]) begin
          csr_mie[SSI] <= csr_wval[SSI];
        end
      end
    end else if (has_n) begin
      if ((ex_csr_we && ex_csr_reg == UIE) || (du_we_csr && du_addr == UIE)) begin
        csr_mie[UEI] <= csr_wval[UEI];
        csr_mie[UTI] <= csr_wval[UTI];
        csr_mie[USI] <= csr_wval[USI];
      end
    end
  end

  // Handle updates to the MSCRATCH control register.
  always @(posedge clk, negedge rstn) begin : p_csr_mscratch
    if (!rstn) begin
      csr_mscratch <= 'h0;
    end else if ((ex_csr_we && ex_csr_reg == MSCRATCH && st_prv == PRV_M) || (du_we_csr && du_addr == MSCRATCH)) begin
      csr_mscratch <= csr_wval;
    end
  end

  assign trap_cause = get_trap_cause(wb_exception & ~du_ie[15:0]);

  assign st_int = csr_mip & csr_mie &
    (({12{machine_enabled}} & ~csr_mideleg[11:0]) | ({12{supervisor_enabled}} & csr_mideleg[11:0]));
  // Resolve simultaneous eligible interrupts in architectural priority order.
  always @(*) begin : p_interrupt_cause
    interrupt_cause = 0;
    if (pending_irq[5]) begin
      interrupt_cause = 4'd5;
    end
    if (pending_irq[1]) begin
      interrupt_cause = 4'd1;
    end
    if (pending_irq[9]) begin
      interrupt_cause = 4'd9;
    end
    if (pending_irq[7]) begin
      interrupt_cause = 4'd7;
    end
    if (pending_irq[3]) begin
      interrupt_cause = 4'd3;
    end
    if (pending_irq[11]) begin
      interrupt_cause = 4'd11;
    end
  end
  // One trap per sampled rising edge. Hold a request across debug stalls and flushes.
  always @(posedge clk, negedge rstn) begin : p_nmi_request
    if (!rstn) begin
      nmi_sample  <= 1'b0;
      nmi_pending <= 1'b0;
    end else begin
      nmi_sample  <= ext_nmi;
      nmi_pending <= nmi_request && !take_nmi;
    end
  end

  assign irq_hold       = (nmi_request || |pending_irq) && !du_stall && !du_flush && !st_flush;
  assign take_interrupt = |pending_irq && !nmi_request && entry_ready;
  assign trigger_enable = trigger_mte;

  // for Debug Unit
  assign du_exceptions = {{16 - $bits(st_int) {1'b0}}, st_int, {16 - $bits(wb_exception) {1'b0}}, wb_exception} & du_ie;

  // Update mepc and mcause
  always @(posedge clk, negedge rstn) begin : p_st_interrupt
    if (!rstn) begin
      st_interrupt <= 'b0;

      csr_mepc <= 'h0;
      csr_hepc <= 'h0;
      csr_sepc <= 'h0;
      csr_uepc <= 'h0;

      csr_mcause <= 'h0;
      csr_hcause <= 'h0;
      csr_scause <= 'h0;
      csr_ucause <= 'h0;

      csr_mtval <= 'h0;
      csr_htval <= 'h0;
      csr_stval <= 'h0;
      csr_utval <= 'h0;
    end else begin
      // Write access to regs (lowest priority)
      if ((ex_csr_we && ex_csr_reg == MEPC && st_prv == PRV_M) || (du_we_csr && du_addr == MEPC)) begin
        csr_mepc <= {csr_wval[XLEN-1:2], csr_wval[1] & has_rvc, 1'b0};
      end

      if ((ex_csr_we && ex_csr_reg == HEPC && st_prv >= PRV_H) || (du_we_csr && du_addr == HEPC)) begin
        csr_hepc <= {csr_wval[XLEN-1:2], csr_wval[1] & has_rvc, 1'b0};
      end

      if ((ex_csr_we && ex_csr_reg == SEPC && st_prv >= PRV_S) || (du_we_csr && du_addr == SEPC)) begin
        csr_sepc <= {csr_wval[XLEN-1:2], csr_wval[1] & has_rvc, 1'b0};
      end

      if ((ex_csr_we && ex_csr_reg == UEPC && st_prv >= PRV_U) || (du_we_csr && du_addr == UEPC)) begin
        csr_uepc <= {csr_wval[XLEN-1:2], csr_wval[1] & has_rvc, 1'b0};
      end

      if ((ex_csr_we && ex_csr_reg == MCAUSE && st_prv == PRV_M) || (du_we_csr && du_addr == MCAUSE)) begin
        csr_mcause <= csr_wval;
      end

      if ((ex_csr_we && ex_csr_reg == HCAUSE && st_prv >= PRV_H) || (du_we_csr && du_addr == HCAUSE)) begin
        csr_hcause <= csr_wval;
      end

      if ((ex_csr_we && ex_csr_reg == SCAUSE && st_prv >= PRV_S) || (du_we_csr && du_addr == SCAUSE)) begin
        csr_scause <= csr_wval;
      end

      if ((ex_csr_we && ex_csr_reg == UCAUSE && st_prv >= PRV_U) || (du_we_csr && du_addr == UCAUSE)) begin
        csr_ucause <= csr_wval;
      end

      if ((ex_csr_we && ex_csr_reg == MTVAL && st_prv == PRV_M) || (du_we_csr && du_addr == MTVAL)) begin
        csr_mtval <= csr_wval;
      end

      if ((ex_csr_we && ex_csr_reg == HTVAL && st_prv >= PRV_H) || (du_we_csr && du_addr == HTVAL)) begin
        csr_htval <= csr_wval;
      end

      if ((ex_csr_we && ex_csr_reg == STVAL && st_prv >= PRV_S) || (du_we_csr && du_addr == STVAL)) begin
        csr_stval <= csr_wval;
      end

      if ((ex_csr_we && ex_csr_reg == UTVAL && st_prv >= PRV_U) || (du_we_csr && du_addr == UTVAL)) begin
        csr_utval <= csr_wval;
      end

      // Handle exceptions
      st_interrupt <= 1'b0;

      // priority external interrupts, software interrupts, timer interrupts, traps
      if (take_nmi) begin
        // NMI always at Machine Level
        st_interrupt <= 1'b1;
        csr_mepc     <= bu_flush ? bu_nxt_pc : id_pc;
        csr_mcause   <= (1 << (XLEN - 1)) | 'h0;  // Implementation dependent. '0' indicates 'unknown cause'
      end else if (take_interrupt) begin
        st_interrupt <= 1'b1;

        // Check if interrupts are delegated
        if (has_n && st_prv == PRV_U && (st_int & csr_mideleg & 12'h111)) begin
          csr_ucause <= (1 << (XLEN - 1)) | interrupt_cause;
          csr_uepc   <= id_pc;
        end else if (has_s && st_prv <= PRV_S && csr_mideleg[interrupt_cause]) begin
          csr_scause <= (1 << (XLEN - 1)) | interrupt_cause;
          csr_sepc   <= id_pc;
        end else if (has_h && st_prv >= PRV_H && (st_int & csr_mideleg & 12'h777)) begin
          csr_hcause <= (1 << (XLEN - 1)) | interrupt_cause;
          csr_hepc   <= id_pc;
        end else begin
          csr_mcause <= (1 << (XLEN - 1)) | interrupt_cause;
          csr_mepc   <= id_pc;
        end
      end else if (|(wb_exception & ~du_ie[15:0])) begin
        // Trap
        if (has_n && st_prv == PRV_U && |(wb_exception & csr_medeleg)) begin
          csr_uepc   <= wb_pc;
          csr_ucause <= trap_cause;
          csr_utval  <= wb_badaddr;
        end else if (has_s && st_prv <= PRV_S && csr_medeleg[trap_cause]) begin
          csr_sepc   <= wb_pc;
          csr_scause <= trap_cause;
          csr_stval  <= '0;

          if (wb_exception[CAUSE_ILLEGAL_INSTRUCTION]) begin
            csr_stval <= XLEN'(wb_instr[31:0]);  // Original encoding saved at fetch.
          end else if (wb_exception[CAUSE_MISALIGNED_INSTRUCTION] || wb_exception[CAUSE_INSTRUCTION_ACCESS_FAULT] ||
                       wb_exception[CAUSE_INSTRUCTION_PAGE_FAULT] || wb_exception[CAUSE_MISALIGNED_LOAD] ||
                       wb_exception[CAUSE_LOAD_ACCESS_FAULT] || wb_exception[CAUSE_LOAD_PAGE_FAULT] ||
                       wb_exception[CAUSE_MISALIGNED_STORE] || wb_exception[CAUSE_STORE_ACCESS_FAULT] ||
                       wb_exception[CAUSE_STORE_PAGE_FAULT]) begin
            csr_stval <= wb_badaddr;
          end
        end else if (has_h && st_prv >= PRV_H && |(wb_exception & csr_medeleg)) begin
          csr_hepc   <= wb_pc;
          csr_hcause <= trap_cause;

          if (wb_exception[CAUSE_ILLEGAL_INSTRUCTION]) begin
            csr_htval <= wb_instr;
          end else if (wb_exception[CAUSE_MISALIGNED_INSTRUCTION] || wb_exception[CAUSE_INSTRUCTION_ACCESS_FAULT] ||
                       wb_exception[CAUSE_INSTRUCTION_PAGE_FAULT] || wb_exception[CAUSE_MISALIGNED_LOAD] ||
                       wb_exception[CAUSE_LOAD_ACCESS_FAULT] || wb_exception[CAUSE_LOAD_PAGE_FAULT] ||
                       wb_exception[CAUSE_MISALIGNED_STORE] || wb_exception[CAUSE_STORE_ACCESS_FAULT] ||
                       wb_exception[CAUSE_STORE_PAGE_FAULT]) begin
            csr_htval <= wb_badaddr;
          end
        end else begin
          csr_mepc   <= wb_pc;
          csr_mcause <= trap_cause;
          csr_mtval  <= '0;

          if (wb_exception[CAUSE_ILLEGAL_INSTRUCTION]) begin
            csr_mtval <= XLEN'(wb_instr[31:0]);  // Original encoding saved at fetch.
          end else if (wb_exception[CAUSE_MISALIGNED_INSTRUCTION] || wb_exception[CAUSE_INSTRUCTION_ACCESS_FAULT] ||
                       wb_exception[CAUSE_INSTRUCTION_PAGE_FAULT] || wb_exception[CAUSE_MISALIGNED_LOAD] ||
                       wb_exception[CAUSE_LOAD_ACCESS_FAULT] || wb_exception[CAUSE_LOAD_PAGE_FAULT] ||
                       wb_exception[CAUSE_MISALIGNED_STORE] || wb_exception[CAUSE_STORE_ACCESS_FAULT] ||
                       wb_exception[CAUSE_STORE_PAGE_FAULT]) begin
            csr_mtval <= wb_badaddr;
          end
        end
      end
    end
  end

  // Each protection entry has a single driver for every supported XLEN.
  generate
    // Generate zero readback for any unused architectural slots.
    for (idx = 0; idx < 16; idx = idx + 1) begin : gen_pmp_entry
      // Only implemented entries allocate configuration and address registers.
      if (idx < PMP_CNT) begin : gen_present
        // RV32 uses four consecutive CSRs. RV64 uses only PMPCFG0 and PMPCFG2.
        localparam integer LANE = idx % (XLEN / 8);
        localparam integer BANK = (idx / (XLEN / 8)) * (XLEN / 32);
        localparam [11:0] CFG_CSR = 12'(PMPCFG0 + BANK);
        localparam [11:0] ADDR_CSR = 12'(PMPADDR0 + idx);
        localparam integer ADDR_BITS = (XLEN == 32) ? 32 : 54;

        // Keep each byte and its address in an independently writable register pair.
        logic [     7:0] cfg;
        logic [XLEN-1:0] addr;
        // Apply the writable mask to the selected byte before enforcing the WARL rule.
        wire  [     7:0] write_byte = csr_wval[LANE*8+:8] & PMPCFG_MASK;
        wire             tor_locked;

        // A locked TOR region freezes the lower bound stored in its predecessor.
        if (idx < 15) begin : gen_neighbor
          assign tor_locked = csr_pmpcfg[idx+1][7] && (csr_pmpcfg[idx+1][4:3] == TOR);
        end else begin : gen_last  // No successor can lock the final bound.
          assign tor_locked = 1'b0;
        end

        // The base PMP profile forbids write permission without read permission.
        always @(posedge clk, negedge rstn) begin : p_pmp_config
          if (!rstn) begin
            cfg <= '0;
          end else if (!cfg[7] && ((ex_csr_we && ex_csr_reg == CFG_CSR && st_prv == PRV_M) ||
                                   (du_we_csr && du_addr == CFG_CSR))) begin
            cfg <= {write_byte[7:2], write_byte[1] & write_byte[0], write_byte[0]};
          end
        end

        // Retain every locked bound until reset.
        always @(posedge clk, negedge rstn) begin : p_pmp_address
          if (!rstn) begin
            addr <= '0;
          end else if (!cfg[7] && !tor_locked && ((ex_csr_we && ex_csr_reg == ADDR_CSR && st_prv == PRV_M) ||
                                                  (du_we_csr && du_addr == ADDR_CSR))) begin
            addr <= XLEN'(csr_wval[ADDR_BITS-1:0]);
          end
        end

        assign csr_pmpcfg[idx]  = cfg;
        assign csr_pmpaddr[idx] = addr;
      end else begin : gen_absent  // Unimplemented slots always read as zero.
        assign csr_pmpcfg[idx]  = '0;
        assign csr_pmpaddr[idx] = '0;
      end
    end
  endgenerate

  assign st_pmpcfg  = csr_pmpcfg[PMP_CNT-1:0];
  assign st_pmpaddr = csr_pmpaddr[PMP_CNT-1:0];

  //////////////////////////////////////////////////////////////////////////////
  // Supervisor Registers
  //////////////////////////////////////////////////////////////////////////////
  generate
    // Implement the supervisor control registers.
    if (HAS_SUPER) begin : gen_supervisor_state
      // Handle updates to the STVEC control register.
      always @(posedge clk, negedge rstn) begin : p_csr_stvec
        if (!rstn) begin
          csr_stvec <= STVEC_DEFAULT;
        end else if ((ex_csr_we && ex_csr_reg == STVEC && st_prv >= PRV_S) || (du_we_csr && du_addr == STVEC)) begin
          csr_stvec <= csr_wval & ~'h2;
        end
      end

      // Handle updates to the SCOUNTEREN control register.
      always @(posedge clk, negedge rstn) begin : p_csr_scounteren
        if (!rstn) begin
          csr_scounteren <= 'h0;
        end else
          if ((ex_csr_we && ex_csr_reg == SCOUNTEREN && st_prv >= PRV_S) || (du_we_csr && du_addr == SCOUNTEREN)) begin
          csr_scounteren <= csr_wval & 'h7;
        end
      end

      // Handle updates to the SEDELEG control register.
      always @(posedge clk, negedge rstn) begin : p_csr_sedeleg
        if (!rstn) begin
          csr_sedeleg <= 'h0;
        end else if ((ex_csr_we && ex_csr_reg == SEDELEG && st_prv >= PRV_S) || (du_we_csr && du_addr == SEDELEG)) begin
          csr_sedeleg <= csr_wval & ((1 << CAUSE_UMODE_ECALL) | (1 << CAUSE_SMODE_ECALL));
        end
      end

      // Handle updates to the SSCRATCH control register.
      always @(posedge clk, negedge rstn) begin : p_csr_sscratch
        if (!rstn) begin
          csr_sscratch <= 'h0;
        end else
          if ((ex_csr_we && ex_csr_reg == SSCRATCH && st_prv >= PRV_S) || (du_we_csr && du_addr == SSCRATCH)) begin
          csr_sscratch <= csr_wval;
        end
      end

      // Handle updates to the SATP control register.
      always @(posedge clk, negedge rstn) begin : p_csr_satp
        if (!rstn) begin
          csr_satp <= 'h0;
        end else if ((ex_csr_we && ex_csr_reg == SATP && st_prv >= PRV_S) || (du_we_csr && du_addr == SATP)) begin
          if (XLEN == 32 || csr_wval[XLEN-1-:4] == 4'd0 || csr_wval[XLEN-1-:4] == 4'd8) begin
            csr_satp <= csr_wval;
          end
        end
      end
    end else begin : gen_without_supervisor  // NO SUPERVISOR MODE
      assign csr_stvec      = 'h0;
      assign csr_scounteren = 'h0;
      assign csr_sedeleg    = 'h0;
      assign csr_sscratch   = 'h0;
      assign csr_satp       = 'h0;
    end
  endgenerate

  assign st_scounteren = csr_scounteren;

  //////////////////////////////////////////////////////////////////////////////
  // User Registers
  //////////////////////////////////////////////////////////////////////////////
  generate
    // Implement the user control registers.
    if (HAS_USER) begin : gen_user_state
      // Handle updates to the UTVEC control register.
      always @(posedge clk, negedge rstn) begin : p_csr_utvec
        if (!rstn) begin
          csr_utvec <= UTVEC_DEFAULT;
        end else if ((ex_csr_we && ex_csr_reg == UTVEC) || (du_we_csr && du_addr == UTVEC)) begin
          csr_utvec <= {csr_wval[XLEN-1:2], 2'b00};
        end
      end

      // Handle updates to the USCRATCH control register.
      always @(posedge clk, negedge rstn) begin : p_csr_uscratch
        if (!rstn) begin
          csr_uscratch <= 'h0;
        end else if ((ex_csr_we && ex_csr_reg == USCRATCH) || (du_we_csr && du_addr == USCRATCH)) begin
          csr_uscratch <= csr_wval;
        end
      end

    end else begin : gen_without_user  // NO USER MODE
      assign csr_utvec    = 'h0;
      assign csr_uscratch = 'h0;

    end
  endgenerate
endmodule
