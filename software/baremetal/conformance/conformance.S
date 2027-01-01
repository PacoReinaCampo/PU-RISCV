/* P1 images use the core testbench's P1_CHECK selector. Keep code
   addresses stable for the restart, cancellation and mtval checks. */
#if defined(P1_5_LOAD)
/* A failing load must prevent younger transfers from reaching the BIU. */
.option norvc
.section .text
.globl _start
_start:
    .word 0x51300013
    .word 0x6ab00013
    la s8, tohost
    la s9, scratch
    la a6, load_handler
    csrw mtvec, a6
    li s11, 0
    li a4, 68
    li a5, 85
    lw x0, 0(s9)
    lw t0, 0(s9)
    lw t1, 4(s9)
    add t2, t0, t1
    sw t2, 8(s9)
    lw t3, 8(s9)
#if __riscv_xlen == 64
    lwu t4, 24(s9)
#else
    lw t4, 24(s9)
#endif
    lw t5, 4(t4)
    add t6, t3, t5
    li a0, 65
    bne t6, a0, fail
fault:
    lw a4, 16(s9)
    lw a5, 20(s9)
    sw t0, 28(s9)
    j fail
resume:
    li a3, 68
    bne a4, a3, fail
    li a3, 85
    bne a5, a3, fail
    li a3, 1
    bne s11, a3, fail
    sw a3, 0(s8)
    j .
fail:
    li a3, 3
    sw a3, 0(s8)
    j .
    .org 0x300
load_handler:
    addi s11, s11, 1
    csrr a1, mcause
    li a6, 5
    bne a1, a6, fail
    csrr a1, mepc
    la a6, fault
    bne a1, a6, fail
    csrr a2, mtval
    addi a6, s9, 16
    bne a2, a6, fail
    la a1, resume
    csrw mepc, a1
    mret
.section .regions,"aw"
scratch:
    .word 19,23,0,0,0,7,0x80000800,0
.section .tohost,"aw"
.globl tohost
tohost:
    .zero 72

#elif defined(P1_12) || defined(P1_5_LSU) || defined(P1_5_FP)
/* Distinct two-word signatures select the expected interrupt window.
   The paired stream wraps the ROB before the deliberate illegal CSR. */
.option norvc
.section .text
.globl _start
_start:
#if defined(P1_12)
    .word 0x51200013
#elif defined(P1_5_FP)
    .word 0x51f00013
#else
    .word 0x51500013
#endif
    .word 0x6ab00013
    la s8, tohost
    la s9, scratch
    la a6, illegal_handler
    csrw mtvec, a6
    li s10, 0
    li s11, 0
#if defined(P1_12)
    li s0, 0
    li s1, 0
    li a0, 0
    li a1, 0
    li a2, 0
    li a3, 0
    li a4, 0
    li a5, 0
    nop
    .option rvc
    .rept 10
    c.addi s0, 1
    c.addi s1, 1
    c.addi a0, 1
    c.addi a1, 1
    c.addi a2, 1
    c.addi a3, 1
    c.addi a4, 1
    c.addi a5, 1
    .endr
    .option norvc
    add t0, s0, s1
    add t0, t0, a0
    add t0, t0, a1
    add t0, t0, a2
    add t0, t0, a3
    add t0, t0, a4
    add t0, t0, a5
    li t1, 80
    beq t0, t1, taken
poison_branch:
    sw t1, 12(s9)
    j fail
taken:
    sw t0, 0(s9)
    jal t2, target
poison_jump:
    sw t1, 16(s9)
    j fail
target:
    la a7, poison_jump
    bne t2, a7, fail
    lw t3, 0(s9)
    addi t3, t3, 1
    sw t3, 4(s9)
    li t4, 81
    bne t3, t4, fail
#else
    la a6, nmi_handler
    csrw 0x7c0, a6
#ifdef P1_5_FP
    li a5, 0x6000
    csrs mstatus, a5
    li a4, 38
    li a5, 2
    fcvt.d.w f0, a4
    fcvt.d.w f1, a5
fdiv:
    fdiv.d f2, f0, f1
    fcvt.w.d t0, f2, rtz
#else
    lw t0, 0(s9)
#endif
    addi t1, t0, 23
    addi t1, t1, 1
    li t2, 43
    bne t1, t2, fail
    li t2, 1
    bne s10, t2, fail
    sw t1, 4(s9)
#endif
illegal:
    .word 0xc0001073
poison_fault:
    sw t1, 20(s9)
    j fail
resume:
    li a3, 1
    bne s11, a3, fail
    sw a3, 0(s8)
    j .
fail:
    li a3, 3
    sw a3, 0(s8)
    j .
    .org 0x200
nmi_handler:
    addi s10, s10, 1
    csrr a5, mcause
    li a6, 1
    slli a6, a6, __riscv_xlen - 1
    bne a5, a6, fail
    csrr a7, mepc
    mret
    .org 0x300
illegal_handler:
    addi s11, s11, 1
    csrr a5, mcause
    li a6, 2
    bne a5, a6, fail
    csrr a5, mepc
    la a6, illegal
    bne a5, a6, fail
    /* The scalar decoder discards the original encoding and reports
       zero. The ROB retains the raw instruction for a precise trap. */
    csrr a2, mtval
#if defined(P1_12)
    li a6, 0xc0001073
    bne a2, a6, fail
#else
    bnez a2, fail
#endif
    la a5, resume
    csrw mepc, a5
    mret
.section .regions,"aw"
scratch:
    .word 19
    .zero 28
.section .tohost,"aw"
.globl tohost
tohost:
    .zero 72

#elif defined(PIPELINE12)
.option norvc
.global _start
.text
_start:
#if defined(P12_nmi) || defined(P12_replay)
  /* Interrupt or replay a division while independent instructions are live. */
#ifdef P12_nmi
#define EVENT_EXPECTED 1
#else
#define EVENT_EXPECTED 0
#endif
  li gp,3
  la t0,fail
  csrw mtvec,t0
  la t0,handler
  csrw 0x7c0,t0
  li s0,0
  li s1,0
  li s2,31
  li s3,3
  li s4,12
  li s5,0
  li s6,0
loop:
  div a0,s2,s3
  addi s0,s0,1
  addi s1,s1,7
  add s5,s5,a0
  addi s4,s4,-1
  bnez s4,loop
  li t0,12
  bne s0,t0,fail
  li t0,84
  bne s1,t0,fail
  li t0,120
  bne s5,t0,fail
  li t0,EVENT_EXPECTED
  bne s6,t0,fail
  li gp,1
fail:
  la t0,tohost
  sw gp,0(t0)
  j .
handler:
  csrr t2,mcause
  li t3,1
  slli t3,t3,__riscv_xlen-1
  bne t2,t3,fail
  addi s6,s6,1
  mret
  .rept 10
  nop
  .endr
#elif defined(P12_split) || defined(P12_splitok)
  /* An instruction straddles the page at 0x80002000. */
  li gp,3
#ifdef P12_split
  la t0,handler
#else
  la t0,fail
#endif
  csrw mtvec,t0
  li a0,11
  j split
fail:
  la t0,tohost
  sw gp,0(t0)
  j .
#ifdef P12_split
handler:
  csrr t0,mcause
  li t1,12
  bne t0,t1,fail
  csrr t0,mepc
  la t1,split
  bne t0,t1,fail
  csrr t0,mtval
  addi t1,t1,2
  bne t0,t1,fail
  li t1,11
  bne a0,t1,fail
  li gp,1
  j fail
.org 8190
split:
  addi a0,a0,1
  j fail
#else
.org 8190
split:
  addi a0,a0,1
  li t0,12
  bne a0,t0,fail
  li gp,1
  j fail
  .rept 10
  nop
  .endr
#endif
#elif defined(P12_war)
  /* A younger write must not overwrite an older instruction's source. */
  li gp,3
  la t0,fail
  csrw mtvec,t0
  li a0,32
  li a1,11
  li a2,23
  li a3,37
  la s4,buf
  sw zero,0(s4)
  .balign 4
loop:
.option rvc
  c.mv s0,a1
  c.mv a1,a2
  c.mv s1,a1
  c.mv a1,a3
  c.mv s2,a1
  c.li a1,11
.option norvc
  mul t3,s0,s1
  add t4,t3,s2
  li t5,290
  bne t4,t5,fail
  div t1,t4,a2
  addi t1,a1,1
  addi t2,t1,1
  li t0,13
  bne t2,t0,fail
  addi a0,a0,-1
  bnez a0,loop
  beq a0,zero,done
  sw t2,0(s4)
  .word 0
done:
  lw t3,0(s4)
  bnez t3,fail
  li gp,1
fail:
  la t0,tohost
  sw gp,0(t0)
  j .
  .rept 12
  nop
  .endr
#elif defined(P12_word) || defined(P12_compact)
  /* Identical dependency-free loops at two different instruction widths. */
  li gp,3
  la t0,fail
  csrw mtvec,t0
  li a0,7
  li a1,11
  li a2,23
  li a3,37
  li a4,53
  li a5,61
  li a6,71
  li a7,83
  csrw minstret,zero
  csrr t2,minstret
  j loop
  nop
loop:
#ifdef P12_compact
.option rvc
#endif
  .rept 32
  mv s0,a1
  mv s1,a2
  mv s2,a3
  mv s3,a4
  mv s4,a5
  mv s5,a6
  mv s6,a7
  li s7,9
  .endr
  .option norvc
  addi a0,a0,-1
  bnez a0,loop
  csrr t3,minstret
  sub t3,t3,t2
  li t4,1808
  bne t3,t4,fail
  li gp,5
  bne s0,a1,fail
  bne s1,a2,fail
  bne s2,a3,fail
  bne s3,a4,fail
  bne s4,a5,fail
  bne s5,a6,fail
  bne s6,a7,fail
  li t0,9
  bne s7,t0,fail
  li gp,1
fail:
  la t0,tohost
  sw gp,0(t0)
  j .
  .rept 12
  nop
  .endr
#else
#error Missing pipeline scenario
#endif
.section .tohost,"aw"
.global tohost
tohost: .dword 0
.global fromhost
fromhost: .dword 0
buf: .zero 64
#else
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
#endif
