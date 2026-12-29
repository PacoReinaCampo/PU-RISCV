--------------------------------------------------------------------------------
--                                            __ _      _     _               --
--                                           / _(_)    | |   | |              --
--                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              --
--               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              --
--              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              --
--               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              --
--                  | |                                                       --
--                  |_|                                                       --
--                                                                            --
--                                                                            --
--              MPSoC-RISCV CPU                                               --
--              Core - State Unit                                             --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2017-2018 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.pu_riscv_vhdl_pkg.all;
use work.vhdl_pkg.all;

-- Privilege transitions, traps and control register state.
entity pu_riscv_state is
  generic (
    -- Processor word size and interface dimensions.
    XLEN           : integer := 64;
    FLEN           : integer := 64;
    ILEN           : integer := 64;
    EXCEPTION_SIZE : integer := 16;

    -- Register file and ISA configuration.
    IS_RV32E : std_logic := '0';
    HAS_RVN  : std_logic := '1';
    HAS_RVC  : std_logic := '1';
    HAS_FPU  : std_logic := '1';
    HAS_MMU  : std_logic := '1';
    HAS_RVM  : std_logic := '1';
    HAS_RVA  : std_logic := '1';
    HAS_RVB  : std_logic := '1';
    HAS_RVT  : std_logic := '1';
    HAS_RVP  : std_logic := '1';
    HAS_EXT  : std_logic := '1';

    -- Privilege and instruction set options.
    HAS_USER  : std_logic := '1';
    HAS_SUPER : std_logic := '1';
    HAS_HYPER : std_logic := '1';

    -- Startup addresses and processor configuration.
    PC_INIT : std_logic_vector(63 downto 0) := X"0000000080000000";

    -- Initial exception and interrupt vectors.
    MNMIVEC_DEFAULT : std_logic_vector(63 downto 0) := X"0000000000000004";
    MTVEC_DEFAULT   : std_logic_vector(63 downto 0) := X"0000000000000040";
    HTVEC_DEFAULT   : std_logic_vector(63 downto 0) := X"0000000000000080";
    STVEC_DEFAULT   : std_logic_vector(63 downto 0) := X"00000000000000C0";
    UTVEC_DEFAULT   : std_logic_vector(63 downto 0) := X"0000000000000100";

    -- Manufacturer identification fields.
    JEDEC_BANK            : integer                      := 10;
    JEDEC_MANUFACTURER_ID : std_logic_vector(7 downto 0) := X"6E";

    -- Physical memory protection entries.
    PMP_CNT : integer := 16;
    HARTID  : integer := 0
    );
  port (
    -- Reset and clock connections.
    rstn : in std_logic;
    clk  : in std_logic;

    -- Program counter at decode.
    id_pc     : in std_logic_vector(XLEN-1 downto 0);
    id_bubble : in std_logic;
    id_instr  : in std_logic_vector(63 downto 0);
    id_stall  : in std_logic;

    -- Branch redirection controls.
    bu_flush  : in  std_logic;
    bu_nxt_pc : in  std_logic_vector(XLEN-1 downto 0);
    st_flush  : out std_logic;
    st_nxt_pc : out std_logic_vector(XLEN-1 downto 0);

    -- Program counter at writeback.
    wb_pc        : in std_logic_vector(XLEN-1 downto 0);
    wb_bubble    : in std_logic;
    wb_instr     : in std_logic_vector(ILEN-1 downto 0);
    wb_exception : in std_logic_vector(EXCEPTION_SIZE-1 downto 0);
    wb_badaddr   : in std_logic_vector(XLEN-1 downto 0);

    -- Interrupt and trap state.
    st_interrupt : out std_logic;
    st_prv       : out std_logic_vector(1 downto 0);   -- Privilege level
    st_xlen : out std_logic_vector(1 downto 0);        -- Active Architecture
    st_tvm : out std_logic;             -- trap on satp access or SFENCE.VMA
    st_tw : out std_logic;              -- trap on WFI (after time >=0)
    st_tsr : out std_logic;             -- trap SRET
    st_mcounteren : out std_logic_vector(XLEN-1 downto 0);
    st_scounteren : out std_logic_vector(XLEN-1 downto 0);
    st_pmpcfg     : out std_logic_matrix(PMP_CNT-1 downto 0)(7 downto 0);
    st_pmpaddr    : out std_logic_matrix(PMP_CNT-1 downto 0)(PLEN-1 downto 0);

    -- interrupts (3=M-mode, 0=U-mode)
    ext_int : in std_logic_vector(3 downto 0);   -- external interrupt (per privilege mode; determined by PIC)
    ext_tint : in std_logic;            -- machine timer interrupt
    ext_sint : in std_logic;            -- machine software interrupt (for ipi)
    ext_nmi : in std_logic;             -- non-maskable interrupt

    -- CSR interface
    ex_csr_reg  : in  std_logic_vector(11 downto 0);
    ex_csr_we   : in  std_logic;
    ex_csr_wval : in  std_logic_vector(XLEN-1 downto 0);
    st_csr_rval : out std_logic_vector(XLEN-1 downto 0);

    -- Debug interface
    du_stall  : in std_logic;
    du_flush  : in std_logic;
    du_we_csr : in std_logic;
    du_dato   : in std_logic_vector(XLEN-1 downto 0);       -- output from debug unit
    du_addr       : in  std_logic_vector(11 downto 0);
    du_ie         : in  std_logic_vector(31 downto 0);
    du_exceptions : out std_logic_vector(31 downto 0);
    vm_context_o  : out std_logic_vector(XLEN+4 downto 0) := (others => '0');
    fp_flags      : in  std_logic_vector(4 downto 0)      := (others => '0');
    fp_dirty      : in  std_logic                         := '0';
    fp_control    : out std_logic_vector(4 downto 0)
    );
end pu_riscv_state;

-- Decode control register accesses and preserve trap state across privilege transitions.
architecture rtl of pu_riscv_state is
  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  -- Extended operand width.
  constant EXT_XLEN : integer := XLEN-32;

  ------------------------------------------------------------------------------
  -- Signals
  ------------------------------------------------------------------------------
  -- Floating point registers
  signal csr_fcsr_rm    : std_logic_vector(2 downto 0);
  signal csr_fcsr_flags : std_logic_vector(4 downto 0);

  -- Floating point control and status.
  signal m_cbze   : std_logic;
  signal s_cbze   : std_logic;
  signal csr_fcsr : std_logic_vector(7 downto 0);

  -- User trap setup
  signal csr_utvec : std_logic_vector(XLEN-1 downto 0);

  -- Control register write enables.
  signal csr_utvec_we : std_logic_vector(XLEN-1 downto 0);

  -- User trap handler
  signal csr_uscratch : std_logic_vector(XLEN-1 downto 0);  -- scratch register
  signal csr_uepc : std_logic_vector(XLEN-1 downto 0);      -- exception program counter
  signal csr_ucause : std_logic_vector(XLEN-1 downto 0);    -- trap cause
  signal csr_utval : std_logic_vector(XLEN-1 downto 0);     -- bad address

  -- Supervisor

  -- Supervisor trap setup
  signal csr_stvec : std_logic_vector(XLEN-1 downto 0);       -- trap handler base address
  signal csr_scounteren : std_logic_vector(XLEN-1 downto 0);  -- Enable performance counters for lower privilege level
  signal csr_sedeleg : std_logic_vector(XLEN-1 downto 0);     -- trap delegation register

  signal csr_stvec_we : std_logic_vector(XLEN-1 downto 0);

  -- Supervisor trap handler
  signal csr_sscratch : std_logic_vector(XLEN-1 downto 0);  -- scratch register
  signal csr_sepc : std_logic_vector(XLEN-1 downto 0);      -- exception program counter
  signal csr_scause : std_logic_vector(XLEN-1 downto 0);    -- trap cause
  signal csr_stval : std_logic_vector(XLEN-1 downto 0);     -- bad address

  -- Supervisor protection and Translation
  signal csr_satp : std_logic_vector(XLEN-1 downto 0);  -- Address translation & protection

--  //Hypervisor
--  //Hypervisor Trap Setup
--  logic  [XLEN-1:0] csr_htvec;    //trap handler base address
--  logic  [XLEN-1:0] csr_hedeleg;  //trap delegation register
--
--  //Hypervisor trap handler
--  logic  [XLEN-1:0] csr_hscratch; //scratch register
--  logic  [XLEN-1:0] csr_hepc;     //exception program counter
--  logic  [XLEN-1:0] csr_hcause;   //trap cause
--  logic  [XLEN-1:0] csr_htval;    //bad address
--
--  //Hypervisor protection and Translation
--  //TBD per spec v1.7, somewhat defined in 1.9, removed in 1.10

  -- Machine
  signal csr_mvendorid_bank : std_logic_vector(7 downto 0);    -- Vendor-ID
  signal csr_mvendorid_offset : std_logic_vector(6 downto 0);  -- Vendor-ID

  signal csr_mvendorid : std_logic_vector(14 downto 0);

  signal csr_marchid : std_logic_vector(XLEN-1 downto 0);  -- Architecture ID
  signal csr_mimpid : std_logic_vector(31 downto 0);   -- Revision number
  signal csr_mhartid : std_logic_vector(XLEN-1 downto 0);  -- Hardware Thread ID

  -- Machine Trap Setup
  signal csr_mstatus_sd  : std_logic;
  signal csr_mstatus_sxl : std_logic_vector(1 downto 0);   -- S-Mode XLEN
  signal csr_mstatus_uxl : std_logic_vector(1 downto 0);   -- U-Mode XLEN
  -- logic  [4      :0] csr_mstatus_vm;   //virtualisation management
  signal csr_mstatus_tsr  : std_logic;
  signal csr_mstatus_tw   : std_logic;
  signal csr_mstatus_tvm  : std_logic;
  signal csr_mstatus_mxr  : std_logic;
  signal csr_mstatus_sum  : std_logic;
  signal csr_mstatus_mprv : std_logic;                     -- memory privilege

  signal csr_mstatus_xs : std_logic_vector(1 downto 0);  -- user extension status
  signal csr_mstatus_fs : std_logic_vector(1 downto 0);  -- floating point status

  signal csr_mstatus_mpp : std_logic_vector(1 downto 0);
  signal csr_mstatus_hpp : std_logic_vector(1 downto 0);   -- previous privilege levels
  signal csr_mstatus_spp : std_logic;   -- supervisor previous privilege level
  signal csr_mstatus_mpie : std_logic;
  signal csr_mstatus_hpie : std_logic;
  signal csr_mstatus_spie : std_logic;
  signal csr_mstatus_upie : std_logic;  -- previous interrupt enable bits
  signal csr_mstatus_mie : std_logic;
  signal csr_mstatus_hie : std_logic;
  signal csr_mstatus_sie : std_logic;
  signal csr_mstatus_uie : std_logic;   -- interrupt enable bits (per privilege level)

  signal csr_misa_base : std_logic_vector(1 downto 0);        -- Machine ISA
  signal csr_misa_extensions : std_logic_vector(25 downto 0);

  signal csr_mnmivec : std_logic_vector(XLEN-1 downto 0);     -- ROALOGIC NMI handler base address
  signal csr_mtvec : std_logic_vector(XLEN-1 downto 0);       -- trap handler base address
  signal csr_mcounteren : std_logic_vector(XLEN-1 downto 0);  -- Enable performance counters for lower level
  signal csr_medeleg : std_logic_vector(XLEN-1 downto 0);     -- Exception delegation
  signal csr_mideleg : std_logic_vector(XLEN-1 downto 0);     -- Interrupt delegation

  signal csr_mtvec_we : std_logic_vector(XLEN-1 downto 0);

  -- Interrupt enable fields.

  -- interrupt enable
  signal csr_mie : std_logic_vector(11 downto 0);
  -- Machine trap handler
  signal csr_mscratch : std_logic_vector(XLEN-1 downto 0);  -- scratch register
  signal csr_mepc : std_logic_vector(XLEN-1 downto 0);      -- exception program counter
  signal csr_mcause : std_logic_vector(XLEN-1 downto 0);    -- trap cause
  signal csr_mtval : std_logic_vector(XLEN-1 downto 0);     -- bad address

  -- interrupt pending
  signal csr_mip : std_logic_vector(11 downto 0);
  -- Machine protection and Translation
  signal csr_pmpcfg  : std_logic_matrix(PMP_CNT-1 downto 0)(7 downto 0);
  signal csr_pmpaddr : std_logic_matrix(PMP_CNT-1 downto 0)(PLEN-1 downto 0);

  -- Machine counters/Timers

  signal rtc_ticks  : std_logic_vector(63 downto 0);
  signal csr_mcycle : std_logic_vector(63 downto 0);

  -- Count instructions that retire without an exception.
  signal csr_minstret : std_logic_vector(63 downto 0);

  -- Active register width selection.
  signal is_rv32    : std_logic;
  signal is_rv32e_s : std_logic;
  signal is_rv64    : std_logic;
  signal is_rv128   : std_logic;
  signal has_rvc_s  : std_logic;
  signal has_fpu_s  : std_logic;
  signal has_fpud   : std_logic;
  signal has_fpuq   : std_logic;
  signal has_decfpu : std_logic;
  signal has_mmu_s  : std_logic;
  signal has_muldiv : std_logic;
  signal has_amo    : std_logic;
  signal has_bm     : std_logic;
  signal has_tmem   : std_logic;
  signal has_simd   : std_logic;
  signal has_n      : std_logic;
  signal has_u      : std_logic;
  signal has_s      : std_logic;
  signal has_h      : std_logic;
  signal has_ext_s  : std_logic;

  signal mstatus_s : std_logic_vector(127 downto 0);  -- mstatus_s is special (can be larger than 32bits)
  signal uxl_wval : std_logic_vector(1 downto 0);   -- u/sxl are taken from bits 35:32
  signal sxl_wval : std_logic_vector(1 downto 0);   -- and can only have limited values

  signal soft_seip : std_logic;  -- software supervisor-external-interrupt
  signal soft_ueip : std_logic;         -- software user-external-interrupt

  signal take_interrupt : std_logic;

  -- Pending interrupt arbitration.
  signal st_int          : std_logic_vector(11 downto 0);
  signal interrupt_cause : std_logic_vector(3 downto 0);
  signal trap_cause      : std_logic_vector(3 downto 0);

  -- Mux for debug-unit
  signal csr_raddr : std_logic_vector(11 downto 0);      -- CSR read address
  signal csr_wval : std_logic_vector(XLEN-1 downto 0);   -- CSR write value

  signal st_prv_sgn : std_logic_vector(1 downto 0);  -- Privilege level

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------
  -- Determine the cause code for an exception vector.
  function get_trap_cause (
    -- Active exception flags.
    exception : std_logic_vector(EXCEPTION_SIZE-1 downto 0)
    ) return std_logic_vector is
    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Accumulate the result of get_trap_cause.
    variable get_trap_cause_return : std_logic_vector(3 downto 0);
  begin
    get_trap_cause_return := "0000";

    for n in 0 to EXCEPTION_SIZE - 1 loop
      if (exception(n) = '1') then
        get_trap_cause_return := std_logic_vector(to_unsigned(n, 4));
      end if;
    end loop;
    return get_trap_cause_return;
  end get_trap_cause;

begin
  ------------------------------------------------------------------------------
  -- Body
  ------------------------------------------------------------------------------
  csr_mvendorid <= (csr_mvendorid_bank & csr_mvendorid_offset);

  is_rv32    <= to_stdlogic(XLEN = 32);
  is_rv64    <= to_stdlogic(XLEN = 64);
  is_rv128   <= to_stdlogic(XLEN = 128);
  is_rv32e_s <= to_stdlogic(IS_RV32E /= '0') and is_rv32;
  has_n <= '0';  -- Unimplemented extension.
  has_u      <= to_stdlogic(HAS_USER /= '0');
  has_s      <= to_stdlogic(HAS_SUPER /= '0') and has_u;
  has_h      <= '0';  -- (HAS_HYPER  !=   0) & has_s;   //No Hypervisor

  has_rvc_s  <= to_stdlogic(HAS_RVC /= '0');
  has_fpu_s <= HAS_FPU;
  has_fpuq   <= to_stdlogic(FLEN = 128) and has_fpu_s;
  has_fpud   <= (to_stdlogic(FLEN = 64) and has_fpu_s) or has_fpuq;
  has_decfpu <= '0';
  has_mmu_s  <= to_stdlogic(HAS_MMU /= '0') and has_s;
  has_muldiv <= to_stdlogic(HAS_RVM /= '0');
  has_amo    <= to_stdlogic(HAS_RVA /= '0');
  has_bm     <= to_stdlogic(HAS_RVB /= '0');
  has_tmem <= '0';  -- Unimplemented extension.
  has_simd <= '0';  -- Unimplemented extension.
  has_ext_s <= '0';  -- Unimplemented extension.

  -- Mux address/data for Debug-Unit access
  csr_raddr <= du_addr
               when du_stall = '1' else ex_csr_reg;
  csr_wval <= du_dato
              when du_stall = '1' else ex_csr_wval;

  -- Priviliged Control Registers

  -- mstatus_s has different values for RV32 and RV64/RV128
  -- treat it here as though it is a 128bit register
  mstatus_s <= (csr_mstatus_sd & "0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000" & csr_mstatus_sxl & csr_mstatus_uxl & "000000000" & csr_mstatus_tsr & csr_mstatus_tw & csr_mstatus_tvm & csr_mstatus_mxr & csr_mstatus_sum & csr_mstatus_mprv & csr_mstatus_xs & csr_mstatus_fs & csr_mstatus_mpp & "00" & csr_mstatus_spp & csr_mstatus_mpie & '0' & csr_mstatus_spie & csr_mstatus_upie & csr_mstatus_mie & '0' & csr_mstatus_sie & csr_mstatus_uie);

  -- Read
  -- Read csr.
  p_read_csr : process (m_cbze, s_cbze, csr_fcsr, rtc_ticks, csr_raddr, csr_fcsr_flags, csr_fcsr_rm, csr_marchid, csr_mcause, csr_mcounteren, csr_mcycle, csr_medeleg, csr_mepc, csr_mhartid, csr_mideleg, csr_mie, csr_mimpid, csr_minstret, csr_mip, csr_misa_base, csr_misa_extensions, csr_mnmivec, csr_mscratch, csr_mtval, csr_mtvec, csr_mvendorid, csr_pmpaddr, csr_pmpcfg, csr_satp, csr_scause, csr_scounteren, csr_sedeleg, csr_sepc, csr_sscratch, csr_stval, csr_stvec, csr_ucause, csr_uepc, csr_uscratch, csr_utval, csr_utvec, has_fpu_s, has_mmu_s, has_n, has_s, is_rv128, is_rv32, mstatus_s)
  begin
    case (csr_raddr) is
      -- User
      when USTATUS =>
        st_csr_rval <= (mstatus_s(127) & mstatus_s(XLEN-2 downto 0)) and (XLEN-1 downto 0 => '1');
      when UIE =>
        if (has_n = '1') then
          st_csr_rval <= (XLEN-1 downto 12 => '0') & (csr_mie and X"111");
        else
          st_csr_rval <= (others => '0');
        end if;
      when UTVEC =>
        if (has_n = '1') then
          st_csr_rval <= csr_utvec;
        else
          st_csr_rval <= (others => '0');
        end if;
      when USCRATCH =>
        if (has_n = '1') then
          st_csr_rval <= csr_uscratch;
        else
          st_csr_rval <= (others => '0');
        end if;
      when UEPC =>
        if (has_n = '1') then
          st_csr_rval <= csr_uepc;
        else
          st_csr_rval <= (others => '0');
        end if;
      when UCAUSE =>
        if (has_n = '1') then
          st_csr_rval <= csr_ucause;
        else
          st_csr_rval <= (others => '0');
        end if;
      when UTVAL =>
        if (has_n = '1') then
          st_csr_rval <= csr_utval;
        else
          st_csr_rval <= (others => '0');
        end if;
      when UIP =>
        if (has_n = '1') then
          st_csr_rval <= (XLEN-1 downto 12 => '0') & (csr_mip and csr_mideleg(11 downto 0) and X"111");
        else
          st_csr_rval <= (others => '0');
        end if;
      when x"30A" => st_csr_rval <= (XLEN-1 downto 8 => '0') & m_cbze & "0000000";
      when x"10A" => st_csr_rval <= (XLEN-1 downto 8 => '0') & s_cbze & "0000000";
      when FFLAGS =>
        if (has_fpu_s = '1') then
          st_csr_rval <= (XLEN-1 downto 5 => '0') & csr_fcsr_flags;
        else
          st_csr_rval <= (others => '0');
        end if;
      when FRM =>
        if (has_fpu_s = '1') then
          st_csr_rval <= (XLEN-1 downto 3 => '0') & csr_fcsr_rm;
        else
          st_csr_rval <= (others => '0');
        end if;
      when FCSR =>
        if (has_fpu_s = '1') then
          st_csr_rval <= (XLEN-1 downto 8 => '0') & csr_fcsr;
        else
          st_csr_rval <= (others => '0');
        end if;
      when CYCLE =>
        st_csr_rval <= csr_mcycle(XLEN-1 downto 0);
      when TIMEX => st_csr_rval <= rtc_ticks(XLEN-1 downto 0);
      when INSTRET =>
        st_csr_rval <= csr_minstret(XLEN-1 downto 0);
      when CYCLEH =>
        if (is_rv32 = '1') then
          st_csr_rval <= std_logic_vector(resize(unsigned(csr_mcycle(63 downto 32)), XLEN));
        else
          st_csr_rval <= (others => '0');
        end if;
      when TIMEH => st_csr_rval <= std_logic_vector(resize(unsigned(rtc_ticks(63 downto 32)), XLEN)) when XLEN = 32 else (others => '0');
      when INSTRETH =>
        if (is_rv32 = '1') then
          st_csr_rval <= std_logic_vector(resize(unsigned(csr_minstret(63 downto 32)), XLEN));
        else
          st_csr_rval <= (others => '0');
        end if;
      -- Supervisor
      when SSTATUS =>
        st_csr_rval <= (mstatus_s(127) & mstatus_s(XLEN-2 downto 0)) and (std_logic_vector(to_unsigned(1, XLEN) sll (XLEN-1)) or std_logic_vector(to_unsigned(3, XLEN) sll 32) or std_logic_vector(to_unsigned(16#DE133#, XLEN)));
      when STVEC =>
        if (has_s = '1') then
          st_csr_rval <= csr_stvec;
        else
          st_csr_rval <= (others => '0');
        end if;
      when SCOUNTEREN =>
        if (has_s = '1') then
          st_csr_rval <= csr_scounteren;
        else
          st_csr_rval <= (others => '0');
        end if;
      when SIE =>
        if (has_s = '1') then
          st_csr_rval <= (XLEN-1 downto 12 => '0') & (csr_mie and csr_mideleg(11 downto 0) and X"222");
        else
          st_csr_rval <= (others => '0');
        end if;
      when SEDELEG =>
        if (has_s = '1') then
          st_csr_rval <= csr_sedeleg;
        else
          st_csr_rval <= (others => '0');
        end if;
      when SIDELEG =>
        if (has_s = '1') then
          st_csr_rval <= csr_mideleg and (XLEN-1 downto 0 => '1');
        else
          st_csr_rval <= (others => '0');
        end if;
      when SSCRATCH =>
        if (has_s = '1') then
          st_csr_rval <= csr_sscratch;
        else
          st_csr_rval <= (others => '0');
        end if;
      when SEPC =>
        if (has_s = '1') then
          st_csr_rval <= csr_sepc;
        else
          st_csr_rval <= (others => '0');
        end if;
      when SCAUSE =>
        if (has_s = '1') then
          st_csr_rval <= csr_scause;
        else
          st_csr_rval <= (others => '0');
        end if;
      when STVAL =>
        if (has_s = '1') then
          st_csr_rval <= csr_stval;
        else
          st_csr_rval <= (others => '0');
        end if;
      when SIP =>
        if (has_s = '1') then
          st_csr_rval <= (XLEN-1 downto 12 => '0') & (csr_mip and csr_mideleg(11 downto 0) and X"333");
        else
          st_csr_rval <= (others => '0');
        end if;
      when SATP =>
        if (has_s = '1' and has_mmu_s = '1') then
          st_csr_rval <= csr_satp;
        else
          st_csr_rval <= (others => '0');
        end if;

--      //Hypervisor
--      HSTATUS   : st_csr_rval = {mstatus_s[127],mstatus_s[XLEN-2:0] & (1 << XLEN-1 | 2'b11 << 32 | 'hde133);
--      HTVEC     : st_csr_rval = has_h ? csr_htvec                       : 'h0;
--      HIE       : st_csr_rval = has_h ? csr_mie & 12'h777               : 'h0;
--      HEDELEG   : st_csr_rval = has_h ? csr_hedeleg                     : 'h0;
--      HIDELEG   : st_csr_rval = has_h ? csr_mideleg & 12'h333           : 'h0;
--      HSCRATCH  : st_csr_rval = has_h ? csr_hscratch                    : 'h0;
--      HEPC      : st_csr_rval = has_h ? csr_hepc                        : 'h0;
--      HCAUSE    : st_csr_rval = has_h ? csr_hcause                      : 'h0;
--      HTVAL     : st_csr_rval = has_h ? csr_htval                       : 'h0;
--      HIP       : st_csr_rval = has_h ? csr_mip & csr_mideleg & 12'h777 : 'h0;

      -- Machine
      when MISA =>
        st_csr_rval <= (csr_misa_base & (XLEN-3 downto 26 => '0') & csr_misa_extensions);
      when MVENDORID =>
        st_csr_rval <= (XLEN-1 downto csr_mvendorid'length => '0') & csr_mvendorid;
      when MARCHID =>
        st_csr_rval <= csr_marchid;
      when MIMPID =>
        -- Extend the four revision bytes to the architectural width.
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_mimpid), XLEN));
      when MHARTID =>
        st_csr_rval <= csr_mhartid;
      when MSTATUS =>
        st_csr_rval <= (mstatus_s(127) & mstatus_s(XLEN-2 downto 0));
      when MTVEC =>
        st_csr_rval <= csr_mtvec;
      when MCOUNTEREN =>
        st_csr_rval <= csr_mcounteren;
      when MNMIVEC =>
        st_csr_rval <= csr_mnmivec;
      when MEDELEG =>
        st_csr_rval <= csr_medeleg;
      when MIDELEG =>
        st_csr_rval <= csr_mideleg;
      when MIE =>
        st_csr_rval <= (XLEN-1 downto 12 => '0') & (csr_mie and X"FFF");
      when MSCRATCH =>
        st_csr_rval <= csr_mscratch;
      when MEPC =>
        st_csr_rval <= csr_mepc;
      when MCAUSE =>
        st_csr_rval <= csr_mcause;
      when MTVAL =>
        st_csr_rval <= csr_mtval;
      when MIP =>
        st_csr_rval <= (XLEN-1 downto 12 => '0') & csr_mip;
      when PMPCFG0 =>
        st_csr_rval <= (XLEN-1 downto 8 => '0') & csr_pmpcfg(00);
      when PMPCFG1 =>
        if (is_rv32 = '1') then
          st_csr_rval <= (XLEN-1 downto 8 => '0') & csr_pmpcfg(04);
        else
          st_csr_rval <= (others => '0');
        end if;
      when PMPCFG2 =>
        if (is_rv128 = '1') then
          st_csr_rval <= (XLEN-1 downto 8 => '0') & csr_pmpcfg(08);
        else
          st_csr_rval <= (others => '0');
        end if;
      when PMPCFG3 =>
        if (is_rv32 = '1') then
          st_csr_rval <= (XLEN-1 downto 8 => '0') & csr_pmpcfg(12);
        else
          st_csr_rval <= (others => '0');
        end if;
      when PMPADDR0 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(00)), XLEN));
      when PMPADDR1 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(01)), XLEN));
      when PMPADDR2 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(02)), XLEN));
      when PMPADDR3 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(03)), XLEN));
      when PMPADDR4 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(04)), XLEN));
      when PMPADDR5 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(05)), XLEN));
      when PMPADDR6 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(06)), XLEN));
      when PMPADDR7 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(07)), XLEN));
      when PMPADDR8 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(08)), XLEN));
      when PMPADDR9 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(09)), XLEN));
      when PMPADDR10 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(10)), XLEN));
      when PMPADDR11 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(11)), XLEN));
      when PMPADDR12 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(12)), XLEN));
      when PMPADDR13 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(13)), XLEN));
      when PMPADDR14 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(14)), XLEN));
      when PMPADDR15 =>
        st_csr_rval <= std_logic_vector(resize(unsigned(csr_pmpaddr(15)), XLEN));
      when MCYCLE =>
        st_csr_rval <= csr_mcycle(XLEN-1 downto 0);
      when MINSTRET =>
        st_csr_rval <= csr_minstret(XLEN-1 downto 0);
      when MCYCLEH =>
        if (is_rv32 = '1') then
          st_csr_rval <= std_logic_vector(resize(unsigned(csr_mcycle(63 downto 32)), XLEN));
        else
          st_csr_rval <= (others => '0');
        end if;
      when MINSTRETH =>
        if (is_rv32 = '1') then
          st_csr_rval <= std_logic_vector(resize(unsigned(csr_minstret(63 downto 32)), XLEN));
        else
          st_csr_rval <= (others => '0');
        end if;
      when others =>
        st_csr_rval <= (others => '0');
    end case;
  end process p_read_csr;

  -- Machine registers
  csr_misa_base <= RV128I
                   when is_rv128 = '1' else RV64I
                   when is_rv64 = '1'  else RV32I;
  -- reserved
  -- reserved
  -- reserved
  -- reserved for vector extensions
  -- user mode supported
  -- supervisor mode supported
  -- reserved
  -- reserved
  -- reserved
  -- reserved for JIT
  -- reserved
  -- additional extensions
  csr_misa_extensions <= ('0' & '0' & has_ext_s & '0' & '0' & has_u & has_tmem & has_s & '0' & has_fpuq & has_simd & '0' & has_n & has_muldiv & has_decfpu & '0' & '0' & not is_rv32e_s & '0' & '0' & has_fpu_s & is_rv32e_s & has_fpud & has_rvc_s & has_bm & has_amo);

  csr_mvendorid_bank       <= std_logic_vector(to_unsigned(JEDEC_BANK-1, 8));
  csr_mvendorid_offset     <= JEDEC_MANUFACTURER_ID(6 downto 0);
  csr_marchid              <= std_logic_vector(to_unsigned(1, XLEN) sll (XLEN-1)) or std_logic_vector(to_unsigned(ARCHID, XLEN));
  csr_mimpid(31 downto 24) <= std_logic_vector(to_unsigned(REVPRV_MAJOR, 8));
  csr_mimpid(23 downto 16) <= std_logic_vector(to_unsigned(REVPRV_MINOR, 8));
  csr_mimpid(15 downto 8)  <= std_logic_vector(to_unsigned(REVUSR_MAJOR, 8));
  csr_mimpid(7 downto 0)   <= std_logic_vector(to_unsigned(REVUSR_MINOR, 8));
  csr_mhartid              <= std_logic_vector(to_unsigned(HARTID, XLEN));

  -- mstatus_s
  csr_mstatus_sd <= reduce_and(csr_mstatus_fs) or reduce_and(csr_mstatus_xs);

  -- Pass a snapshot of the translation control fields to the memory system.
  vm_context_o <= csr_satp & csr_mstatus_mprv & csr_mstatus_mpp & csr_mstatus_sum & csr_mstatus_mxr
                  when has_mmu_s = '1' else (others => '0');

  -- Preserve the independent rounding mode, exception flags and environment controls.
  fp_control(4) <= to_stdlogic(st_prv_sgn = PRV_M or
                      (m_cbze = '1' and (st_prv_sgn = PRV_S or has_s = '0' or s_cbze = '1')));
  fp_control(3) <= has_fpu_s and reduce_or(csr_mstatus_fs);
  fp_control(2 downto 0) <= csr_fcsr_rm;
  csr_fcsr <= csr_fcsr_rm & csr_fcsr_flags;
  -- Writes replace the selected CSR field while arithmetic flags accumulate.
  p_fp_environment : process (clk, rstn)
  begin
    if rstn = '0' then
      csr_fcsr_rm <= (others => '0');
      csr_fcsr_flags <= (others => '0');
      m_cbze <= '0';
      s_cbze <= '0';
    elsif rising_edge(clk) then
      if has_fpu_s = '1' and fp_dirty = '1' then
        csr_fcsr_flags <= csr_fcsr_flags or fp_flags;
      end if;
      if ex_csr_we = '1' or du_we_csr = '1' then
        case csr_raddr is
          when FFLAGS => csr_fcsr_flags <= csr_wval(4 downto 0);
          when FRM => csr_fcsr_rm <= csr_wval(2 downto 0);
          when FCSR =>
            csr_fcsr_flags <= csr_wval(4 downto 0);
            csr_fcsr_rm <= csr_wval(7 downto 5);
          when x"30A" => m_cbze <= csr_wval(7);
          when x"10A" => s_cbze <= csr_wval(7);
          when others => null;
        end case;
      end if;
    end if;
  end process p_fp_environment;
  st_tvm <= csr_mstatus_tvm;
  st_tw  <= csr_mstatus_tw;
  st_tsr <= csr_mstatus_tsr;

  -- Choose the legal privilege widths for the configured register size.
  gen_privilege_width : if gen_rv128 : (XLEN = 128) generate
    sxl_wval <= csr_wval(35 downto 34)
                when reduce_or(csr_wval(35 downto 34)) = '1' else csr_mstatus_sxl;
    uxl_wval <= csr_wval(33 downto 32)
                when reduce_or(csr_wval(33 downto 32)) = '1' else csr_mstatus_uxl;
  elsif gen_rv64 : (XLEN = 64) generate
    sxl_wval <= csr_wval(35 downto 34)
                when csr_wval(35 downto 34) = RV32I or csr_wval(35 downto 34) = RV64I else csr_mstatus_sxl;
    uxl_wval <= csr_wval(33 downto 32)
                when csr_wval(33 downto 32) = RV32I or csr_wval(33 downto 32) = RV64I else csr_mstatus_uxl;
  elsif gen_default_width : (XLEN /= 32 and XLEN /= 64) generate
    sxl_wval <= "00";
    uxl_wval <= "00";
  end generate gen_privilege_width;

  -- Resolve xlen.
  p_resolve_xlen : process (csr_misa_base, csr_mstatus_sxl, csr_mstatus_uxl, has_s, has_u, st_prv_sgn)
  begin
    case (st_prv_sgn) is
      when PRV_S =>
        if (has_s = '1') then
          st_xlen <= csr_misa_base when XLEN = 32 else csr_mstatus_sxl;
        else
          st_xlen <= csr_misa_base;
        end if;
      when PRV_U =>
        if (has_u = '1') then
          st_xlen <= csr_misa_base when XLEN = 32 else csr_mstatus_uxl;
        else
          st_xlen <= csr_misa_base;
        end if;
      when others =>
        st_xlen <= csr_misa_base;
    end case;
  end process p_resolve_xlen;

  -- On the rising edge of clk, update privilege control.
  p_privilege_control : process (clk, rstn, csr_misa_base, has_ext_s, has_s, has_u)
  begin
    if (rstn = '0') then
      st_prv_sgn <= PRV_M;              -- start in machine mode
      st_nxt_pc  <= PC_INIT(XLEN-1 downto 0);
      st_flush   <= '1';
      -- csr_mstatus_vm   <= VM_MBARE;
      if (has_s = '1') then
        csr_mstatus_sxl <= csr_misa_base;
      else
        csr_mstatus_sxl <= "00";
      end if;

      if (has_u = '1') then
        csr_mstatus_uxl <= csr_misa_base;
      else
        csr_mstatus_uxl <= "00";
      end if;

      csr_mstatus_tsr  <= '0';
      csr_mstatus_tw   <= '0';
      csr_mstatus_tvm  <= '0';
      csr_mstatus_mxr  <= '0';
      csr_mstatus_sum  <= '0';
      csr_mstatus_mprv <= '0';
      csr_mstatus_xs   <= (has_ext_s & has_ext_s);
      csr_mstatus_fs   <= "00";

      csr_mstatus_mpp  <= "11";
      csr_mstatus_hpp  <= (others => '0');  -- reserved
      csr_mstatus_spp  <= has_s;
      csr_mstatus_mpie <= '0';
      csr_mstatus_hpie <= '0';              -- reserved
      csr_mstatus_spie <= '0';
      csr_mstatus_upie <= '0';
      csr_mstatus_mie  <= '0';
      csr_mstatus_hie  <= '0';              -- reserved
      csr_mstatus_sie  <= '0';
      csr_mstatus_uie  <= '0';
    elsif (rising_edge(clk)) then
      st_flush <= '0';
      if has_fpu_s = '1' and (fp_dirty = '1' or ((ex_csr_we = '1' or du_we_csr = '1') and
          (csr_raddr = FRM or csr_raddr = FFLAGS or csr_raddr = FCSR))) then
        csr_mstatus_fs <= "11";
      end if;
      -- write from EX, Machine Mode
      if ((ex_csr_we = '1' and ex_csr_reg = MSTATUS and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MSTATUS)) then
        --            csr_mstatus_vm    <= csr_wval[28:24];

        if (has_s = '1' and XLEN > 32) then
          csr_mstatus_sxl <= csr_misa_base;
        else
          csr_mstatus_sxl <= "00";
        end if;

        if (has_u = '1' and XLEN > 32) then
          csr_mstatus_uxl <= csr_misa_base when has_u = '1' else "00";
        else
          csr_mstatus_uxl <= "00";
        end if;

        if (has_s = '1') then
          csr_mstatus_tsr <= csr_wval(22);
        else
          csr_mstatus_tsr <= '0';
        end if;

        if (has_s = '1') then
          csr_mstatus_tw <= csr_wval(21);
        else
          csr_mstatus_tw <= '0';
        end if;

        if (has_s = '1') then
          csr_mstatus_tvm <= csr_wval(20);
        else
          csr_mstatus_tvm <= '0';
        end if;

        if (has_s = '1') then
          csr_mstatus_mxr <= csr_wval(19);
        else
          csr_mstatus_mxr <= '0';
        end if;

        if (has_s = '1') then
          csr_mstatus_sum <= csr_wval(18);
        else
          csr_mstatus_sum <= '0';
        end if;

        if (has_s = '1') then
          csr_mstatus_mprv <= csr_wval(17);
        else
          csr_mstatus_mprv <= '0';
        end if;

        if (has_ext_s = '1') then
          csr_mstatus_xs <= csr_wval(16 downto 15);
        else
          csr_mstatus_xs <= "00";
        end if;

        if (has_fpu_s = '1') then
          csr_mstatus_fs <= csr_wval(14 downto 13);
        else
          csr_mstatus_fs <= "00";
        end if;

        if csr_wval(12 downto 11) = PRV_M or (has_s = '1' and csr_wval(12 downto 11) = PRV_S) or (has_u = '1' and csr_wval(12 downto 11) = PRV_U) then
          csr_mstatus_mpp <= csr_wval(12 downto 11);
        end if;
        csr_mstatus_hpp <= (others => '0');  -- reserved

        if (has_s = '1') then
          csr_mstatus_spp <= csr_wval(8);
        else
          csr_mstatus_spp <= '0';
        end if;

        csr_mstatus_mpie <= csr_wval(7);
        csr_mstatus_hpie <= '0';        -- reserved

        if (has_s = '1') then
          csr_mstatus_spie <= csr_wval(5);
        else
          csr_mstatus_spie <= '0';
        end if;

        if (has_n = '1') then
          csr_mstatus_upie <= csr_wval(4);
        else
          csr_mstatus_upie <= '0';
        end if;

        csr_mstatus_mie <= csr_wval(3);
        csr_mstatus_hie <= '0';         -- reserved

        if (has_s = '1') then
          csr_mstatus_sie <= csr_wval(1);
        else
          csr_mstatus_sie <= '0';
        end if;

        if (has_n = '1') then
          csr_mstatus_uie <= csr_wval(0);
        else
          csr_mstatus_uie <= '0';
        end if;
      end if;
      -- Supervisor Mode access
      if (has_s = '1') then
        if ((ex_csr_we = '1' and ex_csr_reg = SSTATUS and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = SSTATUS)) then
          csr_mstatus_uxl <= csr_misa_base when has_u = '1' else "00";
          csr_mstatus_mxr <= csr_wval(19);
          csr_mstatus_sum <= csr_wval(18);

          if (has_ext_s = '1') then
            csr_mstatus_xs <= csr_wval(16 downto 15);
          else
            csr_mstatus_xs <= "00";
          end if;

          if (has_fpu_s = '1') then
            csr_mstatus_fs <= csr_wval(14 downto 13);
          else
            csr_mstatus_fs <= "00";
          end if;

          csr_mstatus_spp  <= csr_wval(8);
          csr_mstatus_spie <= csr_wval(5);

          if (has_n = '1') then
            csr_mstatus_upie <= csr_wval(4);
          else
            csr_mstatus_upie <= '0';
          end if;

          csr_mstatus_sie <= csr_wval(1);
          csr_mstatus_uie <= csr_wval(0);
        end if;
      end if;
      -- MRET,HRET,SRET,URET
      if id_bubble = '0' and bu_flush = '0' and du_stall = '0' and ((id_instr = MRET and st_prv_sgn = PRV_M) or (id_instr = SRET and (st_prv_sgn = PRV_M or (st_prv_sgn = PRV_S and csr_mstatus_tsr = '0')))) then
        case (id_instr) is
          -- pop privilege stack
          when MRET =>
            -- set privilege level
            st_prv_sgn       <= csr_mstatus_mpp;
            if csr_mstatus_mpp /= PRV_M then csr_mstatus_mprv <= '0'; end if;
            st_nxt_pc        <= csr_mepc;
            st_flush         <= '1';
            -- set MIE
            csr_mstatus_mie  <= csr_mstatus_mpie;
            csr_mstatus_mpie <= '1';

            if (has_u = '1') then
              csr_mstatus_mpp <= PRV_U;
            else
              csr_mstatus_mpp <= PRV_M;
            end if;

--          HRET : begin
--            //set privilege level
--            st_prv_sgn    <= csr_mstatus_hpp;
--            st_nxt_pc <= csr_hepc;
--            st_flush  <= 1'b1;
--
--            //set HIE
--            csr_mstatus_hie  <= csr_mstatus_hpie;
--            csr_mstatus_hpie <= 1'b1;
--            csr_mstatus_hpp  <= has_u ? PRV_U : PRV_M;
--          end
          when SRET =>
            -- set privilege level
            st_prv_sgn       <= ('0' & csr_mstatus_spp);
            csr_mstatus_mprv <= '0';
            st_nxt_pc        <= csr_sepc;
            st_flush         <= '1';
            -- set SIE
            csr_mstatus_sie  <= csr_mstatus_spie;
            csr_mstatus_spie <= '1';
            csr_mstatus_spp  <= '0';  -- Must have User-mode. SPP is only 1 bit
          when URET =>
            -- set privilege level
            st_prv_sgn       <= PRV_U;
            st_nxt_pc        <= csr_uepc;
            st_flush         <= '1';
            -- set UIE
            csr_mstatus_uie  <= csr_mstatus_upie;
            csr_mstatus_upie <= '1';
          when others =>
            null;
        end case;
      end if;
      -- push privilege stack
      if (ext_nmi = '1') then
        -- NMI always at Machine-mode
        st_prv_sgn       <= PRV_M;
        st_nxt_pc        <= csr_mnmivec;
        st_flush         <= '1';
        -- store current state
        csr_mstatus_mpie <= csr_mstatus_mie;
        csr_mstatus_mie  <= '0';
        csr_mstatus_mpp  <= st_prv_sgn;
      elsif (take_interrupt = '1') then
        st_flush <= not du_stall and not du_flush;

        -- Check if interrupts are delegated
        if (has_n = '1' and st_prv_sgn = PRV_U and (st_int and csr_mideleg(11 downto 0) and X"111") = X"111") then
          st_prv_sgn <= PRV_U;
          st_nxt_pc  <= std_logic_vector(unsigned(csr_utvec and not std_logic_vector(to_unsigned(3, XLEN))) + unsigned(csr_utvec_we));

          if (csr_utvec(0) = '1') then
            csr_utvec_we <= (XLEN-1 downto 4 => '0') & std_logic_vector(unsigned(interrupt_cause) sll 2);
          else
            csr_utvec_we <= (others => '0');
          end if;

          csr_mstatus_upie <= csr_mstatus_uie;
          csr_mstatus_uie  <= '0';
        elsif (has_s = '1' and (st_prv_sgn = PRV_U or st_prv_sgn = PRV_S) and csr_mideleg(to_integer(unsigned(interrupt_cause))) = '1') then
          st_prv_sgn <= PRV_S;
          st_nxt_pc <= csr_stvec and not std_logic_vector(to_unsigned(3, XLEN));
          if csr_stvec(0) = '1' then
            st_nxt_pc <= std_logic_vector(unsigned(csr_stvec(XLEN-1 downto 2)) + resize(unsigned(interrupt_cause), XLEN-2)) & "00";
          end if;

          csr_mstatus_spie <= csr_mstatus_sie;
          csr_mstatus_sie  <= '0';
          csr_mstatus_spp  <= st_prv_sgn(0);
        else                            --
--        else if (has_h && st_prv_sgn >= PRV_H && (st_int & csr_mideleg & 12'h777) ) begin
--          st_prv_sgn    <= PRV_H;
--          st_nxt_pc <= csr_htvec;
--
--          csr_mstatus_hpie <= csr_mstatus_hie;
--          csr_mstatus_hie  <= 1'b0;
--          csr_mstatus_hpp  <= st_prv_sgn;
--        end
          st_prv_sgn <= PRV_M;
          st_nxt_pc <= csr_mtvec and not std_logic_vector(to_unsigned(3, XLEN));
          if csr_mtvec(0) = '1' then
            st_nxt_pc <= std_logic_vector(unsigned(csr_mtvec(XLEN-1 downto 2)) + resize(unsigned(interrupt_cause), XLEN-2)) & "00";
          end if;

          csr_mstatus_mpie <= csr_mstatus_mie;
          csr_mstatus_mie  <= '0';
          csr_mstatus_mpp  <= st_prv_sgn;
        end if;
      elsif (reduce_or(wb_exception and not du_ie(15 downto 0)) = '1') then
        st_flush <= '1';
        if (has_n = '1' and st_prv_sgn = PRV_U and reduce_or(wb_exception and csr_medeleg(EXCEPTION_SIZE-1 downto 0)) = '1') then
          st_prv_sgn       <= PRV_U;
          st_nxt_pc        <= csr_utvec;
          csr_mstatus_upie <= csr_mstatus_uie;
          csr_mstatus_uie  <= '0';
        elsif (has_s = '1' and (st_prv_sgn = PRV_U or st_prv_sgn = PRV_S) and csr_medeleg(to_integer(unsigned(trap_cause))) = '1') then
          st_prv_sgn       <= PRV_S;
          st_nxt_pc        <= csr_stvec(XLEN-1 downto 2) & "00";
          csr_mstatus_spie <= csr_mstatus_sie;
          csr_mstatus_sie  <= '0';
          csr_mstatus_spp  <= st_prv_sgn(0);
        else
--        else if (has_h && st_prv_sgn >= PRV_H && |(wb_exception & csr_medeleg)) begin
--          st_prv_sgn <= PRV_H;
--          st_nxt_pc  <= csr_htvec;
--
--          csr_mstatus_hpie <= csr_mstatus_hie;
--          csr_mstatus_hie  <= 1'b0;
--          csr_mstatus_hpp  <= st_prv_sgn;
--        end

          st_prv_sgn       <= PRV_M;
          st_nxt_pc        <= csr_mtvec and not std_logic_vector(to_unsigned(3, XLEN));
          csr_mstatus_mpie <= csr_mstatus_mie;
          csr_mstatus_mie  <= '0';
          csr_mstatus_mpp  <= st_prv_sgn;
        end if;
      end if;
    end if;
  end process p_privilege_control;

  st_prv <= st_prv_sgn;

  -- Keep the wall-clock timebase independent of writes to the cycle counter.
  p_timebase : process (clk, rstn)
  begin
    if rstn = '0' then
      rtc_ticks <= (others => '0');
    elsif rising_edge(clk) then
      rtc_ticks <= std_logic_vector(unsigned(rtc_ticks) + 1);
    end if;
  end process p_timebase;

  -- mcycle, minstret
  gen_counter_width : if gen_word_counters : (XLEN = 32) generate
    -- On the rising edge of clk, update split counters.
    p_split_counters : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_mcycle   <= (others => '0');
        csr_minstret <= (others => '0');
      elsif (rising_edge(clk)) then
        -- cycle always counts (thread active time)
        if ((ex_csr_we = '1' and ex_csr_reg = MCYCLE and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MCYCLE)) then
          csr_mcycle(31 downto 0) <= csr_wval(31 downto 0);
        elsif ((ex_csr_we = '1' and ex_csr_reg = MCYCLEH and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MCYCLEH)) then
          csr_mcycle(63 downto 32) <= csr_wval(31 downto 0);
        else
          csr_mcycle <= std_logic_vector(unsigned(csr_mcycle)+1);
        end if;
        -- instruction retire counter
        if ((ex_csr_we = '1' and ex_csr_reg = MINSTRET and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MINSTRET)) then
          csr_minstret(31 downto 0) <= csr_wval(31 downto 0);
        elsif ((ex_csr_we = '1' and ex_csr_reg = MINSTRETH and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MINSTRETH)) then
          csr_minstret(63 downto 32) <= csr_wval(31 downto 0);
        elsif (wb_bubble = '0' and reduce_or(wb_exception) = '0') then
          csr_minstret <= std_logic_vector(unsigned(csr_minstret)+1);
        end if;
      end if;
    end process p_split_counters;
  elsif gen_wide_counters : (XLEN > 32) generate            -- (XLEN > 32) begin
    p_wide_counters : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_mcycle   <= (others => '0');
        csr_minstret <= (others => '0');
      elsif (rising_edge(clk)) then
        -- cycle always counts (thread active time)
        if ((ex_csr_we = '1' and ex_csr_reg = MCYCLE and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MCYCLE)) then
          csr_mcycle <= csr_wval(63 downto 0);
        else
          csr_mcycle <= std_logic_vector(unsigned(csr_mcycle)+1);
        end if;
        -- instruction retire counter
        if ((ex_csr_we = '1' and ex_csr_reg = MINSTRET and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MINSTRET)) then
          csr_minstret <= csr_wval(63 downto 0);
        elsif (wb_bubble = '0' and reduce_or(wb_exception) = '0') then
          csr_minstret <= std_logic_vector(unsigned(csr_minstret)+1);
        end if;
      end if;
    end process p_wide_counters;
  end generate gen_counter_width;

  -- mnmivec - RoaLogic Extension
  p_nonmaskable_vector : process (clk, rstn)
  begin
    if (rstn = '0') then
      csr_mnmivec <= MNMIVEC_DEFAULT(XLEN-1 downto 0);
    elsif (rising_edge(clk)) then
      if ((ex_csr_we = '1' and ex_csr_reg = MNMIVEC and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MNMIVEC)) then
        csr_mnmivec <= (csr_wval(XLEN-1 downto 2) & "00");
      end if;
    end if;
  end process p_nonmaskable_vector;

  -- mtvec
  -- On the rising edge of clk, update machine vector.
  p_machine_vector : process (clk, rstn)
  begin
    if (rstn = '0') then
      csr_mtvec <= MTVEC_DEFAULT(XLEN-1 downto 0);
    elsif (rising_edge(clk)) then
      if ((ex_csr_we = '1' and ex_csr_reg = MTVEC and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MTVEC)) then
        csr_mtvec <= csr_wval and not std_logic_vector(to_unsigned(2, XLEN));
      end if;
    end if;
  end process p_machine_vector;

  -- mcounteren
  -- On the rising edge of clk, update machine counter enable.
  p_machine_counter_enable : process (clk, rstn)
  begin
    if (rstn = '0') then
      csr_mcounteren <= (others => '0');
    elsif (rising_edge(clk)) then
      if ((ex_csr_we = '1' and ex_csr_reg = MCOUNTEREN and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MCOUNTEREN)) then
        csr_mcounteren <= csr_wval and std_logic_vector(to_unsigned(7, XLEN));
      end if;
    end if;
  end process p_machine_counter_enable;

  st_mcounteren <= csr_mcounteren;

  -- medeleg, mideleg
  gen_delegation : if gen_limited_modes : ((HAS_HYPER and HAS_SUPER and HAS_USER) = '0') generate
  -- csr_medeleg <= (others => '0');
  -- csr_mideleg <= (others => '0');
  elsif gen_delegated_modes : ((HAS_HYPER or HAS_SUPER or HAS_USER) = '1') generate  -- medeleg
    -- On the rising edge of clk, delegate exceptions.
    p_delegate_exceptions : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_medeleg <= (others => '0');
      elsif (rising_edge(clk)) then
        if ((ex_csr_we = '1' and ex_csr_reg = MEDELEG and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MEDELEG)) then
          csr_medeleg <= csr_wval and (XLEN-1 downto 0 => '1');
        end if;
      end if;
    end process p_delegate_exceptions;

    -- mideleg
    -- On the rising edge of clk, delegate interrupts.
    p_delegate_interrupts : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_mideleg <= (others => '0');
      elsif (rising_edge(clk)) then
        if ((ex_csr_we = '1' and ex_csr_reg = MIDELEG and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MIDELEG)) then
          csr_mideleg(SEI) <= has_s and csr_wval(SEI);
          csr_mideleg(STI) <= has_s and csr_wval(STI);
          csr_mideleg(SSI) <= has_s and csr_wval(SSI);
          csr_mideleg(USI) <= has_n and csr_wval(USI);
--
--        else if (has_h) begin
--          if ( (ex_csr_we && ex_csr_reg == HIDELEG && st_prv_sgn >= PRV_H) ||
--               (du_we_csr && du_addr    == HIDELEG)                  ) begin
--            csr_mideleg[SSI] <= has_s & csr_wval[SSI];
--            csr_mideleg[USI] <= has_n & csr_wval[USI];
--          end
--        end
        elsif (has_s = '1') then
          if ((ex_csr_we = '1' and ex_csr_reg = SIDELEG and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = SIDELEG)) then
            csr_mideleg(USI) <= has_n and csr_wval(USI);
          end if;
        end if;
      end if;
    end process p_delegate_interrupts;
  end generate gen_delegation;

  -- mip
  -- On the rising edge of clk, update pending interrupts.
  p_pending_interrupts : process (clk, rstn)
  begin
    if (rstn = '0') then
      csr_mip   <= (others => '0');
      soft_seip <= '0';
      soft_ueip <= '0';
    elsif (rising_edge(clk)) then
      -- external interrupts
      csr_mip(MEI) <= ext_int(to_integer(unsigned(PRV_M)));
      csr_mip(HEI) <= has_h and ext_int(to_integer(unsigned(PRV_H)));
      csr_mip(SEI) <= has_s and (ext_int(to_integer(unsigned(PRV_S))) or soft_seip);
      csr_mip(UEI) <= has_n and (ext_int(to_integer(unsigned(PRV_U))) or soft_ueip);
      -- may only be written by M-mode
      if ((ex_csr_we = '1' and ex_csr_reg = MIP and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MIP)) then
        soft_seip <= csr_wval(SEI) and has_s;
        soft_ueip <= csr_wval(UEI) and has_n;
      end if;
      -- timer interrupts
      csr_mip(MTI) <= ext_tint;
      -- may only be written by M-mode
      if ((ex_csr_we = '1' and ex_csr_reg = MIP and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MIP)) then
        csr_mip(HTI) <= csr_wval(HTI) and has_h;
        csr_mip(STI) <= csr_wval(STI) and has_s;
        csr_mip(UTI) <= csr_wval(UTI) and has_n;
      end if;
      -- software interrupts
      csr_mip(MSI) <= ext_sint;
      -- Machine Mode write
      if ((ex_csr_we = '1' and ex_csr_reg = MIP and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MIP)) then
        csr_mip(HSI) <= csr_wval(HSI) and has_h;
        csr_mip(SSI) <= csr_wval(SSI) and has_s;
        csr_mip(USI) <= csr_wval(USI) and has_n;
--        else if (has_h) begin
--          //Hypervisor Mode write
--          if ( (ex_csr_we && ex_csr_reg == HIP && st_prv_sgn >= PRV_H) ||
--               (du_we_csr && du_addr    == HIP)                   ) begin
--              csr_mip(HSI) <= csr_wval[HSI] & csr_mideleg[HSI];
--              csr_mip(SSI) <= csr_wval[SSI] & csr_mideleg[SSI] & has_s;
--              csr_mip(USI) <= csr_wval[USI] & csr_mideleg[USI] & has_n;
--            end
--        end
      elsif (has_s = '1') then
        -- Supervisor Mode write
        if ((ex_csr_we = '1' and ex_csr_reg = SIP and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = SIP)) then
          csr_mip(SSI) <= csr_wval(SSI) and csr_mideleg(SSI);
          csr_mip(USI) <= csr_wval(USI) and csr_mideleg(USI) and has_n;
        end if;
      elsif (has_n = '1') then
        -- User Mode write
        if ((ex_csr_we = '1' and ex_csr_reg = UIP) or (du_we_csr = '1' and du_addr = UIP)) then
          csr_mip(USI) <= csr_wval(USI) and csr_mideleg(USI);
        end if;
      end if;
    end if;
  end process p_pending_interrupts;

  -- mie
  -- On the rising edge of clk, enable interrupts.
  p_enable_interrupts : process (clk, rstn)
  begin
    if (rstn = '0') then
      csr_mie <= (others => '0');
    elsif (rising_edge(clk)) then
      if ((ex_csr_we = '1' and ex_csr_reg = MIE and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MIE)) then
        csr_mie(MEI) <= csr_wval(MEI);
        csr_mie(HEI) <= csr_wval(HEI) and has_h;
        csr_mie(SEI) <= csr_wval(SEI) and has_s;
        csr_mie(UEI) <= csr_wval(UEI) and has_n;
        csr_mie(MTI) <= csr_wval(MTI);
        csr_mie(HTI) <= csr_wval(HTI) and has_h;
        csr_mie(STI) <= csr_wval(STI) and has_s;
        csr_mie(UTI) <= csr_wval(UTI) and has_n;
        csr_mie(MSI) <= csr_wval(MSI);
        csr_mie(HSI) <= csr_wval(HSI) and has_h;
        csr_mie(SSI) <= csr_wval(SSI) and has_s;
        csr_mie(USI) <= csr_wval(USI) and has_n;

--    else if (has_h) begin
--      if ( (ex_csr_we && ex_csr_reg == HIE && st_prv_sgn >= PRV_H) ||
--           (du_we_csr && du_addr    == HIE)                  ) begin
--        csr_mie(HEI) <= csr_wval[HEI];
--        csr_mie(SEI) <= csr_wval[SEI] & has_s;
--        csr_mie(UEI) <= csr_wval[UEI] & has_n;
--        csr_mie(HTI) <= csr_wval[HTI];
--        csr_mie(STI) <= csr_wval[STI] & has_s;
--        csr_mie(UTI) <= csr_wval[UTI] & has_n;
--        csr_mie(HSI) <= csr_wval[HSI];
--        csr_mie(SSI) <= csr_wval[SSI] & has_s;
--        csr_mie(USI) <= csr_wval[USI] & has_n;
--      end
--    end
      elsif (has_s = '1') then
        if ((ex_csr_we = '1' and ex_csr_reg = SIE and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = SIE)) then
          csr_mie(SEI) <= csr_wval(SEI);
          csr_mie(UEI) <= csr_wval(UEI) and has_n;
          csr_mie(STI) <= csr_wval(STI);
          csr_mie(UTI) <= csr_wval(UTI) and has_n;
          csr_mie(SSI) <= csr_wval(SSI);
          csr_mie(USI) <= csr_wval(USI) and has_n;
        end if;
      elsif (has_n = '1') then
        if ((ex_csr_we = '1' and ex_csr_reg = UIE) or (du_we_csr = '1' and du_addr = UIE)) then
          csr_mie(UEI) <= csr_wval(UEI);
          csr_mie(UTI) <= csr_wval(UTI);
          csr_mie(USI) <= csr_wval(USI);
        end if;
      end if;
    end if;
  end process p_enable_interrupts;

  -- mscratch
  -- On the rising edge of clk, update machine scratch.
  p_machine_scratch : process (clk, rstn)
  begin
    if (rstn = '0') then
      csr_mscratch <= (others => '0');
    elsif (rising_edge(clk)) then
      if ((ex_csr_we = '1' and ex_csr_reg = MSCRATCH and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MSCRATCH)) then
        csr_mscratch <= csr_wval;
      end if;
    end if;
  end process p_machine_scratch;

  trap_cause <= get_trap_cause(wb_exception and not du_ie(15 downto 0));

  -- decode interrupts
  -- priority external, software, timer
  -- Resolve the destination of each source before applying the global enable.
  p_interrupt_enable : process (all)
  begin
    for i in 0 to 11 loop
      if csr_mideleg(i) = '1' then
        st_int(i) <= csr_mip(i) and csr_mie(i) and
                     to_stdlogic(st_prv_sgn < PRV_S or (st_prv_sgn = PRV_S and csr_mstatus_sie = '1'));
      else
        st_int(i) <= csr_mip(i) and csr_mie(i) and
                     to_stdlogic(st_prv_sgn < PRV_M or (st_prv_sgn = PRV_M and csr_mstatus_mie = '1'));
      end if;
    end loop;
  end process p_interrupt_enable;

  -- Resolve simultaneous eligible interrupts in architectural priority order.
  p_select_interrupt_cause : process (all)

    ----------------------------------------------------------------------------
    -- Variables
    ----------------------------------------------------------------------------
    -- Mask the interrupts intercepted by the debug unit.
    variable pending_irq : std_logic_vector(11 downto 0);
  begin
    pending_irq := st_int and not du_ie(27 downto 16);
    interrupt_cause <= (others => '0');
    if pending_irq(5) = '1' then interrupt_cause <= std_logic_vector(to_unsigned(5, 4)); end if;
    if pending_irq(1) = '1' then interrupt_cause <= std_logic_vector(to_unsigned(1, 4)); end if;
    if pending_irq(9) = '1' then interrupt_cause <= std_logic_vector(to_unsigned(9, 4)); end if;
    if pending_irq(7) = '1' then interrupt_cause <= std_logic_vector(to_unsigned(7, 4)); end if;
    if pending_irq(3) = '1' then interrupt_cause <= std_logic_vector(to_unsigned(3, 4)); end if;
    if pending_irq(11) = '1' then interrupt_cause <= std_logic_vector(to_unsigned(11, 4)); end if;
    take_interrupt <= reduce_or(pending_irq) and not reduce_or(wb_exception) and not du_stall and not du_flush;
  end process p_select_interrupt_cause;

  -- for Debug Unit
  du_exceptions <= (X"0" & st_int & wb_exception) and du_ie;

  -- Update mepc and mcause
  p_take_trap : process (clk, rstn)
  begin
    if (rstn = '0') then
      st_interrupt <= '0';

      csr_mepc <= (others => '0');
      -- csr_hepc     <= 'h0;
      csr_sepc <= (others => '0');
      csr_uepc <= (others => '0');

      csr_mcause <= (others => '0');
      -- csr_hcause   <= 'h0;
      csr_scause <= (others => '0');
      csr_ucause <= (others => '0');

      csr_mtval <= (others => '0');
      -- csr_htval    <= 'h0;
      csr_stval <= (others => '0');
      csr_utval <= (others => '0');
    elsif (rising_edge(clk)) then
      -- Write access to regs (lowest priority)
      if ((ex_csr_we = '1' and ex_csr_reg = MEPC and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MEPC)) then
        csr_mepc <= (csr_wval(XLEN-1 downto 2) & (csr_wval(1) and has_rvc_s) & '0');
      end if;

--      if ( (ex_csr_we && ex_csr_reg == HEPC && st_prv_sgn >= PRV_H) ||
--           (du_we_csr && du_addr    == HEPC)                  )
--        csr_hepc <= {csr_wval[XLEN-1:2], csr_wval[1] & has_rvc_s, 1'b0};

      if ((ex_csr_we = '1' and ex_csr_reg = SEPC and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = SEPC)) then
        csr_sepc <= (csr_wval(XLEN-1 downto 2) & (csr_wval(1) and has_rvc_s) & '0');
      end if;
      if ((ex_csr_we = '1' and ex_csr_reg = UEPC and st_prv_sgn >= PRV_U) or (du_we_csr = '1' and du_addr = UEPC)) then
        csr_uepc <= (csr_wval(XLEN-1 downto 2) & (csr_wval(1) and has_rvc_s) & '0');
      end if;
      if ((ex_csr_we = '1' and ex_csr_reg = MCAUSE and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MCAUSE)) then
        csr_mcause <= csr_wval;
      end if;

--      if ( (ex_csr_we && ex_csr_reg == HCAUSE && st_prv_sgn >= PRV_H) ||
--           (du_we_csr && du_addr    == HCAUSE)                  )
--        csr_hcause <= csr_wval;

      if ((ex_csr_we = '1' and ex_csr_reg = SCAUSE and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = SCAUSE)) then
        csr_scause <= csr_wval;
      end if;
      if ((ex_csr_we = '1' and ex_csr_reg = UCAUSE and st_prv_sgn >= PRV_U) or (du_we_csr = '1' and du_addr = UCAUSE)) then
        csr_ucause <= csr_wval;
      end if;
      if ((ex_csr_we = '1' and ex_csr_reg = MTVAL and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = MTVAL)) then
        csr_mtval <= csr_wval;
      end if;

--      if ( (ex_csr_we && ex_csr_reg == HTVAL && st_prv_sgn >= PRV_H) ||
--           (du_we_csr && du_addr    == HTVAL)                  )
--        csr_htval <= csr_wval;

      if ((ex_csr_we = '1' and ex_csr_reg = STVAL and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = STVAL)) then
        csr_stval <= csr_wval;
      end if;
      if ((ex_csr_we = '1' and ex_csr_reg = UTVAL and st_prv_sgn >= PRV_U) or (du_we_csr = '1' and du_addr = UTVAL)) then
        csr_utval <= csr_wval;
      end if;
      -- Handle exceptions
      st_interrupt <= '0';

      -- priority external interrupts, software interrupts, timer interrupts, traps
      if (ext_nmi = '1') then  -- TO-DO: doesn't this cause a deadlock? Need to hold of NMI once handled
        -- NMI always at Machine Level
        st_interrupt <= '1';

        if (bu_flush = '1') then
          csr_mepc <= bu_nxt_pc;
        else
          csr_mepc <= id_pc;
        end if;

        csr_mcause <= std_logic_vector(to_unsigned(1, XLEN) sll (XLEN-1)) or (csr_mcause'range => '0');  -- Implementation dependent. '0' indicates 'unknown cause'
      elsif (take_interrupt = '1') then
        st_interrupt <= '1';
        -- Check if interrupts are delegated
        if (has_n = '1' and st_prv_sgn = PRV_U and (st_int and csr_mideleg(11 downto 0) and X"111") = X"111") then
          csr_ucause <= std_logic_vector(to_unsigned(1, XLEN) sll (XLEN-1)) or ((XLEN-1 downto 4 => '0') & interrupt_cause);
          csr_uepc   <= id_pc;
        elsif (has_s = '1' and (st_prv_sgn = PRV_U or st_prv_sgn = PRV_S) and csr_mideleg(to_integer(unsigned(interrupt_cause))) = '1') then
          csr_scause <= std_logic_vector(to_unsigned(1, XLEN) sll (XLEN-1)) or ((XLEN-1 downto 4 => '0') & interrupt_cause);
          csr_sepc   <= id_pc;
        else                            --
--        else if (has_h && st_prv_sgn >= PRV_H && (st_int & csr_mideleg & 12'h777) ) begin
--          csr_hcause <= (1 << (XLEN-1)) | interrupt_cause;
--          csr_hepc   <= id_pc;
--        end
          csr_mcause <= std_logic_vector(to_unsigned(1, XLEN) sll (XLEN-1)) or ((XLEN-1 downto 4 => '0') & interrupt_cause);
          csr_mepc   <= id_pc;
        end if;
      elsif (reduce_or(wb_exception and not du_ie(15 downto 0)) = '1') then
        -- Trap
        if (has_n = '1' and st_prv_sgn = PRV_U and reduce_or(wb_exception and csr_medeleg(EXCEPTION_SIZE-1 downto 0)) = '1') then
          csr_uepc   <= wb_pc;
          csr_ucause <= (XLEN-1 downto 4 => '0') & trap_cause;
          csr_utval  <= wb_badaddr;
        elsif (has_s = '1' and (st_prv_sgn = PRV_U or st_prv_sgn = PRV_S) and csr_medeleg(to_integer(unsigned(trap_cause))) = '1') then
          csr_sepc   <= wb_pc;
          csr_scause <= (XLEN-1 downto 4 => '0') & trap_cause;
          csr_stval <= (others => '0');

          if (wb_exception(CAUSE_ILLEGAL_INSTRUCTION) = '1') then
            csr_stval <= (others => '0');  -- Raw parcels are unavailable after decompression.
          elsif (wb_exception(CAUSE_MISALIGNED_INSTRUCTION) = '1' or
                 wb_exception(CAUSE_INSTRUCTION_ACCESS_FAULT) = '1' or
                 wb_exception(CAUSE_INSTRUCTION_PAGE_FAULT) = '1' or
                 wb_exception(CAUSE_MISALIGNED_LOAD) = '1' or
                 wb_exception(CAUSE_LOAD_ACCESS_FAULT) = '1' or
                 wb_exception(CAUSE_LOAD_PAGE_FAULT) = '1' or
                 wb_exception(CAUSE_MISALIGNED_STORE) = '1' or
                 wb_exception(CAUSE_STORE_ACCESS_FAULT) = '1' or
                 wb_exception(CAUSE_STORE_PAGE_FAULT) = '1') then
            csr_stval <= wb_badaddr;
          end if;
        else
--        else if (has_h && st_prv_sgn >= PRV_H && |(wb_exception & csr_medeleg)) begin
--          csr_hepc   <= wb_pc;
--          csr_hcause <= trap_cause;
--
--          if (wb_exception[CAUSE_ILLEGAL_INSTRUCTION]) begin
--            csr_htval <= wb_instr;
--          else if (wb_exception[CAUSE_MISALIGNED_INSTRUCTION] || wb_exception[CAUSE_INSTRUCTION_ACCESS_FAULT] || wb_exception[CAUSE_INSTRUCTION_PAGE_FAULT] ||
--                   wb_exception[CAUSE_MISALIGNED_LOAD       ] || wb_exception[CAUSE_LOAD_ACCESS_FAULT       ] || wb_exception[CAUSE_LOAD_PAGE_FAULT       ] ||
--                   wb_exception[CAUSE_MISALIGNED_STORE      ] || wb_exception[CAUSE_STORE_ACCESS_FAULT      ] || wb_exception[CAUSE_STORE_PAGE_FAULT      ] )
--            csr_htval <= wb_badaddr;
--          end
--        end
          csr_mepc   <= wb_pc;
          csr_mcause <= (XLEN -1 downto 4 => '0') & trap_cause;
          csr_mtval <= (others => '0');
          if (wb_exception(CAUSE_ILLEGAL_INSTRUCTION) = '1') then
            csr_mtval <= (others => '0');  -- Raw parcels are unavailable after decompression.
          elsif (wb_exception(CAUSE_MISALIGNED_INSTRUCTION) = '1' or
                 wb_exception(CAUSE_INSTRUCTION_ACCESS_FAULT) = '1' or
                 wb_exception(CAUSE_INSTRUCTION_PAGE_FAULT) = '1' or
                 wb_exception(CAUSE_MISALIGNED_LOAD) = '1' or
                 wb_exception(CAUSE_LOAD_ACCESS_FAULT) = '1' or
                 wb_exception(CAUSE_LOAD_PAGE_FAULT) = '1' or
                 wb_exception(CAUSE_MISALIGNED_STORE) = '1' or
                 wb_exception(CAUSE_STORE_ACCESS_FAULT) = '1' or
                 wb_exception(CAUSE_STORE_PAGE_FAULT) = '1') then
            csr_mtval <= wb_badaddr;
          end if;
        end if;
      end if;
    end if;
  end process p_take_trap;

  -- Physical Memory Protection & Translation registers
  gen_pmp_wide : if (XLEN > 64) generate  -- RV128
    -- Replicate PMP wide entries across the selected range.
    gen_pmp_wide_entries : for idx in 0 to 15 generate
      -- Select the PMP wide config implementation.
      gen_pmp_wide_config : if gen_wide_present : (idx < PMP_CNT) generate
        -- On the rising edge of clk, update PMP configuration wide.
        p_pmp_configuration_wide : process (clk, rstn)
        begin
          if (rstn = '0') then
            csr_pmpcfg(idx) <= (others => '0');
          elsif (rising_edge(clk)) then
            if ((ex_csr_we = '1' and ex_csr_reg = PMPCFG0 and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = PMPCFG0)) then
              if (csr_pmpcfg(idx)(7) = '0') then
                csr_pmpcfg(idx) <= csr_wval(idx*8+7 downto idx*8) and PMPCFG_MASK;
              end if;
            end if;
          end if;
        end process p_pmp_configuration_wide;
      elsif gen_wide_absent : (idx >= PMP_CNT) generate
        csr_pmpcfg(idx) <= (others => '0');
      end generate gen_pmp_wide_config;
    end generate gen_pmp_wide_entries;
  end generate gen_pmp_wide;
  -- next idx

  -- pmpaddr not defined for RV128 yet
  gen_pmp_double : if (XLEN > 32) generate  -- RV64
    -- Replicate PMP double low across the selected range.
    gen_pmp_double_low : for idx in 0 to 7 generate
      -- On the rising edge of clk, update PMP configuration low.
      p_pmp_configuration_low : process (clk, rstn)
      begin
        if (rstn = '0') then
          csr_pmpcfg(idx) <= (others => '0');
        elsif (rising_edge(clk)) then
          if ((ex_csr_we = '1' and ex_csr_reg = PMPCFG0 and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = PMPCFG0)) then
            if (idx < PMP_CNT and csr_pmpcfg(idx)(7) = '0') then
              csr_pmpcfg(idx) <= csr_wval(idx*8+7 downto idx*8) and PMPCFG_MASK;
            end if;
          end if;
        end if;
      end process p_pmp_configuration_low;
    end generate gen_pmp_double_low;
    -- next idx

    gen_pmp_double_high : for idx in 8 to 15 generate
      -- On the rising edge of clk, update PMP configuration high.
      p_pmp_configuration_high : process (clk, rstn)
      begin
        if (rstn = '0') then
          csr_pmpcfg(idx) <= (others => '0');
        elsif (rising_edge(clk)) then
          if ((ex_csr_we = '1' and ex_csr_reg = PMPCFG2 and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = PMPCFG2)) then
            if (idx < PMP_CNT and csr_pmpcfg(idx)(7) = '0') then
              csr_pmpcfg(idx) <= csr_wval((idx-8)*8+7 downto (idx-8)*8) and PMPCFG_MASK;
            end if;
          end if;
        end if;
      end process p_pmp_configuration_high;
    end generate gen_pmp_double_high;
    -- next idx

    gen_pmp_double_entries : for idx in 0 to 15 generate
      -- Select the PMP double address implementation.
      gen_pmp_double_address : if gen_double_present : (idx < PMP_CNT) generate
        -- Select the PMP double boundary implementation.
        gen_pmp_double_boundary : if gen_double_last : (idx = 15) generate
          -- On the rising edge of clk, update PMP last address wide.
          p_pmp_last_address_wide : process (clk, rstn)
          begin
            if (rstn = '0') then
              csr_pmpaddr(idx) <= (others => '0');
            elsif (rising_edge(clk)) then
              if ((ex_csr_we = '1' and ex_csr_reg = std_logic_vector(unsigned(PMPADDR0)+to_unsigned(idx, 12)) and st_prv_sgn = PRV_M and csr_pmpcfg(idx)(7) = '0') or (du_we_csr = '1' and du_addr = std_logic_vector(unsigned(PMPADDR0)+to_unsigned(idx, 12)))) then
                csr_pmpaddr(idx) <= ((XLEN-1 downto 54 => '0') & csr_wval(53 downto 0));
              end if;
            end if;
          end process p_pmp_last_address_wide;
        elsif gen_double_other : (idx /= 15) generate
          -- On the rising edge of clk, update PMP address wide.
          p_pmp_address_wide : process (clk, rstn)
          begin
            if (rstn = '0') then
              csr_pmpaddr(idx) <= (others => '0');
            elsif (rising_edge(clk)) then
              if ((ex_csr_we = '1' and ex_csr_reg = std_logic_vector(unsigned(PMPADDR0)+to_unsigned(idx, 12)) and st_prv_sgn = PRV_M and csr_pmpcfg(idx)(7) = '0' and not (csr_pmpcfg(idx+1)(4 downto 3) = TOR and csr_pmpcfg(idx+1)(7) = '1')) or (du_we_csr = '1' and du_addr = std_logic_vector(unsigned(PMPADDR0)+to_unsigned(idx, 12)))) then
                csr_pmpaddr(idx) <= ((XLEN-1 downto 54 => '0') & csr_wval(53 downto 0));
              end if;
            end if;
          end process p_pmp_address_wide;
        end generate gen_pmp_double_boundary;
      elsif gen_double_absent : (idx >= PMP_CNT) generate
        csr_pmpaddr(idx) <= (others => '0');
      end generate gen_pmp_double_address;
    end generate gen_pmp_double_entries;
  end generate gen_pmp_double;  -- next idx
  gen_pmp_word : if (XLEN <= 32) generate
    -- RV32
    -- Replicate PMP word bank 0 across the selected range.
    gen_pmp_word_bank_0 : for idx in 0 to 3 generate
      -- On the rising edge of clk, update PMP configuration bank 0.
      p_pmp_configuration_bank_0 : process (clk, rstn)
      begin
        if (rstn = '0') then
          csr_pmpcfg(idx) <= (others => '0');
        elsif (rising_edge(clk)) then
          if ((ex_csr_we = '1' and ex_csr_reg = PMPCFG0 and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = PMPCFG0)) then
            if (idx < PMP_CNT and csr_pmpcfg(idx)(7) = '0') then
              csr_pmpcfg(idx) <= csr_wval(idx*8+7 downto idx*8) and PMPCFG_MASK;
            end if;
          end if;
        end if;
      end process p_pmp_configuration_bank_0;
    end generate gen_pmp_word_bank_0;
    -- next idx

    gen_pmp_word_bank_1 : for idx in 4 to 8 - 1 generate
      -- On the rising edge of clk, update PMP configuration bank 1.
      p_pmp_configuration_bank_1 : process (clk, rstn)
      begin
        if (rstn = '0') then
          csr_pmpcfg(idx) <= (others => '0');
        elsif (rising_edge(clk)) then
          if ((ex_csr_we = '1' and ex_csr_reg = PMPCFG1 and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = PMPCFG1)) then
            if (idx < PMP_CNT and csr_pmpcfg(idx)(7) = '0') then
              csr_pmpcfg(idx) <= csr_wval((idx-4)*8+7 downto (idx-4)*8) and PMPCFG_MASK;
            end if;
          end if;
        end if;
      end process p_pmp_configuration_bank_1;
    end generate gen_pmp_word_bank_1;
    -- next idx

    gen_pmp_word_bank_2 : for idx in 8 to 12 - 1 generate
      -- On the rising edge of clk, update PMP configuration bank 2.
      p_pmp_configuration_bank_2 : process (clk, rstn)
      begin
        if (rstn = '0') then
          csr_pmpcfg(idx) <= (others => '0');
        elsif (rising_edge(clk)) then
          if ((ex_csr_we = '1' and ex_csr_reg = PMPCFG2 and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = PMPCFG2)) then
            if (idx < PMP_CNT and csr_pmpcfg(idx)(7) = '0') then
              csr_pmpcfg(idx) <= csr_wval((idx-8)*8+7 downto (idx-8)*8) and PMPCFG_MASK;
            end if;
          end if;
        end if;
      end process p_pmp_configuration_bank_2;
    end generate gen_pmp_word_bank_2;
    -- next idx

    gen_pmp_word_bank_3 : for idx in 12 to 15 generate
      -- On the rising edge of clk, update PMP configuration bank 3.
      p_pmp_configuration_bank_3 : process (clk, rstn)
      begin
        if (rstn = '0') then
          csr_pmpcfg(idx) <= (others => '0');
        elsif (rising_edge(clk)) then
          if ((ex_csr_we = '1' and ex_csr_reg = PMPCFG3 and st_prv_sgn = PRV_M) or (du_we_csr = '1' and du_addr = PMPCFG3)) then
            if (idx < PMP_CNT and csr_pmpcfg(idx)(7) = '0') then
              csr_pmpcfg(idx) <= csr_wval((idx-12)*8+7 downto (idx-12)*8) and PMPCFG_MASK;
            end if;
          end if;
        end if;
      end process p_pmp_configuration_bank_3;
    end generate gen_pmp_word_bank_3;
    -- next idx

    gen_pmp_word_entries : for idx in 0 to 15 generate
      -- Select the PMP word address implementation.
      gen_pmp_word_address : if gen_word_present : (idx < PMP_CNT) generate
        -- Select the PMP word boundary implementation.
        gen_pmp_word_boundary : if gen_word_last : (idx = 15) generate
          -- On the rising edge of clk, update PMP last address word.
          p_pmp_last_address_word : process (clk, rstn)
          begin
            if (rstn = '0') then
              csr_pmpaddr(idx) <= (others => '0');
            elsif (rising_edge(clk)) then
              if ((ex_csr_we = '1' and ex_csr_reg = std_logic_vector(unsigned(PMPADDR0)+to_unsigned(idx, 12)) and st_prv_sgn = PRV_M and csr_pmpcfg(idx)(7) = '0') or (du_we_csr = '1' and du_addr = std_logic_vector(unsigned(PMPADDR0)+to_unsigned(idx, 12)))) then
                csr_pmpaddr(idx) <= std_logic_vector(resize(unsigned(csr_wval), PLEN));
              end if;
            end if;
          end process p_pmp_last_address_word;
        elsif gen_word_other : (idx /= 15) generate
          -- On the rising edge of clk, update PMP address word.
          p_pmp_address_word : process (clk, rstn)
          begin
            if (rstn = '0') then
              csr_pmpaddr(idx) <= (others => '0');
            elsif (rising_edge(clk)) then
              if ((ex_csr_we = '1' and ex_csr_reg = std_logic_vector(unsigned(PMPADDR0)+to_unsigned(idx, 12)) and st_prv_sgn = PRV_M and csr_pmpcfg(idx)(7) = '0' and not (csr_pmpcfg(idx+1)(4 downto 3) = TOR and csr_pmpcfg(idx+1)(7) = '1')) or (du_we_csr = '1' and du_addr = std_logic_vector(unsigned(PMPADDR0)+to_unsigned(idx, 12)))) then
                csr_pmpaddr(idx) <= std_logic_vector(resize(unsigned(csr_wval), PLEN));
              end if;
            end if;
          end process p_pmp_address_word;
        end generate gen_pmp_word_boundary;
      elsif gen_word_fallback : (idx < PMP_CNT) generate
        csr_pmpaddr(idx) <= (others => '0');
      end generate gen_pmp_word_address;
    end generate gen_pmp_word_entries;
  end generate gen_pmp_word;
  -- next idx

  st_pmpcfg  <= csr_pmpcfg;
  st_pmpaddr <= csr_pmpaddr;

  ------------------------------------------------------------------------------
  -- Supervisor Registers
  ------------------------------------------------------------------------------
  -- Select the supervisor implementation.
  gen_supervisor : if gen_with_supervisor : (HAS_SUPER = '1') generate
    -- stvec
    -- On the rising edge of clk, update supervisor vector.
    p_supervisor_vector : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_stvec <= STVEC_DEFAULT(XLEN-1 downto 0);
      elsif (rising_edge(clk)) then
        if ((ex_csr_we = '1' and ex_csr_reg = STVEC and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = STVEC)) then
          csr_stvec <= csr_wval and not std_logic_vector(to_unsigned(2, XLEN));
        end if;
      end if;
    end process p_supervisor_vector;

    -- scounteren
    -- On the rising edge of clk, update supervisor counter enable.
    p_supervisor_counter_enable : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_scounteren <= (others => '0');
      elsif (rising_edge(clk)) then
        if ((ex_csr_we = '1' and ex_csr_reg = SCOUNTEREN and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = SCOUNTEREN)) then
          csr_scounteren <= csr_wval and std_logic_vector(to_unsigned(7, XLEN));
        end if;
      end if;
    end process p_supervisor_counter_enable;

    -- sedeleg
    -- On the rising edge of clk, update supervisor delegation.
    p_supervisor_delegation : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_sedeleg <= (others => '0');
      elsif (rising_edge(clk)) then
        if ((ex_csr_we = '1' and ex_csr_reg = SEDELEG and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = SEDELEG)) then
          csr_sedeleg <= csr_wval and (std_logic_vector(to_unsigned(2**CAUSE_UMODE_ECALL, XLEN)) or std_logic_vector(to_unsigned(2**CAUSE_SMODE_ECALL, XLEN)));
        end if;
      end if;
    end process p_supervisor_delegation;

    -- sscratch
    -- On the rising edge of clk, update supervisor scratch.
    p_supervisor_scratch : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_sscratch <= (others => '0');
      elsif (rising_edge(clk)) then
        if ((ex_csr_we = '1' and ex_csr_reg = SSCRATCH and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = SSCRATCH)) then
          csr_sscratch <= csr_wval;
        end if;
      end if;
    end process p_supervisor_scratch;

    -- satp
    -- On the rising edge of clk, update supervisor translation.
    p_supervisor_translation : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_satp <= (others => '0');
      elsif (rising_edge(clk)) then
        if ((ex_csr_we = '1' and ex_csr_reg = SATP and st_prv_sgn >= PRV_S) or (du_we_csr = '1' and du_addr = SATP)) then
          if XLEN = 32 or csr_wval(XLEN-1 downto XLEN-4) = X"0" or csr_wval(XLEN-1 downto XLEN-4) = X"8" then csr_satp <= csr_wval; end if;
        end if;
      end if;
    end process p_supervisor_translation;
  elsif gen_without_supervisor : (HAS_SUPER = '0') generate
    csr_stvec      <= (others => '0');
    csr_scounteren <= (others => '0');
    csr_sedeleg    <= (others => '0');
    csr_sscratch   <= (others => '0');
    csr_satp       <= (others => '0');
  end generate gen_supervisor;

  st_scounteren <= csr_scounteren;

  -- User Registers
  -- Select the user implementation.
  gen_user : if gen_with_user : (HAS_USER = '1') generate
    -- utvec
    -- On the rising edge of clk, update user vector.
    p_user_vector : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_utvec <= UTVEC_DEFAULT(XLEN-1 downto 0);
      elsif (rising_edge(clk)) then
        if ((ex_csr_we = '1' and ex_csr_reg = UTVEC) or (du_we_csr = '1' and du_addr = UTVEC)) then
          csr_utvec <= (csr_wval(XLEN-1 downto 2) & "00");
        end if;
      end if;
    end process p_user_vector;

    -- uscratch
    -- On the rising edge of clk, update user scratch.
    p_user_scratch : process (clk, rstn)
    begin
      if (rstn = '0') then
        csr_uscratch <= (others => '0');
      elsif (rising_edge(clk)) then
        if ((ex_csr_we = '1' and ex_csr_reg = USCRATCH) or (du_we_csr = '1' and du_addr = USCRATCH)) then
          csr_uscratch <= csr_wval;
        end if;
      end if;
    end process p_user_scratch;
  elsif gen_without_user : (HAS_USER = '0') generate
    csr_utvec    <= (others => '0');
    csr_uscratch <= (others => '0');
  end generate gen_user;
end rtl;
