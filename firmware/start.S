.section .text.boot, "ax"
.global _start
.type _start, %function

_start:
    /* Read core affinity ID (Aff0 = MPIDR_EL1[7:0]). Park non-primary cores. */
    mrs     x0, mpidr_el1
    and     x0, x0, #0xFF
    cbnz    x0, secondary_halt

    /* Set stack pointer to top of 256 KiB SRAM (0x0004_0000). */
    ldr     x0, =_stack_top
    mov     sp, x0

    /* Clear .bss section. */
    ldr     x1, =__bss_start
    ldr     x2, =__bss_end
bss_clear_loop:
    cmp     x1, x2
    b.hs    bss_clear_done
    str     xzr, [x1], #8
    b       bss_clear_loop
bss_clear_done:

    /* Jump to C entry point. */
    bl      boot_main

halt:
    wfi
    b       halt

secondary_halt:
    wfe
    wfi
    b       secondary_halt

.size _start, . - _start
