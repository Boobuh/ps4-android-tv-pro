ENTRY(_start)
SECTIONS {
 . = 0;
 .text : { *(.text.start) *(.text*) }
 .rodata : { *(.rodata*) }
 /*
  * Freestanding GoldHEN payload has no BSS zeroing ABI. Fold .bss into the
  * already-PROGBITS .data output (plus BYTE(0) pad) so the raw BIN contains
  * zero-init storage without ld warning about a .bss NOBITS→PROGBITS change.
  */
 .data : { *(.data*) *(.got*) *(.bss*) *(COMMON) BYTE(0); }
 /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) *(.interp) }
}
