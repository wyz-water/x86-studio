; x86 Studio starter terminal debugger.
; Entry point uses the Linux process stack, not a C runtime.
bits 64
default rel
%include "constants.inc"

global _start
extern cpu_reset
extern adv_clear_undo, adv_reverse, adv_watch_set, adv_watch_clear, adv_watch_hit
extern adv_edit_reg, adv_edit_mem, adv_depth, adv_valid, adv_frames
extern adv_trace_export, adv_teach, adv_help
extern ide_menu, ide_confirm_exit
extern device_keys, device_show, guest_exited, guest_exit_code
extern dbg_init, dbg_reset, dbg_step, dbg_toggle, dbg_list, dbg_clear, dbg_history
extern dbg_run_begin, dbg_check_break, dbg_resume
extern disasm_one, disasm_list
extern tui_requested, tui_active, tui_watch, tui_draw, tui_detail, tui_leave
extern tui_clear_note, tui_set_note, tui_start_note, tui_end_note
extern v_regs, v_ip, v_flags, v_memory, v_status, v_fault, v_count
extern program_image, program_size, v_segs, v_code_ptr, segmented_mode
extern mem_read8, mem_read16, physical_address, print_hex20, read_hex20, print_segments
extern print_z, print_hex8, print_hex16, print_hex32, read_command, read_hex16

section .rodata
banner: db 10,"x86 STUDIO | Pure assembly 8086-subset emulator | v0.9.0",10,0
help_text: db "s = step | r = run | x = reset | m = memory | q = quit",10
           db "d = disassemble IP | u = disassemble address | b = toggle breakpoint",10
           db "l = list breakpoints | c = clear breakpoints | h = history",10
           db "t = dashboard | p = plain mode | w = physical memory",10
           db "k = queue guest keyboard input | v = virtual display | i = source IDE",10
           db "z = reverse | n = step over | g = step out | ! = advanced help",10,0
step_target_text: db "Step target reached.",10,0
step_unavailable: db "No active tracked near-call frame (or tracking lost).",10,0
step_tracking_lost: db "Call tracking lost; advanced run paused.",10,0
prompt: db "x86> ",0
; Explicit frame boundary for the local desktop adapter (opt-in only).
bridge_marker: db 30,"X86-READY",31,0
bridge_arg: db "--desktop-bridge",0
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
status_wait: db "STATUS=WAIT_INPUT (k: queue input, r/s: continue)",10,0
keys_good_note: db "Keyboard input queued. r/s: continue guest execution.",0
keys_bad_note: db "Invalid input or keyboard FIFO full; no bytes queued.",0
exit_code_text: db "GUEST EXIT CODE=",0
status_halt: db "STATUS=HALTED",10,0
status_fault: db "STATUS=FAULT  ",0
err_opcode: db "unsupported opcode",10,0
err_fetch: db "instruction fetch outside loaded code",10,0
err_modrm: db "unsupported ModR/M extension",10,0
err_divide: db "divide error (zero divisor or quotient overflow)",10,0
err_service: db "unsupported or invalid virtual BIOS/DOS service",10,0
err_unknown: db "unknown guest fault",10,0
err_load: db "Error: cannot load a nonempty binary of at most 32768 bytes.",10,0
usage: db "Usage: ./build/x86studio [--tui] [--segmented] [--ide] [program.bin]",10,0
tui_arg: db "--tui",0
ide_arg: db "--ide",0
seg_arg: db "--segmented",0
phys_prompt: db "Physical address (hex 00000-FFFFF): ",0
phys_error: db "Invalid physical address; enter 1-5 hex digits.",10,0
phys_text: db "PHYS[",0
ds_phys_text: db "DS:offset physical address=",0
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
start_ide: resb 1
bridge_mode: resb 1
alignb 4
run_target_depth: resd 1

section .text
_start:
    ; Parse optional flags in any order before one optional filename.
    mov r12, [rsp]
    lea r13, [rsp+16]
    dec r12
    xor r15d, r15d
arg_loop:
    test r12, r12
    jz args_done
    mov rdi, [r13]
    lea rsi, [tui_arg]
    call arg_equal
    test eax, eax
    jnz arg_tui
    mov rdi, [r13]
    lea rsi, [seg_arg]
    call arg_equal
    test eax, eax
    jnz arg_segmented
    mov rdi, [r13]
    lea rsi, [ide_arg]
    call arg_equal
    test eax, eax
    jnz arg_ide
    mov rdi, [r13]
    lea rsi, [bridge_arg]
    call arg_equal
    test eax, eax
    jnz arg_bridge
    mov rax, [r13]
    cmp byte [rax], '-'
    je show_usage
    test r15, r15
    jnz show_usage
    mov r15, rax
    jmp arg_next
arg_tui:
    cmp byte [tui_requested], 0
    jne show_usage
    mov byte [tui_requested], 1
    jmp arg_next
arg_segmented:
    cmp byte [segmented_mode], 0
    jne show_usage
    mov byte [segmented_mode], 1
    jmp arg_next
arg_ide:
    cmp byte [start_ide], 0
    jne show_usage
    mov byte [start_ide], 1
    jmp arg_next
arg_bridge:
    cmp byte [bridge_mode], 0
    jne show_usage
    mov byte [bridge_mode], 1
    jmp arg_next
arg_next:
    add r13, 8
    dec r12
    jmp arg_loop
args_done:
    ; Desktop protocol is deliberately restricted to the plain debugger.
    cmp byte [bridge_mode], 0
    je args_mode_ok
    cmp byte [start_ide], 0
    jne show_usage
    cmp byte [tui_requested], 0
    jne show_usage
args_mode_ok:
    test r15, r15
    jz use_demo
    jmp open_program
arg_equal:
    mov al, [rdi]
    cmp al, [rsi]
    jne arg_diff
    test al, al
    jz arg_match
    inc rdi
    inc rsi
    jmp arg_equal
arg_match:
    mov eax, 1
    ret
arg_diff:
    xor eax, eax
    ret
open_program:
    ; sys_open(path, O_RDONLY, 0)
    mov eax, 2
    mov rdi, r15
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
    cmp byte [start_ide], 0
    jne do_ide
refresh:
    cmp byte [tui_requested], 0
    je refresh_plain
    call tui_draw
    test eax, eax
    jnz command_loop
refresh_plain:
    call show_state
command_loop:
    lea rsi, [prompt]
    call print_z
    cmp byte [bridge_mode], 0
    je command_read
    lea rsi, [bridge_marker]
    call print_z
command_read:
    call read_command
    cmp al, 'q'
    je exit_ok
    cmp al, 's'
    je do_step
    cmp al, 'r'
    je do_run
    cmp al, 'm'
    je do_memory
    cmp al, 'w'
    je do_physical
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
    cmp al, 't'
    je do_dashboard
    cmp al, 'p'
    je do_plain
    cmp al, 'k'
    je do_keys
    cmp al, 'v'
    je do_video
    cmp al, 'i'
    je do_ide
    cmp al, 'z'
    je do_reverse
    cmp al, 'y'
    je do_watch_set
    cmp al, 'a'
    je do_watch_clear
    cmp al, 'e'
    je do_edit_reg
    cmp al, 'f'
    je do_edit_mem
    cmp al, 'n'
    je do_over
    cmp al, 'g'
    je do_out
    cmp al, 'j'
    je do_frames
    cmp al, 'o'
    je do_export_trace
    cmp al, '?'
    je do_teach
    cmp al, '!'
    je do_adv_help
    test al, al
    jnz unknown_command
    cmp byte [tui_active], 0
    jne refresh
    jmp command_loop
unknown_command:
    call tui_detail
    lea rsi, [help_text]
    call print_z
    jmp command_loop
do_ide:
    call tui_detail
    call ide_menu
    ; 0: no new guest, 1: load+debug, 2: load+run.
    test eax, eax
    jz refresh
    push rax
    call cpu_reset
    call dbg_init
    mov word [tui_watch], 0
    call tui_clear_note
    pop rax
    cmp eax, 2
    je do_run
    jmp refresh
do_dashboard:
    mov byte [tui_requested], 1
    jmp refresh
do_plain:
    call tui_leave
    mov byte [tui_requested], 0
    jmp refresh
do_keys:
    call tui_detail
    call device_keys
    test eax, eax
    jz keys_rejected
    ; External keyboard injection is a reverse boundary, not an instruction.
    call adv_clear_undo
    lea rsi, [keys_good_note]
    jmp keys_note
keys_rejected:
    lea rsi, [keys_bad_note]
keys_note:
    call tui_set_note
    jmp refresh
do_video:
    call tui_detail
    call device_show
    jmp command_loop
do_step:
    call tui_start_note
    mov dword [dbg_resume], -1
    mov byte [adv_watch_hit], 0
    call dbg_step
    call tui_end_note
    jmp refresh
do_reverse:
    call tui_start_note
    call adv_reverse
    call tui_end_note
    jmp refresh
do_watch_set:
    call tui_detail
    call adv_watch_set
    jmp command_loop
do_watch_clear:
    call tui_start_note
    call adv_watch_clear
    call tui_end_note
    jmp refresh
do_edit_reg:
    call tui_detail
    call adv_edit_reg
    call show_state
    jmp command_loop
do_edit_mem:
    call tui_detail
    call adv_edit_mem
    call show_state
    jmp command_loop
do_frames:
    call tui_detail
    call adv_frames
    jmp command_loop
do_export_trace:
    call tui_detail
    call adv_trace_export
    jmp command_loop
do_teach:
    call tui_detail
    call adv_teach
    call show_state
    jmp command_loop
do_adv_help:
    call tui_detail
    call adv_help
    jmp command_loop
do_disasm:
    call tui_detail
    movzx edi, word [v_ip]
    call disasm_list
    jmp command_loop
do_disasm_at:
    lea rsi, [address_prompt]
    call print_z
    call read_hex16
    jc memory_invalid
    mov r12d, eax
    call tui_detail
    mov edi, r12d
    call disasm_list
    jmp command_loop
do_breakpoint:
    lea rsi, [address_prompt]
    call print_z
    call read_hex16
    jc memory_invalid
    mov r12d, eax
    call tui_start_note
    mov edi, r12d
    call dbg_toggle
    cmp byte [tui_active], 0
    je command_loop
    call tui_end_note
    jmp refresh
do_breaklist:
    call tui_detail
    call dbg_list
    jmp command_loop
do_breakclear:
    call tui_start_note
    call dbg_clear
    cmp byte [tui_active], 0
    je command_loop
    call tui_end_note
    jmp refresh
do_history:
    call tui_detail
    call dbg_history
    jmp command_loop
do_memory:
    lea rsi, [address_prompt]
    call print_z
    call read_hex16
    jc memory_invalid
    cmp byte [tui_active], 0
    je memory_plain
    mov [tui_watch], ax
    call tui_clear_note
    jmp refresh
memory_plain:
    mov r12d, eax
    lea rsi, [ds_phys_text]
    call print_z
    movzx edi, word [v_segs+SEG_DS*2]
    mov esi, r12d
    call physical_address
    mov eax, ecx
    call print_hex20
    lea rsi, [newline]
    call print_z
    lea rsi, [mem_text]
    call print_z
    mov eax, r12d
    call print_hex16
    lea rsi, [mem_close]
    call print_z
    mov r13d, 16
memory_loop:
    movzx edi, word [v_segs+SEG_DS*2]
    mov esi, r12d
    call mem_read8
    call print_hex8
    lea rsi, [space]
    call print_z
    inc r12w
    dec r13d
    jnz memory_loop
    lea rsi, [newline]
    call print_z
    jmp command_loop
do_physical:
    call tui_detail
    lea rsi, [phys_prompt]
    call print_z
    call read_hex20
    jc physical_invalid
    mov r12d, eax
    lea rsi, [phys_text]
    call print_z
    mov eax, r12d
    call print_hex20
    lea rsi, [mem_close]
    call print_z
    mov r13d, 16
    lea r14, [v_memory]
physical_loop:
    movzx eax, byte [r14+r12]
    call print_hex8
    lea rsi, [space]
    call print_z
    inc r12d
    and r12d, PHYS_MASK
    dec r13d
    jnz physical_loop
    lea rsi, [newline]
    call print_z
    jmp command_loop
physical_invalid:
    lea rsi, [phys_error]
    call print_z
    jmp command_loop
memory_invalid:
    lea rsi, [address_error]
    cmp byte [tui_active], 0
    je memory_invalid_plain
    call tui_set_note
    jmp refresh
memory_invalid_plain:
    call print_z
    jmp command_loop
do_reset:
    call tui_clear_note
    call cpu_reset
    call dbg_reset
    jmp refresh
; Step over ignores the initial breakpoint like single-step. If a near CALL
; actually pushes a tracked frame, continue until that depth unwinds.
do_over:
    call tui_start_note
    mov dword [run_target_depth], -1
    cmp byte [v_status], READY
    jne run_done
    mov r13d, [adv_depth]
    mov dword [dbg_resume], -1
    call dbg_step
    cmp byte [v_status], READY
    jne run_done
    cmp byte [adv_watch_hit], 0
    jne run_done
    cmp byte [adv_valid], 0
    je run_lost
    cmp [adv_depth], r13d
    jbe run_done
    mov [run_target_depth], r13d
    call dbg_run_begin
    mov r14d, RUN_LIMIT-1
    jmp run_loop
do_out:
    call tui_start_note
    cmp byte [v_status], READY
    jne out_unavailable
    cmp byte [adv_valid], 0
    je out_unavailable
    mov eax, [adv_depth]
    test eax, eax
    jz out_unavailable
    dec eax
    mov [run_target_depth], eax
    jmp run_begin
out_unavailable:
    lea rsi, [step_unavailable]
    call print_z
    jmp run_done
do_run:
    call tui_start_note
    mov dword [run_target_depth], -1
run_begin:
    mov byte [adv_watch_hit], 0
    call dbg_run_begin
    mov r14d, RUN_LIMIT
run_loop:
    cmp byte [v_status], READY
    jne run_done
    call dbg_check_break
    test eax, eax
    jnz run_done
    call dbg_step
    cmp byte [adv_watch_hit], 0
    jne run_done
    cmp byte [v_status], READY
    jne run_done
    cmp dword [run_target_depth], -1
    je run_next
    cmp byte [adv_valid], 0
    je run_lost
    mov eax, [adv_depth]
    cmp eax, [run_target_depth]
    jbe run_reached
run_next:
    dec r14d
    jnz run_loop
    cmp byte [v_status], READY
    jne run_done
    lea rsi, [limit_text]
    call print_z
    jmp run_done
run_reached:
    lea rsi, [step_target_text]
    call print_z
    jmp run_done
run_lost:
    lea rsi, [step_tracking_lost]
    call print_z
run_done:
    mov dword [run_target_depth], -1
    call tui_end_note
    jmp refresh
exit_ok:
    call tui_leave
    call ide_confirm_exit
    test eax, eax
    jz refresh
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
    cmp byte [v_status], WAIT_INPUT
    je show_wait
    lea rsi, [status_ready]
    call print_z
    jmp show_registers
show_wait:
    lea rsi, [status_wait]
    call print_z
    jmp show_registers
show_halted:
    lea rsi, [status_halt]
    call print_z
    cmp byte [guest_exited], 0
    je show_registers
    lea rsi, [exit_code_text]
    call print_z
    movzx eax, byte [guest_exit_code]
    call print_hex8
    lea rsi, [newline]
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
    cmp byte [v_fault], ERR_SERVICE
    je show_service_error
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
    jmp print_fault
show_service_error:
    lea rsi, [err_service]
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
    call print_segments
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
    movzx edi, word [v_segs+SEG_SS*2]
    movzx esi, word [v_regs+REG_SP*2]
    call mem_read16
    call print_hex16
    lea rsi, [newline]
    call print_z

    lea rsi, [next_text]
    call print_z
    movzx r12d, word [v_ip]
    mov r13d, 6
    mov r14, [v_code_ptr]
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
    je show_next_instruction
    cmp byte [v_status], WAIT_INPUT
    jne show_state_return
show_next_instruction:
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
