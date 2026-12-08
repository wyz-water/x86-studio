; Read-only 8086-subset disassembler. All decoding is performed in assembly.
; Does not invoke cpu_step, NASM, NDISASM or host machine-code execution.
; disasm_one(EDI=offset) prints a line and returns next offset in EAX.
; disasm_list(EDI=offset) prints up to eight lines. Invalid bytes use DB.
bits 64
default rel
%include "constants.inc"
global disasm_one, disasm_list
extern v_memory, v_code_ptr, program_size, print_z, print_hex8, print_hex16

section .rodata
mnemonics:
    db "ADD",0,0,0,0,0
    db "OR",0,0,0,0,0,0
    db "ADC",0,0,0,0,0
    db "SBB",0,0,0,0,0
    db "AND",0,0,0,0,0
    db "SUB",0,0,0,0,0
    db "XOR",0,0,0,0,0
    db "CMP",0,0,0,0,0
    db "MOV",0,0,0,0,0
    db "TEST",0,0,0,0
    db "INC",0,0,0,0,0
    db "DEC",0,0,0,0,0
    db "PUSH",0,0,0,0
    db "POP",0,0,0,0,0
    db "NOT",0,0,0,0,0
    db "NEG",0,0,0,0,0
    db "MUL",0,0,0,0,0
    db "DIV",0,0,0,0,0
    db "NOP",0,0,0,0,0
    db "HLT",0,0,0,0,0
    db "RET",0,0,0,0,0
    db "JMP",0,0,0,0,0
    db "CALL",0,0,0,0
    db "LOOP",0,0,0,0
    db "JO",0,0,0,0,0,0
    db "JNO",0,0,0,0,0
    db "JB",0,0,0,0,0,0
    db "JAE",0,0,0,0,0
    db "JE",0,0,0,0,0,0
    db "JNE",0,0,0,0,0
    db "JBE",0,0,0,0,0
    db "JA",0,0,0,0,0,0
    db "JS",0,0,0,0,0,0
    db "JNS",0,0,0,0,0
    db "JP",0,0,0,0,0,0
    db "JNP",0,0,0,0,0
    db "JL",0,0,0,0,0,0
    db "JGE",0,0,0,0,0
    db "JLE",0,0,0,0,0
    db "JG",0,0,0,0,0,0
    db "IMUL",0,0,0,0
    db "IDIV",0,0,0,0
    db "SHL",0,0,0,0,0
    db "SHR",0,0,0,0,0
    db "SAR",0,0,0,0,0
    db "MOVSB",0,0,0
    db "MOVSW",0,0,0
    db "CMPSB",0,0,0
    db "CMPSW",0,0,0
    db "STOSB",0,0,0
    db "STOSW",0,0,0
    db "LODSB",0,0,0
    db "LODSW",0,0,0
    db "SCASB",0,0,0
    db "SCASW",0,0,0
    db "CBW",0,0,0,0,0
    db "CWD",0,0,0,0,0
    db "PUSHF",0,0,0
    db "POPF",0,0,0,0
    db "CMC",0,0,0,0,0
    db "CLC",0,0,0,0,0
    db "STC",0,0,0,0,0
    db "CLD",0,0,0,0,0
    db "STD",0,0,0,0,0
    db "INT",0,0,0,0,0
opcode_table:
    db 1, 0, 1, 0, 1, 0, 1, 0, 2, 0, 2, 0, 14, 12, 14, 13 ; 00h
    db 1, 1, 1, 1, 1, 1, 1, 1, 2, 1, 2, 1, 14, 12, 0, 0 ; 08h
    db 1, 2, 1, 2, 1, 2, 1, 2, 2, 2, 2, 2, 14, 12, 14, 13 ; 10h
    db 1, 3, 1, 3, 1, 3, 1, 3, 2, 3, 2, 3, 14, 12, 14, 13 ; 18h
    db 1, 4, 1, 4, 1, 4, 1, 4, 2, 4, 2, 4, 0, 0, 0, 0 ; 20h
    db 1, 5, 1, 5, 1, 5, 1, 5, 2, 5, 2, 5, 0, 0, 0, 0 ; 28h
    db 1, 6, 1, 6, 1, 6, 1, 6, 2, 6, 2, 6, 0, 0, 0, 0 ; 30h
    db 1, 7, 1, 7, 1, 7, 1, 7, 2, 7, 2, 7, 0, 0, 0, 0 ; 38h
    db 4, 10, 4, 10, 4, 10, 4, 10, 4, 10, 4, 10, 4, 10, 4, 10 ; 40h
    db 4, 11, 4, 11, 4, 11, 4, 11, 4, 11, 4, 11, 4, 11, 4, 11 ; 48h
    db 4, 12, 4, 12, 4, 12, 4, 12, 4, 12, 4, 12, 4, 12, 4, 12 ; 50h
    db 4, 13, 4, 13, 4, 13, 4, 13, 4, 13, 4, 13, 4, 13, 4, 13 ; 58h
    db 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; 60h
    db 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; 68h
    db 6, 24, 6, 25, 6, 26, 6, 27, 6, 28, 6, 29, 6, 30, 6, 31 ; 70h
    db 6, 32, 6, 33, 6, 34, 6, 35, 6, 36, 6, 37, 6, 38, 6, 39 ; 78h
    db 8, 0, 8, 0, 0, 0, 8, 0, 9, 9, 9, 9, 0, 0, 0, 0 ; 80h
    db 1, 8, 1, 8, 1, 8, 1, 8, 15, 8, 0, 0, 15, 8, 0, 0 ; 88h
    db 5, 18, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; 90h
    db 5, 55, 5, 56, 0, 0, 0, 0, 5, 57, 5, 58, 0, 0, 0, 0 ; 98h
    db 11, 8, 11, 8, 11, 8, 11, 8, 5, 45, 5, 46, 5, 47, 5, 48 ; A0h
    db 2, 9, 2, 9, 5, 49, 5, 50, 5, 51, 5, 52, 5, 53, 5, 54 ; A8h
    db 3, 8, 3, 8, 3, 8, 3, 8, 3, 8, 3, 8, 3, 8, 3, 8 ; B0h
    db 3, 8, 3, 8, 3, 8, 3, 8, 3, 8, 3, 8, 3, 8, 3, 8 ; B8h
    db 0, 0, 0, 0, 0, 0, 5, 20, 0, 0, 0, 0, 10, 8, 10, 8 ; C0h
    db 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 17, 64, 0, 0, 0, 0 ; C8h
    db 16, 42, 16, 42, 16, 42, 16, 42, 0, 0, 0, 0, 0, 0, 0, 0 ; D0h
    db 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; D8h
    db 0, 0, 0, 0, 6, 23, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; E0h
    db 7, 22, 7, 21, 0, 0, 6, 21, 0, 0, 0, 0, 0, 0, 0, 0 ; E8h
    db 0, 0, 0, 0, 0, 0, 0, 0, 5, 19, 5, 59, 12, 9, 12, 9 ; F0h
    db 5, 60, 5, 61, 0, 0, 0, 0, 5, 62, 5, 63, 13, 10, 13, 10 ; F8h
seg_names: db "ES",0,"CS",0,"SS",0,"DS",0
seg_colon: db ":",0
cl_name: db "CL",0
one_name: db "1",0
rep_name: db "REP ",0
repe_name: db "REPE ",0
repne_name: db "REPNE ",0
reg16_names: db "AX",0,"CX",0,"DX",0,"BX",0,"SP",0,"BP",0,"SI",0,"DI",0
reg8_names: db "AL",0,"CL",0,"DL",0,"BL",0,"AH",0,"CH",0,"DH",0,"BH",0
; 6-byte slots (longest: BX+SI).
ea_names: db "BX+SI",0,"BX+DI",0,"BP+SI",0,"BP+DI",0
          db "SI",0,0,0,0,"DI",0,0,0,0,"BP",0,0,0,0,"BX",0,0,0,0
colon: db ": ",0
space: db " ",0
bar: db "| ",0
comma: db ", ",0
suffix: db "h",0
byte_open: db "BYTE [",0
word_open: db "WORD [",0
close_bracket: db "]",0
plus: db "+",0
minus: db "-",0
newline: db 10,0
unknown: db "DB ",0
unknown_note: db "h ; unsupported or truncated instruction",10,0
outside: db "Disassembly address outside loaded code.",10,0

section .bss
alignb 4
d_start: resd 1
d_cursor: resd 1
d_op: resd 1
d_kind: resd 1
d_name: resd 1
d_width: resd 1
d_dst: resd 1
d_src: resd 1
d_mod: resd 1
d_rm: resd 1
d_reg: resd 1
d_disp: resd 1
d_imm: resd 1
d_invalid: resb 1
d_override: resb 1
d_repeat: resb 1
d_prefixes: resb 1

section .text
; Fetch only within the originally loaded code region. Never change v_ip.
d_get8:
    mov ecx, [d_cursor]
    cmp ecx, [program_size]
    jae d_fetch_fail
    mov rdx, [v_code_ptr]
    movzx eax, byte [rdx+rcx]
    inc dword [d_cursor]
    clc
    ret
d_get16:
    mov ecx, [d_cursor]
    lea eax, [rcx+1]
    cmp eax, [program_size]
    jae d_fetch_fail
    mov rdx, [v_code_ptr]
    movzx eax, word [rdx+rcx]
    add dword [d_cursor], 2
    clc
    ret
d_fetch_fail:
    stc
    ret
d_get_width:
    cmp dword [d_width], 0
    je d_get8
    jmp d_get16

; Decode ModR/M into fields. Descriptor 8 denotes a memory operand.
d_modrm:
    call d_get8
    jc d_fetch_fail
    mov ecx, eax
    and ecx, 7
    mov [d_rm], ecx
    mov edx, eax
    shr edx, 3
    and edx, 7
    mov [d_reg], edx
    shr eax, 6
    mov [d_mod], eax
    mov dword [d_disp], 0
    cmp eax, 3
    je d_modrm_register
    mov dword [d_dst], 8
    cmp eax, 1
    je d_disp8
    cmp eax, 2
    je d_disp16
    cmp ecx, 6
    jne d_modrm_done
    call d_get16
    jc d_fetch_fail
    mov [d_disp], eax
    jmp d_modrm_done
d_disp8:
    call d_get8
    jc d_fetch_fail
    movsx eax, al
    mov [d_disp], eax
    jmp d_modrm_done
d_disp16:
    call d_get16
    jc d_fetch_fail
    movsx eax, ax
    mov [d_disp], eax
    jmp d_modrm_done
d_modrm_register:
    mov [d_dst], ecx
d_modrm_done:
    clc
    ret

; Operand descriptors: 0..7 reg, 8 r/m memory, 9 immediate, 10 branch target, -1 absent.
d_decode:
    mov dword [d_dst], -1
    mov dword [d_src], -1
    mov byte [d_invalid], 0
    mov byte [d_override], 0xFF
    mov byte [d_repeat], 0
    mov byte [d_prefixes], 0
d_prefix_fetch:
    call d_get8
    jc d_bad
    cmp al, 0x26
    je d_seg_prefix
    cmp al, 0x2E
    je d_seg_prefix
    cmp al, 0x36
    je d_seg_prefix
    cmp al, 0x3E
    je d_seg_prefix
    cmp al, 0xF2
    je d_rep_prefix
    cmp al, 0xF3
    je d_rep_prefix
    jmp d_opcode_ready
d_seg_prefix:
    sub al, 0x26
    shr al, 3
    mov [d_override], al
    jmp d_prefix_next
d_rep_prefix:
    mov [d_repeat], al
d_prefix_next:
    inc byte [d_prefixes]
    cmp byte [d_prefixes], 8
    jae d_bad
    jmp d_prefix_fetch
d_opcode_ready:
    mov [d_op], eax
    cmp byte [d_repeat], 0
    je d_opcode_no_rep
    cmp al, 0xA4
    jb d_bad
    cmp al, 0xA7
    jbe d_opcode_no_rep
    cmp al, 0xAA
    jb d_bad
    cmp al, 0xAF
    ja d_bad
d_opcode_no_rep:
    mov ecx, eax
    and ecx, 1
    mov [d_width], ecx
    lea rdx, [opcode_table]
    movzx ecx, byte [rdx+rax*2]
    movzx edx, byte [rdx+rax*2+1]
    mov [d_kind], ecx
    mov [d_name], edx
    cmp ecx, 1
    je d_binary
    cmp ecx, 2
    je d_acc_imm
    cmp ecx, 3
    je d_reg_imm
    cmp ecx, 4
    je d_reg_unary
    cmp ecx, 5
    je d_done
    cmp ecx, 6
    je d_rel8
    cmp ecx, 7
    je d_rel16
    cmp ecx, 8
    je d_group1
    cmp ecx, 9
    je d_test_rm
    cmp ecx, 10
    je d_mov_rm_imm
    cmp ecx, 11
    je d_moffs
    cmp ecx, 12
    je d_group3
    cmp ecx, 13
    je d_group45
    cmp ecx, 14
    je d_seg_stack
    cmp ecx, 15
    je d_seg_mov
    cmp ecx, 16
    je d_shift
    cmp ecx, 17
    je d_interrupt
    jmp d_bad
d_interrupt:
    call d_get8
    jc d_bad
    mov [d_imm], eax
    mov dword [d_width], 0
    mov dword [d_dst], 9
    jmp d_done
d_seg_stack:
    mov eax, [d_op]
    shr eax, 3
    add eax, 11
    mov [d_dst], eax
    mov dword [d_width], 1
    jmp d_done
d_seg_mov:
    mov dword [d_width], 1
    call d_modrm
    jc d_bad
    mov eax, [d_reg]
    cmp eax, 3
    ja d_bad
    add eax, 11
    mov [d_src], eax
    cmp dword [d_op], 0x8E
    jne d_done
    cmp eax, 12
    je d_bad
    xchg eax, [d_dst]
    mov [d_src], eax
    jmp d_done
d_shift:
    call d_modrm
    jc d_bad
    mov eax, [d_reg]
    cmp eax, 4
    je d_shift_shl
    cmp eax, 5
    je d_shift_shr
    cmp eax, 7
    jne d_bad
    mov eax, 44
    jmp d_shift_name
d_shift_shl:
    mov eax, 42
    jmp d_shift_name
d_shift_shr:
    mov eax, 43
d_shift_name:
    mov [d_name], eax
    mov dword [d_src], 16
    test dword [d_op], 2
    jz d_done
    mov dword [d_src], 15
    jmp d_done
d_binary:
    call d_modrm
    jc d_bad
    mov eax, [d_reg]
    mov [d_src], eax
    test dword [d_op], 2
    jz d_done
    xchg eax, [d_dst]
    mov [d_src], eax
    jmp d_done
d_test_rm:
    call d_modrm
    jc d_bad
    mov eax, [d_reg]
    mov [d_src], eax
    jmp d_done
d_acc_imm:
    mov dword [d_dst], 0
    jmp d_immediate
d_reg_imm:
    mov eax, [d_op]
    mov ecx, eax
    shr ecx, 3
    and ecx, 1
    mov [d_width], ecx
    and eax, 7
    mov [d_dst], eax
    jmp d_immediate
d_reg_unary:
    mov dword [d_width], 1
    mov eax, [d_op]
    and eax, 7
    mov [d_dst], eax
    jmp d_done
d_rel8:
    call d_get8
    jc d_bad
    movsx eax, al
    jmp d_rel_target
d_rel16:
    call d_get16
    jc d_bad
    movsx eax, ax
d_rel_target:
    add eax, [d_cursor]
    and eax, 0xffff
    mov [d_imm], eax
    mov dword [d_dst], 10
    jmp d_done
d_group1:
    call d_modrm
    jc d_bad
    mov eax, [d_reg]
    mov [d_name], eax
    cmp dword [d_op], 0x83
    jne d_immediate
    call d_get8
    jc d_bad
    movsx eax, al
    jmp d_imm_ready
d_mov_rm_imm:
    call d_modrm
    jc d_bad
    cmp dword [d_reg], 0
    jne d_bad
    jmp d_immediate
d_moffs:
    call d_get16
    jc d_bad
    mov [d_disp], eax
    mov dword [d_mod], 0
    mov dword [d_rm], 6
    mov dword [d_dst], 8
    mov dword [d_src], 0
    test dword [d_op], 2
    jnz d_done
    mov dword [d_dst], 0
    mov dword [d_src], 8
    jmp d_done
d_group3:
    call d_modrm
    jc d_bad
    mov eax, [d_reg]
    test eax, eax
    jz d_immediate
    cmp eax, 2
    je d_g3_not
    cmp eax, 3
    je d_g3_neg
    cmp eax, 4
    je d_g3_mul
    cmp eax, 5
    je d_g3_imul
    cmp eax, 6
    je d_g3_div
    cmp eax, 7
    je d_g3_idiv
    jmp d_bad
d_g3_imul:
    mov dword [d_name], 40
    jmp d_done
d_g3_idiv:
    mov dword [d_name], 41
    jmp d_done
d_g3_not:
    mov dword [d_name], 14
    jmp d_done
d_g3_neg:
    mov dword [d_name], 15
    jmp d_done
d_g3_mul:
    mov dword [d_name], 16
    jmp d_done
d_g3_div:
    mov dword [d_name], 17
    jmp d_done
d_group45:
    call d_modrm
    jc d_bad
    mov eax, [d_reg]
    cmp eax, 1
    ja d_bad
    add eax, 10
    mov [d_name], eax
    jmp d_done
d_immediate:
    call d_get_width
    jc d_bad
d_imm_ready:
    mov [d_imm], eax
    mov dword [d_src], 9
d_done:
    ret
d_bad:
    mov byte [d_invalid], 1
    mov eax, [d_start]
    inc eax
    mov [d_cursor], eax
    ret

; Render one operand, using the same width for both data operands.
d_operand:
    cmp edi, 8
    je d_print_mem
    cmp edi, 9
    je d_print_imm
    cmp edi, 10
    je d_print_target
    cmp edi, 15
    je d_print_cl
    cmp edi, 16
    je d_print_one
    cmp edi, 11
    jae d_print_segment
    lea rsi, [reg8_names]
    cmp dword [d_width], 0
    je d_print_reg
    lea rsi, [reg16_names]
d_print_reg:
    lea rax, [rdi+rdi*2]
    add rsi, rax
    jmp print_z
d_print_cl:
    lea rsi, [cl_name]
    jmp print_z
d_print_one:
    lea rsi, [one_name]
    jmp print_z
d_print_segment:
    sub edi, 11
    lea rsi, [seg_names]
    jmp d_print_reg
d_print_imm:
    mov eax, [d_imm]
    cmp dword [d_width], 0
    jne d_print_word_value
    call print_hex8
    jmp d_print_suffix
d_print_target:
    mov eax, [d_imm]
d_print_word_value:
    call print_hex16
d_print_suffix:
    lea rsi, [suffix]
    jmp print_z
d_print_mem:
    lea rsi, [byte_open]
    cmp dword [d_width], 0
    je d_mem_open
    lea rsi, [word_open]
d_mem_open:
    call print_z
    cmp byte [d_override], 0xFF
    je d_mem_effective
    call d_print_override
d_mem_effective:
    cmp dword [d_mod], 0
    jne d_mem_base
    cmp dword [d_rm], 6
    jne d_mem_base
    mov eax, [d_disp]
    call print_hex16
    jmp d_mem_suffix
d_mem_base:
    mov eax, [d_rm]
    imul eax, eax, 6
    lea rsi, [ea_names]
    add rsi, rax
    call print_z
    cmp dword [d_disp], 0
    je d_mem_close
    lea rsi, [plus]
    jg d_mem_sign
    lea rsi, [minus]
d_mem_sign:
    call print_z
    mov eax, [d_disp]
    test eax, eax
    jns d_mem_magnitude
    neg eax
d_mem_magnitude:
    cmp dword [d_mod], 1
    jne d_mem_word
    call print_hex8
    jmp d_mem_suffix
d_mem_word:
    call print_hex16
d_mem_suffix:
    lea rsi, [suffix]
    call print_z
d_mem_close:
    lea rsi, [close_bracket]
    jmp print_z

; Print the selected override as ES: / CS: / SS: / DS:.
d_print_override:
    movzx eax, byte [d_override]
    lea rsi, [seg_names]
    lea rax, [rax+rax*2]
    add rsi, rax
    call print_z
    lea rsi, [seg_colon]
    jmp print_z

disasm_one:
    push r12
    cmp edi, [program_size]
    jae d_outside
    mov [d_start], edi
    mov [d_cursor], edi
    call d_decode
    mov eax, [d_start]
    call print_hex16
    lea rsi, [colon]
    call print_z
    mov r12d, [d_start]
d_raw_loop:
    mov rdx, [v_code_ptr]
    movzx eax, byte [rdx+r12]
    call print_hex8
    lea rsi, [space]
    call print_z
    inc r12d
    cmp r12d, [d_cursor]
    jb d_raw_loop
    lea rsi, [bar]
    call print_z
    cmp byte [d_invalid], 0
    jne d_raw_fallback
    ; For implicit string source operands (or redundant prefixes), show the
    ; segment before the mnemonic; explicit memory operands show it inside [].
    cmp byte [d_override], 0xFF
    je d_render_repeat
    cmp dword [d_dst], 8
    je d_render_repeat
    cmp dword [d_src], 8
    je d_render_repeat
    call d_print_override
    lea rsi, [space]
    call print_z
d_render_repeat:
    cmp byte [d_repeat], 0
    je d_render_name
    lea rsi, [repne_name]
    cmp byte [d_repeat], 0xF2
    je d_render_rep_name
    lea rsi, [rep_name]
    cmp dword [d_op], 0xA6
    je d_render_repe
    cmp dword [d_op], 0xA7
    je d_render_repe
    cmp dword [d_op], 0xAE
    jb d_render_rep_name
d_render_repe:
    lea rsi, [repe_name]
d_render_rep_name:
    call print_z
d_render_name:
    mov eax, [d_name]
    imul eax, eax, 8
    lea rsi, [mnemonics]
    add rsi, rax
    call print_z
    cmp dword [d_dst], -1
    je d_line_end
    lea rsi, [space]
    call print_z
    mov edi, [d_dst]
    call d_operand
    cmp dword [d_src], -1
    je d_line_end
    lea rsi, [comma]
    call print_z
    mov edi, [d_src]
    call d_operand
d_line_end:
    lea rsi, [newline]
    call print_z
    jmp d_return
d_raw_fallback:
    lea rsi, [unknown]
    call print_z
    mov eax, [d_start]
    mov rdx, [v_code_ptr]
    movzx eax, byte [rdx+rax]
    call print_hex8
    lea rsi, [unknown_note]
    call print_z
d_return:
    mov eax, [d_cursor]
    pop r12
    ret
d_outside:
    mov r12d, edi
    lea rsi, [outside]
    call print_z
    mov eax, r12d
    pop r12
    ret

disasm_list:
    push r12
    mov r12d, 8
    cmp edi, [program_size]
    jae d_list_outside
d_list_loop:
    call disasm_one
    mov edi, eax
    cmp edi, [program_size]
    jae d_list_done
    dec r12d
    jnz d_list_loop
d_list_done:
    pop r12
    ret
d_list_outside:
    call disasm_one
    jmp d_list_done

section .note.GNU-stack noalloc noexec nowrite progbits
