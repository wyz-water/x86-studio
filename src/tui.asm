; Optional ANSI dashboard. 80x24 minimum; no raw input or alternate screen.
; All views query the same guest state and debugger as the plain interface.
bits 64
default rel
%include "constants.inc"
global tui_requested, tui_active, tui_watch, tui_draw, tui_detail, tui_leave
global tui_clear_note, tui_set_note, tui_start_note, tui_end_note
extern v_regs, v_ip, v_flags, v_memory, v_status, v_fault, v_count, program_size
extern v_segs, mem_read8, mem_read16, print_segments
extern device_preview, guest_exited, guest_exit_code
extern dbg_recent, dbg_has_breakpoint, dbg_resume, break_count, disasm_one
extern adv_watch_hit
extern print_z, print_span, print_hex8, print_hex16, print_hex32, capture_start, capture_end

section .rodata
screen: db 27,"[0m",27,"[2J",27,"[H",0
normal: db 27,"[0m",0
heading: db 27,"[1;36m",0
muted: db 27,"[2m",0
changed: db 27,"[1;33m",0
current: db 27,"[1;7;32m",0
red: db 27,"[1;31m",0
green: db 27,"[1;32m",0
nl: db 10,0
bar: db "-------------------------------------------------------------------------------",0
app_title: db "x86 STUDIO / v0.9.0 / 8086 DEBUGGER",0
keys: db "r Run s Step z Reverse n Over g Out b Break m Mem i IDE q Quit ! Help",0
code_head: db "01  DISASSEMBLY / from IP",0
reg_head: db "02  REGISTERS (* changed)",0
legend: db "> next   * breakpoint   d: full code",0
mem_head: db "03  MEMORY WATCH / DS:offset / 32 bytes",0
trace_head: db "04  EXECUTION TRACE / last 2 attempts / h: full history",0
ready: db "STATUS=READY",0
waiting: db "STATUS=WAIT_INPUT",0
exit_short: db " EXIT=",0
wait_note: db "Guest waiting for input: k queues ASCII line; r/s resumes.",0
halted: db "STATUS=HALTED",0
fault: db "STATUS=FAULT ",0
paused: db "STATUS=BREAKPOINT",0
watched: db "STATUS=WATCHPOINT",0
segnames: db "ES=",0,"CS=",0,"SS=",0,"DS=",0
regnames: db "AX=",0,"CX=",0,"DX=",0,"BX=",0,"SP=",0,"BP=",0,"SI=",0,"DI=",0
bytenames: db "AL=",0,"AH=",0,"CL=",0,"CH=",0,"DL=",0,"DH=",0,"BL=",0,"BH=",0
flagnames: db "CF=",0,"PF=",0,"AF=",0,"ZF=",0,"SF=",0,"OF=",0
flagbits: db 0,2,4,6,7,11
iplabel: db "IP=",0
flabel: db "FLAGS=",0
space: db " ",0
star: db "*",0
arrow: db ">",0
trace_arrow: db " -> ",0
colon: db ": ",0
ellip: db "...",0
no_code: db "(no instruction at IP)",0
no_trace: db "(no execution yet)",0
count_label: db "COUNT=",0
stack_label: db "STACK[SP]=",0
bp_label: db "BP COUNT=",0
op_label: db " OP=",0
trace_ip: db " IP=",0
trace_changes: db " | changed: ",0
no_changes: db "none",0
unknown_op: db "--",0
zero_bit: db "0",0
one_bit: db "1",0
fault_note: db "Guest fault. h: history; x: reset. Fault code shown in status.",0
hint: db "! Advanced help | y Watchpoint  ? Teach  j Calls  t Refresh  p Plain",0
detail_head: db "x86 STUDIO / DETAILS   (t: return to dashboard, p: plain mode)",10,10,0
small: db 10,"TUI needs an interactive terminal of at least 80 columns x 24 rows; using plain mode. Resize and type t.",10,0

section .data
cursor: db 27,"[00;00H",0
section .bss
tui_requested: resb 1
tui_active: resb 1
warned: resb 1
alignb 2
tui_watch: resw 1
winsize: resw 4
note: resb 78

section .text
; Move to row EDI / column ESI (both 1..99). No newlines in dashboard.
tui_move:
    mov r8d, esi
    mov eax, edi
    xor edx, edx
    mov ecx, 10
    div ecx
    add al, '0'
    add dl, '0'
    mov [cursor+2], al
    mov [cursor+3], dl
    mov eax, r8d
    xor edx, edx
    div ecx
    add al, '0'
    add dl, '0'
    mov [cursor+5], al
    mov [cursor+6], dl
    lea rsi, [cursor]
    jmp print_z

tui_clear_note:
    mov byte [note], 0
    ret
; Copy a bounded single-line message from RSI.
tui_set_note:
    cld
    lea rdi, [note]
    mov ecx, 77
note_copy:
    lodsb
    test al, al
    jz note_done
    cmp al, 10
    je note_done
    cmp al, 13
    je note_done
    stosb
    dec ecx
    jnz note_copy
note_done:
    mov byte [rdi], 0
    ret

tui_start_note:
    call tui_clear_note
    cmp byte [tui_active], 0
    je note_start_done
    call capture_start
note_start_done:
    ret
tui_end_note:
    cmp byte [tui_active], 0
    je note_end_done
    call capture_end
    call tui_set_note
note_end_done:
    ret

tui_leave:
    cmp byte [tui_active], 0
    je leave_done
    mov byte [tui_active], 0
    lea rsi, [normal]
    call print_z
    lea rsi, [nl]
    call print_z
leave_done:
    ret

tui_detail:
    cmp byte [tui_active], 0
    je detail_done
    mov byte [tui_active], 0
    lea rsi, [screen]
    call print_z
    lea rsi, [detail_head]
    call print_z
detail_done:
    ret

; Return 1 if a frame was rendered; 0 requests the plain renderer.
tui_draw:
    mov eax, 16                   ; ioctl(stdout, TIOCGWINSZ, &winsize)
    mov edi, 1
    mov esi, 0x5413
    lea rdx, [winsize]
    syscall
    test rax, rax
    js too_small
    cmp word [winsize], 24
    jb too_small
    cmp word [winsize+2], 80
    jb too_small
    mov byte [warned], 0
    mov byte [tui_active], 1
    push rbx
    push r12
    push r13
    push r14
    push r15
    xor edi, edi
    call dbg_recent
    mov r15, rax                 ; latest record, read-only
    lea rsi, [screen]
    call print_z
    lea rsi, [heading]
    call print_z
    lea rsi, [app_title]
    call print_z
    lea rsi, [normal]
    call print_z
    mov edi, 1
    mov esi, 52
    call tui_move
    cmp byte [v_status], FAULT
    je draw_fault
    cmp byte [v_status], HALTED
    je draw_halt
    cmp byte [v_status], WAIT_INPUT
    je draw_wait
    cmp byte [adv_watch_hit], 0
    jne draw_watched
    cmp dword [dbg_resume], -1
    jne draw_paused
    lea rsi, [green]
    call print_z
    lea rsi, [ready]
    jmp draw_status
draw_watched:
    lea rsi, [changed]
    call print_z
    lea rsi, [watched]
    jmp draw_status
draw_paused:
    lea rsi, [changed]
    call print_z
    lea rsi, [paused]
    jmp draw_status
draw_wait:
    lea rsi, [changed]
    call print_z
    lea rsi, [waiting]
    jmp draw_status
draw_halt:
    lea rsi, [green]
    call print_z
    lea rsi, [halted]
    call print_z
    cmp byte [guest_exited], 0
    je draw_status_end
    lea rsi, [exit_short]
    call print_z
    movzx eax, byte [guest_exit_code]
    call print_hex8
    jmp draw_status_end
draw_fault:
    lea rsi, [red]
    call print_z
    lea rsi, [fault]
    call print_z
    movzx eax, byte [v_fault]
    call print_hex8
    jmp draw_status_end
draw_status:
    call print_z
draw_status_end:
    lea rsi, [normal]
    call print_z
    mov edi, 2
    mov esi, 1
    call tui_move
    lea rsi, [keys]
    call print_z
    mov edi, 3
    mov esi, 1
    call tui_move
    call print_segments
    mov edi, 4
    mov esi, 1
    call tui_move
    lea rsi, [heading]
    call print_z
    lea rsi, [code_head]
    call print_z
    mov edi, 4
    mov esi, 52
    call tui_move
    lea rsi, [reg_head]
    call print_z
    lea rsi, [normal]
    call print_z

    ; Left column: at most eight decoded rows. Clip long rows at 49 columns.
    movzx r12d, word [v_ip]
    mov r13d, 5
    cmp r12d, [program_size]
    jae draw_no_code
code_loop:
    mov edi, r13d
    mov esi, 1
    call tui_move
    mov edi, r12d
    call dbg_has_breakpoint
    test eax, eax
    jz code_no_bp
    lea rsi, [red]
    call print_z
    lea rsi, [star]
    call print_z
    lea rsi, [normal]
    call print_z
    jmp code_next_mark
code_no_bp:
    lea rsi, [space]
    call print_z
code_next_mark:
    cmp r13d, 5
    jne code_other
    cmp byte [v_status], READY
    je code_mark_current
    cmp byte [v_status], WAIT_INPUT
    jne code_other
code_mark_current:
    lea rsi, [current]
    call print_z
    lea rsi, [arrow]
    call print_z
    jmp code_decode
code_other:
    lea rsi, [space]
    call print_z
code_decode:
    call capture_start
    mov edi, r12d
    call disasm_one
    mov r12d, eax
    call capture_end
    test edx, edx
    jz code_reset_color
    cmp byte [rsi+rdx-1], 10
    jne code_clip
    dec edx
code_clip:
    cmp edx, 47
    jbe code_print
    mov edx, 44
    call print_span
    lea rsi, [ellip]
    call print_z
    jmp code_reset_color
code_print:
    call print_span
code_reset_color:
    lea rsi, [normal]
    call print_z
    inc r13d
    cmp r13d, 13
    jae draw_legend
    cmp r12d, [program_size]
    jb code_loop
    jmp draw_legend
draw_no_code:
    mov edi, 5
    mov esi, 1
    call tui_move
    lea rsi, [no_code]
    call print_z
draw_legend:
    mov edi, 13
    mov esi, 1
    call tui_move
    lea rsi, [muted]
    call print_z
    lea rsi, [legend]
    call print_z
    lea rsi, [normal]
    call print_z

    ; Right column: two registers per row, highlights reflect last attempt.
    xor r12d, r12d
    lea r14, [v_regs]
reg_loop:
    mov edi, r12d
    shr edi, 1
    add edi, 5
    mov esi, r12d
    and esi, 1
    imul esi, esi, 13
    add esi, 52
    call tui_move
    lea rsi, [regnames]
    lea rsi, [rsi+r12*4]
    call print_z
    test r15, r15
    jz reg_same
    mov ax, [r15+8+r12*2]
    cmp ax, [r15+24+r12*2]
    je reg_same
    lea rsi, [changed]
    call print_z
    lea rsi, [star]
    call print_z
    jmp reg_value
reg_same:
    lea rsi, [space]
    call print_z
reg_value:
    movzx eax, word [r14+r12*2]
    call print_hex16
    lea rsi, [normal]
    call print_z
    inc r12d
    cmp r12d, 8
    jb reg_loop
    mov edi, 9
    mov esi, 52
    call tui_move
    lea rsi, [iplabel]
    call print_z
    movzx eax, word [v_ip]
    call print_hex16
    mov edi, 9
    mov esi, 65
    call tui_move
    lea rsi, [flabel]
    call print_z
    test r15, r15
    jz flags_value
    mov ax, [r15+4]
    cmp ax, [r15+6]
    je flags_value
    lea rsi, [changed]
    call print_z
    lea rsi, [star]
    call print_z
flags_value:
    movzx eax, word [v_flags]
    call print_hex16
    lea rsi, [normal]
    call print_z
    xor r12d, r12d
byte_loop:
    mov edi, r12d
    shr edi, 2
    add edi, 10
    mov esi, r12d
    and esi, 3
    imul esi, esi, 7
    add esi, 52
    call tui_move
    lea rsi, [bytenames]
    lea rsi, [rsi+r12*4]
    call print_z
    movzx edi, word [v_segs+SEG_DS*2]
    mov esi, r12d
    call mem_read8
    call print_hex8
    inc r12d
    cmp r12d, 8
    jb byte_loop
    xor r12d, r12d
flag_loop:
    mov eax, r12d
    xor edx, edx
    mov ecx, 3
    div ecx
    lea edi, [rax+12]
    imul esi, edx, 9
    add esi, 52
    call tui_move
    lea rsi, [flagnames]
    lea rsi, [rsi+r12*4]
    call print_z
    lea rdx, [flagbits]
    movzx edx, byte [rdx+r12]
    movzx eax, word [v_flags]
    bt eax, edx
    jnc flag_zero
    lea rsi, [green]
    call print_z
    lea rsi, [one_bit]
    jmp flag_value
flag_zero:
    lea rsi, [zero_bit]
flag_value:
    call print_z
    lea rsi, [normal]
    call print_z
    inc r12d
    cmp r12d, 6
    jb flag_loop

    mov edi, 14
    call draw_bar
    mov edi, 15
    mov esi, 1
    call tui_move
    lea rsi, [heading]
    call print_z
    lea rsi, [mem_head]
    call print_z
    lea rsi, [normal]
    call print_z
    mov edi, 15
    mov esi, 59
    call tui_move
    lea rsi, [bp_label]
    call print_z
    mov eax, [break_count]
    call print_hex16
    movzx r12d, word [tui_watch]
    mov r13d, 16
mem_rows:
    mov edi, r13d
    mov esi, 1
    call tui_move
    mov eax, r12d
    call print_hex16
    lea rsi, [colon]
    call print_z
    mov ebx, 16
mem_bytes:
    movzx edi, word [v_segs+SEG_DS*2]
    mov esi, r12d
    call mem_read8
    call print_hex8
    lea rsi, [space]
    call print_z
    inc r12w
    dec ebx
    jnz mem_bytes
    inc r13d
    cmp r13d, 18
    jb mem_rows
    mov edi, 16
    mov esi, 59
    call tui_move
    lea rsi, [count_label]
    call print_z
    mov eax, [v_count]
    call print_hex32
    mov edi, 17
    mov esi, 59
    call tui_move
    lea rsi, [stack_label]
    call print_z
    movzx edi, word [v_segs+SEG_SS*2]
    movzx esi, word [v_regs+REG_SP*2]
    call mem_read16
    call print_hex16

    mov edi, 18
    mov esi, 1
    call tui_move
    lea rsi, [heading]
    call print_z
    lea rsi, [trace_head]
    call print_z
    lea rsi, [normal]
    call print_z
    mov r13d, 1
    mov edi, 1
    call dbg_recent
    test rax, rax
    jnz trace_rows
    xor r13d, r13d
trace_rows:
    mov edi, r13d
    call dbg_recent
    mov r12, rax
    mov edi, 20
    sub edi, r13d
    mov esi, 1
    call tui_move
    test r12, r12
    jz trace_none
    lea rsi, [count_label]
    call print_z
    mov eax, [r12+40]
    call print_hex32
    lea rsi, [trace_ip]
    call print_z
    movzx eax, word [r12]
    call print_hex16
    lea rsi, [trace_arrow]
    call print_z
    movzx eax, word [r12+2]
    call print_hex16
    lea rsi, [op_label]
    call print_z
    cmp byte [r12+45], 0
    je trace_unknown
    movzx eax, byte [r12+44]
    call print_hex8
    jmp trace_list
trace_unknown:
    lea rsi, [unknown_op]
    call print_z
trace_list:
    lea rsi, [trace_changes]
    call print_z
    xor ebx, ebx
    xor r14d, r14d
trace_reg:
    mov ax, [r12+8+r14*2]
    cmp ax, [r12+24+r14*2]
    je trace_next
    ; Print up to 4 changed register names, then ellipsis.
    cmp ebx, 4
    jae trace_more
    inc ebx
    lea rsi, [regnames]
    lea rsi, [rsi+r14*4]
    mov edx, 2
    call print_span
    lea rsi, [space]
    call print_z
trace_next:
    inc r14d
    cmp r14d, 8
    jb trace_reg
    xor r14d, r14d
trace_seg:
    mov ax, [r12+48+r14*2]
    cmp ax, [r12+56+r14*2]
    je trace_seg_next
    cmp ebx, 4
    jae trace_more
    inc ebx
    lea rsi, [segnames]
    lea rsi, [rsi+r14*4]
    mov edx, 2
    call print_span
    lea rsi, [space]
    call print_z
trace_seg_next:
    inc r14d
    cmp r14d, 4
    jb trace_seg
    mov ax, [r12+4]
    cmp ax, [r12+6]
    je trace_no_flags
    cmp ebx, 4
    jae trace_more
    inc ebx
    lea rsi, [flabel]
    mov edx, 5
    call print_span
    jmp trace_end
trace_more:
    lea rsi, [ellip]
    call print_z
    jmp trace_end
trace_no_flags:
    test ebx, ebx
    jnz trace_end
    lea rsi, [no_changes]
    call print_z
    jmp trace_end
trace_none:
    lea rsi, [no_trace]
    call print_z
trace_end:
    dec r13d
    jns trace_rows

    mov edi, 21
    mov esi, 1
    call tui_move
    cmp byte [note], 0
    je default_note
    lea rsi, [changed]
    call print_z
    lea rsi, [note]
    jmp print_note
default_note:
    cmp byte [v_status], WAIT_INPUT
    jne default_fault_note
    lea rsi, [wait_note]
    jmp print_note
default_fault_note:
    cmp byte [v_status], FAULT
    jne print_hint
    lea rsi, [fault_note]
    jmp print_note
print_hint:
    lea rsi, [hint]
print_note:
    call print_z
    lea rsi, [normal]
    call print_z
    mov edi, 22
    mov esi, 1
    call tui_move
    call device_preview
    mov edi, 23
    mov esi, 1
    call tui_move
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov eax, 1
    ret

draw_bar:
    mov esi, 1
    call tui_move
    lea rsi, [muted]
    call print_z
    lea rsi, [bar]
    call print_z
    lea rsi, [normal]
    jmp print_z

too_small:
    call tui_leave
    cmp byte [warned], 0
    jne small_done
    mov byte [warned], 1
    lea rsi, [small]
    call print_z
small_done:
    xor eax, eax
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
