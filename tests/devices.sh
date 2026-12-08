#!/bin/sh
# Guest interrupt services, screen and keyboard integration tests.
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
expect_line() { printf '%s\n' "$output" | grep -Fx -- "$1" >/dev/null || fail "expected full line $1"; }
reject_text() { if printf '%s\n' "$output" | grep -F -- "$1" >/dev/null; then fail "unexpected $1"; fi; }
pass() { count=$((count+1)); }
assemble() { "$asm" "$tmp/source.asm" "$tmp/code.bin" >/dev/null; }
run() { output=$(printf '%b' "$1" | timeout 10s "$cpu" --segmented "$tmp/code.bin"); }
hex_is() { actual=$(od -An -v -tx1 "$tmp/code.bin" | tr -d ' \n'); [ "$actual" = "$1" ] || fail "expected $1; got $actual"; }
reject() {
    printf 'unchanged' > "$tmp/code.bin"
    if output=$($asm "$tmp/source.asm" "$tmp/code.bin" 2>&1); then fail 'invalid source accepted'; fi
    expect 'Error at line'
    [ "$(cat "$tmp/code.bin")" = unchanged ] || fail 'old output modified'
    pass
}

for origin in examples self; do
    name="BIOS clear, cursor placement, teletype and get cursor ($origin)"
    output=$(printf 'r\nv\nq\n' | "$cpu" --segmented "build/$origin/bios_hello.bin")
    expect 'STATUS=HALTED'; expect '    Hi, x86!'; expect 'DX=010C'; expect 'CX=0607'; expect 'CURSOR row/col(hex)=01/0C'; pass
    name="DOS greeting wait, queue, echo and normal exit ($origin)"
    output=$(printf 'r\nv\nk\nStudent\nr\nv\nm\n0200\nq\n' | "$cpu" --segmented "build/$origin/dos_greet.bin")
    expect 'STATUS=WAIT_INPUT'; expect 'Name: Student'; expect 'Hello, Student'; expect 'GUEST EXIT CODE=00'; expect 'MEM[0200]: 53  74  75  64  65  6E  74'; expect 'KEY FIFO=0000'; pass
    name="BIOS peek when empty and resumed input ($origin)"
    output=$(printf 'r\nh\nk\nQ\nr\nv\nq\n' | "$cpu" --segmented "build/$origin/keyboard.bin")
    expect 'STATUS=WAIT_INPUT'; expect 'WAIT_INPUT'; expect 'DX=0051  BX=0042'; expect 'KEY FIFO=0001'; expect 'STATUS=HALTED'; pass
done

name='INT and character literal encodings and disassembly'
cat > "$tmp/source.asm" <<'ASM'
mov al,'A'
mov al,'a'
mov al,';'
mov al,','
mov al,' '
int 10h
hlt
db 'Z','z'
ASM
assemble; hex_is 'b041b061b03bb02cb020cd10f45a7a'; run 'd\nq\n'; expect '000A: CD 10 | INT 10h'; pass

name='BIOS keyboard peek leaves byte in FIFO, ZF clear when present'
cat > "$tmp/source.asm" <<'ASM'
mov ah,1
int 0x16
mov bx,ax
pushf
pop si
mov ah,0
int 0x16
mov dx,ax
hlt
ASM
assemble; run 'k\nA\nr\nv\nq\n'; expect 'AX=0041'; expect 'DX=0041  BX=0041'; expect 'SI=0002'; expect 'KEY FIFO=0001'; pass

name='WAIT_INPUT retries same IP, does not increase count or spin'
cat > "$tmp/source.asm" <<'ASM'
mov ah,0
int 0x16
hlt
ASM
assemble; run 'r\nr\ns\nh\nk\nZ\ns\nr\nv\nq\n'; expect 'STATUS=WAIT_INPUT'; expect 'COUNT=00000001 IP=0002 OP=CD -> IP=0002 CHANGES: (none) WAIT_INPUT'; expect 'AX=005A'; expect 'COUNT=00000003'; reject_text 'Run budget reached'; pass

name='bounded queue, overcapacity line rejected atomically, ring wraps'
cat > "$tmp/source.asm" <<'ASM'
mov cx,256
again:
    mov ah,0
    int 0x16
    loop again
mov bx,ax
mov ah,0
int 0x16
mov dx,ax
hlt
ASM
assemble
output=$({ printf 'k\n'; awk 'BEGIN{for(i=0;i<255;i++)printf "A";print ""}'; printf 'k\nB\nv\nr\nv\nk\nZ\nr\nv\nq\n'; } | timeout 10s "$cpu" --segmented "$tmp/code.bin")
expect 'Invalid input or keyboard FIFO full; no bytes queued.'; expect 'KEY FIFO=0100'; expect 'STATUS=WAIT_INPUT'; expect 'DX=005A  BX=000D'; expect 'KEY FIFO=0001'; pass

name='reject overlong line and non-ASCII without losing next command'
output=$({ printf 'k\n'; awk 'BEGIN{for(i=0;i<256;i++)printf "A";print ""}'; printf 'k\n\001\nv\nq\n'; } | timeout 10s "$cpu")
expect 'Invalid input or keyboard FIFO full; no bytes queued.'; expect 'KEY FIFO=0000'; expect 'Goodbye.'; pass

name='empty keyboard line queues CR'
cat > "$tmp/source.asm" <<'ASM'
mov ah,0
int 0x16
hlt
ASM
assemble; run 'r\nk\n\nr\nv\nq\n'; expect 'AX=000D'; expect 'KEY FIFO=0000'; pass

name='reset clears virtual screen, keys, exit code and guest memory'
output=$(printf 'k\nBob\nr\nv\nx\nv\nq\n' | "$cpu" --segmented build/self/dos_greet.bin)
expect 'Hello, Bob'; expect 'GUEST EXIT CODE=00'; expect '(blank)'; expect 'CURSOR row/col(hex)=00/00  KEY FIFO=0000'; expect 'IP=0000  FLAGS=0002  COUNT=00000000'; pass

name='DOS nonzero guest exit code independent of host process status'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0x4c07
int 0x21
mov bx,0xdead
hlt
ASM
assemble; run 'r\nh\nq\n'; expect 'GUEST EXIT CODE=07'; expect 'BX=0000'; expect 'COUNT=00000002'; expect 'HALTED'; pass

name='INT 20h simplified zero exit'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0x1234
int 0x20
hlt
ASM
assemble; run 'r\nq\n'; expect 'GUEST EXIT CODE=00'; expect 'AX=1234'; expect 'COUNT=00000002'; pass

name='DOS string reads DS with offset wrap (not code segment)'
cat > "$tmp/source.asm" <<'ASM'
mov byte [0xffff],'X'
mov byte [0],'Y'
mov byte [1],'$'
mov dx,0xffff
mov ah,9
int 0x21
hlt
ASM
assemble; run 'r\nv\nq\n'; expect_line 'XY'; expect 'AX=0924'; expect 'STATUS=HALTED'; pass

name='DOS string validation before output, missing terminator faults'
cat > "$tmp/source.asm" <<'ASM'
mov byte [0x100],'X'
mov dx,0x100
mov ah,9
int 0x21
hlt
ASM
assemble; run 'r\nv\nh\nq\n'; expect 'STATUS=FAULT  unsupported or invalid virtual BIOS/DOS service'; expect 'FAULT=05'; expect '(blank)'; expect 'COUNT=00000003'; pass

name='screen CR, LF, backspace, control-byte sanitization'
cat > "$tmp/source.asm" <<'ASM'
mov ah,0x0e
mov al,'A'
int 0x10
mov al,'B'
int 0x10
mov al,8
int 0x10
mov al,'C'
int 0x10
mov al,13
int 0x10
mov al,10
int 0x10
mov al,27
int 0x10
mov al,'Z'
int 0x10
hlt
ASM
assemble; run 'r\nv\nq\n'; expect_line 'AC'; expect_line '?Z'; expect 'CURSOR row/col(hex)=01/02'; esc=$(printf '\033'); reject_text "$esc"; pass

name='scroll up from last row and keep column after LF'
cat > "$tmp/source.asm" <<'ASM'
mov ah,2
mov bx,0
mov dx,0x1800
int 0x10
mov ah,0x0e
mov al,'X'
int 0x10
mov al,10
int 0x10
mov al,'Y'
int 0x10
hlt
ASM
assemble; run 'r\nv\nq\n'; expect_line 'X'; expect_line ' Y'; expect 'CURSOR row/col(hex)=18/02'; pass

name='cursor bounds and page number checked'
cat > "$tmp/source.asm" <<'ASM'
mov ah,2
mov dx,0x1950
int 0x10
hlt
ASM
assemble; run 'r\nv\nq\n'; expect 'STATUS=FAULT  unsupported or invalid virtual BIOS/DOS service'; expect 'CURSOR row/col(hex)=00/00'; pass

name='nonzero cursor page rejected'
cat > "$tmp/source.asm" <<'ASM'
mov ah,2
mov bh,1
mov dx,0
int 0x10
hlt
ASM
assemble; run 'r\nv\nq\n'; expect 'STATUS=FAULT  unsupported or invalid virtual BIOS/DOS service'; expect 'CURSOR row/col(hex)=00/00'; pass

name='last column wraps and bottom-right write scrolls'
cat > "$tmp/source.asm" <<'ASM'
mov ah,2
mov dx,0x184f
int 0x10
mov ah,0x0e
mov al,'Z'
int 0x10
mov al,'Q'
int 0x10
hlt
ASM
assemble; run 'r\nv\nq\n'; expect_line '                                                                               Z'; expect_line 'Q'; expect 'CURSOR row/col(hex)=18/01'; pass

name='reset discards pending keys, including while waiting'
cat > "$tmp/source.asm" <<'ASM'
mov ah,0
int 0x16
hlt
ASM
assemble; run 'k\nAB\nv\nx\nv\nr\nx\nv\nq\n'; expect 'KEY FIFO=0003'; expect 'KEY FIFO=0000'; expect 'STATUS=WAIT_INPUT'; expect 'STATUS=READY'; pass

name='unsupported interrupt and truncated machine code' 
printf '\315\377\364' > "$tmp/code.bin"; run 'd\nr\nh\nq\n'; expect 'INT FFh'; expect 'STATUS=FAULT  unsupported or invalid virtual BIOS/DOS service'; expect 'FAULT=05'; expect 'IP=0000'; expect 'COUNT=00000000'
printf '\315' > "$tmp/code.bin"; run 'd\nr\nq\n'; expect 'unsupported or truncated instruction'; expect 'STATUS=FAULT  instruction fetch outside loaded code'; pass

name='unsupported BIOS video mode leaves screen unchanged'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0x0e41
int 0x10
mov ax,0x0013
int 0x10
hlt
ASM
assemble; run 'r\nv\nq\n'; expect 'STATUS=FAULT  unsupported or invalid virtual BIOS/DOS service'; expect 'CURSOR row/col(hex)=00/01'; expect '--- VIRTUAL DISPLAY'; expect_line 'A'; pass

name='guest name containing dollar is not truncated by DOS string service'
output=$(printf 'r\nk\nA$B\nr\nv\nq\n' | "$cpu" --segmented build/self/dos_greet.bin)
expect 'Name: A$B'; expect 'Hello, A$B'; pass

for instruction in 'int 256' 'int -1' 'int ax' 'int 0x10,1' "mov al,'ab'" "db '"; do
    name="assembler rejects $instruction"
    printf '%s\n' "$instruction" > "$tmp/source.asm"; reject
done

name='TUI wait, preview, input, exit and full-screen detail'
output=$(printf 'r\nk\nStudent\nr\nv\nt\nq\n' | timeout 10s script -q -e -c 'stty rows 24 cols 80; ./build/x86studio --tui --segmented build/self/dos_greet.bin' /dev/null | sed 's/\x1b\[[0-9;]*[mHJK]//g' | tr -d '\r')
expect 'STATUS=WAIT_INPUT'; expect 'VGA> Name:'; expect 'Keyboard input queued.'; expect 'STATUS=HALTED EXIT=00'; expect 'VGA> Hello, Student'; expect 'Hello, Student'; expect 'KEY FIFO=0000'; pass

printf 'PASS: all %s virtual device test groups\n' "$count"
