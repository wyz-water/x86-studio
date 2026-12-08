; Standalone CLI entry, shares the assembler engine with x86studio.
bits 64
default rel
global _start
extern assembler_cli
section .text
_start:
    jmp assembler_cli
section .note.GNU-stack noalloc noexec nowrite progbits
