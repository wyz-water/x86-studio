; Line-oriented integrated development environment, all host logic in NASM.
; Source buffer and assembled image are independent of the active guest.
; Editor commands never execute shell commands or guest machine code natively.
bits 64
default rel
%include "constants.inc"
global ide_menu, ide_confirm_exit
global get_path, save_file
extern assemble_buffer, program_image, program_size
extern print_z, print_span, print_hex8, print_hex16
%define EDIT_MAX 262144
%define LINE_MAX 1024
%define PATH_MAX_IDE 1024

section .rodata
menu_title: db 10,"=== x86 STUDIO / v0.9.0 / SOURCE IDE ===",10,0
menu_help: db "n New   o Open   f Examples   s Save source",10
           db "a Append/paste   e Replace line   d Delete line   l List source",10
           db "b Assemble   m Machine code   z Export binary",10
           db "g Build + debug   r Build + run   q Back to debugger   ? Help",10,0
ide_prompt: db "ide> ",0
source_label: db "SOURCE bytes=",0
build_label: db " | BUILD bytes=",0
no_build: db "not built",0
modified_label: db " | MODIFIED",0
nl: db 10,0
space: db " ",0
colon: db ": ",0
ellipsis: db " ...",0
empty_label: db "(empty source)",10,0
unknown: db "Unknown IDE command; ? for help.",10,0
new_msg: db "New source buffer.",10,0
append_msg: db "Enter/paste source lines; type .end on its own line to finish.",10,0
line_prompt: db "Line number (decimal): ",0
list_prompt: db "Start line (decimal, Enter=1): ",0
replace_prompt: db "Replacement text (empty line allowed): ",0
bad_line: db "Invalid line number.",10,0
bad_input: db "Invalid input (ASCII text, max 1024 bytes per input line).",10,0
full_msg: db "Source capacity reached (256 KiB); edit rejected.",10,0
edit_msg: db "Source updated; build invalidated.",10,0
open_prompt: db "Open source path: ",0
save_prompt: db "Save source path: ",0
export_prompt: db "Export binary path: ",0
open_error: db "Error: cannot open source (regular ASCII text, max 256 KiB). Source unchanged.",10,0
open_ok: db "Source opened.",10,0
save_error: db "Error: cannot save file (check path, permissions, or existing .x86studio.tmp).",10,0
save_ok: db "Source saved.",10,0
export_ok: db "Machine code exported.",10,0
cancel_msg: db "Cancelled.",10,0
discard_prompt: db "Unsaved source changes. Discard? [y/N]: ",0
exit_prompt: db "Unsaved source changes. Quit application? [y/N]: ",0
overwrite_prompt: db "File exists. Replace regular file? [y/N]: ",0
suffix: db ".x86studio.tmp",0
build_ok: db "OK: assembled guest machine code. Bytes=",0
build_error: db "Error at line ",0
build_error_general: db "Assembly error: ",0
need_build: db "No current machine code. Assemble source first (b).",10,0
load_ok: db "OK: loaded assembled guest image; CPU and breakpoints reset.",10,0
hex_head: db "MACHINE CODE (first 256 bytes):",10,0
example_head: db "BUILT-IN EXAMPLES (source embedded in executable):",10,0
example_prompt: db "Example number (decimal, 0 cancels): ",0
example_ok: db "Example loaded into editor (not saved).",10,0
list_more: db "More source lines available; l to select the next start line.",10,0
source_end: db "(end of source)",10,0
ex_name_0: db "bios_hello.asm",0
ex_src_0:
    incbin "examples/bios_hello.asm"
ex_end_0:
ex_name_1: db "branch.asm",0
ex_src_1:
    incbin "examples/branch.asm"
ex_end_1:
ex_name_2: db "dos_greet.asm",0
ex_src_2:
    incbin "examples/dos_greet.asm"
ex_end_2:
ex_name_3: db "factorial.asm",0
ex_src_3:
    incbin "examples/factorial.asm"
ex_end_3:
ex_name_4: db "flags.asm",0
ex_src_4:
    incbin "examples/flags.asm"
ex_end_4:
ex_name_5: db "keyboard.asm",0
ex_src_5:
    incbin "examples/keyboard.asm"
ex_end_5:
ex_name_6: db "memory.asm",0
ex_src_6:
    incbin "examples/memory.asm"
ex_end_6:
ex_name_7: db "muldiv.asm",0
ex_src_7:
    incbin "examples/muldiv.asm"
ex_end_7:
ex_name_8: db "segments.asm",0
ex_src_8:
    incbin "examples/segments.asm"
ex_end_8:
ex_name_9: db "segstack.asm",0
ex_src_9:
    incbin "examples/segstack.asm"
ex_end_9:
ex_name_10: db "signed.asm",0
ex_src_10:
    incbin "examples/signed.asm"
ex_end_10:
ex_name_11: db "strings.asm",0
ex_src_11:
    incbin "examples/strings.asm"
ex_end_11:
ex_name_12: db "sum.asm",0
ex_src_12:
    incbin "examples/sum.asm"
ex_end_12:
example_table:
    dq ex_name_0, ex_src_0, ex_end_0 - ex_src_0
    dq ex_name_1, ex_src_1, ex_end_1 - ex_src_1
    dq ex_name_2, ex_src_2, ex_end_2 - ex_src_2
    dq ex_name_3, ex_src_3, ex_end_3 - ex_src_3
    dq ex_name_4, ex_src_4, ex_end_4 - ex_src_4
    dq ex_name_5, ex_src_5, ex_end_5 - ex_src_5
    dq ex_name_6, ex_src_6, ex_end_6 - ex_src_6
    dq ex_name_7, ex_src_7, ex_end_7 - ex_src_7
    dq ex_name_8, ex_src_8, ex_end_8 - ex_src_8
    dq ex_name_9, ex_src_9, ex_end_9 - ex_src_9
    dq ex_name_10, ex_src_10, ex_end_10 - ex_src_10
    dq ex_name_11, ex_src_11, ex_end_11 - ex_src_11
    dq ex_name_12, ex_src_12, ex_end_12 - ex_src_12
%define EX_COUNT 13

section .bss
edit_source: resb EDIT_MAX+1
scratch: resb EDIT_MAX+2
edit_length: resd 1
build_length: resd 1
built_code: resb MAX_PROGRAM
dirty: resb 1
line_buffer: resb LINE_MAX+1
path_buffer: resb PATH_MAX_IDE+1
temp_path: resb PATH_MAX_IDE+32
one_byte: resb 1
stat_buffer: resb 144
edit_start: resd 1
edit_end: resd 1
replacement_length: resd 1
example_loading: resb 1
number_buffer: resb 16

section .text
; Enter IDE from either CLI or dashboard. Return EAX 0 (back), 1 (debug), 2 (run).
ide_menu:
    push rbx
    push r12
    push r13
    push r14
    push r15
    lea rsi, [menu_title]
    call print_z
ide_help:
    lea rsi, [menu_help]
    call print_z
ide_loop:
    lea rsi, [source_label]
    call print_z
    mov eax, [edit_length]
    call print_decimal
    lea rsi, [build_label]
    call print_z
    cmp dword [build_length], 0
    je status_unbuilt
    mov eax, [build_length]
    call print_decimal
    jmp status_dirty
status_unbuilt:
    lea rsi, [no_build]
    call print_z
status_dirty:
    cmp byte [dirty], 0
    je status_end
    lea rsi, [modified_label]
    call print_z
status_end:
    lea rsi, [nl]
    call print_z
    lea rsi, [ide_prompt]
    call print_z
    call get_line
    cmp eax, -1
    je ide_back
    cmp eax, -2
    je ide_bad_input
    test eax, eax
    jz ide_loop
    cmp eax, 1
    jne ide_unknown
    mov al, [line_buffer]
    cmp al, '?'
    je ide_help
    or al, 32
    cmp al, 'q'
    je ide_back
    cmp al, 'n'
    je ide_new
    cmp al, 'a'
    je ide_append
    cmp al, 'e'
    je ide_replace
    cmp al, 'd'
    je ide_delete
    cmp al, 'l'
    je ide_list
    cmp al, 'o'
    je ide_open
    cmp al, 's'
    je ide_save
    cmp al, 'f'
    je ide_examples
    cmp al, 'b'
    je ide_build
    cmp al, 'm'
    je ide_hex
    cmp al, 'z'
    je ide_export
    cmp al, 'g'
    je ide_debug
    cmp al, 'r'
    je ide_run
ide_unknown:
    lea rsi, [unknown]
    jmp ide_message
ide_bad_input:
    lea rsi, [bad_input]
    jmp ide_message
ide_cancel:
    lea rsi, [cancel_msg]
    jmp ide_message
ide_message:
    call print_z
    jmp ide_loop
ide_back:
    xor eax, eax
ide_return:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

ide_new:
    call confirm_discard
    test eax, eax
    jz ide_cancel
    mov dword [edit_length], 0
    mov dword [build_length], 0
    mov byte [dirty], 0
    lea rsi, [new_msg]
    jmp ide_message

; Append is a paste-friendly mode. Each accepted line is a separate edit.
ide_append:
    lea rsi, [append_msg]
    call print_z
append_loop:
    call get_line
    cmp eax, -1
    je ide_back
    cmp eax, -2
    je append_bad
    cmp eax, 4
    jne append_line
    cmp dword [line_buffer], 0x646E652E ; '.end' in little endian
    je ide_loop
append_line:
    mov edx, [edit_length]
    mov [edit_start], edx
    mov [edit_end], edx
    mov [replacement_length], eax
    call apply_edit
    test eax, eax
    jz append_loop
    lea rsi, [full_msg]
    jmp ide_message
append_bad:
    lea rsi, [bad_input]
    call print_z
    jmp append_loop

ide_replace:
    call select_line
    jc ide_bad_line
    lea rsi, [replace_prompt]
    call print_z
    call get_line
    cmp eax, -1
    je ide_back
    cmp eax, -2
    je ide_bad_input
    mov [replacement_length], eax
    call apply_edit
    jmp edit_result
ide_delete:
    call select_line
    jc ide_bad_line
    mov dword [replacement_length], -1 ; no replacement line / LF
    call apply_edit
edit_result:
    test eax, eax
    jnz ide_full
    lea rsi, [edit_msg]
    jmp ide_message
ide_full:
    lea rsi, [full_msg]
    jmp ide_message
ide_bad_line:
    lea rsi, [bad_line]
    jmp ide_message

; Select a valid existing source line. Save bounds including its trailing LF.
select_line:
    lea rsi, [line_prompt]
    call print_z
    call get_number
    jc select_fail
    call line_bounds
    jc select_fail
    mov [edit_start], eax
    mov [edit_end], edx
    clc
    ret
select_fail:
    stc
    ret

; EAX=1-based decimal line. EAX=start, EDX=end (exclusive incl LF).
line_bounds:
    test eax, eax
    jz bounds_bad
    lea r8, [edit_source]
    mov r9d, [edit_length]
    xor edx, edx
    mov ecx, 1
bounds_seek:
    cmp edx, r9d
    jae bounds_bad
    cmp ecx, eax
    je bounds_found
    cmp byte [r8+rdx], 10
    jne bounds_next
    inc ecx
bounds_next:
    inc edx
    jmp bounds_seek
bounds_found:
    mov eax, edx
bounds_end:
    cmp byte [r8+rdx], 10
    je bounds_lf
    inc edx
    cmp edx, r9d
    jb bounds_end
    jmp bounds_bad
bounds_lf:
    inc edx
    clc
    ret
bounds_bad:
    stc
    ret

; Transactional splice via scratch: prefix + optional line + suffix.
; All buffers are LF-terminated when nonempty; no in-place overlap hazards.
apply_edit:
    cld
    mov eax, [edit_length]
    sub eax, [edit_end]
    add eax, [edit_start]
    add eax, [replacement_length]
    inc eax
    cmp eax, EDIT_MAX
    ja apply_bad
    mov r10d, eax
    lea rsi, [edit_source]
    lea rdi, [scratch]
    mov ecx, [edit_start]
    rep movsb
    mov ecx, [replacement_length]
    cmp ecx, -1
    je apply_tail
    lea rsi, [line_buffer]
    rep movsb
    mov byte [rdi], 10
    inc rdi
apply_tail:
    lea rsi, [edit_source]
    mov edx, [edit_end]
    add rsi, rdx
    mov ecx, [edit_length]
    sub ecx, edx
    rep movsb
    lea rsi, [scratch]
    lea rdi, [edit_source]
    mov ecx, r10d
    rep movsb
    mov [edit_length], r10d
    call invalidate_build
    xor eax, eax
    ret
apply_bad:
    mov eax, 1
    ret
invalidate_build:
    mov dword [build_length], 0
    mov byte [dirty], 1
    ret

; List up to 20 lines; long lines clipped to 120 characters for display only.
ide_list:
    cmp dword [edit_length], 0
    je list_empty
    lea rsi, [list_prompt]
    call print_z
    call get_line
    test eax, eax
    js ide_bad_line
    jnz list_parse
    mov eax, 1
    jmp list_start
list_parse:
    call parse_decimal
    jc ide_bad_line
list_start:
    mov r12d, eax
    call line_bounds
    jc ide_bad_line
    mov r13d, eax
    mov r14d, 20
    lea r15, [edit_source]
list_loop:
    mov eax, r12d
    call print_decimal
    lea rsi, [colon]
    call print_z
    mov ebx, r13d
list_seek_end:
    cmp byte [r15+rbx], 10
    je list_print_line
    inc ebx
    jmp list_seek_end
list_print_line:
    mov edx, ebx
    sub edx, r13d
    mov eax, 120
    cmp edx, eax
    cmova edx, eax
    lea rsi, [r15+r13]
    call print_span
    mov eax, ebx
    sub eax, r13d
    cmp eax, 120
    jbe list_newline
    lea rsi, [ellipsis]
    call print_z
list_newline:
    lea rsi, [nl]
    call print_z
    lea r13d, [rbx+1]
    inc r12d
    cmp r13d, [edit_length]
    jae list_done
    dec r14d
    jnz list_loop
    lea rsi, [list_more]
    jmp ide_message
list_done:
    lea rsi, [source_end]
    jmp ide_message
list_empty:
    lea rsi, [empty_label]
    jmp ide_message

; File open: read regular file into scratch, validate ASCII + LF/CRLF,
; normalize to LF and append a trailing LF if needed. Commit only on success.
ide_open:
    call confirm_discard
    test eax, eax
    jz ide_cancel
    lea rsi, [open_prompt]
    call print_z
    call get_path
    jc ide_cancel
    mov eax, 2
    lea rdi, [path_buffer]
    mov esi, 2048 ; O_RDONLY | O_NONBLOCK (do not hang on a FIFO)
    xor edx, edx
    syscall
    test rax, rax
    js open_fail
    mov r12, rax
    mov eax, 5
    mov rdi, r12
    lea rsi, [stat_buffer]
    syscall
    test rax, rax
    js open_close_fail
    mov eax, [stat_buffer+24]
    and eax, 0xF000
    cmp eax, 0x8000
    jne open_close_fail
    xor r13d, r13d
open_read:
    xor eax, eax
    mov rdi, r12
    lea rsi, [scratch]
    add rsi, r13
    mov edx, EDIT_MAX+1
    sub edx, r13d
    syscall
    cmp rax, -4
    je open_read
    test rax, rax
    js open_close_fail
    jz open_read_done
    add r13d, eax
    cmp r13d, EDIT_MAX
    ja open_close_fail
    jmp open_read
open_close_fail:
    mov eax, 3
    mov rdi, r12
    syscall
open_fail:
    lea rsi, [open_error]
    jmp ide_message
open_read_done:
    mov eax, 3
    mov rdi, r12
    syscall
    mov byte [example_loading], 0
normalize_source:
    lea r8, [scratch]
    xor ecx, ecx
    xor edx, edx
open_validate:
    cmp ecx, r13d
    jae open_validated
    mov al, [r8+rcx]
    inc ecx
    cmp al, 13
    je open_cr
    cmp al, 10
    je open_store
    cmp al, 9
    je open_store
    cmp al, 32
    jb open_fail
    cmp al, 126
    ja open_fail
open_store:
    mov [r8+rdx], al
    inc edx
    jmp open_validate
open_cr:
    cmp ecx, r13d
    jae open_fail
    cmp byte [r8+rcx], 10
    jne open_fail
    jmp open_validate
open_validated:
    test edx, edx
    jz open_commit
    cmp byte [r8+rdx-1], 10
    je open_commit
    cmp edx, EDIT_MAX
    jae open_fail
    mov byte [r8+rdx], 10
    inc edx
open_commit:
    mov [edit_length], edx
    lea rsi, [scratch]
    lea rdi, [edit_source]
    mov ecx, edx
    cld
    rep movsb
    mov byte [dirty], 0
    mov dword [build_length], 0
    cmp byte [example_loading], 0
    jne example_finish
    lea rsi, [open_ok]
    jmp ide_message

; Embedded source examples: no dependence on the working directory.
ide_examples:
    call confirm_discard
    test eax, eax
    jz ide_cancel
    lea rsi, [example_head]
    call print_z
    lea r13, [example_table]
    mov r12d, 1
examples_list:
    mov eax, r12d
    call print_decimal
    lea rsi, [colon]
    call print_z
    mov rsi, [r13]
    call print_z
    lea rsi, [nl]
    call print_z
    add r13, 24
    inc r12d
    cmp r12d, EX_COUNT
    jbe examples_list
    lea rsi, [example_prompt]
    call print_z
    call get_number
    jc ide_bad_line
    test eax, eax
    jz ide_cancel
    cmp eax, EX_COUNT
    ja ide_bad_line
    dec eax
    imul eax, eax, 24
    lea rdx, [example_table]
    add rdx, rax
    mov rsi, [rdx+8]
    mov ecx, [rdx+16]
    cmp ecx, EDIT_MAX
    ja ide_full
    mov r13d, ecx
    lea rdi, [scratch]
    cld
    rep movsb
    mov byte [example_loading], 1
    jmp normalize_source
example_finish:
    call invalidate_build
    lea rsi, [example_ok]
    jmp ide_message

; The shared assembler never exits the process on an IDE diagnostic.
ide_build:
    call build_source
    jmp ide_loop
ide_debug:
    mov ebx, 1
    jmp build_and_load
ide_run:
    mov ebx, 2
build_and_load:
    call build_source
    test eax, eax
    jnz ide_loop
    mov ecx, [build_length]
    mov [program_size], ecx
    lea rsi, [built_code]
    lea rdi, [program_image]
    cld
    rep movsb
    lea rsi, [load_ok]
    call print_z
    mov eax, ebx
    jmp ide_return
build_source:
    mov dword [build_length], 0
    lea rdi, [edit_source]
    mov esi, [edit_length]
    call assemble_buffer
    test eax, eax
    jnz build_failed
    mov [build_length], edx
    mov ecx, edx
    lea rdi, [built_code]
    cld
    rep movsb
    lea rsi, [build_ok]
    call print_z
    mov eax, [build_length]
    call print_decimal
    lea rsi, [nl]
    call print_z
    xor eax, eax
    ret
build_failed:
    push rsi
    push rdx
    test edx, edx
    jz build_general
    lea rsi, [build_error]
    call print_z
    mov eax, [rsp]
    call print_decimal
    lea rsi, [colon]
    call print_z
    jmp build_diag
build_general:
    lea rsi, [build_error_general]
    call print_z
build_diag:
    pop rdx
    pop rsi
    call print_z
    mov eax, 1
    ret

ide_hex:
    cmp dword [build_length], 0
    je ide_need_build
    lea rsi, [hex_head]
    call print_z
    xor r12d, r12d
    mov r13d, [build_length]
    mov eax, 256
    cmp r13d, eax
    cmova r13d, eax
    lea r14, [built_code]
hex_loop_ide:
    test r12d, 15
    jnz hex_byte_ide
    mov eax, r12d
    call print_hex16
    lea rsi, [colon]
    call print_z
hex_byte_ide:
    movzx eax, byte [r14+r12]
    call print_hex8
    inc r12d
    cmp r12d, r13d
    jae hex_end_ide
    lea rsi, [space]
    test r12d, 15
    jnz hex_separator
    lea rsi, [nl]
hex_separator:
    call print_z
    jmp hex_loop_ide
hex_end_ide:
    lea rsi, [nl]
    jmp ide_message
ide_need_build:
    lea rsi, [need_build]
    jmp ide_message

ide_save:
    lea rsi, [save_prompt]
    call print_z
    call get_path
    jc ide_cancel
    lea rsi, [edit_source]
    mov edx, [edit_length]
    call save_file
    test eax, eax
    jnz save_result_bad
    mov byte [dirty], 0
    lea rsi, [save_ok]
    jmp ide_message
ide_export:
    cmp dword [build_length], 0
    je ide_need_build
    lea rsi, [export_prompt]
    call print_z
    call get_path
    jc ide_cancel
    lea rsi, [built_code]
    mov edx, [build_length]
    call save_file
    test eax, eax
    jnz save_result_bad
    lea rsi, [export_ok]
    jmp ide_message
save_result_bad:
    cmp eax, 2
    je ide_cancel
    lea rsi, [save_error]
    jmp ide_message

; Save bytes using a same-directory temporary file (O_EXCL). Publish via
; renameat2(RENAME_NOREPLACE) / link() for new paths, or rename() after confirmation.
; Existing symlinks/nonregular files are refused. No truncation in place.
; EAX=0 success, 1 I/O error, 2 cancelled. Atomic publication, not fsync durability.
save_file:
    push r12
    push r13
    push r14
    push r15
    mov r14, rsi
    mov r15d, edx
    lea rsi, [path_buffer]
    lea rdi, [temp_path]
    cld
save_path_copy:
    lodsb
    test al, al
    jz save_suffix
    stosb
    jmp save_path_copy
save_suffix:
    lea rsi, [suffix]
save_suffix_copy:
    lodsb
    stosb
    test al, al
    jnz save_suffix_copy
    mov eax, 2
    lea rdi, [temp_path]
    mov esi, 193 ; O_WRONLY|O_CREAT|O_EXCL
    mov edx, 420
    syscall
    test rax, rax
    js save_fail_no_temp
    mov r12, rax
    xor r13d, r13d
save_write:
    mov edx, r15d
    sub edx, r13d
    jz save_close
    mov eax, 1
    mov rdi, r12
    lea rsi, [r14+r13]
    syscall
    cmp rax, -4
    je save_write
    test rax, rax
    jle save_close_fail
    add r13d, eax
    jmp save_write
save_close:
    mov eax, 3
    mov rdi, r12
    syscall
    test rax, rax
    js save_cleanup_fail
    ; renameat2 RENAME_NOREPLACE publishes without overwriting an existing name.
    mov eax, 316
    mov edi, -100
    lea rsi, [temp_path]
    mov edx, -100
    lea r10, [path_buffer]
    mov r8d, 1
    syscall
    test rax, rax
    jz save_success
    cmp rax, -17 ; EEXIST
    je save_existing
    ; Fallback for filesystems/kernel versions without renameat2 flags.
    mov eax, 86 ; link(oldpath, newpath)
    lea rdi, [temp_path]
    lea rsi, [path_buffer]
    syscall
    test rax, rax
    jz save_unlink_success
    cmp rax, -17
    jne save_cleanup_fail
save_existing:
    mov eax, 6 ; lstat
    lea rdi, [path_buffer]
    lea rsi, [stat_buffer]
    syscall
    test rax, rax
    js save_cleanup_fail
    mov eax, [stat_buffer+24]
    and eax, 0xF000
    cmp eax, 0x8000
    jne save_cleanup_fail
    lea rsi, [overwrite_prompt]
    call print_z
    call get_line
    call answer_yes
    test eax, eax
    jz save_cleanup_cancel
    mov eax, 82 ; rename atomically replaces the destination directory entry
    lea rdi, [temp_path]
    lea rsi, [path_buffer]
    syscall
    test rax, rax
    js save_cleanup_fail
    jmp save_success
save_close_fail:
    mov eax, 3
    mov rdi, r12
    syscall
save_cleanup_fail:
    mov r13d, 1
    jmp save_cleanup
save_cleanup_cancel:
    mov r13d, 2
    jmp save_cleanup
save_unlink_success:
    xor r13d, r13d
save_cleanup:
    mov eax, 87
    lea rdi, [temp_path]
    syscall
    mov eax, r13d
    jmp save_return
save_fail_no_temp:
    mov eax, 1
    jmp save_return
save_success:
    xor eax, eax
save_return:
    pop r15
    pop r14
    pop r13
    pop r12
    ret

; Confirm destructive editor commands only if there are unsaved changes.
confirm_discard:
    cmp byte [dirty], 0
    je confirm_yes
    lea rsi, [discard_prompt]
    call print_z
    call get_line
    jmp answer_yes
ide_confirm_exit:
    cmp byte [dirty], 0
    je confirm_yes
    lea rsi, [exit_prompt]
    call print_z
    call get_line
    cmp eax, -1 ; EOF cannot be confirmed interactively; terminate cleanly.
    je confirm_yes
answer_yes:
    cmp eax, 1
    jne confirm_no
    mov al, [line_buffer]
    or al, 32
    cmp al, 'y'
    jne confirm_no
confirm_yes:
    mov eax, 1
    ret
confirm_no:
    xor eax, eax
    ret

; Input reader: no raw terminal mode, drain overlong/invalid lines.
; Return EAX=len (0 allowed), -1 EOF with no pending bytes, -2 invalid.
; CR is ignored to accept CRLF. Only printable ASCII and TAB admitted.
get_line:
    push r12
    push r13
    push r14
    xor r12d, r12d
    xor r13d, r13d
    lea r14, [line_buffer]
read_line_loop:
    xor eax, eax
    xor edi, edi
    lea rsi, [one_byte]
    mov edx, 1
    syscall
    cmp rax, -4
    je read_line_loop
    test rax, rax
    js read_line_abort
    jz read_line_eof
    mov al, [one_byte]
    cmp al, 10
    je read_line_done
    cmp al, 13
    je read_line_loop
    cmp al, 9
    je read_line_store
    cmp al, 32
    jb read_line_bad
    cmp al, 126
    ja read_line_bad
read_line_store:
    cmp r12d, LINE_MAX
    jae read_line_bad
    mov [r14+r12], al
    inc r12d
    jmp read_line_loop
read_line_bad:
    mov r13d, 1
    jmp read_line_loop
read_line_eof:
    test r12d, r12d
    jnz read_line_done
    test r13d, r13d
    jnz read_line_error
read_line_abort:
    mov eax, -1
    jmp read_line_return
read_line_error:
    mov eax, -2
    jmp read_line_return
read_line_done:
    mov byte [r14+r12], 0
    mov eax, r12d
    test r13d, r13d
    jz read_line_return
    mov eax, -2
read_line_return:
    pop r14
    pop r13
    pop r12
    ret
get_path:
    call get_line
    test eax, eax
    jle path_invalid
    cmp eax, PATH_MAX_IDE
    ja path_invalid
    lea rsi, [line_buffer]
    lea rdi, [path_buffer]
    mov ecx, eax
    inc ecx
    cld
    rep movsb
    clc
    ret
path_invalid:
    stc
    ret
get_number:
    call get_line
    test eax, eax
    jle number_invalid
parse_decimal:
    lea rsi, [line_buffer]
    mov ecx, eax
    xor eax, eax
parse_decimal_loop:
    movzx edx, byte [rsi]
    sub edx, '0'
    cmp edx, 9
    ja number_invalid
    imul eax, eax, 10
    add eax, edx
    cmp eax, EDIT_MAX+1
    ja number_invalid
    inc rsi
    dec ecx
    jnz parse_decimal_loop
    clc
    ret
number_invalid:
    stc
    ret
print_decimal:
    lea rsi, [number_buffer+16]
    mov ecx, 10
    xor r8d, r8d
print_dec_loop:
    xor edx, edx
    div ecx
    add dl, '0'
    dec rsi
    mov [rsi], dl
    inc r8d
    test eax, eax
    jnz print_dec_loop
    mov edx, r8d
    jmp print_span
section .note.GNU-stack noalloc noexec nowrite progbits
