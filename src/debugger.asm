; Guest software breakpoints and bounded register history. No host breakpoints.
bits 64
default rel
%include "constants.inc"
global dbg_init, dbg_reset, dbg_step, dbg_toggle, dbg_list, dbg_clear, dbg_history
global dbg_run_begin, dbg_check_break, dbg_resume
global dbg_recent, dbg_has_breakpoint, break_count
global dbg_rewind, dbg_barrier
extern adv_reset, adv_init, adv_capture, adv_after_step, adv_clear_undo
extern cpu_step, v_regs, v_flags, v_ip, v_memory, v_status, v_fault, v_count, program_size
extern v_segs, v_code_ptr
extern print_z, print_hex8, print_hex16, print_hex32
%define HISTORY_CAP 32
%define RECORD_SIZE 64
; Record layout: start IP 0, next IP 2, preFLAGS 4, postFLAGS 6,
; before regs 8..23, after regs 24..39, count 40, opcode 44,
; opcode present 45, status 46, fault 47, pre-segments 48..55,
; post-segments 56..63 (ES, CS, SS, DS).
section .rodata
bp_set: db "Breakpoint set at ",0
bp_removed: db "Breakpoint removed at ",0
bp_invalid: db "Breakpoint address outside loaded code.",10,0
bp_heading: db "BREAKPOINTS:",10,0
bp_none: db "  (none)",10,0
bp_prefix: db "  ",0
bp_cleared: db "All breakpoints cleared.",10,0
bp_hit: db "BREAKPOINT HIT at IP=",0
hist_heading: db "HISTORY (last 32 attempts, oldest first):",10,0
hist_empty: db "  (empty)",10,0
hist_count: db "TRACE COUNT=",0
hist_ip: db " IP=",0
hist_op: db " OP=",0
hist_unknown: db "--",0
hist_next: db " -> IP=",0
hist_changes: db " CHANGES:",0
hist_none: db " (none)",0
hist_reg: db " AX=",0," CX=",0," DX=",0," BX=",0," SP=",0," BP=",0," SI=",0," DI=",0
hist_segs: db " ES=",0," CS=",0," SS=",0," DS=",0
hist_flags: db " FLAGS=",0
hist_arrow: db "->",0
hist_wait: db " WAIT_INPUT",0
hist_halt: db " HALTED",0
hist_fault: db " FAULT=",0
newline: db 10,0
section .bss
alignb 16
breakpoints: resb MAX_PROGRAM
break_count: resd 1
dbg_resume: resd 1
run_skip: resd 1
history_head: resd 1
history_size: resd 1
history: resb HISTORY_CAP*RECORD_SIZE
section .text
; Reset history but preserve breakpoints on guest reset.
dbg_reset:
    call adv_reset
    jmp dbg_barrier
; Reset trace after explicit edits, not breakpoints.
dbg_barrier:
    call adv_clear_undo
    mov dword [history_head], 0
    mov dword [history_size], 0
    mov dword [dbg_resume], -1
    mov dword [run_skip], -1
    ret
dbg_init:
    call adv_init
    call dbg_barrier
    jmp dbg_clear_silent
dbg_clear_silent:
    cld
    lea rdi, [breakpoints]
    xor eax, eax
    mov ecx, MAX_PROGRAM
    rep stosb
    mov dword [break_count], 0
    mov dword [dbg_resume], -1
    mov dword [run_skip], -1
    ret
dbg_clear:
    call dbg_clear_silent
    lea rsi, [bp_cleared]
    jmp print_z
; EDI = validated hexadecimal address. Toggle a persistent guest breakpoint.
dbg_toggle:
    cmp edi, [program_size]
    jae dbg_toggle_invalid
    push r12
    mov r12d, edi
    lea rdx, [breakpoints]
    xor byte [rdx+r12], 1
    jz dbg_toggle_off
    inc dword [break_count]
    lea rsi, [bp_set]
    jmp dbg_toggle_msg
dbg_toggle_off:
    dec dword [break_count]
    lea rsi, [bp_removed]
dbg_toggle_msg:
    mov dword [dbg_resume], -1
    call print_z
    mov eax, r12d
    call print_hex16
    lea rsi, [newline]
    call print_z
    pop r12
    ret
dbg_toggle_invalid:
    lea rsi, [bp_invalid]
    jmp print_z

dbg_list:
    push r12
    push r13
    lea rsi, [bp_heading]
    call print_z
    cmp dword [break_count], 0
    je dbg_list_empty
    xor r12d, r12d
    mov r13d, [break_count]
dbg_list_loop:
    lea rdx, [breakpoints]
    cmp byte [rdx+r12], 0
    je dbg_list_next
    lea rsi, [bp_prefix]
    call print_z
    mov eax, r12d
    call print_hex16
    lea rsi, [newline]
    call print_z
    dec r13d
    jz dbg_list_end
dbg_list_next:
    inc r12d
    cmp r12d, [program_size]
    jb dbg_list_loop
    jmp dbg_list_end
dbg_list_empty:
    lea rsi, [bp_none]
    call print_z
dbg_list_end:
    pop r13
    pop r12
    ret

; On a second run after a breakpoint hit, skip only the first check at that IP.
dbg_run_begin:
    mov eax, [dbg_resume]
    mov [run_skip], eax
    mov dword [dbg_resume], -1
    ret
; Return EAX=1 if execution should pause BEFORE the current instruction.
dbg_check_break:
    movzx eax, word [v_ip]
    mov ecx, [run_skip]
    mov dword [run_skip], -1
    cmp eax, ecx
    je dbg_no_hit
    cmp eax, [program_size]
    jae dbg_no_hit
    lea rdx, [breakpoints]
    cmp byte [rdx+rax], 0
    je dbg_no_hit
    mov [dbg_resume], eax
    lea rsi, [bp_hit]
    call print_z
    mov eax, [dbg_resume]
    call print_hex16
    lea rsi, [newline]
    call print_z
    mov eax, 1
    ret
dbg_no_hit:
    xor eax, eax
    ret

; Remove the newest history entry after restoring its pre-state.
dbg_rewind:
    cmp dword [history_size], 0
    je rewind_resume
    dec dword [history_head]
    and dword [history_head], HISTORY_CAP-1
    dec dword [history_size]
rewind_resume:
    mov dword [dbg_resume], -1
    mov dword [run_skip], -1
    ret

; Record active execution attempts, including guest faults. Preserve host callee-saved regs.
dbg_step:
    cmp byte [v_status], READY
    jne dbg_step_inactive
    push r12
    call adv_capture
    mov eax, [history_head]
    shl eax, 6
    lea r12, [history]
    add r12, rax
    mov ax, [v_ip]
    mov [r12], ax
    mov ax, [v_flags]
    mov [r12+4], ax
    mov rax, [v_regs]
    mov [r12+8], rax
    mov rax, [v_regs+8]
    mov [r12+16], rax
    mov rax, [v_segs]
    mov [r12+48], rax
    mov byte [r12+45], 0
    movzx eax, word [v_ip]
    cmp eax, [program_size]
    jae dbg_step_execute
    mov rdx, [v_code_ptr]
    mov al, [rdx+rax]
    mov [r12+44], al
    mov byte [r12+45], 1
dbg_step_execute:
    call cpu_step
    mov ax, [v_ip]
    mov [r12+2], ax
    mov ax, [v_flags]
    mov [r12+6], ax
    mov rax, [v_regs]
    mov [r12+24], rax
    mov rax, [v_regs+8]
    mov [r12+32], rax
    mov eax, [v_count]
    mov [r12+40], eax
    mov al, [v_status]
    mov [r12+46], al
    mov al, [v_fault]
    mov [r12+47], al
    mov rax, [v_segs]
    mov [r12+56], rax
    inc dword [history_head]
    and dword [history_head], HISTORY_CAP-1
    cmp dword [history_size], HISTORY_CAP
    jae dbg_step_done
    inc dword [history_size]
dbg_step_done:
    call adv_after_step
    pop r12
dbg_step_inactive:
    ret

; Read-only UI query: EDI=age (0 newest), RAX=record pointer or zero.
dbg_recent:
    xor eax, eax
    cmp edi, [history_size]
    jae dbg_recent_done
    mov eax, [history_head]
    dec eax
    sub eax, edi
    and eax, HISTORY_CAP-1
    shl eax, 6
    lea rdx, [history]
    add rax, rdx
dbg_recent_done:
    ret

; Read-only UI query: EDI=guest offset, EAX=0 or 1.
dbg_has_breakpoint:
    xor eax, eax
    cmp edi, [program_size]
    jae dbg_has_bp_done
    lea rdx, [breakpoints]
    movzx eax, byte [rdx+rdi]
dbg_has_bp_done:
    ret

dbg_history:
    push r12
    push r13
    push r14
    push r15
    push rbx
    lea rsi, [hist_heading]
    call print_z
    mov r13d, [history_size]
    test r13d, r13d
    jz dbg_hist_empty
    mov r14d, [history_head]
    sub r14d, r13d
    and r14d, HISTORY_CAP-1
dbg_hist_loop:
    mov eax, r14d
    shl eax, 6
    lea r12, [history]
    add r12, rax
    lea rsi, [hist_count]
    call print_z
    mov eax, [r12+40]
    call print_hex32
    lea rsi, [hist_ip]
    call print_z
    movzx eax, word [r12]
    call print_hex16
    lea rsi, [hist_op]
    call print_z
    cmp byte [r12+45], 0
    je dbg_hist_unknown
    movzx eax, byte [r12+44]
    call print_hex8
    jmp dbg_hist_next_ip
dbg_hist_unknown:
    lea rsi, [hist_unknown]
    call print_z
dbg_hist_next_ip:
    lea rsi, [hist_next]
    call print_z
    movzx eax, word [r12+2]
    call print_hex16
    lea rsi, [hist_changes]
    call print_z
    xor r15d, r15d
    xor ebx, ebx
dbg_hist_reg_loop:
    mov ax, [r12+8+r15*2]
    cmp ax, [r12+24+r15*2]
    je dbg_hist_reg_next
    inc ebx
    lea rsi, [hist_reg]
    imul eax, r15d, 5
    add rsi, rax
    call print_z
    movzx eax, word [r12+8+r15*2]
    call print_hex16
    lea rsi, [hist_arrow]
    call print_z
    movzx eax, word [r12+24+r15*2]
    call print_hex16
dbg_hist_reg_next:
    inc r15d
    cmp r15d, 8
    jb dbg_hist_reg_loop
    xor r15d, r15d
dbg_hist_seg_loop:
    mov ax, [r12+48+r15*2]
    cmp ax, [r12+56+r15*2]
    je dbg_hist_seg_next
    inc ebx
    lea rsi, [hist_segs]
    imul eax, r15d, 5
    add rsi, rax
    call print_z
    movzx eax, word [r12+48+r15*2]
    call print_hex16
    lea rsi, [hist_arrow]
    call print_z
    movzx eax, word [r12+56+r15*2]
    call print_hex16
dbg_hist_seg_next:
    inc r15d
    cmp r15d, 4
    jb dbg_hist_seg_loop
    mov ax, [r12+4]
    cmp ax, [r12+6]
    je dbg_hist_no_flags
    inc ebx
    lea rsi, [hist_flags]
    call print_z
    movzx eax, word [r12+4]
    call print_hex16
    lea rsi, [hist_arrow]
    call print_z
    movzx eax, word [r12+6]
    call print_hex16
dbg_hist_no_flags:
    test ebx, ebx
    jnz dbg_hist_status
    lea rsi, [hist_none]
    call print_z
dbg_hist_status:
    cmp byte [r12+46], WAIT_INPUT
    je dbg_hist_wait
    cmp byte [r12+46], HALTED
    je dbg_hist_halted
    cmp byte [r12+46], FAULT
    jne dbg_hist_end_line
    lea rsi, [hist_fault]
    call print_z
    movzx eax, byte [r12+47]
    call print_hex8
    jmp dbg_hist_end_line
dbg_hist_wait:
    lea rsi, [hist_wait]
    call print_z
    jmp dbg_hist_end_line
dbg_hist_halted:
    lea rsi, [hist_halt]
    call print_z
dbg_hist_end_line:
    lea rsi, [newline]
    call print_z
    inc r14d
    and r14d, HISTORY_CAP-1
    dec r13d
    jnz dbg_hist_loop
    jmp dbg_hist_end
dbg_hist_empty:
    lea rsi, [hist_empty]
    call print_z
dbg_hist_end:
    pop rbx
    pop r15
    pop r14
    pop r13
    pop r12
    ret
section .note.GNU-stack noalloc noexec nowrite progbits
