; x86 Studio starter terminal debugger.
; Entry point uses the Linux process stack, not a C runtime.
bits 64
default rel
%include "constants.inc"

global _start
extern cpu_reset
extern dbg_init, dbg_reset, dbg_step, dbg_toggle, dbg_list, dbg_clear, dbg_history
extern dbg_run_begin, dbg_check_break, dbg_resume
extern disasm_one, disasm_list
extern v_regs, v_ip, v_flags, v_memory, v_status, v_fault, v_count
extern program_image, program_size
extern print_z, print_hex8, print_hex16, print_hex32, read_command, read_hex16

section .rodata
banner: db 10,"x86 STUDIO | Pure assembly 8086-subset emulator | v0.4.0",10,0
help_text: db "s = step | r = run | x = reset | m = memory | q = quit",10
           db "d = disassemble IP | u = disassemble address | b = toggle breakpoint",10
           db "l = list breakpoints | c = clear breakpoints | h = history",10,0
prompt: db "x86> ",0
separator: db 10,"------------------------------------------------------------",10,0
register_names:
    db "AX=",0,"CX=",0,"DX=",0,"BX=",0
    db "SP=",0,"BP=",0,"SI=",0,"DI=",0
byte_names: db "AL=",0,"AH=",0,"CL=",0,"CH=",0,"DL=",0,"DH=",0,"BL=",0,"BH=",0
space: db "  ",0
newline: db 10,0
ip_text: db "IP=",0
flags_text: db "FLAGS=",0
count_text: db "COUNT=",0
next_text: db "NEXT: ",0
stack_text: db "STACK[SP]=",0
status_ready: db "STATUS=READY",10,0
status_halt: db "STATUS=HALTED",10,0
status_fault: db "STATUS=FAULT  ",0
err_opcode: db "unsupported opcode",10,0
err_fetch: db "instruction fetch outside loaded code",10,0
err_modrm: db "unsupported ModR/M extension",10,0
err_divide: db "divide error (zero divisor or quotient overflow)",10,0
err_unknown: db "unknown guest fault",10,0
err_load: db "Error: cannot load a nonempty binary of at most 32768 bytes.",10,0
usage: db "Usage: ./build/x86studio [program.bin]",10,0
limit_text: db "Run budget reached (10000 instructions); execution paused.",10,0
address_prompt: db "Address (hex 0000-FFFF): ",0
address_error: db "Invalid address; enter 1-4 hex digits.",10,0
mem_text: db "MEM[",0
mem_close: db "]: ",0
bye: db "Goodbye.",10,0

; Built-in program: sum 5+4+3+2+1, then transfer result via stack.
demo:
    db 0xB8,0,0, 0xB9,5,0, 0x01,0xC8, 0x49,0x75,0xFB,0x50,0x5B,0xF4
demo_end:

section .bss
extra_byte: resb 1

section .text
_start:
    mov rax, [rsp]
    cmp rax, 1
    je use_demo
    cmp rax, 2
    jne show_usage

    ; sys_open(argv[1], O_RDONLY, 0)
    mov eax, 2
    mov rdi, [rsp + 16]
    xor esi, esi
    xor edx, edx
    syscall
    test rax, rax
    js load_error
    mov r12, rax                   ; file descriptor
    xor r13d, r13d                 ; bytes loaded

load_loop:
    mov edx, MAX_PROGRAM
    sub edx, r13d
    jz check_file_end
    xor eax, eax
    mov rdi, r12
    lea rsi, [program_image]
    add rsi, r13
    syscall
    test rax, rax
    js close_error
    jz finish_load
    add r13d, eax
    jmp load_loop
check_file_end:
    xor eax, eax
    mov rdi, r12
    lea rsi, [extra_byte]
    mov edx, 1
    syscall
    test rax, rax
    jne close_error
finish_load:
    mov eax, 3
    mov rdi, r12
    syscall
    test r13d, r13d
    jz load_error
    mov [program_size], r13d
    jmp initialize

close_error:
    mov eax, 3
    mov rdi, r12
    syscall
load_error:
    lea rsi, [err_load]
    call print_z
    jmp exit_error
show_usage:
    lea rsi, [usage]
    call print_z
exit_error:
    mov edi, 1
    mov eax, 60
    syscall

use_demo:
    cld
    lea rsi, [demo]
    lea rdi, [program_image]
    mov ecx, demo_end - demo
    mov [program_size], ecx
    rep movsb
initialize:
    call cpu_reset
    call dbg_init
    lea rsi, [banner]
    call print_z
    lea rsi, [help_text]
    call print_z
refresh:
    call show_state
command_loop:
    lea rsi, [prompt]
    call print_z
    call read_command
    cmp al, 'q'
    je exit_ok
    cmp al, 's'
    je do_step
    cmp al, 'r'
    je do_run
    cmp al, 'm'
    je do_memory
    cmp al, 'x'
    je do_reset
    cmp al, 'd'
    je do_disasm
    cmp al, 'u'
    je do_disasm_at
    cmp al, 'b'
    je do_breakpoint
    cmp al, 'l'
    je do_breaklist
    cmp al, 'c'
    je do_breakclear
    cmp al, 'h'
    je do_history
    test al, al
    jz command_loop
    lea rsi, [help_text]
    call print_z
    jmp command_loop
do_step:
    mov dword [dbg_resume], -1
    call dbg_step
    jmp refresh
do_disasm:
    movzx edi, word [v_ip]
    call disasm_list
    jmp command_loop
do_disasm_at:
    lea rsi, [address_prompt]
    call print_z
    call read_hex16
    jc memory_invalid
    mov edi, eax
    call disasm_list
    jmp command_loop
do_breakpoint:
    lea rsi, [address_prompt]
    call print_z
    call read_hex16
    jc memory_invalid
    mov edi, eax
    call dbg_toggle
    jmp command_loop
do_breaklist:
    call dbg_list
    jmp command_loop
do_breakclear:
    call dbg_clear
    jmp command_loop
do_history:
    call dbg_history
    jmp command_loop
do_memory:
    lea rsi, [address_prompt]
    call print_z
    call read_hex16
    jc memory_invalid
    mov r12d, eax
    lea rsi, [mem_text]
    call print_z
    mov eax, r12d
    call print_hex16
    lea rsi, [mem_close]
    call print_z
    mov r13d, 16
    lea r14, [v_memory]
memory_loop:
    movzx eax, byte [r14 + r12]
    call print_hex8
    lea rsi, [space]
    call print_z
    inc r12w
    dec r13d
    jnz memory_loop
    lea rsi, [newline]
    call print_z
    jmp command_loop
memory_invalid:
    lea rsi, [address_error]
    call print_z
    jmp command_loop
do_reset:
    call cpu_reset
    call dbg_reset
    jmp refresh
do_run:
    call dbg_run_begin
    mov r14d, RUN_LIMIT
run_loop:
    cmp byte [v_status], READY
    jne refresh
    call dbg_check_break
    test eax, eax
    jnz refresh
    call dbg_step
    dec r14d
    jnz run_loop
    cmp byte [v_status], READY
    jne refresh
    lea rsi, [limit_text]
    call print_z
    jmp refresh
exit_ok:
    lea rsi, [bye]
    call print_z
    xor edi, edi
    mov eax, 60
    syscall

; Display guest state. R12-R14 are used as local loop counters only.
show_state:
    push r12
    push r13
    push r14
    lea rsi, [separator]
    call print_z
    cmp byte [v_status], HALTED
    je show_halted
    cmp byte [v_status], FAULT
    je show_fault
    lea rsi, [status_ready]
    call print_z
    jmp show_registers
show_halted:
    lea rsi, [status_halt]
    call print_z
    jmp show_registers
show_fault:
    lea rsi, [status_fault]
    call print_z
    cmp byte [v_fault], ERR_OPCODE
    je show_opcode_error
    cmp byte [v_fault], ERR_FETCH
    je show_fetch_error
    cmp byte [v_fault], ERR_MODRM
    je show_modrm_error
    cmp byte [v_fault], ERR_DIVIDE
    je show_divide_error
    lea rsi, [err_unknown]
    jmp print_fault
show_opcode_error:
    lea rsi, [err_opcode]
    jmp print_fault
show_fetch_error:
    lea rsi, [err_fetch]
    jmp print_fault
show_modrm_error:
    lea rsi, [err_modrm]
    jmp print_fault
show_divide_error:
    lea rsi, [err_divide]
print_fault:
    call print_z

show_registers:
    xor r12d, r12d
    lea r13, [register_names]
    lea r14, [v_regs]
show_reg_loop:
    mov rsi, r13
    call print_z
    movzx eax, word [r14 + r12*2]
    call print_hex16
    inc r12d
    add r13, 4
    cmp r12d, 4
    je reg_line_end
    cmp r12d, 8
    je reg_last
    lea rsi, [space]
    call print_z
    jmp show_reg_loop
reg_line_end:
    lea rsi, [newline]
    call print_z
    jmp show_reg_loop
reg_last:
    lea rsi, [newline]
    call print_z
    xor r12d, r12d
    lea r13, [byte_names]
show_byte_regs:
    mov rsi, r13
    call print_z
    movzx eax, byte [r14 + r12]
    call print_hex8
    inc r12d
    add r13, 4
    cmp r12d, 8
    je byte_regs_done
    lea rsi, [space]
    call print_z
    jmp show_byte_regs
byte_regs_done:
    lea rsi, [newline]
    call print_z

    lea rsi, [ip_text]
    call print_z
    movzx eax, word [v_ip]
    call print_hex16
    lea rsi, [space]
    call print_z
    lea rsi, [flags_text]
    call print_z
    movzx eax, word [v_flags]
    call print_hex16
    lea rsi, [space]
    call print_z
    lea rsi, [count_text]
    call print_z
    mov eax, [v_count]
    call print_hex32
    lea rsi, [newline]
    call print_z

    lea rsi, [stack_text]
    call print_z
    movzx ecx, word [v_regs + REG_SP*2]
    lea rdx, [v_memory]
    mov al, [rdx + rcx]
    inc cx
    mov ah, [rdx + rcx]
    movzx eax, ax
    call print_hex16
    lea rsi, [newline]
    call print_z

    lea rsi, [next_text]
    call print_z
    movzx r12d, word [v_ip]
    mov r13d, 6
    lea r14, [v_memory]
show_byte_loop:
    cmp r12d, [program_size]
    jae show_state_end
    movzx eax, byte [r14 + r12]
    call print_hex8
    lea rsi, [space]
    call print_z
    inc r12d
    dec r13d
    jnz show_byte_loop
show_state_end:
    lea rsi, [newline]
    call print_z
    cmp byte [v_status], READY
    jne show_state_return
    movzx edi, word [v_ip]
    cmp edi, [program_size]
    jae show_state_return
    call disasm_one
show_state_return:
    pop r14
    pop r13
    pop r12
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
