; x86 Studio: 16-bit x86 instruction-level emulator.
; Host: x86-64 Linux. No guest instructions are executed as native code.
; All guest architectural state resides in data memory.
; Public entry points: cpu_reset, cpu_step.
; General-purpose scratch registers follow the SysV caller-saved convention.
bits 64
default rel
%include "constants.inc"

global cpu_reset, cpu_step
extern device_reset, device_interrupt
extern adv_call_push, adv_call_pop
global cpu_state_end, v_last_ip
global v_regs, v_ip, v_flags, v_memory, v_status, v_fault, v_count
global program_image, program_size
global v_code_ptr, segmented_mode
global v_segs, mem_read8, mem_read16, mem_write8, mem_write16, physical_address

section .bss
alignb 16
v_code_ptr:    resq 1
segmented_mode: resb 1
alignb 2
v_regs:        resw 8
v_segs:        resw 4            ; ES, CS, SS, DS (Intel encoding)
ea_seg:        resw 1            ; current decoded memory operand segment
seg_override:  resb 1            ; FFh = no override
repeat_prefix: resb 1            ; 0, F2h or F3h
prefix_count:  resb 1
v_ip:          resw 1
v_flags:       resw 1
v_last_ip:     resw 1
v_status:      resb 1
v_fault:       resb 1
v_count:       resd 1
cpu_state_end:
program_size:  resd 1
alignb 16
program_image: resb MAX_PROGRAM
v_memory:      resb MEM_SIZE

section .text
; Restore registers, memory and the originally loaded program.
cpu_reset:
    cld
    lea rdi, [v_regs]
    xor eax, eax
    mov ecx, 12                 ; registers followed by segment registers
    rep stosw
    mov word [v_regs + REG_SP*2], 0xFFFE
    mov word [v_ip], 0
    mov word [v_flags], 2          ; reserved bit 1
    mov word [v_last_ip], 0
    mov byte [v_status], READY
    mov byte [v_fault], 0
    mov dword [v_count], 0
    lea rdi, [v_memory]
    mov ecx, MEM_SIZE
    rep stosb
    lea rdi, [v_memory]
    cmp byte [segmented_mode], 0
    je reset_code_base
    mov word [v_segs+SEG_CS*2], 0x1000
    mov word [v_segs+SEG_DS*2], 0x2000
    mov word [v_segs+SEG_ES*2], 0x3000
    mov word [v_segs+SEG_SS*2], 0x4000
    add rdi, 0x10000
reset_code_base:
    mov [v_code_ptr], rdi
    lea rsi, [program_image]
    mov ecx, [program_size]
    rep movsb
    jmp device_reset

; Fetch from the loaded code region, not from arbitrary host addresses.
; Return EAX=byte/word and CF=0, or CF=1 on an invalid fetch.
fetch8:
    movzx ecx, word [v_ip]
    cmp ecx, [program_size]
    jae fetch_fail
    mov rdx, [v_code_ptr]
    movzx eax, byte [rdx + rcx]
    inc cx
    mov [v_ip], cx
    clc
    ret

fetch16:
    movzx ecx, word [v_ip]
    lea eax, [rcx + 1]
    cmp eax, [program_size]
    jae fetch_fail
    mov rdx, [v_code_ptr]
    movzx eax, word [rdx + rcx]     ; x86 little-endian
    add cx, 2
    mov [v_ip], cx
    clc
    ret

fetch_fail:
    stc
    ret

; Shared memory bus helpers: EDI=segment VALUE, ESI=16-bit offset.
; Return ECX=20-bit address; EDI/ESI unchanged. No host pointer supplied by guest.
physical_address:
    movzx ecx, di
    shl ecx, 4
    movzx edx, si
    add ecx, edx
    and ecx, PHYS_MASK
    ret
mem_read8:
    call physical_address
    lea rdx, [v_memory]
    movzx eax, byte [rdx+rcx]
    ret
mem_read16:
    call mem_read8
    inc si                       ; offset wraps within segment, as on 8086
    call physical_address
    lea rdx, [v_memory]
    mov ah, [rdx+rcx]
    dec si
    ret
mem_write8:
    call physical_address
    lea rdx, [v_memory]
    mov [rdx+rcx], al
    ret
mem_write16:
    call mem_write8
    inc si
    call physical_address
    lea rdx, [v_memory]
    mov [rdx+rcx], ah
    dec si
    ret

; AL=default segment index, choose override if any. Save actual segment value.
select_ea_segment:
    cmp byte [seg_override], 0xFF
    je ea_seg_index
    mov al, [seg_override]
ea_seg_index:
    movzx eax, al
    lea rdx, [v_segs]
    mov ax, [rdx+rax*2]
    mov [ea_seg], ax
    ret

; Operand descriptors: 0..7 = encoded register, 10000h | offset = memory.
; 20000h = immediate (value in r10d). Width r14d: 0=byte, 1=word.
; Host callee-saved rbx and r12-r15 are saved for every active step.
cpu_step:
    cmp byte [v_status], READY
    jne inactive_return
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov ax, [v_ip]
    mov [v_last_ip], ax
    mov byte [seg_override], 0xFF
    mov byte [repeat_prefix], 0
    mov byte [prefix_count], 0
prefix_fetch:
    call fetch8
    jc fault_fetch
    cmp al, 0x26
    je prefix_segment
    cmp al, 0x2E
    je prefix_segment
    cmp al, 0x36
    je prefix_segment
    cmp al, 0x3E
    je prefix_segment
    cmp al, 0xF2
    je prefix_repeat
    cmp al, 0xF3
    je prefix_repeat
    jmp opcode_ready
prefix_segment:
    sub al, 0x26
    shr al, 3
    mov [seg_override], al
    jmp prefix_next
prefix_repeat:
    mov [repeat_prefix], al
prefix_next:
    inc byte [prefix_count]
    cmp byte [prefix_count], 8      ; teaching decoder prefix safety bound
    jae fault_opcode
    jmp prefix_fetch
opcode_ready:
    mov r9d, eax
    cmp byte [repeat_prefix], 0
    je opcode_no_repeat
    cmp al, 0xA4
    jb fault_opcode
    cmp al, 0xA7
    jbe opcode_no_repeat
    cmp al, 0xAA
    jb fault_opcode
    cmp al, 0xAF
    ja fault_opcode
opcode_no_repeat:
    mov r14d, eax
    and r14d, 1
    cmp al, 0x06
    je op_segment_stack
    cmp al, 0x07
    je op_segment_stack
    cmp al, 0x0E
    je op_segment_stack
    cmp al, 0x16
    je op_segment_stack
    cmp al, 0x17
    je op_segment_stack
    cmp al, 0x1E
    je op_segment_stack
    cmp al, 0x1F
    je op_segment_stack
    cmp al, 0x40
    jb decode_alu
    cmp al, 0x47
    jbe op_inc
    cmp al, 0x4F
    jbe op_dec
    cmp al, 0x57
    jbe op_push
    cmp al, 0x5F
    jbe op_pop
    cmp al, 0xB0
    jb decode_other
    cmp al, 0xBF
    jbe op_mov_imm
    jmp decode_other

decode_alu:
    and eax, 7
    cmp eax, 5
    ja fault_opcode
    mov r15d, r9d
    shr r15d, 3
    test r9b, 4
    jnz op_acc_imm
    jmp op_binary_modrm

decode_other:
    cmp r9d, 0x8C
    je op_segment_mov
    cmp r9d, 0x8E
    je op_segment_mov
    cmp r9d, 0xD0
    jb decode_extra_low
    cmp r9d, 0xD3
    jbe op_shift
decode_extra_low:
    cmp r9d, 0xA4
    jb decode_extra_flags
    cmp r9d, 0xA7
    jbe op_string
    cmp r9d, 0xAA
    jb decode_extra_flags
    cmp r9d, 0xAF
    jbe op_string
decode_extra_flags:
    cmp r9d, 0x98
    je op_cbw
    cmp r9d, 0x99
    je op_cwd
    cmp r9d, 0x9C
    je op_pushf
    cmp r9d, 0x9D
    je op_popf
    cmp r9d, 0xF5
    je op_cmc
    cmp r9d, 0xF8
    je op_clc
    cmp r9d, 0xF9
    je op_stc
    cmp r9d, 0xFC
    je op_cld
    cmp r9d, 0xFD
    je op_std
    cmp r9d, 0x80
    je op_group1
    cmp r9d, 0x81
    je op_group1
    cmp r9d, 0x83
    je op_group1
    cmp r9d, 0x84
    je op_test
    cmp r9d, 0x85
    je op_test
    cmp r9d, 0x88
    jb decode_control
    cmp r9d, 0x8B
    jbe op_mov_modrm
    cmp r9d, 0xA0
    jb decode_control
    cmp r9d, 0xA3
    jbe op_moffs
    cmp r9d, 0xA8
    je op_test_acc
    cmp r9d, 0xA9
    je op_test_acc
    cmp r9d, 0xC6
    je op_mov_rm_imm
    cmp r9d, 0xC7
    je op_mov_rm_imm
    cmp r9d, 0xF6
    je op_group3
    cmp r9d, 0xF7
    je op_group3
    cmp r9d, 0xFE
    je op_group45
    cmp r9d, 0xFF
    je op_group45

decode_control:
    cmp r9d, 0xCD
    je op_int
    cmp r9d, 0x90
    je step_done
    cmp r9d, 0xF4
    je op_hlt
    cmp r9d, 0x70
    jb decode_near
    cmp r9d, 0x7F
    jbe op_rel8
decode_near:
    cmp r9d, 0xEB
    je op_rel8
    cmp r9d, 0xE2
    je op_loop
    cmp r9d, 0xE8
    je op_near
    cmp r9d, 0xE9
    je op_near
    cmp r9d, 0xC3
    je op_ret
    jmp fault_opcode

fetch_width:
    test r14d, r14d
    jnz fetch16
    jmp fetch8

; Decode all four 8086 ModR/M modes. CF=1 only on truncated input.
; r12d = r/m descriptor, r13d = reg field. BP defaults to SS; otherwise DS.
decode_modrm:
    call fetch8
    jc modrm_fail
    mov r13d, eax
    shr r13d, 3
    and r13d, 7
    mov r12d, eax
    and r12d, 7
    mov r8d, eax
    shr r8d, 6
    cmp r8d, 3
    je modrm_ok
    test r8d, r8d
    jnz ea_table
    cmp r12d, 6
    jne ea_table
    call fetch16
    jc modrm_fail
    mov r12d, eax
    mov al, SEG_DS
    call select_ea_segment
    jmp ea_done
ea_table:
    mov al, SEG_DS
    cmp r12d, 2
    je ea_use_ss
    cmp r12d, 3
    je ea_use_ss
    cmp r12d, 6
    jne ea_select
ea_use_ss:
    mov al, SEG_SS
ea_select:
    call select_ea_segment
    lea rdx, [v_regs]
    cmp r12d, 4
    jae ea_single
    mov ax, [rdx + REG_BX*2]
    test r12b, 2
    jz ea_index
    mov ax, [rdx + REG_BP*2]
ea_index:
    test r12b, 1
    jnz ea_di
    add ax, [rdx + REG_SI*2]
    jmp ea_base_done
ea_di:
    add ax, [rdx + REG_DI*2]
    jmp ea_base_done
ea_single:
    cmp r12d, 4
    je ea_si_only
    cmp r12d, 5
    je ea_di_only
    cmp r12d, 6
    je ea_bp_only
    mov ax, [rdx + REG_BX*2]
    jmp ea_base_done
ea_si_only:
    mov ax, [rdx + REG_SI*2]
    jmp ea_base_done
ea_di_only:
    mov ax, [rdx + REG_DI*2]
    jmp ea_base_done
ea_bp_only:
    mov ax, [rdx + REG_BP*2]
ea_base_done:
    movzx r12d, ax
    cmp r8d, 1
    je ea_disp8
    cmp r8d, 2
    je ea_disp16
    jmp ea_done
ea_disp8:
    call fetch8
    jc modrm_fail
    movsx eax, al
    jmp ea_add_disp
ea_disp16:
    call fetch16
    jc modrm_fail
ea_add_disp:
    add r12w, ax
ea_done:
    or r12d, 0x10000
modrm_ok:
    clc
    ret
modrm_fail:
    stc
    ret

; EDI = operand descriptor. EAX = value, zero-extended on reads.
; These helpers preserve the saved instruction operands and r10d immediate.
read_operand:
    test edi, 0x10000
    jnz read_mem
    lea rdx, [v_regs]
    test r14d, r14d
    jnz read_word_reg
    mov ecx, edi
    and edi, 3
    shr ecx, 2
    lea ecx, [ecx + edi*2]
    movzx eax, byte [rdx + rcx]
    ret
read_word_reg:
    movzx eax, word [rdx + rdi*2]
    ret
read_mem:
    movzx esi, di
    movzx edi, word [ea_seg]
    test r14d, r14d
    jnz mem_read16
    jmp mem_read8

write_operand:
    test edi, 0x10000
    jnz write_mem
    lea rdx, [v_regs]
    test r14d, r14d
    jnz write_word_reg
    mov ecx, edi
    and edi, 3
    shr ecx, 2
    lea ecx, [ecx + edi*2]
    mov [rdx + rcx], al
    ret
write_word_reg:
    mov [rdx + rdi*2], ax
    ret
write_mem:
    movzx esi, di
    movzx edi, word [ea_seg]
    test r14d, r14d
    jnz mem_write16
    jmp mem_write8

op_mov_imm:
    mov r14d, r9d
    shr r14d, 3
    and r14d, 1
    mov r12d, r9d
    and r12d, 7
    mov r15d, 8
    jmp immediate_width
op_acc_imm:
    xor r12d, r12d
    jmp immediate_width
op_test_acc:
    mov r15d, 9
    jmp op_acc_imm
op_mov_rm_imm:
    call decode_modrm
    jc fault_fetch
    test r13d, r13d
    jnz fault_modrm
    mov r15d, 8
    jmp immediate_width
op_group1:
    call decode_modrm
    jc fault_fetch
    mov r15d, r13d
    cmp r9d, 0x83
    jne immediate_width
    call fetch8
    jc fault_fetch
    movsx eax, al
    jmp immediate_ready
immediate_width:
    call fetch_width
    jc fault_fetch
immediate_ready:
    mov r10d, eax
    mov r13d, 0x20000
    jmp binary_exec
op_mov_modrm:
    mov r15d, 8
    jmp op_binary_modrm
op_test:
    mov r15d, 9
    call decode_modrm
    jc fault_fetch
    jmp binary_exec
op_binary_modrm:
    call decode_modrm
    jc fault_fetch
    test r9b, 2
    jz binary_exec
    xchg r12d, r13d
    jmp binary_exec
op_moffs:
    call fetch16
    jc fault_fetch
    or eax, 0x10000
    mov r12d, eax
    mov al, SEG_DS
    call select_ea_segment
    xor r13d, r13d
    test r9b, 2
    jnz moffs_ready
    xchg r12d, r13d
moffs_ready:
    mov r15d, 8
    jmp binary_exec

; Operation IDs match group-1 /reg encoding; 8=MOV, 9=TEST.
binary_exec:
    mov edi, r12d
    call read_operand
    mov ebx, eax
    cmp r13d, 0x20000
    je binary_imm
    mov edi, r13d
    call read_operand
    jmp binary_values
binary_imm:
    mov eax, r10d
binary_values:
    mov edx, eax
    mov eax, ebx
    cmp r15d, 8
    je binary_mov
    test r14d, r14d
    jz alu_byte
    jmp alu_word
binary_mov:
    mov eax, edx
    mov edi, r12d
    call write_operand
    jmp step_done
alu_byte:
    cmp r15d, 0
    je alu_byte_add
    cmp r15d, 1
    je alu_byte_or
    cmp r15d, 2
    je alu_byte_adc
    cmp r15d, 3
    je alu_byte_sbb
    cmp r15d, 4
    je alu_byte_and
    cmp r15d, 5
    je alu_byte_sub
    cmp r15d, 6
    je alu_byte_xor
    cmp r15d, 7
    je alu_byte_cmp
    jmp alu_byte_test
alu_byte_add:
    add al, dl
    pushfq
    pop rbx
    jmp binary_write
alu_byte_or:
    or al, dl
    pushfq
    pop rbx
    and bx, 0x08C5
    jmp binary_write
alu_byte_adc:
    bt word [v_flags], 0
    adc al, dl
    pushfq
    pop rbx
    jmp binary_write
alu_byte_sbb:
    bt word [v_flags], 0
    sbb al, dl
    pushfq
    pop rbx
    jmp binary_write
alu_byte_and:
    and al, dl
    pushfq
    pop rbx
    and bx, 0x08C5
    jmp binary_write
alu_byte_sub:
    sub al, dl
    pushfq
    pop rbx
    jmp binary_write
alu_byte_xor:
    xor al, dl
    pushfq
    pop rbx
    and bx, 0x08C5
    jmp binary_write
alu_byte_cmp:
    cmp al, dl
    pushfq
    pop rbx
    jmp binary_flags
alu_byte_test:
    test al, dl
    pushfq
    pop rbx
    and bx, 0x08C5
    jmp binary_flags
alu_word:
    cmp r15d, 0
    je alu_word_add
    cmp r15d, 1
    je alu_word_or
    cmp r15d, 2
    je alu_word_adc
    cmp r15d, 3
    je alu_word_sbb
    cmp r15d, 4
    je alu_word_and
    cmp r15d, 5
    je alu_word_sub
    cmp r15d, 6
    je alu_word_xor
    cmp r15d, 7
    je alu_word_cmp
    jmp alu_word_test
alu_word_add:
    add ax, dx
    pushfq
    pop rbx
    jmp binary_write
alu_word_or:
    or ax, dx
    pushfq
    pop rbx
    and bx, 0x08C5
    jmp binary_write
alu_word_adc:
    bt word [v_flags], 0
    adc ax, dx
    pushfq
    pop rbx
    jmp binary_write
alu_word_sbb:
    bt word [v_flags], 0
    sbb ax, dx
    pushfq
    pop rbx
    jmp binary_write
alu_word_and:
    and ax, dx
    pushfq
    pop rbx
    and bx, 0x08C5
    jmp binary_write
alu_word_sub:
    sub ax, dx
    pushfq
    pop rbx
    jmp binary_write
alu_word_xor:
    xor ax, dx
    pushfq
    pop rbx
    and bx, 0x08C5
    jmp binary_write
alu_word_cmp:
    cmp ax, dx
    pushfq
    pop rbx
    jmp binary_flags
alu_word_test:
    test ax, dx
    pushfq
    pop rbx
    and bx, 0x08C5
    jmp binary_flags

binary_write:
    mov edi, r12d
    call write_operand
binary_flags:
    and bx, ARITH_MASK
    and word [v_flags], 0xF72A
    or [v_flags], bx
    jmp step_done

; FE/FF /0 and /1: register or memory INC/DEC. Other extensions unsupported.
op_group45:
    call decode_modrm
    jc fault_fetch
    cmp r13d, 1
    ja fault_modrm
    mov edi, r12d
    call read_operand
    test r14d, r14d
    jz incdec_byte
    test r13d, r13d
    jnz dec_word_rm
    inc ax
    jmp incdec_capture
dec_word_rm:
    dec ax
    jmp incdec_capture
incdec_byte:
    test r13d, r13d
    jnz dec_byte_rm
    inc al
    jmp incdec_capture
dec_byte_rm:
    dec al
incdec_capture:
    pushfq
    pop rbx
    mov edi, r12d
    call write_operand
    and bx, INCDEC_MASK
    and word [v_flags], 0xF72B
    or [v_flags], bx
    jmp step_done

; F6/F7: TEST /0, NOT /2, NEG /3, MUL /4, DIV /6.
op_group3:
    call decode_modrm
    jc fault_fetch
    test r13d, r13d
    jz group3_test
    cmp r13d, 2
    je group3_unary
    cmp r13d, 3
    je group3_unary
    cmp r13d, 4
    je group3_mul
    cmp r13d, 5
    je group3_imul
    cmp r13d, 6
    je group3_div
    cmp r13d, 7
    je group3_idiv
    jmp fault_modrm
group3_test:
    mov r15d, 9
    jmp immediate_width
group3_unary:
    mov edi, r12d
    call read_operand
    cmp r13d, 2
    je group3_not
    test r14d, r14d
    jz neg_byte
    neg ax
    jmp neg_capture
neg_byte:
    neg al
neg_capture:
    pushfq
    pop rbx
    jmp binary_write
group3_not:
    not eax
    mov edi, r12d
    call write_operand
    jmp step_done
group3_mul:
    mov edi, r12d
    call read_operand
    mov edx, eax
    test r14d, r14d
    jz mul_byte
    movzx eax, word [v_regs + REG_AX*2]
    imul eax, edx
    mov [v_regs + REG_AX*2], ax
    shr eax, 16
    mov [v_regs + REG_DX*2], ax
    jmp mul_flags
mul_byte:
    movzx eax, byte [v_regs + REG_AX*2]
    imul eax, edx
    mov [v_regs + REG_AX*2], ax
    shr eax, 8
mul_flags:
    ; Only CF/OF are defined for unsigned MUL; preserve the other flags.
    and word [v_flags], 0xF7FE
    test eax, eax
    jz step_done
    or word [v_flags], 0x0801
    jmp step_done
group3_div:
    mov edi, r12d
    call read_operand
    test eax, eax
    jz fault_divide
    mov ecx, eax
    test r14d, r14d
    jz div_byte
    movzx eax, word [v_regs + REG_DX*2]
    shl eax, 16
    mov ax, [v_regs + REG_AX*2]
    xor edx, edx
    div ecx
    cmp eax, 0xFFFF
    ja fault_divide
    mov [v_regs + REG_AX*2], ax
    mov [v_regs + REG_DX*2], dx
    jmp step_done
div_byte:
    movzx eax, word [v_regs + REG_AX*2]
    xor edx, edx
    div ecx
    cmp eax, 0xFF
    ja fault_divide
    mov [v_regs + REG_AX*2], al
    mov [v_regs + REG_AX*2 + 1], dl
    jmp step_done

op_inc:
    mov r8d, r9d
    and r8d, 7
    lea rsi, [v_regs]
    inc word [rsi + r8*2]
    pushfq
    pop rdx
    jmp incdec_flags
op_dec:
    mov r8d, r9d
    and r8d, 7
    lea rsi, [v_regs]
    dec word [rsi + r8*2]
    pushfq
    pop rdx
incdec_flags:
    ; INC/DEC affect arithmetic flags except CF.
    and dx, INCDEC_MASK
    and word [v_flags], 0xF72B
    or [v_flags], dx
    jmp step_done

; Shared guest stack helpers. PUSH AX value (AX), POP -> EAX; segment SS.
stack_push:
    sub word [v_regs+REG_SP*2], 2
    movzx esi, word [v_regs+REG_SP*2]
    movzx edi, word [v_segs+SEG_SS*2]
    jmp mem_write16
stack_pop:
    movzx esi, word [v_regs+REG_SP*2]
    movzx edi, word [v_segs+SEG_SS*2]
    call mem_read16
    add word [v_regs+REG_SP*2], 2
    ret
op_push:
    and r9d, 7
    lea rsi, [v_regs]
    mov ax, [rsi+r9*2]
    cmp r9d, REG_SP
    jne push_value
    sub ax, 2                      ; original 8086 PUSH SP
push_value:
    call stack_push
    jmp step_done
op_pop:
    and r9d, 7
    call stack_pop
    lea rsi, [v_regs]
    mov [rsi+r9*2], ax
    jmp step_done

; MOV r/m16,Sreg or Sreg,r/m16. MOV CS is invalid.
op_segment_mov:
    mov r14d, 1
    call decode_modrm
    jc fault_fetch
    cmp r13d, 3
    ja fault_modrm
    cmp r9d, 0x8E
    je mov_into_segment
    lea rdx, [v_segs]
    movzx eax, word [rdx+r13*2]
    mov edi, r12d
    call write_operand
    jmp step_done
mov_into_segment:
    cmp r13d, SEG_CS
    je fault_modrm
    mov edi, r12d
    call read_operand
    lea rdx, [v_segs]
    mov [rdx+r13*2], ax
    jmp step_done
op_segment_stack:
    mov r12d, r9d
    shr r12d, 3
    test r9b, 1
    jnz pop_segment
    lea rdx, [v_segs]
    mov ax, [rdx+r12*2]
    call stack_push
    jmp step_done
pop_segment:
    call stack_pop
    lea rdx, [v_segs]
    mov [rdx+r12*2], ax
    jmp step_done
op_pushf:
    mov ax, [v_flags]
    call stack_push
    jmp step_done
op_popf:
    call stack_pop
    and ax, 0x0FD5                ; writable 8086 status/control bits in this model
    or ax, 2
    mov [v_flags], ax
    jmp step_done
op_cmc:
    xor word [v_flags], 1
    jmp step_done
op_clc:
    and word [v_flags], 0xFFFE
    jmp step_done
op_stc:
    or word [v_flags], 1
    jmp step_done
op_cld:
    and word [v_flags], 0xFBFF
    jmp step_done
op_std:
    or word [v_flags], 0x0400
    jmp step_done
op_cbw:
    movsx ax, byte [v_regs+REG_AX*2]
    mov [v_regs+REG_AX*2], ax
    jmp step_done
op_cwd:
    mov ax, [v_regs+REG_AX*2]
    cwd
    mov [v_regs+REG_DX*2], dx
    jmp step_done

; Signed multiplication: use native signed widened operands; CF/OF only.
group3_imul:
    mov edi, r12d
    call read_operand
    test r14d, r14d
    jz imul_byte
    movsx edx, ax
    movsx eax, word [v_regs+REG_AX*2]
    imul eax, edx
    mov [v_regs+REG_AX*2], ax
    mov edx, eax
    sar edx, 16
    mov [v_regs+REG_DX*2], dx
    movsx edx, ax
    jmp imul_flags
imul_byte:
    movsx edx, al
    movsx eax, byte [v_regs+REG_AX*2]
    imul eax, edx
    mov [v_regs+REG_AX*2], ax
    movsx edx, al
imul_flags:
    and word [v_flags], 0xF7FE
    cmp eax, edx
    je step_done
    or word [v_flags], 0x0801
    jmp step_done
; Widen to 64 bits so host IDIV cannot trap on guest quotient overflow.
group3_idiv:
    mov edi, r12d
    call read_operand
    test r14d, r14d
    jz idiv_byte
    movsx rcx, ax
    test rcx, rcx
    jz fault_divide
    movzx eax, word [v_regs+REG_DX*2]
    shl eax, 16
    mov ax, [v_regs+REG_AX*2]
    movsxd rax, eax
    cqo
    idiv rcx
    cmp rax, -32768
    jl fault_divide
    cmp rax, 32767
    jg fault_divide
    mov [v_regs+REG_AX*2], ax
    mov [v_regs+REG_DX*2], dx
    jmp step_done
idiv_byte:
    movsx rcx, al
    test rcx, rcx
    jz fault_divide
    movsx rax, word [v_regs+REG_AX*2]
    cqo
    idiv rcx
    cmp rax, -128
    jl fault_divide
    cmp rax, 127
    jg fault_divide
    mov [v_regs+REG_AX*2], al
    mov [v_regs+REG_AX*2+1], dl
    jmp step_done

; D0/D1 count=1, D2/D3 count=CL. 8086 uses full 8-bit count.
; Support SHL /4, SHR /5, SAR /7. Preserve flags undefined by the ISA.
op_shift:
    call decode_modrm
    jc fault_fetch
    cmp r13d, 4
    je shift_count
    cmp r13d, 5
    je shift_count
    cmp r13d, 7
    jne fault_modrm
shift_count:
    mov r10d, 1
    test r9b, 2
    jz shift_count_ready
    movzx r10d, byte [v_regs+REG_CX*2]
shift_count_ready:
    test r10d, r10d
    jz step_done
    mov edi, r12d
    call read_operand
    mov r8d, r10d
shift_again:
    test r14d, r14d
    jz shift_byte
    cmp r13d, 4
    je shift_shl16
    cmp r13d, 5
    je shift_shr16
    sar ax, 1
    jmp shift_capture
shift_shl16:
    shl ax, 1
    jmp shift_capture
shift_shr16:
    shr ax, 1
    jmp shift_capture
shift_byte:
    cmp r13d, 4
    je shift_shl8
    cmp r13d, 5
    je shift_shr8
    sar al, 1
    jmp shift_capture
shift_shl8:
    shl al, 1
    jmp shift_capture
shift_shr8:
    shr al, 1
shift_capture:
    pushfq
    pop rbx
    dec r8d
    jnz shift_again
    mov edi, r12d
    call write_operand
    cmp r10d, 1
    jne shift_many
    and bx, 0x08C5
    and word [v_flags], 0xF73A
    jmp shift_merge
shift_many:
    and bx, 0x00C5
    and word [v_flags], 0xFF3A
shift_merge:
    or [v_flags], bx
    jmp step_done

; String instruction engine. REP completes in one guest instruction (<=65535
; iterations); CX=0 performs no memory access. Source segment defaults to DS,
; destination always ES. DF controls signed 1/2 byte index adjustment.
op_string:
    mov al, SEG_DS
    call select_ea_segment
    cmp byte [repeat_prefix], 0
    je string_iter
    cmp word [v_regs+REG_CX*2], 0
    je step_done
string_iter:
    ; A4/A5 MOVS, A6/A7 CMPS, AA/AB STOS, AC/AD LODS, AE/AF SCAS.
    cmp r9d, 0xA7
    jbe string_read_source
    cmp r9d, 0xAB
    jbe string_acc
    cmp r9d, 0xAD
    jbe string_read_source
string_acc:
    movzx eax, word [v_regs+REG_AX*2]
    jmp string_value
string_read_source:
    movzx edi, word [ea_seg]
    movzx esi, word [v_regs+REG_SI*2]
    call string_read
string_value:
    mov r12d, eax
    cmp r9d, 0xAD
    je string_lods
    cmp r9d, 0xAC
    je string_lods
    movzx edi, word [v_segs+SEG_ES*2]
    movzx esi, word [v_regs+REG_DI*2]
    cmp r9d, 0xA6
    jb string_store
    cmp r9d, 0xAB
    ja string_compare
    cmp r9d, 0xAA
    jae string_store
string_compare:
    call string_read
    mov edx, eax
    mov eax, r12d
    test r14d, r14d
    jz string_cmp8
    cmp ax, dx
    jmp string_flags
string_cmp8:
    cmp al, dl
string_flags:
    pushfq
    pop rbx
    and bx, ARITH_MASK
    and word [v_flags], 0xF72A
    or [v_flags], bx
    jmp string_advance
string_store:
    mov eax, r12d
    test r14d, r14d
    jz string_store8
    call mem_write16
    jmp string_advance
string_store8:
    call mem_write8
    jmp string_advance
string_lods:
    test r14d, r14d
    jz string_lods8
    mov [v_regs+REG_AX*2], ax
    jmp string_advance
string_lods8:
    mov [v_regs+REG_AX*2], al
string_advance:
    lea eax, [r14+1]
    test word [v_flags], 0x0400
    jz string_delta
    neg eax
string_delta:
    cmp r9d, 0xA7
    jbe string_inc_both
    cmp r9d, 0xAB
    jbe string_inc_di
    cmp r9d, 0xAD
    jbe string_inc_si
    jmp string_inc_di
string_inc_both:
    add [v_regs+REG_SI*2], ax
    jmp string_inc_di
string_inc_si:
    add [v_regs+REG_SI*2], ax
    jmp string_repeat
string_inc_di:
    add [v_regs+REG_DI*2], ax
string_repeat:
    cmp byte [repeat_prefix], 0
    je step_done
    dec word [v_regs+REG_CX*2]
    jz step_done
    ; Only CMPS and SCAS use the ZF repeat termination condition.
    cmp r9d, 0xA6
    jb string_iter
    cmp r9d, 0xA7
    jbe string_repeat_zf
    cmp r9d, 0xAE
    jb string_iter
string_repeat_zf:
    test word [v_flags], 0x40
    jz string_zf_clear
    cmp byte [repeat_prefix], 0xF3
    je string_iter
    jmp step_done
string_zf_clear:
    cmp byte [repeat_prefix], 0xF2
    je string_iter
    jmp step_done
string_read:
    test r14d, r14d
    jnz mem_read16
    jmp mem_read8

; Relative branches. Evaluate the guest flag bits; host FLAGS are not guest FLAGS.
op_rel8:
    call fetch8
    jc fault_fetch
    movsx eax, al
    cmp r9d, 0xEB
    je branch_taken
    movzx edx, word [v_flags]
    ; r8 = condition index, low bit inverts the base predicate.
    mov r8d, r9d
    and r8d, 15
    mov ecx, r8d
    shr ecx, 1
    cmp ecx, 0
    je cond_o
    cmp ecx, 1
    je cond_c
    cmp ecx, 2
    je cond_z
    cmp ecx, 3
    je cond_be
    cmp ecx, 4
    je cond_s
    cmp ecx, 5
    je cond_p
    ; SF xor OF
    mov ecx, edx
    shr ecx, 4
    xor ecx, edx
    and ecx, 0x80
    cmp r8d, 14
    jb cond_finish
    and edx, 0x40
    or ecx, edx
    jmp cond_finish
cond_o:
    and edx, 0x800
    jmp cond_value
cond_c:
    and edx, 1
    jmp cond_value
cond_z:
    and edx, 0x40
    jmp cond_value
cond_be:
    and edx, 0x41
    jmp cond_value
cond_s:
    and edx, 0x80
    jmp cond_value
cond_p:
    and edx, 4
cond_value:
    mov ecx, edx
cond_finish:
    test ecx, ecx
    setnz cl
    and r8d, 1
    xor cl, r8b
    test cl, cl
    jnz branch_taken
    jmp step_done
op_loop:
    call fetch8
    jc fault_fetch
    movsx eax, al
    dec word [v_regs + REG_CX*2]
    jnz branch_taken
    jmp step_done
op_near:
    call fetch16
    jc fault_fetch
    cmp r9d, 0xE9
    je branch_taken
    ; CALL pushes next IP using SS:SP, preserving displacement.
    mov r12d, eax
    mov ax, [v_ip]
    call stack_push
    movzx edi, word [v_ip]
    lea esi, [rdi+r12]
    call adv_call_push
    mov eax, r12d
    jmp branch_taken
op_ret:
    call stack_pop
    mov [v_ip], ax
    movzx edi, ax
    call adv_call_pop
    jmp step_done
branch_taken:
    add [v_ip], ax
    jmp step_done
; INT imm8 dispatches a bounded built-in teaching service.
op_int:
    call fetch8
    jc fault_fetch
    mov edi, eax
    call device_interrupt
    test eax, eax
    jz step_done
    cmp eax, 2
    jne fault_service
    ; Retry the same instruction when the host debugger queues input.
    mov ax, [v_last_ip]
    mov [v_ip], ax
    mov byte [v_status], WAIT_INPUT
    jmp step_return
fault_service:
    mov al, ERR_SERVICE
    jmp set_fault
op_hlt:
    mov byte [v_status], HALTED
step_done:
    inc dword [v_count]
step_return:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
inactive_return:
    ret
fault_opcode:
    mov al, ERR_OPCODE
    jmp set_fault
fault_fetch:
    mov al, ERR_FETCH
    jmp set_fault
fault_modrm:
    mov al, ERR_MODRM
    jmp set_fault
fault_divide:
    mov al, ERR_DIVIDE
set_fault:
    mov [v_fault], al
    mov byte [v_status], FAULT
    mov ax, [v_last_ip]
    mov [v_ip], ax
    jmp step_return

section .note.GNU-stack noalloc noexec nowrite progbits
