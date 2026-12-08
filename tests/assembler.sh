#!/bin/sh
# The new assembler itself is pure assembly. Shell is only the test harness.
set -eu
cd "$(dirname "$0")/.."
asm=./build/x86asm
cpu=./build/x86studio
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
count=0
pass() { count=$((count+1)); }
fail() { printf 'FAIL [assembler: %s]\n' "$*" >&2; exit 1; }
expect() {
    printf '%s\n' "$output" | grep -F -- "$1" >/dev/null || fail "$name: expected $1; got $output"
}
assemble() { "$asm" "$tmp/input.asm" "$tmp/output.bin" >/dev/null; }
hex_is() {
    actual=$(od -An -v -tx1 "$tmp/output.bin" | tr -d ' \n')
    [ "$actual" = "$1" ] || fail "$name: expected $1, got $actual"
    pass
}
reject() {
    # An invalid source must not truncate or replace an existing output file.
    printf 'keep-me' > "$tmp/output.bin"
    if output=$("$asm" "$tmp/input.asm" "$tmp/output.bin" 2>&1); then
        fail "$name: invalid source accepted"
    fi
    expect "$1"
    [ "$(cat "$tmp/output.bin")" = 'keep-me' ] || fail "$name: previous output destroyed"
    pass
}

name='register and little-endian encoding'
cat > "$tmp/input.asm" <<'SRC'
BITS 16
MOV AX, 5
mov bx, 0003h
ADD ax, bx
hlt
SRC
assemble
hex_is 'b80500bb030001d8f4'

name='CRLF, comments, tabs, case, final line without newline'
printf 'bits 16\r\n\tMOV AL,0x10 ; comment\r\nHLT' > "$tmp/input.asm"
assemble
hex_is 'b010f4'

name='all register encodings and aliases'
cat > "$tmp/input.asm" <<'SRC'
mov ax,1
mov cx,2
mov dx,3
mov bx,4
mov sp,5
mov bp,6
mov si,7
mov di,8
mov al,9
mov cl,10
mov dl,11
mov bl,12
mov ah,13
mov ch,14
mov dh,15
mov bh,16
hlt
SRC
assemble
hex_is 'b80100b90200ba0300bb0400bc0500bd0600be0700bf0800b009b10ab20bb30cb40db50eb60fb710f4'

name='effective address ModR/M forms'
cat > "$tmp/input.asm" <<'SRC'
mov [bx+si],ax
mov [di+bx],ax
mov [bp+si],ax
mov [di+bp],ax
mov [si],ax
mov [di],ax
mov [bp],ax
mov [bx],ax
mov ax,[0x1234]
mov al,[bx+si-2]
mov al,[bx+si+256]
mov word [0x2000],0x1234
mov byte [bp+di-2],0xAB
hlt
SRC
assemble
hex_is '89008901890289038904890589460089078b0634128a40fe8a800001c70600203412c643feabf4'

name='immediate ALU, TEST, unary and stack encodings'
cat > "$tmp/input.asm" <<'SRC'
add ax,1
or al,2
adc bx,3
sbb bl,4
and cx,5
sub cl,6
xor dx,7
cmp dl,8
test ah,9
test ax,bx
test ax,[si]
inc ax
dec ah
not word [bp]
neg al
mul bx
div bl
push si
pop di
nop
ret
hlt
SRC
assemble
hex_is '81c0010080c80281d3030080db0481e1050080e90681f2070080fa08f6c40985d8850440feccf75600f6d8f7e3f6f3565f90c3f4'

name='all 16 condition opcodes and aliases'
cat > "$tmp/input.asm" <<'SRC'
jo 2
jno 4
jc 6
jnc 8
jz 10
jnz 12
jbe 14
ja 16
js 18
jns 20
jpe 22
jpo 24
jl 26
jge 28
jle 30
jg 32
hlt
SRC
assemble
hex_is '70007100720073007400750076007700780079007a007b007c007d007e007f00f4'

name='two-pass forward and backward branch fixups'
cat > "$tmp/input.asm" <<'SRC'
org 0
start: jmp short later
again: inc ax
call fn
jmp near end
later: jmp short again
fn: ret
end: hlt
SRC
assemble
# 0000 EB 07 -> 0009; 0003 E8 05 00 -> 000B;
# 0006 E9 03 00 -> 000C; 0009 EB F7 -> 0002.
hex_is 'eb0740e80500e90300ebf7c3f4'

name='numeric syntax and DB/DW'
cat > "$tmp/input.asm" <<'SRC'
org 0
mov ax, -32768
mov al, -128
hlt
db 0,255,-1,0ffh
dw 0x1234,65535,-1
SRC
assemble
hex_is 'b80080b080f400ffffff3412ffffffff'

name='sum via self-generated machine code'
output=$(printf 'r\nq\n' | "$cpu" build/self/sum.bin)
expect 'STATUS=HALTED'; expect 'AX=000F  CX=0000  DX=0000  BX=000F'; pass
name='flags via self-generated machine code'
output=$(printf 'r\nq\n' | "$cpu" build/self/flags.bin)
expect 'STATUS=HALTED'; expect 'FLAGS=0057'; pass
name='branch via self-generated machine code'
output=$(printf 'r\nq\n' | "$cpu" build/self/branch.bin)
expect 'STATUS=HALTED'; expect 'AX=0000  CX=0000  DX=0007  BX=0003'; pass
name='memory via self-generated machine code'
output=$(printf 'r\nm\n2000\nm\n2010\nq\n' | "$cpu" build/self/memory.bin)
expect 'STATUS=HALTED'; expect 'AX=001E'; expect 'SP=FFFE'; expect 'MEM[2000]: 01  00  02  00  03  00  04  00  05  00'; expect 'MEM[2010]: 1E  00'; pass
name='muldiv via self-generated machine code'
output=$(printf 'r\nq\n' | "$cpu" build/self/muldiv.bin)
expect 'STATUS=HALTED'; expect 'AX=010F'; expect 'AL=0F  AH=01'; pass
name='factorial via self-generated machine code'
output=$(printf 'r\nm\n2100\nq\n' | "$cpu" build/self/factorial.bin)
expect 'STATUS=HALTED'; expect 'AX=0078  CX=0000  DX=0000  BX=2100'; expect 'SP=FFFE'; expect 'MEM[2100]: 78  00'; pass

name='error line and unknown mnemonic'
printf 'bits 16\n; comment\nmov ax,1\nxyz ax\n' > "$tmp/input.asm"
reject 'Error at line 4: unknown instruction or directive'
name='duplicate case-insensitive label'
printf 'Start: nop\nstart: hlt\n' > "$tmp/input.asm"
reject 'Error at line 2: invalid or duplicate label'
name='undefined forward label'
printf 'jmp nowhere\nhlt\n' > "$tmp/input.asm"
reject 'Error at line 1: undefined label'
name='byte immediate overflow'
printf 'mov al,256\n' > "$tmp/input.asm"
reject 'invalid number or immediate out of range'
name='word negative overflow'
printf 'mov ax,-32769\n' > "$tmp/input.asm"
reject 'invalid number or immediate out of range'
name='invalid decimal/hex'
printf 'mov ax,0xGG\n' > "$tmp/input.asm"
reject 'invalid number or immediate out of range'
name='mixed register widths'
printf 'mov al,bx\n' > "$tmp/input.asm"
reject 'unsupported operand combination'
name='ambiguous memory immediate'
printf 'mov [0x2000],1\n' > "$tmp/input.asm"
reject 'ambiguous width'
name='memory to memory'
printf 'mov word [bx],word [si]\n' > "$tmp/input.asm"
reject 'unsupported operand combination'
name='invalid effective address'
printf 'mov ax,[bx+bp]\n' > "$tmp/input.asm"
reject 'invalid 8086 effective address'
name='invalid register for address'
printf 'mov ax,[sp]\n' > "$tmp/input.asm"
reject 'invalid 8086 effective address'
name='missing comma'
printf 'mov ax 3\n' > "$tmp/input.asm"
reject 'invalid syntax or operand count'
name='trailing token'
printf 'hlt extra\n' > "$tmp/input.asm"
reject 'invalid syntax or operand count'
name='unsupported guest mode'
printf 'bits 32\nhlt\n' > "$tmp/input.asm"
reject 'unsupported operand combination'
name='short branch range'
{ printf 'jmp short faraway\n'; awk 'BEGIN { for (i=0;i<128;i++) print "nop" }'; printf 'faraway: hlt\n'; } > "$tmp/input.asm"
reject 'Error at line 1: relative branch out of range'
name='empty output'
printf '; only a comment\n' > "$tmp/input.asm"
reject 'output exceeds 32768 bytes or is empty'
name='code size exact limit'
awk 'BEGIN { for (i=0;i<32768;i++) print "nop" }' > "$tmp/input.asm"
assemble
[ "$(wc -c < "$tmp/output.bin")" -eq 32768 ] || fail "$name"
pass
name='code size overflow'
printf 'hlt\n' >> "$tmp/input.asm"
reject 'output exceeds 32768 bytes or is empty'
name='symbol table overflow'
awk 'BEGIN { for(i=0;i<1025;i++) print "l" i ":"; print "hlt" }' > "$tmp/input.asm"
reject 'symbol table full'
name='NUL rejected'
printf 'hlt\000nop\n' > "$tmp/input.asm"
reject 'cannot read source'
name='source size limit'
# 262145 bytes, one more than the source limit.
dd if=/dev/zero of="$tmp/input.asm" bs=262145 count=1 2>/dev/null
reject 'cannot read source'
name='token size limit'
awk 'BEGIN { for(i=0;i<64;i++) printf "a"; print ": hlt" }' > "$tmp/input.asm"
reject 'invalid syntax or operand count'
name='source output alias protection'
printf 'hlt\n' > "$tmp/input.asm"
rm -f "$tmp/output.bin"
ln -s "$tmp/input.asm" "$tmp/output.bin"
if output=$("$asm" "$tmp/input.asm" "$tmp/output.bin" 2>&1); then fail "$name"; fi
expect 'input and output must be different files'
[ "$(cat "$tmp/input.asm")" = 'hlt' ] || fail "$name: source modified"
pass
printf 'PASS: all %s assembler tests\n' "$count"
