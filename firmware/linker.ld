ENTRY(_start)

MEMORY
{
    SRAM (rwx) : ORIGIN = 0x00000000, LENGTH = 256K
}

SECTIONS
{
    .text 0x00000000 : ALIGN(16)
    {
        KEEP(*(.text.boot))
        *(.text .text.*)
    } > SRAM

    .rodata : ALIGN(16)
    {
        *(.rodata .rodata.*)
    } > SRAM

    .data : ALIGN(16)
    {
        *(.data .data.*)
    } > SRAM

    .bss (NOLOAD) : ALIGN(16)
    {
        __bss_start = .;
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(16);
        __bss_end = .;
    } > SRAM

    _stack_top = ALIGN(ORIGIN(SRAM) + LENGTH(SRAM), 16);

    /DISCARD/ :
    {
        *(.comment)
        *(.eh_frame*)
        *(.note*)
    }
}
