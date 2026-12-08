; Bounded reversible debugger, physical watchpoint and near-call tracking.
; A snapshot copies guest state only, never the host stack, pointers or files.
bits 64
default rel
%include "constants.inc"
%define UNDO_CAP 32
%define SNAP_DEVICE 64
%define SNAP_CALL 4160
%define SNAP_MEMORY 8192
%define SNAP_SIZE (MEM_SIZE+SNAP_MEMORY)
%define FRAME_CAP 64

global adv_reset, adv_init, adv_clear_undo, adv_capture, adv_after_step, adv_reverse
global adv_watch_set, adv_watch_clear, adv_watch_hit, adv_watch_address
global adv_call_push, adv_call_pop, adv_frames, adv_depth, adv_valid
global adv_edit_reg, adv_edit_mem, adv_trace_export, adv_teach, adv_help
extern v_regs, v_segs, v_ip, v_flags, v_status, v_fault, v_count, v_last_ip
extern v_memory, cpu_state_end, device_state_begin, device_state_end
extern guest_exited, guest_exit_code, program_size, physical_address
extern dbg_rewind, dbg_barrier, dbg_step, dbg_history, dbg_resume, dbg_recent
extern print_z, print_hex8, print_hex16, print_hex20, print_hex32, read_hex16, read_hex20
extern capture_start, capture_end, get_path, save_file, disasm_one

section .rodata
help: db "ADVANCED DEBUGGER (hexadecimal inputs)",10
      db "z reverse step | y set physical byte watchpoint | a clear watchpoint",10
      db "e edit register | f edit physical byte | n step over | g step out",10
      db "j call stack | o export trace | ? teaching step | ! this help",10,0
undo_empty: db "No reversible attempt (32-step limit or state-edit boundary).",10,0
undo_ok: db "Reversed one execution attempt.",10,0
watch_prompt: db "Watch physical address (00000-FFFFF): ",0
watch_set: db "Watchpoint set at ",0
watch_clear: db "Watchpoint cleared.",10,0
watch_msg: db "WATCHPOINT HIT at PHYS=",0
watch_arrow: db " -> ",0
watch_sep: db ": ",0
invalid: db "Invalid advanced debugger input; state unchanged.",10,0
edit_menu: db "Register index (hex): 0 AX  1 CX  2 DX  3 BX  4 SP  5 BP  6 SI  7 DI",10
           db "8 ES  9 SS  A DS  B IP  C FLAGS (CS is read-only): ",0
edit_value: db "New 16-bit hex value: ",0
edit_addr: db "Physical byte address (00000-FFFFF): ",0
edit_byte: db "New byte (00-FF): ",0
edit_ok: db "State edited; reverse history and tracked call frames cleared.",10,0
frames_title: db "NEAR CALL STACK (newest first):",10,0
frames_empty: db "  (empty)",10,0
frames_invalid: db "  Tracking lost (unmatched RET or more than 64 frames); reset or edit to restart.",10,0
frame_target: db "  TARGET=",0
frame_return: db " RETURN=",0
frame_stack: db " SS:SP=",0
colon: db ":",0
trace_prompt: db "Export trace path: ",0
trace_ok: db "Trace exported.",10,0
trace_fail: db "Trace export failed or cancelled.",10,0
teach_head: db "TEACHING STEP (instruction-level, not hardware cycle timing)",10,0
teach_fetch: db "1 FETCH: CS:IP=",0
teach_phys: db " physical=",0
teach_decode: db "2 DECODE: ",0
teach_exec: db "3 EXECUTE: dispatch one guest instruction (or wait/fault).",10,0
teach_write: db "4 WRITE BACK: actual trace; newest record is last:",10,0
teach_inactive: db "CPU is not ready; teaching step did not execute.",10,0
newline: db 10,0
; Pointer table uses fixed relocations in this non-PIE ELF executable.
reg_ptrs: dq v_regs, v_regs+2, v_regs+4, v_regs+6, v_regs+8, v_regs+10, v_regs+12, v_regs+14
          dq v_segs, v_segs+4, v_segs+6, v_ip, v_flags
section .bss
alignb 16
undo_head: resd 1
undo_size: resd 1
adv_watch_address: resd 1 ; -1 means disabled
adv_watch_hit: resb 1
alignb 16
; Frame snapshot includes depth and validity, plus return IP / target / SP / SS.
call_state:
adv_depth: resd 1
adv_valid: resb 1
alignb 8
call_frames: resb FRAME_CAP*8
call_state_end:
alignb 16
snapshots: resb UNDO_CAP*SNAP_SIZE
section .text
adv_help:
    lea rsi, [help]
    jmp print_z
adv_clear_undo:
    mov dword [undo_head], 0
    mov dword [undo_size], 0
    mov byte [adv_watch_hit], 0
    ret
adv_reset:
    call adv_clear_undo
    mov dword [adv_depth], 0
    mov byte [adv_valid], 1
    ret
adv_init:
    mov dword [adv_watch_address], -1
    jmp adv_reset

; Save pre-attempt CPU, device, call-stack and complete 20-bit physical memory.
; 32 slots ~32.25 MiB BSS, touched on demand. No host metadata is rolled back.
adv_capture:
    push r12
    cld
    mov eax, [undo_head]
    imul eax, eax, SNAP_SIZE
    lea r12, [snapshots]
    add r12, rax
    lea rsi, [v_regs]
    lea rcx, [cpu_state_end]
    sub rcx, rsi
    mov rdi, r12
    rep movsb
    lea rsi, [device_state_begin]
    lea rcx, [device_state_end]
    sub rcx, rsi
    lea rdi, [r12+SNAP_DEVICE]
    rep movsb
    lea rsi, [call_state]
    lea rcx, [call_state_end]
    sub rcx, rsi
    lea rdi, [r12+SNAP_CALL]
    rep movsb
    lea rsi, [v_memory]
    lea rdi, [r12+SNAP_MEMORY]
    mov ecx, MEM_SIZE/8
    rep movsq
    inc dword [undo_head]
    and dword [undo_head], UNDO_CAP-1
    cmp dword [undo_size], UNDO_CAP
    jae capture_done
    inc dword [undo_size]
capture_done:
    mov byte [adv_watch_hit], 0
    pop r12
    ret

; Watchpoint detects a net byte value change at the instruction boundary.
adv_after_step:
    mov eax, [adv_watch_address]
    cmp eax, PHYS_MASK
    ja after_done
    push r12
    push r13
    mov r12d, eax
    mov eax, [undo_head]
    dec eax
    and eax, UNDO_CAP-1
    imul eax, eax, SNAP_SIZE
    lea rdx, [snapshots]
    add rdx, rax
    movzx r13d, byte [rdx+r12+SNAP_MEMORY]
    lea rdx, [v_memory]
    cmp r13b, [rdx+r12]
    je after_same
    mov byte [adv_watch_hit], 1
    lea rsi, [watch_msg]
    call print_z
    mov eax, r12d
    call print_hex20
    lea rsi, [watch_sep]
    call print_z
    mov eax, r13d
    call print_hex8
    lea rsi, [watch_arrow]
    call print_z
    lea rdx, [v_memory]
    movzx eax, byte [rdx+r12]
    call print_hex8
    lea rsi, [newline]
    call print_z
after_same:
    pop r13
    pop r12
after_done:
    ret

adv_reverse:
    cmp dword [undo_size], 0
    je reverse_empty
    push r12
    cld
    dec dword [undo_head]
    and dword [undo_head], UNDO_CAP-1
    dec dword [undo_size]
    mov eax, [undo_head]
    imul eax, eax, SNAP_SIZE
    lea r12, [snapshots]
    add r12, rax
    lea rdi, [v_regs]
    lea rcx, [cpu_state_end]
    sub rcx, rdi
    mov rsi, r12
    rep movsb
    lea rdi, [device_state_begin]
    lea rcx, [device_state_end]
    sub rcx, rdi
    lea rsi, [r12+SNAP_DEVICE]
    rep movsb
    lea rdi, [call_state]
    lea rcx, [call_state_end]
    sub rcx, rdi
    lea rsi, [r12+SNAP_CALL]
    rep movsb
    lea rdi, [v_memory]
    lea rsi, [r12+SNAP_MEMORY]
    mov ecx, MEM_SIZE/8
    rep movsq
    call dbg_rewind
    mov byte [adv_watch_hit], 0
    lea rsi, [undo_ok]
    call print_z
    pop r12
    mov eax, 1
    ret
reverse_empty:
    lea rsi, [undo_empty]
    call print_z
    xor eax, eax
    ret

adv_watch_set:
    lea rsi, [watch_prompt]
    call print_z
    call read_hex20
    jc invalid_input
    mov [adv_watch_address], eax
    mov byte [adv_watch_hit], 0
    lea rsi, [watch_set]
    call print_z
    mov eax, [adv_watch_address]
    call print_hex20
    lea rsi, [newline]
    jmp print_z
adv_watch_clear:
    mov dword [adv_watch_address], -1
    mov byte [adv_watch_hit], 0
    lea rsi, [watch_clear]
    jmp print_z
invalid_input:
    lea rsi, [invalid]
    jmp print_z

; CALL hook: EDI return offset, ESI target, SS:SP after push from guest state.
adv_call_push:
    cmp byte [adv_valid], 0
    je call_hook_done
    mov eax, [adv_depth]
    cmp eax, FRAME_CAP
    jae frames_lost
    lea rdx, [call_frames]
    mov [rdx+rax*8], di
    mov [rdx+rax*8+2], si
    mov cx, [v_regs+REG_SP*2]
    mov [rdx+rax*8+4], cx
    mov cx, [v_segs+SEG_SS*2]
    mov [rdx+rax*8+6], cx
    inc dword [adv_depth]
    ret
; RET hook: EDI actual return IP, guest SP already advanced. Detect mismatches.
adv_call_pop:
    cmp byte [adv_valid], 0
    je call_hook_done
    mov eax, [adv_depth]
    test eax, eax
    jz frames_lost
    dec eax
    lea rdx, [call_frames]
    cmp di, [rdx+rax*8]
    jne frames_lost
    mov cx, [v_regs+REG_SP*2]
    sub cx, 2
    cmp cx, [rdx+rax*8+4]
    jne frames_lost
    mov cx, [v_segs+SEG_SS*2]
    cmp cx, [rdx+rax*8+6]
    jne frames_lost
    mov [adv_depth], eax
call_hook_done:
    ret
frames_lost:
    mov byte [adv_valid], 0
    mov dword [adv_depth], 0
    ret
adv_frames:
    push r12
    push r13
    lea rsi, [frames_title]
    call print_z
    cmp byte [adv_valid], 0
    je frames_show_invalid
    mov r12d, [adv_depth]
    test r12d, r12d
    jz frames_show_empty
    lea r13, [call_frames]
frames_loop:
    dec r12d
    lea rsi, [frame_target]
    call print_z
    movzx eax, word [r13+r12*8+2]
    call print_hex16
    lea rsi, [frame_return]
    call print_z
    movzx eax, word [r13+r12*8]
    call print_hex16
    lea rsi, [frame_stack]
    call print_z
    movzx eax, word [r13+r12*8+6]
    call print_hex16
    lea rsi, [colon]
    call print_z
    movzx eax, word [r13+r12*8+4]
    call print_hex16
    lea rsi, [newline]
    call print_z
    test r12d, r12d
    jnz frames_loop
    jmp frames_end
frames_show_invalid:
    lea rsi, [frames_invalid]
    call print_z
    jmp frames_end
frames_show_empty:
    lea rsi, [frames_empty]
    call print_z
frames_end:
    pop r13
    pop r12
    ret

adv_edit_reg:
    push r12
    lea rsi, [edit_menu]
    call print_z
    call read_hex16
    jc edit_bad
    cmp eax, 12
    ja edit_bad
    mov r12d, eax
    lea rsi, [edit_value]
    call print_z
    call read_hex16
    jc edit_bad
    cmp r12d, 11
    jne edit_flags_check
    cmp eax, [program_size]
    jae edit_bad
    ; Explicit IP edit is the only edit that restarts a stopped CPU.
    mov byte [v_status], READY
    mov byte [v_fault], 0
    mov byte [guest_exited], 0
    mov byte [guest_exit_code], 0
    jmp edit_store
edit_flags_check:
    cmp r12d, 12
    jne edit_store
    and eax, 0x0FD5
    or eax, 2
edit_store:
    lea rdx, [reg_ptrs]
    mov rdx, [rdx+r12*8]
    mov [rdx], ax
    jmp edit_commit
adv_edit_mem:
    push r12
    lea rsi, [edit_addr]
    call print_z
    call read_hex20
    jc edit_bad
    mov r12d, eax
    lea rsi, [edit_byte]
    call print_z
    call read_hex16
    jc edit_bad
    cmp eax, 255
    ja edit_bad
    lea rdx, [v_memory]
    mov [rdx+r12], al
edit_commit:
    call dbg_barrier
    call adv_reset
    lea rsi, [edit_ok]
    call print_z
    pop r12
    ret
edit_bad:
    pop r12
    jmp invalid_input

; Reuse the IDE's atomic file writer; capture capacity covers all 32 records.
adv_trace_export:
    lea rsi, [trace_prompt]
    call print_z
    call get_path
    jc export_bad
    call capture_start
    call dbg_history
    call capture_end
    call save_file
    test eax, eax
    jnz export_bad
    lea rsi, [trace_ok]
    jmp print_z
export_bad:
    lea rsi, [trace_fail]
    jmp print_z

; Read real current bytes and decode, execute once, then show actual trace.
adv_teach:
    cmp byte [v_status], READY
    jne teach_not_ready
    lea rsi, [teach_head]
    call print_z
    lea rsi, [teach_fetch]
    call print_z
    movzx eax, word [v_segs+SEG_CS*2]
    call print_hex16
    lea rsi, [colon]
    call print_z
    movzx eax, word [v_ip]
    call print_hex16
    lea rsi, [teach_phys]
    call print_z
    movzx edi, word [v_segs+SEG_CS*2]
    movzx esi, word [v_ip]
    call physical_address
    mov eax, ecx
    call print_hex20
    lea rsi, [newline]
    call print_z
    lea rsi, [teach_decode]
    call print_z
    movzx edi, word [v_ip]
    call disasm_one
    lea rsi, [teach_exec]
    call print_z
    mov dword [dbg_resume], -1
    call dbg_step
    lea rsi, [teach_write]
    call print_z
    call dbg_history
    ret
teach_not_ready:
    lea rsi, [teach_inactive]
    jmp print_z
section .note.GNU-stack noalloc noexec nowrite progbits
