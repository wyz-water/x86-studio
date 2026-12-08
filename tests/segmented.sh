#!/bin/sh
# Segmentation, string instructions, shifts and signed arithmetic (v0.6).
# Host and guest runtimes remain assembly-only; shell drives black-box tests.
set -eu
cd "$(dirname "$0")/.."
asm=./build/x86asm
cpu=./build/x86studio
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
count=0
name=initial
fail() { printf 'FAIL [%s]: %s\n%s\n' "$name" "$1" "${output:-}" >&2; exit 1; }
expect() { printf '%s\n' "$output" | grep -F -- "$1" >/dev/null || fail "expected $1"; }
pass() { count=$((count+1)); }
assemble() { "$asm" "$tmp/source.asm" "$tmp/code.bin" >/dev/null; }
run() { output=$(printf '%b' "$1" | "$cpu" --segmented "$tmp/code.bin"); }
hex_is() { actual=$(od -An -v -tx1 "$tmp/code.bin" | tr -d ' \n'); [ "$actual" = "$1" ] || fail "expected bytes $1; got $actual"; }
reject() {
    printf 'unchanged' > "$tmp/code.bin"
    if output=$("$asm" "$tmp/source.asm" "$tmp/code.bin" 2>&1); then fail 'invalid source accepted'; fi
    expect 'Error at line'
    [ "$(cat "$tmp/code.bin")" = unchanged ] || fail 'old output modified'
    pass
}

name='separated code/data/stack and legacy defaults'
output=$(printf 'r\nq\n' | "$cpu" --segmented)
expect 'ES=3000  CS=1000  SS=4000  DS=2000'; expect 'AX=000F'; expect 'BX=000F'; expect 'SP=FFFE'; expect 'STATUS=HALTED'
output=$(printf 'r\nq\n' | "$cpu")
expect 'ES=0000  CS=0000  SS=0000  DS=0000'; expect 'AX=000F'; pass

# Test both the independent guest assembler and our self-generated binaries.
for origin in examples self; do
    name="segment alias, BP default SS, and 20-bit wrap ($origin)"
    output=$(printf 'r\nw\n20100\nw\n41000\nw\nFFFFF\nh\nq\n' | "$cpu" --segmented "build/$origin/segments.bin")
    expect 'AX=CDAB  CX=0000  DX=1234  BX=BEEF'; expect 'DS=FFFF'
    expect 'PHYS[20100]: 34  12'; expect 'PHYS[41000]: EF  BE'; expect 'PHYS[FFFFF]: AB  CD'; expect 'DS=2000->FFFF'; pass
    name="REP copy, compare and scan ($origin)"
    output=$(printf 'r\nw\n30200\nq\n' | "$cpu" --segmented "build/$origin/strings.bin")
    expect 'AX=0043  CX=0001'; expect 'SI=0104  DI=0203'; expect 'FLAGS=0046'; expect 'PHYS[30200]: 41  42  43  44'; pass
    name="SS:SP CALL/RET and local data ($origin)"
    output=$(printf 'r\nw\n4FFFC\nq\n' | "$cpu" --segmented "build/$origin/segstack.bin")
    expect 'AX=000E  CX=0000  DX=0000  BX=0007'; expect 'SP=FFFE  BP=0000'; expect 'PHYS[4FFFC]: 07  00'; pass
    name="signed arithmetic and shifts ($origin)"
    output=$(printf 'r\nq\n' | "$cpu" --segmented "build/$origin/signed.bin")
    expect 'AX=0000  CX=0002  DX=FF88  BX=4000'; expect 'SI=FFFE'; expect 'STATUS=HALTED'; pass
done

name='segment and extended instruction machine-code encoding'
cat > "$tmp/source.asm" <<'ASM'
mov ds,ax
mov bx,es
mov word [ss:bp],cs
push cs
pop ds
shl ax,1
shr al,cl
sar word [es:bx],1
imul bl
idiv bx
cbw
cwd
pushf
popf
stc
clc
cmc
std
cld
rep movsb
repe cmpsw
repne scasb
es rep movsw
hlt
ASM
assemble
hex_is '8ed88cc3368c4e000e1fd1e0d2e826d13ff6ebf7fb98999c9df9f8f5fdfcf3a4f3a7f2ae26f3a5f4'
output=$(printf 'd\nu\n0010\nu\n001E\nq\n' | "$cpu" --segmented "$tmp/code.bin")
expect 'MOV DS, AX'; expect 'MOV BX, ES'; expect 'MOV WORD [SS:BP], CS'; expect 'PUSH CS'; expect 'POP DS'; expect 'SHL AX, 1'; expect 'SHR AL, CL'; expect 'SAR WORD [ES:BX], 1'; expect 'IMUL BL'; expect 'IDIV BX'; expect 'REP MOVSB'; pass

name='read/write segment via memory, segment override does not leak'
cat > "$tmp/source.asm" <<'ASM'
mov word [0x0100],0x1234
mov es,[0x0100]
mov [0x0102],es
mov byte [es:0x0200],0xAA
mov byte [0x0200],0xBB
mov al,[es:0x0200]
mov ah,[0x0200]
hlt
ASM
assemble; run 'r\nm\n0100\nw\n12540\nw\n20200\nq\n'
expect 'AX=BBAA'; expect 'ES=1234'; expect 'MEM[0100]: 34  12  34  12'; expect 'PHYS[12540]: AA'; expect 'PHYS[20200]: BB'; pass

name='word crossing 16-bit offset boundary'
cat > "$tmp/source.asm" <<'ASM'
mov word [0xFFFF],0xBEEF
mov ax,[0xFFFF]
hlt
ASM
assemble; run 'r\nm\nFFFF\nw\n2FFFF\nw\n20000\nq\n'
expect 'AX=BEEF'; expect 'MEM[FFFF]: EF  BE'; expect 'PHYS[2FFFF]: EF  00'; expect 'PHYS[20000]: BE'; pass

name='word crossing 20-bit physical boundary'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0xFFFF
mov ds,ax
mov word [0x000F],0x5678
mov bx,[0x000F]
hlt
ASM
assemble; run 'r\nw\nFFFFF\nm\n000F\nq\n'
expect 'BX=5678'; expect 'PHYS[FFFFF]: 78  56'; expect 'DS:offset physical address=FFFFF'; expect 'MEM[000F]: 78  56'; pass

name='stack SS separate from DS and word offset wrap'
cat > "$tmp/source.asm" <<'ASM'
mov sp,1
mov ax,0xABCD
push ax
pop dx
hlt
ASM
assemble; run 'r\nw\n4FFFF\nw\n40000\nw\n2FFFF\nq\n'
expect 'DX=ABCD'; expect 'SP=0001'; expect 'PHYS[4FFFF]: CD'; expect 'PHYS[40000]: AB'; expect 'PHYS[2FFFF]: 00'; pass

name='CS alias self-modification, debugger fetch from relocated code'
cat > "$tmp/source.asm" <<'ASM'
mov byte [cs:0x0006],0xF4
nop
hlt
ASM
assemble; run 's\nd\nr\nh\nw\n10000\nq\n'
expect '0006: F4 | HLT'; expect 'COUNT=00000002'; expect 'TRACE COUNT=00000002 IP=0006 OP=F4'; expect 'PHYS[10000]: 2E  C6'; pass

name='reset restores code, segments and all high physical memory'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0xF000
mov ds,ax
mov word [0x8000],0xCAFE
hlt
ASM
assemble; run 'r\nw\nF8000\nx\nw\nF8000\nq\n'
expect 'PHYS[F8000]: FE  CA'; expect 'PHYS[F8000]: 00  00'; expect 'DS=2000'; expect 'IP=0000  FLAGS=0002  COUNT=00000000'; pass

name='signed word IMUL overflow and IDIV remainder'
cat > "$tmp/source.asm" <<'ASM'
mov ax,-30000
mov bx,3
imul bx
pushf
pop si
mov ax,-17
cwd
mov bx,5
idiv bx
hlt
ASM
assemble; run 'r\nq\n'
expect 'AX=FFFD  CX=0000  DX=FFFE  BX=0005'; expect 'SI=0803'; pass

name='signed byte IMUL and IDIV'
cat > "$tmp/source.asm" <<'ASM'
mov al,-20
mov bl,6
imul bl
mov dx,ax
mov ax,-17
mov bl,5
idiv bl
hlt
ASM
assemble; run 'r\nq\n'
expect 'AX=FEFD'; expect 'DX=FF88'; expect 'AL=FD  AH=FE'; pass

name='CBW/CWD sign extension and PUSHF/POPF'
cat > "$tmp/source.asm" <<'ASM'
mov al,0x80
cbw
cwd
stc
std
pushf
clc
cld
popf
hlt
ASM
assemble; run 'r\nq\n'
expect 'AX=FF80'; expect 'DX=FFFF'; expect 'FLAGS=0403'; expect 'SP=FFFE'; pass

name='IDIV large negative quotient safely faults (no host trap)'
cat > "$tmp/source.asm" <<'ASM'
mov dx,0x8000
mov ax,0
mov bx,-1
idiv bx
hlt
ASM
assemble; run 'r\nh\nq\n'
expect 'STATUS=FAULT  divide error'; expect 'AX=0000'; expect 'DX=8000'; expect 'FAULT=04'; expect 'COUNT=00000003'; pass

name='IDIV zero divisor and byte quotient overflow'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0x8000
mov bl,0
idiv bl
hlt
ASM
assemble; run 'r\nq\n'; expect 'STATUS=FAULT  divide error'
cat > "$tmp/source.asm" <<'ASM'
mov ax,128
mov bl,1
idiv bl
hlt
ASM
assemble; run 'r\nq\n'; expect 'STATUS=FAULT  divide error'; expect 'AX=0080'; pass

name='shift CL=0 preserves flags, register, and memory'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0x8001
mov word [0x0100],0xABCD
stc
mov cl,0
shl ax,cl
sar word [0x0100],cl
hlt
ASM
assemble; run 'r\nm\n0100\nq\n'
expect 'AX=8001'; expect 'FLAGS=0003'; expect 'MEM[0100]: CD  AB'; pass

name='shift full 8086 8-bit count (not masked to 5 bits)'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0x8001
mov cl,32
shl ax,cl
mov bx,0x8000
sar bx,cl
hlt
ASM
assemble; run 'r\nq\n'; expect 'AX=0000  CX=0020  DX=0000  BX=FFFF'; pass

name='shift width, overflow and carry flags'
cat > "$tmp/source.asm" <<'ASM'
mov al,0x80
shl al,1
pushf
pop bx
mov word [0x0100],0x8001
shr word [0x0100],1
hlt
ASM
assemble; run 'r\nm\n0100\nq\n'; expect 'AX=0000'; expect 'BX=0847'; expect 'FLAGS=0807'; expect 'MEM[0100]: 00  40'; pass

name='REP zero count does not touch data or index'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0x1234
mov di,0x0200
mov si,0x0100
mov cx,0
stc
rep stosw
rep movsw
hlt
ASM
assemble; run 'r\nw\n30200\nq\n'; expect 'AX=1234'; expect 'SI=0100  DI=0200'; expect 'FLAGS=0003'; expect 'PHYS[30200]: 00  00'; pass

name='DF reverse word copy, then LODSW and STOSW'
cat > "$tmp/source.asm" <<'ASM'
mov word [0x0100],0x1122
mov word [0x0102],0x3344
mov si,0x0102
mov di,0x0202
mov cx,2
std
rep movsw
cld
mov si,0x0100
lodsw
mov di,0x0300
stosw
hlt
ASM
assemble; run 'r\nw\n30200\nw\n30300\nq\n'; expect 'AX=1122'; expect 'SI=0102  DI=0302'; expect 'PHYS[30200]: 22  11  44  33'; expect 'PHYS[30300]: 22  11'; pass

name='REPE CMPSB stops at mismatch; REPNE SCASW stops at match'
cat > "$tmp/source.asm" <<'ASM'
mov word [0x0100],0x4241
mov word [es:0x0200],0x4341
mov si,0x0100
mov di,0x0200
mov cx,4
repe cmpsb
mov bx,cx
mov ax,0x4341
mov di,0x0200
mov cx,2
repne scasw
hlt
ASM
assemble; run 'r\nq\n'; expect 'CX=0001'; expect 'BX=0002'; expect 'SI=0102  DI=0202'; expect 'FLAGS=0046'; pass

name='segment override for implicit string source'
cat > "$tmp/source.asm" <<'ASM'
mov word [es:0x0100],0xABCD
mov si,0x0100
mov di,0x0200
mov cx,1
es rep movsw
hlt
ASM
assemble; run 'd\nr\nw\n30200\nq\n'; expect 'ES: REP MOVSW'; expect 'PHYS[30200]: CD  AB'; pass

name='malformed prefixes and invalid segment register faults'
printf '\046' > "$tmp/code.bin"; run 'd\ns\nq\n'; expect 'unsupported or truncated instruction'; expect 'STATUS=FAULT  instruction fetch outside loaded code'; expect 'IP=0000'
printf '\216\310\364' > "$tmp/code.bin"; run 'd\nr\nq\n'; expect 'STATUS=FAULT  unsupported ModR/M extension'
printf '\363\220\364' > "$tmp/code.bin"; run 'd\nr\nq\n'; expect 'STATUS=FAULT  unsupported opcode'; pass

name='physical address validation and wrap'
output=$(printf 'w\n100000\nw\nxyz\nw\nFFFFF\nq\n' | "$cpu")
expect 'Invalid physical address; enter 1-5 hex digits.'; expect 'PHYS[FFFFF]: 00  B8  00  00'; pass

for instruction in 'mov cs,ax' 'mov ds,1' 'mov ds,es' 'add ds,ax' 'pop cs' 'shl ax,2' 'shr ax,bl' 'sar [bx],1' 'rep nop' 'mov ax,[es+bx]'; do
    name="assembler rejects $instruction"
    printf '%s\n' "$instruction" > "$tmp/source.asm"; reject
done

name='segmented TUI and physical inspector'
output=$(printf 'r\nw\nFFFFF\nt\nq\n' | timeout 10s script -q -e -c 'stty rows 24 cols 80; ./build/x86studio --tui --segmented build/self/segments.bin' /dev/null | sed 's/\x1b\[[0-9;]*[mHJK]//g' | tr -d '\r')
expect 'ES=3000  CS=1000  SS=4000  DS=2000'; expect 'ES=2000  CS=1000  SS=4000  DS=FFFF'; expect 'PHYS[FFFFF]: AB  CD'; expect 'STATUS=HALTED'; pass
printf 'PASS: all %s segmented/extended ISA test groups\n' "$count"
