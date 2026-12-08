; Teaching BIOS/DOS services and virtual peripherals. No guest host syscalls.
; Screen: private 80x25 ASCII cells (not mapped to B800:0000). Keyboard:
; 256-byte FIFO, host debugger injects printable ASCII followed by CR.
; device_interrupt: EDI=vector; EAX=0 success, 1 unsupported/invalid, 2 wait.
; All routines preserve host callee-saved registers.
bits 64
default rel
%include "constants.inc"
global device_reset, device_interrupt, device_show, device_preview, device_keys
global guest_exited, guest_exit_code, keyboard_count
global device_state_begin, device_state_end
extern v_regs, v_segs, v_flags, v_status, mem_read8
extern print_z, print_span, print_hex8, print_hex16
%define VIDEO_COLS 80
%define VIDEO_ROWS 25
%define VIDEO_SIZE 2000
%define KEY_CAP 256
%define DOS_STRING_MAX 4096

section .rodata
screen_head: db "--- VIRTUAL DISPLAY (80x25, page 0) ---",10,0
screen_end: db "--- END DISPLAY ---",10,0
screen_empty: db "(blank)",10,0
cursor_label: db "CURSOR row/col(hex)=",0
key_label: db "  KEY FIFO=",0
preview_label: db "VGA> ",0
preview_empty: db "(blank)",0
preview_keys: db " | keys=",0
newline: db 10,0
slash: db "/",0
keys_prompt: db "Guest keyboard (ASCII line; Enter queues CR): ",0
keys_ok: db "Keyboard input queued.",10,0
keys_bad: db "Invalid input or keyboard FIFO full; no bytes queued.",10,0

section .bss
device_state_begin:
video_cells: resb VIDEO_SIZE
video_cursor: resd 1
keyboard: resb KEY_CAP
keyboard_head: resd 1
keyboard_tail: resd 1
keyboard_count: resd 1
input_line: resb KEY_CAP
input_char: resb 1
guest_exited: resb 1
guest_exit_code: resb 1
device_state_end:

section .text
device_reset:
    mov dword [keyboard_head], 0
    mov dword [keyboard_tail], 0
    mov dword [keyboard_count], 0
    mov byte [guest_exited], 0
    mov byte [guest_exit_code], 0
    jmp video_clear
video_clear:
    cld
    lea rdi, [video_cells]
    mov ecx, VIDEO_SIZE
    mov al, 32
    rep stosb
    mov dword [video_cursor], 0
    ret

; AL character. Interpret CR/LF/BS, ignore BEL; other nonprintable bytes
; display as '?' so guest bytes cannot become host ANSI escape sequences.
video_put:
    cmp al, 13
    je video_cr
    cmp al, 10
    je video_lf
    cmp al, 8
    je video_bs
    cmp al, 7
    je video_return
    cmp al, 32
    jb video_substitute
    cmp al, 126
    jbe video_store
video_substitute:
    mov al, '?'
video_store:
    mov ecx, [video_cursor]
    lea rdx, [video_cells]
    mov [rdx+rcx], al
    inc ecx
    jmp video_advance
video_cr:
    mov eax, [video_cursor]
    xor edx, edx
    mov ecx, VIDEO_COLS
    div ecx
    sub [video_cursor], edx
    ret
video_lf:
    mov ecx, [video_cursor]
    add ecx, VIDEO_COLS
    jmp video_advance
video_bs:
    mov eax, [video_cursor]
    xor edx, edx
    mov ecx, VIDEO_COLS
    div ecx
    test edx, edx
    jz video_return
    dec dword [video_cursor]
video_return:
    ret
video_advance:
    mov [video_cursor], ecx
    cmp ecx, VIDEO_SIZE
    jb video_return
    ; Scroll one row upward; the new bottom row is blank.
    sub dword [video_cursor], VIDEO_COLS
    cld
    lea rdi, [video_cells]
    lea rsi, [rdi+VIDEO_COLS]
    mov ecx, VIDEO_SIZE-VIDEO_COLS
    rep movsb
    mov ecx, VIDEO_COLS
    mov al, 32
    rep stosb
    ret

; Nonblocking FIFO: EAX=ASCII byte, CF=0; CF=1 if empty.
keyboard_peek:
    cmp dword [keyboard_count], 0
    je keyboard_empty
    mov ecx, [keyboard_head]
    lea rdx, [keyboard]
    movzx eax, byte [rdx+rcx]
    clc
    ret
keyboard_pop:
    call keyboard_peek
    jc keyboard_empty
    inc dword [keyboard_head]
    and dword [keyboard_head], KEY_CAP-1
    dec dword [keyboard_count]
    clc
    ret
keyboard_empty:
    stc
    ret

; Host command k: read a whole line, reject overlong/non-ASCII input atomically.
; Every accepted line appends a CR, including an empty line.
; EAX=1 on success, 0 on rejection. A waiting CPU becomes READY on success.
; It does not execute until s/r.
device_keys:
    push r12
    push r13
    lea rsi, [keys_prompt]
    call print_z
    xor r12d, r12d
    xor r13d, r13d
keys_read:
    xor eax, eax
    xor edi, edi
    lea rsi, [input_char]
    mov edx, 1
    syscall
    cmp rax, -4
    je keys_read
    cmp rax, 1
    jne keys_reject
    mov al, [input_char]
    cmp al, 10
    je keys_finish
    cmp al, 13
    je keys_read
    cmp al, 32
    jb keys_mark_bad
    cmp al, 126
    ja keys_mark_bad
    cmp r12d, KEY_CAP-1
    jae keys_mark_bad
    lea rdx, [input_line]
    mov [rdx+r12], al
    inc r12d
    jmp keys_read
keys_mark_bad:
    mov r13d, 1
    jmp keys_read
keys_finish:
    test r13d, r13d
    jnz keys_reject
    lea eax, [r12+1]
    add eax, [keyboard_count]
    cmp eax, KEY_CAP
    ja keys_reject
    lea rsi, [input_line]
    mov byte [rsi+r12], 13
    inc r12d
    lea rdi, [keyboard]
    mov ecx, [keyboard_tail]
    xor edx, edx
keys_commit:
    mov al, [rsi+rdx]
    mov [rdi+rcx], al
    inc ecx
    and ecx, KEY_CAP-1
    inc edx
    cmp edx, r12d
    jb keys_commit
    mov [keyboard_tail], ecx
    add [keyboard_count], r12d
    cmp byte [v_status], WAIT_INPUT
    jne keys_accepted
    mov byte [v_status], READY
keys_accepted:
    mov r13d, 1
    lea rsi, [keys_ok]
    jmp keys_report
keys_reject:
    xor r13d, r13d
    lea rsi, [keys_bad]
keys_report:
    call print_z
    mov eax, r13d
    pop r13
    pop r12
    ret

; Dispatch a supported high-level firmware/software service atomically.
; No IVT lookup, guest interrupt stack frame, IRQ delivery, or IRET emulation.
device_interrupt:
    cmp edi, 0x10
    je bios_video
    cmp edi, 0x16
    je bios_keyboard
    cmp edi, 0x20
    je dos_exit_zero
    cmp edi, 0x21
    je dos_services
    jmp service_invalid
bios_video:
    mov al, [v_regs+REG_AX*2+1]
    cmp al, 0x0E
    je bios_teletype
    cmp al, 0
    je bios_mode
    cmp al, 2
    je bios_set_cursor
    cmp al, 3
    je bios_get_cursor
    jmp service_invalid
bios_mode:
    cmp byte [v_regs+REG_AX*2], 3
    jne service_invalid
    call video_clear
    jmp service_ok
bios_teletype:
    ; One page, monochrome ASCII model: ignore color and BH.
    mov al, [v_regs+REG_AX*2]
    call video_put
    jmp service_ok
bios_set_cursor:
    cmp byte [v_regs+REG_BX*2+1], 0
    jne service_invalid
    movzx eax, byte [v_regs+REG_DX*2+1]
    cmp eax, VIDEO_ROWS
    jae service_invalid
    movzx ecx, byte [v_regs+REG_DX*2]
    cmp ecx, VIDEO_COLS
    jae service_invalid
    imul eax, VIDEO_COLS
    add eax, ecx
    mov [video_cursor], eax
    jmp service_ok
bios_get_cursor:
    cmp byte [v_regs+REG_BX*2+1], 0
    jne service_invalid
    mov eax, [video_cursor]
    xor edx, edx
    mov ecx, VIDEO_COLS
    div ecx
    mov [v_regs+REG_DX*2+1], al
    mov [v_regs+REG_DX*2], dl
    mov word [v_regs+REG_CX*2], 0x0607
    jmp service_ok
bios_keyboard:
    mov al, [v_regs+REG_AX*2+1]
    cmp al, 0
    je bios_key_read
    cmp al, 1
    je bios_key_status
    jmp service_invalid
bios_key_read:
    call keyboard_pop
    jc service_wait
    ; AH=0 synthetic scan code; ASCII-only teaching input.
    mov [v_regs+REG_AX*2], ax
    jmp service_ok
bios_key_status:
    call keyboard_peek
    jc bios_key_none
    and word [v_flags], 0xFFBF
    mov [v_regs+REG_AX*2], ax
    jmp service_ok
bios_key_none:
    or word [v_flags], 0x40
    jmp service_ok

dos_services:
    mov al, [v_regs+REG_AX*2+1]
    cmp al, 1
    je dos_read_echo
    cmp al, 2
    je dos_write_char
    cmp al, 9
    je dos_write_string
    cmp al, 0x4C
    je dos_exit
    jmp service_invalid
dos_read_echo:
    call keyboard_pop
    jc service_wait
    mov [v_regs+REG_AX*2], al
    call video_put
    jmp service_ok
dos_write_char:
    mov al, [v_regs+REG_DX*2]
    mov [v_regs+REG_AX*2], al
    call video_put
    jmp service_ok
; DS:DX dollar-terminated string. Validate before rendering, scan <=4096
; bytes, with 16-bit offset and 20-bit physical wrapping. No partial output
; on a missing '$' within the limit. Preserve all host callee-saved registers.
dos_write_string:
    push r12
    push r13
    push r14
    movzx r12d, word [v_segs+SEG_DS*2]
    movzx r13d, word [v_regs+REG_DX*2]
    xor r14d, r14d
dos_scan:
    mov edi, r12d
    lea esi, [r13+r14]
    call mem_read8
    cmp al, 36
    je dos_string_ready
    inc r14d
    cmp r14d, DOS_STRING_MAX
    jb dos_scan
    mov eax, 1
    jmp dos_string_done
dos_string_ready:
    test r14d, r14d
    jz dos_string_ok
dos_string_loop:
    mov edi, r12d
    mov esi, r13d
    call mem_read8
    call video_put
    inc r13w
    dec r14d
    jnz dos_string_loop
dos_string_ok:
    mov byte [v_regs+REG_AX*2], 36
    xor eax, eax
dos_string_done:
    pop r14
    pop r13
    pop r12
    ret
dos_exit_zero:
    xor eax, eax
    jmp dos_exit_set
dos_exit:
    mov al, [v_regs+REG_AX*2]
dos_exit_set:
    mov [guest_exit_code], al
    mov byte [guest_exited], 1
    mov byte [v_status], HALTED
service_ok:
    xor eax, eax
    ret
service_invalid:
    mov eax, 1
    ret
service_wait:
    mov eax, 2
    ret

; Determine last nonblank character (count from beginning; 0 means blank).
video_used:
    lea rdx, [video_cells]
    mov eax, VIDEO_SIZE
video_used_loop:
    cmp byte [rdx+rax-1], 32
    jne video_used_done
    dec eax
    jnz video_used_loop
video_used_done:
    ret
; Show all visible rows through the last nonblank row. Trailing blanks trimmed.
device_show:
    push r12
    push r13
    lea rsi, [screen_head]
    call print_z
    call video_used
    test eax, eax
    jz show_blank
    mov r13d, eax
    xor r12d, r12d
show_video_row:
    lea rsi, [video_cells]
    add rsi, r12
    mov edx, VIDEO_COLS
show_trim:
    test edx, edx
    jz show_video_nl
    cmp byte [rsi+rdx-1], 32
    jne show_video_span
    dec edx
    jmp show_trim
show_video_span:
    call print_span
show_video_nl:
    lea rsi, [newline]
    call print_z
    add r12d, VIDEO_COLS
    cmp r12d, r13d
    jb show_video_row
    jmp show_footer
show_blank:
    lea rsi, [screen_empty]
    call print_z
show_footer:
    lea rsi, [screen_end]
    call print_z
    lea rsi, [cursor_label]
    call print_z
    mov eax, [video_cursor]
    xor edx, edx
    mov ecx, VIDEO_COLS
    div ecx
    mov r12d, edx
    call print_hex8
    lea rsi, [slash]
    call print_z
    mov eax, r12d
    call print_hex8
    lea rsi, [key_label]
    call print_z
    mov eax, [keyboard_count]
    call print_hex16
    lea rsi, [newline]
    call print_z
    pop r13
    pop r12
    ret

; Dashboard compact screen preview: first 50 chars of last nonblank row.
; Always <= 5+50+12 characters, safe in an 80-column terminal.
device_preview:
    lea rsi, [preview_label]
    call print_z
    call video_used
    test eax, eax
    jz preview_blank
    dec eax
    xor edx, edx
    mov ecx, VIDEO_COLS
    div ecx
    imul eax, VIDEO_COLS
    lea rsi, [video_cells]
    add rsi, rax
    inc edx
    cmp edx, 50
    jbe preview_print
    mov edx, 50
preview_print:
    call print_span
    jmp preview_count
preview_blank:
    lea rsi, [preview_empty]
    call print_z
preview_count:
    lea rsi, [preview_keys]
    call print_z
    mov eax, [keyboard_count]
    jmp print_hex16

section .note.GNU-stack noalloc noexec nowrite progbits
