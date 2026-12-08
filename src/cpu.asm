; x86 Studio: 16-bit x86 instruction-level emulator.
; Host: x86-64 Linux. No guest instructions are executed as native code.
; All guest architectural state resides in data memory.
; Public entry points: cpu_reset, cpu_step.
; General-purpose scratch registers follow the SysV caller-saved convention.
bits 64
default rel
%include "constants.inc"

global cpu_reset, cpu_step
global v_regs, v_ip, v_flags, v_memory, v_status, v_fault, v_count
global program_image, program_size

section .bss
alignb 16
v_regs:        resw 8
v_ip:          resw 1
v_flags:       resw 1
v_last_ip:     resw 1
v_status:      resb 1
v_fault:       resb 1
v_count:       resd 1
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
    mov ecx, 8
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
    lea rsi, [program_image]
    mov ecx, [program_size]
    rep movsb
    ret

; Fetch from the loaded code region, not from arbitrary host addresses.
; Return EAX=byte/word and CF=0, or CF=1 on an invalid fetch.
fetch8:
    movzx ecx, word [v_ip]
    cmp ecx, [program_size]
    jae fetch_fail
    lea rdx, [v_memory]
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
    lea rdx, [v_memory]
    movzx eax, word [rdx + rcx]     ; x86 little-endian
    add cx, 2
    mov [v_ip], cx
    clc
    ret

fetch_fail:
    stc
    ret

; Fetch -> decode -> execute -> update guest architectural state.
; Faults retain the starting IP; unsupported instructions are not executed.
cpu_step:
    cmp byte [v_status], READY
    jne step_return
    mov ax, [v_ip]
    mov [v_last_ip], ax
    call fetch8
    jc fault_fetch
    mov r9d, eax                   ; opcode

    cmp al, 0xB8
    jb decode_other
    cmp al, 0xBF
    jbe op_mov_imm
decode_other:
    cmp al, 0x40
    jb decode_binary
    cmp al, 0x47
    jbe op_inc
    cmp al, 0x4F
    jbe op_dec
    cmp al, 0x57
    jbe op_push
    cmp al, 0x5F
    jbe op_pop

decode_binary:
    cmp al, 0x89
    je op_reg_reg
    cmp al, 0x8B
    je op_reg_reg
    cmp al, 0x01
    je op_reg_reg
    cmp al, 0x03
    je op_reg_reg
    cmp al, 0x29
    je op_reg_reg
    cmp al, 0x2B
    je op_reg_reg
    cmp al, 0x39
    je op_reg_reg
    cmp al, 0x3B
    je op_reg_reg
    cmp al, 0x31
    je op_reg_reg
    cmp al, 0x33
    je op_reg_reg
    cmp al, 0xEB
    je op_rel8
    cmp al, 0x74
    je op_rel8
    cmp al, 0x75
    je op_rel8
    cmp al, 0x72
    je op_rel8
    cmp al, 0x73
    je op_rel8
    cmp al, 0x90
    je step_done
    cmp al, 0xF4
    je op_hlt
    jmp fault_opcode

op_mov_imm:
    mov r8d, r9d
    and r8d, 7
    call fetch16
    jc fault_fetch
    lea rsi, [v_regs]
    mov [rsi + r8*2], ax
    jmp step_done

; Both direction-bit encodings are supported, with ModR/M.mod = 11 only.
op_reg_reg:
    call fetch8
    jc fault_fetch
    mov ecx, eax
    and ecx, 0xC0
    cmp ecx, 0xC0
    jne fault_modrm
    mov r8d, eax
    and r8d, 7                    ; r/m field
    shr eax, 3
    and eax, 7
    mov r10d, eax                 ; reg field
    test r9b, 2
    jz operands_ready
    xchg r8d, r10d               ; direction bit: reg is destination
operands_ready:
    lea rsi, [v_regs]
    mov ax, [rsi + r8*2]
    mov dx, [rsi + r10*2]
    and r9d, 0xFD                 ; normalize direction variants
    cmp r9d, 0x89
    je reg_mov
    cmp r9d, 0x01
    je reg_add
    cmp r9d, 0x29
    je reg_sub
    cmp r9d, 0x39
    je reg_cmp
    ; XOR: AF is architecturally undefined; this model clears it.
    xor ax, dx
    pushfq
    pop rdx
    and dx, 0x08C5
    jmp arithmetic_write
reg_mov:
    mov [rsi + r8*2], dx
    jmp step_done
reg_add:
    add ax, dx
    pushfq
    pop rdx
    jmp arithmetic_write
reg_sub:
    sub ax, dx
    pushfq
    pop rdx
    jmp arithmetic_write
reg_cmp:
    cmp ax, dx
    pushfq
    pop rdx
    jmp arithmetic_flags
arithmetic_write:
    mov [rsi + r8*2], ax
arithmetic_flags:
    and dx, ARITH_MASK
    and word [v_flags], 0xF72A
    or [v_flags], dx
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

op_push:
    and r9d, 7
    lea rsi, [v_regs]
    mov cx, [rsi + REG_SP*2]
    sub cx, 2
    mov [rsi + REG_SP*2], cx
    ; Original 8086 PUSH SP stores the decremented SP.
    mov ax, [rsi + r9*2]
    lea rdx, [v_memory]
    movzx ecx, cx
    mov [rdx + rcx], al
    inc cx                         ; wrap at 16-bit boundary
    mov [rdx + rcx], ah
    jmp step_done

op_pop:
    and r9d, 7
    lea rsi, [v_regs]
    movzx ecx, word [rsi + REG_SP*2]
    lea rdx, [v_memory]
    mov al, [rdx + rcx]
    inc cx
    mov ah, [rdx + rcx]
    inc cx
    mov [rsi + REG_SP*2], cx
    mov [rsi + r9*2], ax           ; POP SP writes the popped value
    jmp step_done

op_rel8:
    call fetch8
    jc fault_fetch
    movsx eax, al
    cmp r9d, 0xEB
    je branch_taken
    cmp r9d, 0x74
    je branch_z
    cmp r9d, 0x75
    je branch_nz
    cmp r9d, 0x72
    je branch_c
    test word [v_flags], 1
    jz branch_taken                ; JNC
    jmp step_done
branch_z:
    test word [v_flags], 0x40
    jnz branch_taken
    jmp step_done
branch_nz:
    test word [v_flags], 0x40
    jz branch_taken
    jmp step_done
branch_c:
    test word [v_flags], 1
    jz step_done
branch_taken:
    add [v_ip], ax
    jmp step_done

op_hlt:
    mov byte [v_status], HALTED
step_done:
    inc dword [v_count]
step_return:
    ret

fault_opcode:
    mov al, ERR_OPCODE
    jmp set_fault
fault_fetch:
    mov al, ERR_FETCH
    jmp set_fault
fault_modrm:
    mov al, ERR_MODRM
set_fault:
    mov [v_fault], al
    mov byte [v_status], FAULT
    mov ax, [v_last_ip]
    mov [v_ip], ax
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
