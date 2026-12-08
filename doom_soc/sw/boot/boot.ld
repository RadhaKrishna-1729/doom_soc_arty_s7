/* boot.ld - boot ROM (16 KB BRAM). Stack and .bss live in DDR3 just below the
   loaded program area is NOT used: bootloader data sits at the top of DDR,
   below the 16 KB cache-flush window, so it never collides with a program
   loaded at 0x8000_0000. */
MEMORY {
    ROM (rx)  : ORIGIN = 0x00000000, LENGTH = 16K
    RAM (rw)  : ORIGIN = 0x8FFF0000, LENGTH = 48K
}
SECTIONS {
    .text   : { *(.text.init) *(.text*) } > ROM
    .rodata : { *(.rodata*) *(.srodata*) } > ROM
    .data   : { *(.data*) *(.sdata*) } > RAM AT > ROM
    .bss    : { _bss_start = .; *(.bss*) *(.sbss*) *(COMMON) . = ALIGN(4); _bss_end = .; } > RAM
    _stack_top = ORIGIN(RAM) + LENGTH(RAM);
    /DISCARD/ : { *(.comment) *(.riscv.attributes) }
}
