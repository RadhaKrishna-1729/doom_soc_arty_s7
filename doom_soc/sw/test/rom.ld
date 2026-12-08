/* rom.ld - test program placed in the boot ROM (used by the simulation) */
MEMORY { ROM (rx) : ORIGIN = 0x00000000, LENGTH = 16K
         RAM (rw) : ORIGIN = 0x8FFF0000, LENGTH = 48K }
SECTIONS {
  .text   : { *(.text.init) *(.text*) } > ROM
  .rodata : { *(.rodata*) *(.srodata*) } > ROM
  .data   : { *(.data*) *(.sdata*) } > RAM
  .bss    : { _bss_start = .; *(.bss*) *(.sbss*) *(COMMON) . = ALIGN(4); _bss_end = .; } > RAM
  _stack_top = ORIGIN(RAM) + LENGTH(RAM);
  /DISCARD/ : { *(.comment) *(.riscv.attributes) }
}
