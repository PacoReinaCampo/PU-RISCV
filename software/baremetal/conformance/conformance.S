/* Privileged self-checks. Write 1 on success or an odd error code to tohost. */
.section .text
.globl _start
.option norvc
.option norelax
.macro check csr, value
  csrr t1, \csr
  li t2, \value
  bne t1, t2, fail
  addi gp, gp, 2
.endm
_start:
  li gp, 3
  la t0, fail
  csrw mtvec, t0
#ifdef CASE_protection
  /* Exercise every byte and preserve the other lanes on CSR set and clear. */
#if __riscv_xlen == 32
  li t0, 0x19110b09
  csrw pmpcfg0, t0
  li t0, 0x080d181f
  csrw pmpcfg1, t0
  li t0, 0x1113090b
  csrw pmpcfg2, t0
  li t0, 0x1d1b1511
  csrw pmpcfg3, t0
  check pmpcfg0, 0x19110b09
  check pmpcfg1, 0x080d181f
  check pmpcfg2, 0x1113090b
  check pmpcfg3, 0x1d1b1511
#else
  li t0, 0x080d181f19110b09
  csrw pmpcfg0, t0
  li t0, 0x1d1b15111113090b
  csrw pmpcfg2, t0
  check pmpcfg0, 0x080d181f19110b09
  check pmpcfg2, 0x1d1b15111113090b
#endif
  csrsi pmpcfg0, 4
  csrci pmpcfg0, 4
#if __riscv_xlen == 32
  check pmpcfg0, 0x19110b09
#else
  check pmpcfg0, 0x080d181f19110b09
#endif
  /* The chosen WARL policy clears W for a reserved write-only entry. */
  li t0, 0x02
  csrw pmpcfg0, t0
  check pmpcfg0, 0
  /* A locked TOR entry protects both its own address and its lower bound. */
  li t0, 0x400
  csrw pmpaddr0, t0
  li t0, 0x800
  csrw pmpaddr1, t0
  li t0, 0x8900
  csrw pmpcfg0, t0
  csrw pmpaddr0, zero
  csrw pmpaddr1, zero
  csrw pmpcfg0, zero
  check pmpcfg0, 0x8900
  check pmpaddr0, 0x400
  check pmpaddr1, 0x800
  li t0, 0xaaa
  csrw mie, t0
  li t0, 0x20
  csrw mideleg, t0
  csrw sie, zero
  check mie, 0xa8a
  check sie, 0
  li t0, 0x222
  csrw sie, t0
  check mie, 0xaaa
  check sie, 0x20
  /* Start with identical writable status bits on both implementations. */
  csrw mstatus, zero
  csrsi sstatus, 1
  csrr t1, mstatus
  andi t1, t1, 1
  bnez t1, fail
#elif defined(CASE_regions)
  /* Lock three read-only regions in M mode and check exact write boundaries. */
  la s1, samples
  srli t0, s1, 2
  csrw pmpaddr0, t0
  addi t0, t0, 4
  csrw pmpaddr1, t0
  addi t0, t0, 4
  csrw pmpaddr2, t0
  addi t0, t0, 2
  csrw pmpaddr3, t0
  /* NA4 at +0, NAPOT 8 bytes at +16, TOR from +32 to +40. */
  li t0, 0x89009991
  csrw pmpcfg0, t0
  li s0, 0
  la t0, access_fault
  csrw mtvec, t0
  li t1, 123
  sw t1, 0(s1)
  sw t1, 4(s1)
  sw t1, 16(s1)
  sw t1, 20(s1)
  sw t1, 24(s1)
  sw t1, 32(s1)
  sw t1, 36(s1)
  sw t1, 40(s1)
  li t2, 5
  bne s0, t2, fail
  lw t3, 0(s1)
  bnez t3, fail
  lw t3, 4(s1)
  bne t3, t1, fail
  lw t3, 16(s1)
  bnez t3, fail
  lw t3, 20(s1)
  bnez t3, fail
  lw t3, 24(s1)
  bne t3, t1, fail
  lw t3, 32(s1)
  bnez t3, fail
  lw t3, 36(s1)
  bnez t3, fail
  lw t3, 40(s1)
  bne t3, t1, fail
  j pass
access_fault:
  csrr t3, mcause
  li t4, 7
  bne t3, t4, fail
  addi s0, s0, 1
  csrr t3, mepc
  addi t3, t3, 4
  csrw mepc, t3
  mret
.pushsection .regions,"aw"
.balign 16
samples: .zero 48
.popsection
#elif defined(CASE_word)
  li s0, 0
  li t0, -16
  li t1, 2
  li t2, 7
  la t3, illegal
  csrw mtvec, t3
  /* SRAW t2,t0,t1. RV32 must trap and preserve the destination. */
  .word 0x4062d3bb
#if __riscv_xlen == 32
  li t3, 1
  bne s0, t3, fail
  li t3, 7
  bne t2, t3, fail
#else
  bnez s0, fail
  li t3, -4
  bne t2, t3, fail
#endif
  j pass
illegal:
  csrr t3, mcause
  li t4, 2
  bne t3, t4, fail
  addi s0, s0, 1
  csrr t3, mepc
  addi t3, t3, 4
  csrw mepc, t3
  mret
#elif defined(CASE_mnmivec)
  /* Implementation-specific CSR, intentionally outside the standard Spike ISA. */
  li t0, 0x1237
  csrw 0x7c0, t0
  check 0x7c0, 0x1234
  csrsi 0x7c0, 8
  check 0x7c0, 0x123c
  csrci 0x7c0, 8
  check 0x7c0, 0x1234
#else
#error Missing test selection
#endif
pass:
  li gp, 1
fail:
  la t0, tohost
  sw gp, 0(t0)
1: j 1b
.section .tohost,"aw"
.balign 64
.globl tohost
tohost: .dword 0
.balign 64
.globl fromhost
fromhost: .dword 0
