; x86asm: two-pass teaching assembler. Runtime: NASM x86-64 + Linux syscalls.
; Guest encoding: 8086 subset; flat origin 0, deterministic instruction lengths.
; No external assembler, libc, or guest-native execution at runtime.
; Internal routines use an explicit small state block, no heap allocation.
bits 64
default rel
global assembler_cli, assemble_buffer

%define SOURCE_MAX 262144
%define CODE_MAX 32768
%define SYMBOL_MAX 1024
%define SYMBOL_SIZE 68
%define O_KIND 0
%define O_WIDTH 4
%define O_CODE 8
%define O_DISP 12
%define O_SIZE 16
%define OP_REG 1
%define OP_MEM 2
%define OP_IMM 3
%define OP_SEG 4

section .rodata
usage_msg: db "Usage: ./build/x86asm input.asm output.bin",10,0
read_msg: db "Error: cannot read source (limit 256 KiB, no NUL bytes).",10,0
write_msg: db "Error: cannot write output file.",10,0
same_msg: db "Error: input and output must be different files.",10,0
ok_msg: db "OK: assembled guest machine code.",10,0
error_prefix: db "Error at line ",0
error_sep: db ": ",0
syntax_msg: db "invalid syntax or operand count",10,0
mnemonic_msg: db "unknown instruction or directive",10,0
operand_msg: db "unsupported operand combination or ambiguous width",10,0
number_msg: db "invalid number or immediate out of range",10,0
address_msg: db "invalid 8086 effective address",10,0
label_msg: db "invalid or duplicate label (or symbol table full)",10,0
undefined_msg: db "undefined label",10,0
branch_msg: db "relative branch out of range",10,0
size_msg: db "output exceeds 32768 bytes or is empty",10,0
pass_msg: db "internal two-pass size mismatch",10,0
kw_byte: db "byte",0
kw_word: db "word",0
kw_short: db "short",0
kw_near: db "near",0
; mask of BX=1, BP=2, SI=4, DI=8 -> r/m encoding. 255 means illegal.
ea_table: db 6,7,6,255,4,0,2,255,5,1,3,255,255,255,255,255

; Lookup records: zero-terminated spelling, one-byte ID; empty name ends table.
reg_table:
    db "ax",0,0,"cx",0,1,"dx",0,2,"bx",0,3
    db "sp",0,4,"bp",0,5,"si",0,6,"di",0,7
    db "al",0,8,"cl",0,9,"dl",0,10,"bl",0,11
    db "ah",0,12,"ch",0,13,"dh",0,14,"bh",0,15
    db 0
seg_table: db "es",0,0,"cs",0,1,"ss",0,2,"ds",0,3,0
mnemonic_table:
    db "mov",0,1
    db "add",0,0x10,"or",0,0x11,"adc",0,0x12,"sbb",0,0x13
    db "and",0,0x14,"sub",0,0x15,"xor",0,0x16,"cmp",0,0x17
    db "test",0,0x18
    db "inc",0,0x20,"dec",0,0x21,"not",0,0x22,"neg",0,0x23
    db "mul",0,0x24,"imul",0,0x25,"div",0,0x26,"idiv",0,0x27
    db "push",0,0x30,"pop",0,0x31,"nop",0,0x32,"hlt",0,0x33,"ret",0,0x34
    db "jmp",0,0x40,"call",0,0x41,"loop",0,0x42
    db "jo",0,0x50,"jno",0,0x51
    db "jb",0,0x52,"jc",0,0x52,"jnae",0,0x52
    db "jae",0,0x53,"jnb",0,0x53,"jnc",0,0x53
    db "je",0,0x54,"jz",0,0x54,"jne",0,0x55,"jnz",0,0x55
    db "jbe",0,0x56,"jna",0,0x56,"ja",0,0x57,"jnbe",0,0x57
    db "js",0,0x58,"jns",0,0x59,"jp",0,0x5a,"jpe",0,0x5a
    db "jnp",0,0x5b,"jpo",0,0x5b,"jl",0,0x5c,"jnge",0,0x5c
    db "jge",0,0x5d,"jnl",0,0x5d,"jle",0,0x5e,"jng",0,0x5e
    db "jg",0,0x5f,"jnle",0,0x5f
    db "bits",0,0x60,"db",0,0x61,"dw",0,0x62,"org",0,0x63
    db "shl",0,0x64,"sal",0,0x64,"shr",0,0x65,"sar",0,0x66
    db "movsb",0,0x70,"movsw",0,0x71,"cmpsb",0,0x72,"cmpsw",0,0x73
    db "stosb",0,0x74,"stosw",0,0x75,"lodsb",0,0x76,"lodsw",0,0x77
    db "scasb",0,0x78,"scasw",0,0x79
    db "cbw",0,0x80,"cwd",0,0x81,"pushf",0,0x82,"popf",0,0x83
    db "cmc",0,0x84,"clc",0,0x85,"stc",0,0x86,"cld",0,0x87,"std",0,0x88
    db "rep",0,0x90,"repe",0,0x90,"repz",0,0x90,"repne",0,0x91,"repnz",0,0x91
    db "int",0,0xB0
    db "es",0,0xA0,"cs",0,0xA1,"ss",0,0xA2,"ds",0,0xA3
    db 0
extra_opcodes: db 0x98,0x99,0x9C,0x9D,0xF5,0xF8,0xF9,0xFC,0xFD
string_opcodes: db 0xA4,0xA5,0xA6,0xA7,0xAA,0xAB,0xAC,0xAD,0xAE,0xAF

section .bss
source: resb SOURCE_MAX+2
code: resb CODE_MAX
symbols: resb SYMBOL_MAX*SYMBOL_SIZE
symbol_count: resd 1
pc: resd 1
first_size: resd 1
pass_no: resd 1
line_no: resd 1
scan: resq 1
line_start: resq 1
out_path: resq 1
input_dev: resq 1
input_ino: resq 1
stat_buf: resb 144             ; Linux x86-64 struct stat
active_op: resq 1
head: resb 64
tok: resb 64
op1: resd 5
op2: resd 5
inst: resd 1
width: resd 1
extension: resd 1
mem_mask: resd 1
mem_value: resd 1
mem_has_value: resd 1
mem_sign: resd 1
branch_width: resd 1
branch_target: resd 1
error_text: resq 1
decimal_buf: resb 16
alignb 8
lib_rsp: resq 1
lib_active: resb 1

section .text
assembler_cli:
    cld
    cmp qword [rsp], 3
    jne fail_usage
    mov rdi, [rsp+16]
    mov rsi, [rsp+24]
    mov [out_path], rsi
    call str_equal
    test eax, eax
    jnz fail_same
    mov eax, 2
    mov rdi, [rsp+16]
    mov esi, 2048               ; O_RDONLY | O_NONBLOCK
    xor edx, edx
    syscall
    test rax, rax
    js fail_read
    mov r12, rax
    mov eax, 5                  ; fstat: save source inode before closing
    mov rdi, r12
    lea rsi, [stat_buf]
    syscall
    test rax, rax
    js fail_read
    mov eax, [stat_buf+24]       ; st_mode (Linux x86-64)
    and eax, 0xF000
    cmp eax, 0x8000             ; regular file only
    jne fail_read
    mov rax, [stat_buf]
    mov [input_dev], rax
    mov rax, [stat_buf+8]
    mov [input_ino], rax
    xor r13d, r13d
read_loop:
    xor eax, eax
    mov rdi, r12
    lea rsi, [source]
    add rsi, r13
    mov edx, SOURCE_MAX+1
    sub edx, r13d
    syscall
    cmp rax, -4
    je read_loop
    test rax, rax
    js fail_read
    jz read_done
    add r13d, eax
    cmp r13d, SOURCE_MAX
    ja fail_read
    jmp read_loop
read_done:
    mov eax, 3
    mov rdi, r12
    syscall
    lea rdi, [source]
    mov ecx, r13d
    xor eax, eax
    ; Empty source is diagnosed later as empty output.
    test ecx, ecx
    jz source_valid
    repne scasb
    je fail_read
source_valid:
    lea rax, [source]
    mov byte [rax+r13], 0
    call assemble_core
    ; Only touch output after both passes have succeeded.
    mov eax, 2
    mov rdi, [out_path]
    mov esi, 2113                ; O_WRONLY | O_CREAT | O_NONBLOCK; do not truncate yet
    mov edx, 420                 ; 0644
    syscall
    test rax, rax
    js fail_write
    mov r12, rax
    mov eax, 5                  ; fstat: also reject hard links / symlinks to input
    mov rdi, r12
    lea rsi, [stat_buf]
    syscall
    test rax, rax
    js fail_write
    mov eax, [stat_buf+24]
    and eax, 0xF000
    cmp eax, 0x8000
    jne fail_write
    mov rax, [stat_buf]
    cmp rax, [input_dev]
    jne truncate_output
    mov rax, [stat_buf+8]
    cmp rax, [input_ino]
    je fail_same
truncate_output:
    mov eax, 77                 ; ftruncate(fd, 0)
    mov rdi, r12
    xor esi, esi
    syscall
    test rax, rax
    js fail_write
    xor r13d, r13d
write_loop:
    mov edx, [pc]
    sub edx, r13d
    jz write_done
    mov eax, 1
    mov rdi, r12
    lea rsi, [code]
    add rsi, r13
    syscall
    cmp rax, -4
    je write_loop
    test rax, rax
    jle fail_write
    add r13d, eax
    jmp write_loop
write_done:
    mov eax, 3
    mov rdi, r12
    syscall
    test rax, rax
    js fail_write
    lea rsi, [ok_msg]
    mov edi, 1
    call print_string
    xor edi, edi
    jmp exit_program

 ; Public in-process API: RDI=source bytes, ESI=length (<=256 KiB).
; Returns EAX=0, RSI=borrowed code pointer, EDX=length on success;
; EAX=1, RSI=diagnostic string, EDX=1-based line (0 for invalid buffer).
; No syscalls in this path. Non-reentrant; code valid until the next call.
; Parser failures unwind to the saved API frame, not the Linux exit path.
assemble_buffer:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov [lib_rsp], rsp
    mov byte [lib_active], 1
    cld
    cmp esi, SOURCE_MAX
    ja lib_invalid
    mov r13d, esi
    mov rsi, rdi
    lea rdi, [source]
    mov ecx, r13d
    rep movsb
    mov byte [rdi], 0
    lea rdi, [source]
    mov ecx, r13d
    xor eax, eax
    test ecx, ecx
    jz lib_valid
    repne scasb
    je lib_invalid
lib_valid:
    call assemble_core
    lea rsi, [code]
    mov edx, [pc]
    xor eax, eax
    jmp lib_return
lib_invalid:
    lea rsi, [read_msg]
    xor edx, edx
    mov eax, 1
    jmp lib_return
lib_failure:
    mov edx, [line_no]
    mov eax, 1
lib_return:
    mov rsp, [lib_rsp]
    mov byte [lib_active], 0
    cld
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; Common two-pass engine, shared by the CLI and in-process IDE.
assemble_core:
    mov dword [symbol_count], 0
    mov dword [pass_no], 1
    call assemble_pass
    mov eax, [pc]
    test eax, eax
    jz fail_size
    mov [first_size], eax
    mov dword [pass_no], 2
    call assemble_pass
    mov eax, [pc]
    cmp eax, [first_size]
    jne fail_pass
    ret

; One pass. Label addresses are fixed in pass 1; same encodings in pass 2.
assemble_pass:
    mov dword [pc], 0
    mov dword [line_no], 1
    lea rax, [source]
    mov [line_start], rax
pass_line:
    mov rax, [line_start]
    cmp byte [rax], 0
    je pass_done
    mov [scan], rax
    call next_token
line_head:
    cmp byte [tok], 0
    je advance_line
    lea rsi, [tok]
    lea rdi, [head]
    mov ecx, 64
    rep movsb
    call next_token
    cmp byte [tok], ':'
    jne line_instruction
    call define_symbol
    call next_token
    jmp line_head
line_instruction:
    lea rsi, [head]
    lea rdi, [mnemonic_table]
    call lookup
    test eax, eax
    js fail_mnemonic
    mov [inst], eax
    call encode_instruction
    cmp byte [tok], 0
    jne fail_syntax
advance_line:
    mov rax, [scan]
advance_char:
    cmp byte [rax], 0
    je pass_done
    cmp byte [rax], 10
    je advance_newline
    inc rax
    jmp advance_char
advance_newline:
    inc rax
    mov [line_start], rax
    inc dword [line_no]
    jmp pass_line
pass_done:
    ret

; Lexer: words (ASCII letters/digits/_), single-character punctuation,
; case-insensitive, LF ends a line, CR/tabs accepted, semicolon comments.
next_token:
    mov rsi, [scan]
lex_skip:
    mov al, [rsi]
    cmp al, 32
    je lex_space
    cmp al, 9
    je lex_space
    cmp al, 13
    je lex_space
    jmp lex_start
lex_space:
    inc rsi
    jmp lex_skip
lex_start:
    lea rdi, [tok]
    cmp al, 0
    je lex_end
    cmp al, 10
    je lex_end
    cmp al, 59
    je lex_end
    cmp al, 39
    je lex_character
    cmp al, ','
    je lex_punct
    cmp al, ':'
    je lex_punct
    cmp al, '['
    je lex_punct
    cmp al, ']'
    je lex_punct
    cmp al, '+'
    je lex_punct
    cmp al, '-'
    je lex_punct
    xor ecx, ecx
lex_word:
    mov al, [rsi]
    cmp al, 'A'
    jb lex_digit
    cmp al, 'Z'
    ja lex_lower
    or al, 32
lex_lower:
    cmp al, 'a'
    jb lex_underscore
    cmp al, 'z'
    jbe lex_append
lex_underscore:
    cmp al, '_'
    je lex_append
lex_digit:
    cmp al, '0'
    jb lex_word_end
    cmp al, '9'
    ja lex_word_end
lex_append:
    cmp ecx, 63
    jae fail_syntax
    mov [rdi+rcx], al
    inc ecx
    inc rsi
    jmp lex_word
lex_word_end:
    test ecx, ecx
    jz fail_syntax
    add rdi, rcx
    jmp lex_end
; Exactly one printable ASCII character in single quotes, case preserved.
lex_character:
    mov al, [rsi+1]
    cmp al, 32
    jb fail_syntax
    cmp al, 126
    ja fail_syntax
    cmp al, 39
    je fail_syntax
    cmp byte [rsi+2], 39
    jne fail_syntax
    mov byte [rdi], 39
    mov [rdi+1], al
    mov byte [rdi+2], 39
    add rdi, 3
    add rsi, 3
    jmp lex_end
lex_punct:
    mov [rdi], al
    inc rdi
    inc rsi
lex_end:
    mov byte [rdi], 0
    mov [scan], rsi
    ret

; strcmp: RDI and RSI point to NUL strings. EAX=1 if equal, else 0.
str_equal:
    mov al, [rdi]
    cmp al, [rsi]
    jne str_different
    test al, al
    jz str_same
    inc rdi
    inc rsi
    jmp str_equal
str_same:
    mov eax, 1
    ret
str_different:
    xor eax, eax
    ret

; Lookup variable-length table at RDI, search string at RSI. EAX=id or -1.
lookup:
    mov r8, rdi
    mov r9, rsi
lookup_next:
    cmp byte [r8], 0
    je lookup_none
    mov rdi, r8
    mov rsi, r9
    call str_equal
    mov edx, eax
lookup_skip:
    cmp byte [r8], 0
    je lookup_id
    inc r8
    jmp lookup_skip
lookup_id:
    inc r8
    test edx, edx
    jnz lookup_found
    inc r8
    jmp lookup_next
lookup_found:
    movzx eax, byte [r8]
    ret
lookup_none:
    mov eax, -1
    ret

; Labels: global, case-insensitive, 1..63 ASCII alnum/underscore,
; must start with a letter or underscore. Names are stored with offsets.
validate_name:
    mov al, [rsi]
    cmp al, '_'
    je name_good
    cmp al, 'a'
    jb name_bad
    cmp al, 'z'
    ja name_bad
name_good:
    mov eax, 1
    ret
name_bad:
    xor eax, eax
    ret
find_symbol:
    mov r10, rsi
    lea r8, [symbols]
    mov r9d, [symbol_count]
find_next:
    test r9d, r9d
    jz lookup_none
    mov rdi, r8
    mov rsi, r10
    call str_equal
    test eax, eax
    jnz symbol_found
    add r8, SYMBOL_SIZE
    dec r9d
    jmp find_next
symbol_found:
    mov eax, [r8+64]
    ret
define_symbol:
    lea rsi, [head]
    call validate_name
    test eax, eax
    jz fail_label
    cmp dword [pass_no], 2
    je symbol_verify
    lea rsi, [head]
    call find_symbol
    test eax, eax
    jns fail_label
    mov eax, [symbol_count]
    cmp eax, SYMBOL_MAX
    jae fail_label
    imul eax, SYMBOL_SIZE
    lea rdi, [symbols]
    add rdi, rax
    lea rsi, [head]
    mov ecx, 64
    rep movsb
    mov eax, [pc]
    mov [rdi], eax
    inc dword [symbol_count]
    ret
symbol_verify:
    lea rsi, [head]
    call find_symbol
    cmp eax, [pc]
    jne fail_pass
    ret

; Parse unsigned token: decimal, 0x hexadecimal, or hexadecimal ending in h
; (suffix spelling must start with a digit). EAX=0..65535 or -1.
parse_number:
    lea rsi, [tok]
    mov al, [rsi]
    cmp al, 39
    je number_character
    cmp al, '0'
    jb number_bad
    cmp al, '9'
    ja number_bad
    mov rdi, rsi
number_length:
    cmp byte [rdi], 0
    je number_base
    inc rdi
    jmp number_length
number_base:
    mov r8d, 10
    cmp byte [rsi], '0'
    jne number_suffix
    cmp byte [rsi+1], 'x'
    jne number_suffix
    add rsi, 2
    mov r8d, 16
    jmp number_begin
number_suffix:
    cmp byte [rdi-1], 'h'
    jne number_begin
    dec rdi
    mov r8d, 16
number_begin:
    cmp rsi, rdi
    jae number_bad
    xor eax, eax
number_loop:
    movzx edx, byte [rsi]
    cmp dl, '0'
    jb number_bad
    cmp dl, '9'
    jbe number_digit
    cmp dl, 'a'
    jb number_bad
    cmp dl, 'f'
    ja number_bad
    sub edx, 'a'-10
    jmp number_accum
number_digit:
    sub edx, '0'
number_accum:
    cmp edx, r8d
    jae number_bad
    imul eax, r8d
    add eax, edx
    cmp eax, 65535
    ja number_bad
    inc rsi
    cmp rsi, rdi
    jb number_loop
    ret
number_character:
    movzx eax, byte [rsi+1]
    ret
number_bad:
    mov eax, -1
    ret

; Parse optional sign + numeric token; consume it. Returns signed EAX.
parse_signed:
    push rbx
    mov ebx, 1
    cmp byte [tok], '-'
    jne signed_plus
    mov ebx, -1
    call next_token
    jmp signed_value
signed_plus:
    cmp byte [tok], '+'
    jne signed_value
    call next_token
signed_value:
    call parse_number
    test eax, eax
    js fail_number
    imul ebx, eax
    call next_token
    mov eax, ebx
    pop rbx
    ret

; Operand descriptor: kind, width (0 unknown/1 byte/2 word), code,
; displacement, displacement length. Immediate value is stored in O_DISP.
parse_operand:
    mov [active_op], rdi
    xor eax, eax
    mov ecx, 5
    rep stosd
    lea rdi, [tok]
    lea rsi, [kw_byte]
    call str_equal
    test eax, eax
    jnz operand_byte
    lea rdi, [tok]
    lea rsi, [kw_word]
    call str_equal
    test eax, eax
    jnz operand_word
    jmp operand_type
operand_byte:
    mov rdi, [active_op]
    mov dword [rdi+O_WIDTH], 1
    call next_token
    jmp operand_type
operand_word:
    mov rdi, [active_op]
    mov dword [rdi+O_WIDTH], 2
    call next_token
operand_type:
    cmp byte [tok], '['
    je parse_memory
    mov rdi, [active_op]
    cmp dword [rdi+O_WIDTH], 0
    jne fail_operand              ; byte/word qualifiers only on memory
    lea rdi, [reg_table]
    lea rsi, [tok]
    call lookup
    test eax, eax
    js operand_segment
    mov rdi, [active_op]
    mov dword [rdi+O_KIND], OP_REG
    mov edx, 2
    cmp eax, 8
    jb operand_reg_width
    dec edx
operand_reg_width:
    and eax, 7
    mov [rdi+O_CODE], eax
    mov [rdi+O_WIDTH], edx
    call next_token
    ret
operand_segment:
    lea rdi, [seg_table]
    lea rsi, [tok]
    call lookup
    test eax, eax
    js operand_immediate
    mov rdi, [active_op]
    mov dword [rdi+O_KIND], OP_SEG
    mov dword [rdi+O_WIDTH], 2
    mov [rdi+O_CODE], eax
    call next_token
    ret
operand_immediate:
    call parse_signed
    mov rdi, [active_op]
    mov dword [rdi+O_KIND], OP_IMM
    mov [rdi+O_DISP], eax
    ret

; Parse 8086 effective addresses: BX/BP + SI/DI, single base/index,
; or direct numeric offset, plus one optional signed numeric displacement.
parse_memory:
    mov rdi, [active_op]
    mov dword [rdi+O_KIND], OP_MEM
    mov dword [mem_mask], 0
    mov dword [mem_value], 0
    mov dword [mem_has_value], 0
    mov dword [mem_sign], 1
    call next_token
    ; NASM-compatible [es:bx+si] / [ss:1234h]. Prefix precedes opcode.
    lea rdi, [seg_table]
    lea rsi, [tok]
    call lookup
    test eax, eax
    js memory_first_term
    shl eax, 3
    add eax, 0x26
    call emit8
    call next_token
    cmp byte [tok], ':'
    jne fail_address
    call next_token
memory_first_term:
    cmp byte [tok], '-'
    je memory_minus
    cmp byte [tok], '+'
    je memory_plus
    jmp memory_term
memory_minus:
    mov dword [mem_sign], -1
    call next_token
    jmp memory_term
memory_plus:
    mov dword [mem_sign], 1
    call next_token
memory_term:
    lea rdi, [reg_table]
    lea rsi, [tok]
    call lookup
    test eax, eax
    js memory_number
    cmp dword [mem_sign], 1
    jne fail_address
    cmp eax, 3
    je memory_bx
    cmp eax, 5
    je memory_bp
    cmp eax, 6
    je memory_si
    cmp eax, 7
    je memory_di
    jmp fail_address
memory_bx:
    mov eax, 1
    jmp memory_register
memory_bp:
    mov eax, 2
    jmp memory_register
memory_si:
    mov eax, 4
    jmp memory_register
memory_di:
    mov eax, 8
memory_register:
    test [mem_mask], eax
    jnz fail_address
    or [mem_mask], eax
    call next_token
    jmp memory_separator
memory_number:
    cmp dword [mem_has_value], 0
    jne fail_address
    call parse_number
    test eax, eax
    js fail_address
    imul eax, [mem_sign]
    cmp eax, -32768
    jl fail_address
    mov [mem_value], eax
    mov dword [mem_has_value], 1
    call next_token
memory_separator:
    cmp byte [tok], '+'
    je memory_plus
    cmp byte [tok], '-'
    je memory_minus
    cmp byte [tok], ']'
    jne fail_address
    mov eax, [mem_mask]
    lea rsi, [ea_table]
    movzx eax, byte [rsi+rax]
    cmp eax, 255
    je fail_address
    mov rdi, [active_op]
    mov edx, [mem_value]
    mov [rdi+O_DISP], edx
    cmp dword [mem_mask], 0
    je memory_direct
    cmp dword [mem_has_value], 0
    jne memory_displaced
    cmp eax, 6                   ; BP alone cannot use mod=00, r/m=110
    je memory_disp8
    jmp memory_finish
memory_direct:
    cmp dword [mem_has_value], 1
    jne fail_address
    mov dword [rdi+O_SIZE], 2
    jmp memory_finish
memory_displaced:
    cmp edx, -128
    jl memory_disp16
    cmp edx, 127
    jg memory_disp16
memory_disp8:
    or eax, 0x40
    mov dword [rdi+O_SIZE], 1
    jmp memory_finish
memory_disp16:
    or eax, 0x80
    mov dword [rdi+O_SIZE], 2
memory_finish:
    mov [rdi+O_CODE], eax
    call next_token
    ret

parse_two:
    lea rdi, [op1]
    call parse_operand
    cmp byte [tok], ','
    jne fail_syntax
    call next_token
    lea rdi, [op2]
    call parse_operand
    cmp byte [tok], 0
    jne fail_syntax
    cmp dword [op1+O_KIND], OP_IMM
    je fail_operand
    cmp dword [inst], 1
    je two_no_seg_check
    cmp dword [op1+O_KIND], OP_SEG
    je fail_operand
    cmp dword [op2+O_KIND], OP_SEG
    je fail_operand
two_no_seg_check:
    cmp dword [op1+O_KIND], OP_MEM
    jne resolve_width
    cmp dword [op2+O_KIND], OP_MEM
    je fail_operand
resolve_width:
    mov eax, [op1+O_WIDTH]
    mov edx, [op2+O_WIDTH]
    test eax, eax
    jnz width_first
    mov eax, edx
width_first:
    test eax, eax
    jz fail_operand
    test edx, edx
    jz width_done
    cmp eax, edx
    jne fail_operand
width_done:
    mov [width], eax
    ret
parse_one:
    lea rdi, [op1]
    call parse_operand
    cmp byte [tok], 0
    jne fail_syntax
    cmp dword [op1+O_KIND], OP_IMM
    je fail_operand
    cmp dword [op1+O_KIND], OP_SEG
    jne one_width
    cmp dword [inst], 0x30
    jb fail_operand
    cmp dword [inst], 0x31
    ja fail_operand
one_width:
    mov eax, [op1+O_WIDTH]
    test eax, eax
    jz fail_operand
    mov [width], eax
    ret

; Emission primitives. All bounds checked in BOTH passes.
; emit8/16 preserve EAX, RDI, RSI; clobber RDX, R11, flags.
emit8:
    mov edx, [pc]
    cmp edx, CODE_MAX
    jae fail_size
    lea r11, [code]
    mov [r11+rdx], al
    inc dword [pc]
    ret
emit16:
    call emit8
    push rax
    shr eax, 8
    call emit8
    pop rax
    ret
; EAX=extension/register, RDI=operand descriptor. Emit ModR/M and displacement.
emit_rm:
    shl eax, 3
    or eax, [rdi+O_CODE]
    cmp dword [rdi+O_KIND], OP_REG
    jne rm_memory
    or eax, 0xC0
    jmp emit8
rm_memory:
    call emit8
    mov eax, [rdi+O_DISP]
    cmp dword [rdi+O_SIZE], 1
    je emit8
    cmp dword [rdi+O_SIZE], 2
    je emit16
    ret
; EAX=immediate, width from state; accept signed negative or unsigned positive.
emit_immediate:
    cmp dword [width], 1
    jne immediate_word
    cmp eax, -128
    jl fail_number
    cmp eax, 255
    jg fail_number
    jmp emit8
immediate_word:
    cmp eax, -32768
    jl fail_number
    cmp eax, 65535
    jg fail_number
    jmp emit16

; Dispatch by mnemonic family. Encodings deliberately avoid relaxation.
encode_instruction:
    mov eax, [inst]
    cmp eax, 0xB0
    je encode_int
    cmp eax, 0x70
    jae encode_extra
    cmp eax, 0x64
    jae encode_shift
    cmp eax, 1
    je encode_mov
    cmp eax, 0x18
    jbe encode_alu
    cmp eax, 0x27
    jbe encode_unary
    cmp eax, 0x31
    jbe encode_stack
    cmp eax, 0x34
    jbe encode_simple
    cmp eax, 0x5f
    jbe encode_branch
    jmp encode_directive
encode_int:
    call parse_signed
    cmp eax, 255
    ja fail_number
    push rax
    mov eax, 0xCD
    call emit8
    pop rax
    jmp emit8
encode_mov:
    call parse_two
    cmp dword [op1+O_KIND], OP_SEG
    je encode_mov_to_seg
    cmp dword [op2+O_KIND], OP_SEG
    je encode_mov_from_seg
    cmp dword [op2+O_KIND], OP_IMM
    je mov_immediate
    mov dword [extension], 0x88
    jmp encode_binary_rm
encode_mov_to_seg:
    cmp dword [op1+O_CODE], 1
    je fail_operand
    cmp dword [op2+O_KIND], OP_REG
    je seg_to_rm
    cmp dword [op2+O_KIND], OP_MEM
    jne fail_operand
seg_to_rm:
    mov eax, 0x8E
    call emit8
    mov eax, [op1+O_CODE]
    lea rdi, [op2]
    jmp emit_rm
encode_mov_from_seg:
    mov eax, 0x8C
    call emit8
    mov eax, [op2+O_CODE]
    lea rdi, [op1]
    jmp emit_rm
mov_immediate:
    cmp dword [op1+O_KIND], OP_REG
    jne mov_memory_immediate
    mov eax, 0xB0
    cmp dword [width], 1
    je mov_immediate_reg
    add eax, 8
mov_immediate_reg:
    add eax, [op1+O_CODE]
    call emit8
    jmp binary_immediate_value
mov_memory_immediate:
    mov eax, 0xC6
    call emit_width_opcode
    xor eax, eax
    lea rdi, [op1]
    call emit_rm
    jmp binary_immediate_value
encode_alu:
    call parse_two
    mov eax, [inst]
    cmp eax, 0x18
    je encode_test
    sub eax, 0x10
    cmp dword [op2+O_KIND], OP_IMM
    je alu_immediate
    shl eax, 3
    mov [extension], eax
    jmp encode_binary_rm
alu_immediate:
    mov [extension], eax
    mov eax, 0x80
    call emit_width_opcode
    mov eax, [extension]
    lea rdi, [op1]
    call emit_rm
    jmp binary_immediate_value
encode_test:
    cmp dword [op2+O_KIND], OP_IMM
    je test_immediate
    mov eax, 0x84
    call emit_width_opcode
    cmp dword [op2+O_KIND], OP_REG
    je binary_rm_destination
    ; TEST is commutative, r/m source can be placed in ModR/M r/m field.
    jmp binary_rm_source
test_immediate:
    mov eax, 0xF6
    call emit_width_opcode
    xor eax, eax
    lea rdi, [op1]
    call emit_rm
binary_immediate_value:
    mov eax, [op2+O_DISP]
    jmp emit_immediate
encode_binary_rm:
    mov eax, [extension]
    cmp dword [op2+O_KIND], OP_REG
    je binary_dest_opcode
    add eax, 2
    call emit_width_opcode
    jmp binary_rm_source
binary_dest_opcode:
    call emit_width_opcode
binary_rm_destination:
    mov eax, [op2+O_CODE]
    lea rdi, [op1]
    jmp emit_rm
binary_rm_source:
    mov eax, [op1+O_CODE]
    lea rdi, [op2]
    jmp emit_rm
emit_width_opcode:
    cmp dword [width], 1
    je emit8
    inc eax
    jmp emit8
encode_unary:
    call parse_one
    mov eax, [inst]
    sub eax, 0x20
    mov [extension], eax
    cmp eax, 1
    ja unary_group3
    cmp dword [op1+O_KIND], OP_REG
    jne unary_group45
    cmp dword [width], 2
    jne unary_group45
    shl eax, 3
    add eax, 0x40
    add eax, [op1+O_CODE]
    jmp emit8
unary_group45:
    mov eax, 0xFE
    jmp unary_emit
unary_group3:
    mov eax, 0xF6
unary_emit:
    call emit_width_opcode
    mov eax, [extension]
    lea rdi, [op1]
    jmp emit_rm
encode_stack:
    call parse_one
    cmp dword [op1+O_KIND], OP_SEG
    je encode_seg_stack
    cmp dword [op1+O_KIND], OP_REG
    jne fail_operand
    cmp dword [width], 2
    jne fail_operand
    mov eax, [inst]
    sub eax, 0x30
    shl eax, 3
    add eax, 0x50
    add eax, [op1+O_CODE]
    jmp emit8
encode_seg_stack:
    mov eax, [op1+O_CODE]
    cmp dword [inst], 0x31
    jne seg_stack_push
    cmp eax, 1
    je fail_operand
    shl eax, 3
    add eax, 7
    jmp emit8
seg_stack_push:
    shl eax, 3
    add eax, 6
    jmp emit8

; Shift destination must have a known width; count only 1 or CL (8086).
encode_shift:
    lea rdi, [op1]
    call parse_operand
    cmp dword [op1+O_KIND], OP_REG
    je shift_width
    cmp dword [op1+O_KIND], OP_MEM
    jne fail_operand
shift_width:
    mov eax, [op1+O_WIDTH]
    test eax, eax
    jz fail_operand
    mov [width], eax
    cmp byte [tok], ','
    jne fail_syntax
    call next_token
    lea rdi, [op2]
    call parse_operand
    cmp byte [tok], 0
    jne fail_syntax
    mov eax, 0xD0
    cmp dword [op2+O_KIND], OP_IMM
    jne shift_cl
    cmp dword [op2+O_DISP], 1
    jne fail_operand
    jmp shift_emit
shift_cl:
    cmp dword [op2+O_KIND], OP_REG
    jne fail_operand
    cmp dword [op2+O_WIDTH], 1
    jne fail_operand
    cmp dword [op2+O_CODE], 1
    jne fail_operand
    mov eax, 0xD2
shift_emit:
    call emit_width_opcode
    mov eax, [inst]
    sub eax, 0x60
    cmp eax, 6
    jne shift_extension
    inc eax
shift_extension:
    lea rdi, [op1]
    jmp emit_rm

encode_extra:
    cmp eax, 0xA0
    jae encode_implicit_segment
    cmp eax, 0x90
    jae encode_repeat
    cmp byte [tok], 0
    jne fail_syntax
    cmp eax, 0x79
    jbe extra_string
    sub eax, 0x80
    cmp eax, 8
    ja fail_mnemonic
    lea rdx, [extra_opcodes]
    movzx eax, byte [rdx+rax]
    jmp emit8
extra_string:
    sub eax, 0x70
    lea rdx, [string_opcodes]
    movzx eax, byte [rdx+rax]
    jmp emit8
; Segment override on implicit string source: e.g. ES REP MOVSB.
encode_implicit_segment:
    cmp eax, 0xA3
    ja fail_mnemonic
    sub eax, 0xA0
    shl eax, 3
    add eax, 0x26
    call emit8
    lea rdi, [mnemonic_table]
    lea rsi, [tok]
    call lookup
    cmp eax, 0x90
    je implicit_seg_ready
    cmp eax, 0x91
    je implicit_seg_ready
    cmp eax, 0x70
    jb fail_operand
    cmp eax, 0x79
    ja fail_operand
implicit_seg_ready:
    mov [inst], eax
    call next_token
    mov eax, [inst]
    jmp encode_extra
encode_repeat:
    cmp eax, 0x91
    ja fail_mnemonic
    mov eax, 0xF3
    cmp dword [inst], 0x90
    je repeat_emit
    dec eax
repeat_emit:
    call emit8
    lea rdi, [mnemonic_table]
    lea rsi, [tok]
    call lookup
    cmp eax, 0x70
    jb fail_operand
    cmp eax, 0x79
    ja fail_operand
    mov [inst], eax
    call next_token
    cmp byte [tok], 0
    jne fail_syntax
    mov eax, [inst]
    jmp extra_string

encode_simple:
    cmp byte [tok], 0
    jne fail_syntax
    mov eax, [inst]
    cmp eax, 0x32
    je simple_nop
    cmp eax, 0x33
    je simple_hlt
    mov eax, 0xC3
    jmp emit8
simple_nop:
    mov eax, 0x90
    jmp emit8
simple_hlt:
    mov eax, 0xF4
    jmp emit8

; Branch target is absolute guest offset or label. JMP defaults to near.
; Fixed rel8 for Jcc/LOOP and fixed rel16 for CALL/near JMP.
encode_branch:
    mov eax, [inst]
    mov dword [branch_width], 1
    cmp eax, 0x41
    ja branch_qualifier
    mov dword [branch_width], 2
branch_qualifier:
    lea rdi, [tok]
    lea rsi, [kw_short]
    call str_equal
    test eax, eax
    jnz branch_short
    lea rdi, [tok]
    lea rsi, [kw_near]
    call str_equal
    test eax, eax
    jnz branch_near
    jmp branch_parse
branch_short:
    cmp dword [inst], 0x41
    je fail_operand
    mov dword [branch_width], 1
    call next_token
    jmp branch_parse
branch_near:
    cmp dword [inst], 0x41
    ja fail_operand
    mov dword [branch_width], 2
    call next_token
branch_parse:
    call parse_number
    test eax, eax
    jns branch_store
    lea rsi, [tok]
    call validate_name
    test eax, eax
    jz fail_operand
    cmp dword [pass_no], 1
    je branch_placeholder
    lea rsi, [tok]
    call find_symbol
    test eax, eax
    js fail_undefined
    jmp branch_store
branch_placeholder:
    xor eax, eax
branch_store:
    mov [branch_target], eax
    call next_token
    cmp byte [tok], 0
    jne fail_syntax
    mov eax, [inst]
    cmp eax, 0x40
    je branch_jump
    cmp eax, 0x41
    je branch_call
    cmp eax, 0x42
    je branch_loop
    add eax, 0x20                ; 50..5F -> 70..7F
    jmp branch_opcode
branch_jump:
    mov eax, 0xE9
    cmp dword [branch_width], 2
    je branch_opcode
    mov eax, 0xEB
    jmp branch_opcode
branch_call:
    mov eax, 0xE8
    jmp branch_opcode
branch_loop:
    mov eax, 0xE2
branch_opcode:
    call emit8
    xor eax, eax
    cmp dword [pass_no], 1
    je branch_emit
    mov eax, [branch_target]
    sub eax, [pc]
    sub eax, [branch_width]      ; relative to following instruction
    cmp dword [branch_width], 1
    jne branch_word_range
    cmp eax, -128
    jl fail_branch
    cmp eax, 127
    jg fail_branch
    jmp branch_emit
branch_word_range:
    cmp eax, -32768
    jl fail_branch
    cmp eax, 32767
    jg fail_branch
branch_emit:
    cmp dword [branch_width], 1
    je emit8
    jmp emit16

; Directives: BITS 16, ORG 0 (only before any bytes), DB/DW numeric lists.
encode_directive:
    cmp eax, 0x60
    je directive_bits
    cmp eax, 0x63
    je directive_org
    sub eax, 0x60
    mov [width], eax
    jmp directive_values
directive_bits:
    call parse_signed
    cmp eax, 16
    jne fail_operand
    ret
directive_org:
    cmp dword [pc], 0
    jne fail_operand
    call parse_signed
    test eax, eax
    jnz fail_operand
    ret
directive_values:
    call parse_signed
    call emit_immediate
    cmp byte [tok], ','
    jne directive_done
    call next_token
    jmp directive_values
directive_done:
    ret

; Diagnostics exit nonzero, never open output for syntax errors.
fail_syntax:
    lea rsi, [syntax_msg]
    jmp fail_line
fail_mnemonic:
    lea rsi, [mnemonic_msg]
    jmp fail_line
fail_operand:
    lea rsi, [operand_msg]
    jmp fail_line
fail_number:
    lea rsi, [number_msg]
    jmp fail_line
fail_address:
    lea rsi, [address_msg]
    jmp fail_line
fail_label:
    lea rsi, [label_msg]
    jmp fail_line
fail_undefined:
    lea rsi, [undefined_msg]
    jmp fail_line
fail_branch:
    lea rsi, [branch_msg]
    jmp fail_line
fail_size:
    lea rsi, [size_msg]
    jmp fail_line
fail_pass:
    lea rsi, [pass_msg]
    jmp fail_line
fail_line:
    cmp byte [lib_active], 0
    jne lib_failure
    mov [error_text], rsi
    lea rsi, [error_prefix]
    mov edi, 2
    call print_string
    mov eax, [line_no]
    lea rsi, [decimal_buf+16]
    mov ecx, 10
    xor r8d, r8d
line_decimal:
    xor edx, edx
    div ecx
    add dl, '0'
    dec rsi
    mov [rsi], dl
    inc r8d
    test eax, eax
    jnz line_decimal
    mov edx, r8d
    mov edi, 2
    mov eax, 1
    syscall
    lea rsi, [error_sep]
    mov edi, 2
    call print_string
    mov rsi, [error_text]
    jmp fail_message
fail_usage:
    lea rsi, [usage_msg]
    jmp fail_message
fail_read:
    lea rsi, [read_msg]
    jmp fail_message
fail_write:
    lea rsi, [write_msg]
    jmp fail_message
fail_same:
    lea rsi, [same_msg]
fail_message:
    mov edi, 2
    call print_string
    mov edi, 1
exit_program:
    mov eax, 60
    syscall
print_string:
    xor edx, edx
print_length:
    cmp byte [rsi+rdx], 0
    je print_write
    inc rdx
    jmp print_length
print_write:
    mov eax, 1
    syscall
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
