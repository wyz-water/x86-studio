; Minimal stdout and stdin utilities using Linux x86-64 syscalls.
bits 64
default rel
global print_z, print_hex8, print_hex16, print_hex32, read_command, read_hex16
global print_span, capture_start, capture_end
global print_hex20, read_hex20, print_segments
extern v_segs
%include "constants.inc"

section .rodata
seg_names: db "ES=",0,"CS=",0,"SS=",0,"DS=",0
seg_space: db "  ",0
hex_digits: db "0123456789ABCDEF"
section .bss
hex_buffer: resb 8
input_byte: resb 1
command:    resb 1
hex_limit: resb 1
; Bounded output capture for the TUI (never used for terminal input).
capture_on: resb 1
alignb 8
capture_len: resd 1
capture_buf: resb 16384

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
print_span:
    cmp byte [capture_on], 0
    jne capture_write
    mov eax, 1
    mov edi, 1
    syscall
    ret

; Capture up to 16383 bytes, keeping a trailing NUL. Non-nesting API.
capture_start:
    mov byte [capture_on], 1
    mov dword [capture_len], 0
    mov byte [capture_buf], 0
    ret
capture_end:
    mov byte [capture_on], 0
    lea rsi, [capture_buf]
    mov edx, [capture_len]
    ret
capture_write:
    mov ecx, [capture_len]
    mov eax, 16383
    sub eax, ecx
    cmp edx, eax
    cmova edx, eax
    lea rdi, [capture_buf]
    add rdi, rcx
    add [capture_len], edx
    mov ecx, edx
    cld
    rep movsb
    mov byte [rdi], 0
    ret

print_hex8:
    mov ecx, 2
    jmp print_hex
print_hex16:
    mov ecx, 4
    jmp print_hex
print_hex20:
    mov ecx, 5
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

; Read a line of 1..4 hexadecimal digits, allowing CR before LF.
; Invalid or overlong input is drained. EAX=value, CF=0; invalid CF=1.
read_hex16:
    mov byte [hex_limit], 4
    jmp hex_input_start
read_hex20:
    mov byte [hex_limit], 5
hex_input_start:
    xor r8d, r8d
    xor r9d, r9d
    xor r10d, r10d
hex_read_char:
    xor eax, eax
    xor edi, edi
    lea rsi, [input_byte]
    mov edx, 1
    syscall
    test rax, rax
    jle hex_input_end
    mov al, [input_byte]
    cmp al, 10
    je hex_input_end
    cmp al, 13
    je hex_read_char
    cmp r9b, [hex_limit]
    jae hex_bad
    cmp al, '0'
    jb hex_bad
    cmp al, '9'
    jbe hex_decimal
    or al, 0x20
    cmp al, 'a'
    jb hex_bad
    cmp al, 'f'
    ja hex_bad
    sub al, 'a'-10
    jmp hex_accumulate
hex_decimal:
    sub al, '0'
hex_accumulate:
    movzx eax, al
    shl r8d, 4
    or r8d, eax
    inc r9d
    jmp hex_read_char
hex_bad:
    mov r10d, 1
    jmp hex_read_char
hex_input_end:
    test r10d, r10d
    jnz hex_input_fail
    test r9d, r9d
    jz hex_input_fail
    mov eax, r8d
    clc
    ret
hex_input_fail:
    stc
    ret

; Compact segment register line, without newline (shared by plain and TUI).
print_segments:
    push r12
    push r13
    xor r12d, r12d
    lea r13, [v_segs]
segment_print_loop:
    lea rsi, [seg_names]
    lea rsi, [rsi+r12*4]
    call print_z
    movzx eax, word [r13+r12*2]
    call print_hex16
    inc r12d
    cmp r12d, 4
    jae segment_print_end
    lea rsi, [seg_space]
    call print_z
    jmp segment_print_loop
segment_print_end:
    pop r13
    pop r12
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
