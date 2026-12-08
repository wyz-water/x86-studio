; Minimal stdout and stdin utilities using Linux x86-64 syscalls.
bits 64
default rel
global print_z, print_hex8, print_hex16, print_hex32, read_command

section .rodata
hex_digits: db "0123456789ABCDEF"
section .bss
hex_buffer: resb 8
input_byte: resb 1
command:    resb 1

section .text
; RSI points to a NUL-terminated string. Clobbers caller-saved registers.
print_z:
    xor edx, edx
str_len:
    cmp byte [rsi + rdx], 0
    je write_stdout
    inc rdx
    jmp str_len
write_stdout:
    mov eax, 1
    mov edi, 1
    syscall
    ret

print_hex8:
    mov ecx, 2
    jmp print_hex
print_hex16:
    mov ecx, 4
    jmp print_hex
print_hex32:
    mov ecx, 8
print_hex:
    mov r9d, ecx
    lea rsi, [hex_buffer]
    lea r8, [hex_digits]
hex_loop:
    mov edx, eax
    and edx, 15
    mov dl, [r8 + rdx]
    mov [rsi + rcx - 1], dl
    shr eax, 4
    dec ecx
    jnz hex_loop
    mov edx, r9d
    jmp write_stdout

; Read one line, retaining its first non-space character.
; Return AL=lowercase command, 0 for blank, 'q' on EOF or read error.
read_command:
    mov byte [command], 0
read_char:
    xor eax, eax
    xor edi, edi
    lea rsi, [input_byte]
    mov edx, 1
    syscall
    test rax, rax
    jle input_eof
    mov al, [input_byte]
    cmp al, 10
    je input_done
    cmp byte [command], 0
    jne read_char
    cmp al, 32
    je read_char
    cmp al, 9
    je read_char
    cmp al, 13
    je read_char
    cmp al, 'A'
    jb store_command
    cmp al, 'Z'
    ja store_command
    or al, 0x20
store_command:
    mov [command], al
    jmp read_char
input_eof:
    cmp byte [command], 0
    jne input_done
    mov byte [command], 'q'
input_done:
    mov al, [command]
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
