#!/bin/sh
# Black-box regression tests for pure-assembly reverse and advanced debugging.
set -eu
cd "$(dirname "$0")/.."
exe=./build/x86studio
asm=./build/x86asm
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
count=0
name=initial
fail() { printf 'FAIL [advanced: %s]: %s\n%s\n' "$name" "$*" "${output:-}" >&2; exit 1; }
expect() { printf '%s\n' "$output" | grep -F -- "$1" >/dev/null || fail "expected $1"; }
reject() { if printf '%s\n' "$output" | grep -F -- "$1" >/dev/null; then fail "unexpected $1"; fi; }
occurs() { n=$(printf '%s\n' "$output" | grep -Fc -- "$1" || true); [ "$n" -eq "$2" ] || fail "expected $2 occurrences of $1, got $n"; }
pass() { count=$((count+1)); }
run() { commands=$1; shift; output=$(printf '%b' "$commands" | timeout 15s "$exe" "$@"); }
assemble() { "$asm" "$tmp/source.asm" "$tmp/code.bin" >/dev/null; }

name='undo restores AX, flags, IP, count and removes newest trace; replay works'
run 's\ns\ns\nz\nh\ns\nq\n'
expect 'AX=0005  CX=0005'; expect 'Reversed one execution attempt.'
occurs 'IP=0006  FLAGS=0002  COUNT=00000002' 2
occurs 'IP=0008  FLAGS=0006  COUNT=00000003' 2
expect 'TRACE COUNT=00000002 IP=0003 OP=B9 -> IP=0006'; reject 'TRACE COUNT=00000003'; pass

name='undo HALT and replay, reset removes snapshots'
run 'r\nz\ns\nx\nz\nq\n'
occurs 'STATUS=HALTED' 2; expect 'IP=000D  FLAGS=0046  COUNT=00000013'
expect 'No reversible attempt'; pass

name='32-entry bounded ring, no extra rewind, forward branch after undo'
printf '\353\376' > "$tmp/loop.bin"
output=$({ printf 'r\n'; i=0; while [ "$i" -lt 33 ]; do printf 'z\n'; i=$((i+1)); done; printf 'h\ns\nh\nq\n'; } | timeout 15s "$exe" "$tmp/loop.bin")
occurs 'Reversed one execution attempt.' 32; occurs 'No reversible attempt' 1
expect 'COUNT=000026F0'; expect 'TRACE COUNT=000026F1 IP=0000 OP=EB -> IP=0000'; pass

name='watchpoint stops after write, reverse restores physical byte and replay hits again'
run 'y\n20200\nr\nw\n20200\nz\nw\n20200\nr\na\nr\nv\nq\n' --segmented build/self/reverse_demo.bin
occurs 'WATCHPOINT HIT at PHYS=20200: 00 -> 34' 2
expect 'PHYS[20200]: 34  12'; expect 'PHYS[20200]: 00  00'; expect 'Watchpoint cleared.'; expect 'STATUS=HALTED'; pass

name='watchpoint ignores reads and stores of same byte'
cat > "$tmp/source.asm" <<'ASM'
mov al,[0x2000]
mov byte [0x2000],0
mov byte [0x2000],1
hlt
ASM
assemble; run 'y\n02000\nr\nr\nq\n' "$tmp/code.bin"
occurs 'WATCHPOINT HIT at PHYS=02000: 00 -> 01' 1; expect 'COUNT=00000003'; expect 'STATUS=HALTED'; pass

name='watchpoint monitors physical alias, including 20-bit wrap'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0xffff
mov ds,ax
mov byte [0x0010],0xcd
hlt
ASM
assemble; run 'y\n00000\nr\nz\nw\n00000\nq\n' --segmented "$tmp/code.bin"
expect 'WATCHPOINT HIT at PHYS=00000: 00 -> CD'; expect 'DS=FFFF'; expect 'PHYS[00000]: 00  00'; pass

name='reverse an entire REP copy in a single operation'
run 'y\n30202\nr\nw\n30200\nz\nw\n30200\ns\nw\n30200\nq\n' --segmented build/self/strings.bin
occurs 'WATCHPOINT HIT at PHYS=30202: 00 -> 43' 2
occurs 'PHYS[30200]: 41  42  43  44' 2; expect 'PHYS[30200]: 00  00  00  00'; expect 'CX=0004'; pass

name='undo word write crossing 20-bit physical boundary and restore old content'
cat > "$tmp/source.asm" <<'ASM'
mov ax,0xffff
mov ds,ax
mov word [0x000f],0x1234
hlt
ASM
assemble; run 'y\nFFFFF\nr\nw\nFFFFF\nz\nw\nFFFFF\nq\n' --segmented "$tmp/code.bin"
expect 'WATCHPOINT HIT at PHYS=FFFFF: 00 -> 34'; expect 'PHYS[FFFFF]: 34  12'; expect 'PHYS[FFFFF]: 00  00'; pass

name='reverse self-modifying guest code and disassembly'
printf '\306\006\005\000\364\220\364' > "$tmp/selfmod.bin"
run 's\nd\nz\nu\n0005\nq\n' "$tmp/selfmod.bin"
expect '0005: F4 | HLT'; expect '0005: 90 | NOP'; pass

name='undo divide fault / truncated fetch / illegal service restores READY'
for octets in '\270' '\315\377' '\366\363'; do
  printf '%b' "$octets" > "$tmp/fault.bin"
  run 's\nz\ns\nq\n' "$tmp/fault.bin"
  occurs 'STATUS=FAULT' 2; occurs 'STATUS=READY' 2; expect 'Reversed one execution attempt.'
done; pass

name='undo display output and DOS guest exit state'
cat > "$tmp/source.asm" <<'ASM'
mov ah,0x0e
mov al,'A'
int 0x10
mov ax,0x4c07
int 0x21
ASM
assemble; run 'r\nv\nz\nz\nz\nv\ns\nv\nq\n' --segmented "$tmp/code.bin"
occurs 'GUEST EXIT CODE=07' 1; expect 'STATUS=READY'; expect 'CURSOR row/col(hex)=00/01'; expect '(blank)'; expect 'CURSOR row/col(hex)=00/00'; pass

name='undo scroll restores complete prior screen and cursor'
cat > "$tmp/source.asm" <<'ASM'
mov ah,0x0e
mov al,'A'
int 0x10
mov ah,2
mov dx,0x184f
int 0x10
mov ah,0x0e
mov al,'B'
int 0x10
hlt
ASM
assemble; run 'r\nv\nz\nz\nv\nq\n' --segmented "$tmp/code.bin"
expect 'CURSOR row/col(hex)=18/00'; expect 'CURSOR row/col(hex)=18/4F'; printf '%s\n' "$output" | grep -x A >/dev/null || fail 'top row not restored'; pass

name='undo WAIT_INPUT attempt, queue input barrier, undo key consumption and replay'
cat > "$tmp/source.asm" <<'ASM'
mov ah,0
int 0x16
hlt
ASM
assemble; run 'r\nz\ns\nk\nZ\nz\nv\ns\nv\nz\nv\ns\nq\n' --segmented "$tmp/code.bin"
occurs 'STATUS=WAIT_INPUT' 2; expect 'No reversible attempt'; occurs 'KEY FIFO=0002' 2
expect 'KEY FIFO=0001'; occurs 'AX=005A' 2; pass

name='manual register edit, FLAGS mask, invalid index, invalid IP, valid restart'
run 's\ne\n0\nBEEF\nz\ne\nC\nFFFF\ne\nD\ne\nB\nFFFF\ne\nB\n000D\nr\ne\nB\n0000\nq\n'
expect 'AX=BEEF'; expect 'FLAGS=0FD7'; expect 'No reversible attempt'; occurs 'Invalid advanced debugger input' 2
expect 'STATUS=HALTED'; expect 'IP=0000  FLAGS=0FD7'; pass

name='manual physical byte edit changes code and establishes reverse boundary'
run 's\nf\n00003\nF4\nz\nd\nr\nf\n00003\n100\nd\nq\n'
expect 'State edited; reverse history'; expect 'No reversible attempt'; expect '0003: F4 | HLT'; expect 'STATUS=HALTED'; expect 'Invalid advanced debugger input'; pass

name='step over factorial call, reverse RET restores call frame'
run 's\ns\nn\nj\nz\nj\ng\nj\nq\n' --segmented build/self/factorial.bin
occurs 'Step target reached.' 2; expect 'AX=0078'; expect 'IP=0009'; expect 'TARGET=000F RETURN=0009 SS:SP=4000:FFFC'; occurs '  (empty)' 2; pass

name='nested calls, step out of inner then outer, empty stack refuses step out'
run 's\ns\ns\nj\ng\nj\ng\nj\ng\nq\n' --segmented build/self/nested_calls.bin
expect 'TARGET=000F RETURN=000A SS:SP=4000:FFFA'; expect 'TARGET=0007 RETURN=0006 SS:SP=4000:FFFC'
occurs 'Step target reached.' 2; expect 'AX=0007'; expect 'No active tracked near-call frame'; pass

name='step over yields to inner breakpoint; resume step out respects depth'
run 's\nb\n000F\nn\nj\ng\nj\nc\ng\nq\n' --segmented build/self/nested_calls.bin
expect 'BREAKPOINT HIT at IP=000F'; expect 'TARGET=000F RETURN=000A'; expect 'AX=0007'; occurs 'Step target reached.' 2; pass

name='step over interrupted by watchpoint on return-address stack write'
run 's\ns\ny\n4FFFC\nn\nj\na\ng\nq\n' --segmented build/self/factorial.bin
expect 'WATCHPOINT HIT at PHYS=4FFFC: 00 -> 09'; expect 'TARGET=000F RETURN=0009'; expect 'Step target reached.'; pass

name='unmatched return / corrupted return invalidates tracking; undo restores valid frame'
cat > "$tmp/source.asm" <<'ASM'
call fun
hlt
fun:
pop ax
push ax
inc sp
ret
ASM
assemble; run 's\ns\ns\ns\ns\nj\nz\nj\nq\n' "$tmp/code.bin"
expect 'Tracking lost'; expect 'TARGET=0004 RETURN=0003'; pass

name='depth overflow safely loses tracking and does not fabricate frames'
cat > "$tmp/source.asm" <<'ASM'
again: call again
ASM
assemble; output=$({ i=0; while [ "$i" -lt 65 ]; do printf 's\n'; i=$((i+1)); done; printf 'j\nz\nj\nq\n'; } | timeout 15s "$exe" "$tmp/code.bin")
expect 'Tracking lost'; occurs 'TARGET=0000 RETURN=0003' 64; pass

name='teaching view decodes real bytes and executes once; inactive CPU unchanged'
run '?\n?\n?\nr\n?\nq\n' --segmented
expect '1 FETCH: CS:IP=1000:0006 physical=10006'; expect '2 DECODE: 0006: 01 C8 | ADD AX, CX'; expect 'AX=0000->0005 FLAGS=0002->0006'
expect 'CPU is not ready; teaching step did not execute.'; pass

name='export full trace, file with spaces, refuse overwrite without confirmation'
run "r\no\n$tmp/trace file.txt\nh\no\n$tmp/trace file.txt\nn\nq\n"
expect 'Trace exported.'; expect 'Trace export failed or cancelled.'
[ "$(grep -c '^TRACE COUNT=' "$tmp/trace file.txt")" -eq 20 ] || fail 'trace incomplete'
grep -F 'TRACE COUNT=00000014 IP=000D OP=F4 -> IP=000E' "$tmp/trace file.txt" >/dev/null || fail 'last record missing'
ln -s "$tmp/trace file.txt" "$tmp/link.txt"
run "s\no\n$tmp/link.txt\nq\n"; expect 'Trace export failed or cancelled.'; [ -L "$tmp/link.txt" ] || fail 'symlink modified'; pass

name='new IDE guest clears undo, watchpoint and call state; reset retains watchpoint'
run 'y\n02000\nr\nx\nz\ni\na\nmov byte [0x2000],1\nhlt\n.end\ng\nz\nr\nq\ny\n'
occurs 'No reversible attempt' 2; expect 'OK: loaded assembled guest image'; reject 'WATCHPOINT HIT'; expect 'STATUS=HALTED'; pass

name='TUI shows watchpoint status and reverse notification'
esc=$(printf '\033')
raw=$(printf 'y\n20200\nt\nr\nz\nq\n' | timeout 15s script -q -e -c 'stty rows 25 cols 100; ./build/x86studio --tui --segmented build/self/reverse_demo.bin' /dev/null)
output=$(printf '%s' "$raw" | sed "s/${esc}\\[[0-9;]*[mHJK]//g" | tr -d '\r')
expect 'STATUS=WATCHPOINT'; expect 'WATCHPOINT HIT at PHYS=20200: 00 -> 34'; expect 'Reversed one execution attempt.'; expect 'COUNT=00000001'; pass

printf 'PASS: all %s advanced debugger test groups\n' "$count"
