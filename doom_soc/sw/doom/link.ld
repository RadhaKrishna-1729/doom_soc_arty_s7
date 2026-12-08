/* link.ld - Doom in DDR3: code+data from 0x8000_0000, heap above it,
   64 MB total, stack at the top of that 64 MB. The WAD lives at 0x8800_0000. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 64M }
SECTIONS {
  .text : { *(.text.init) *(.text .text.*) } > RAM
  .rodata : { *(.rodata .rodata.* .srodata .srodata.*) } > RAM
  .init_array : { PROVIDE_HIDDEN(__init_array_start = .); KEEP(*(.init_array*)) PROVIDE_HIDDEN(__init_array_end = .); } > RAM
  .data : { *(.data .data.*) . = ALIGN(8); PROVIDE(__global_pointer$ = . + 0x800); *(.sdata .sdata.*) } > RAM
  .bss : { _bss_start = .; *(.sbss .sbss.*) *(.bss .bss.*) *(COMMON) . = ALIGN(16); _bss_end = .; } > RAM
  _end = .;
  _stack_top  = ORIGIN(RAM) + LENGTH(RAM);
  _heap_limit = _stack_top - 1M;
}
