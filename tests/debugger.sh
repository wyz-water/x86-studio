#!/bin/sh
# Black-box guest debugger tests: read-only disassembly, breakpoints, trace ring.
set -eu
cd "$(dirname "$0")/.."
exe=./build/x86studio
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
expect() {
    if ! printf '%s\n' "$output" | grep -F -- "$1" >/dev/null; then
        printf 'FAIL [%s]: expected %s\n%s\n' "$name" "$1" "$output" >&2
        exit 1
    fi
}
reject() {
    if printf '%s\n' "$output" | grep -F -- "$1" >/dev/null; then
        printf 'FAIL [%s]: unexpected %s\n%s\n' "$name" "$1" "$output" >&2
        exit 1
    fi
}
equal() {
    if [ "$1" != "$2" ]; then
        printf 'FAIL [%s]: expected %s, got %s\n' "$name" "$2" "$1" >&2
        exit 1
    fi
}

name='built-in listing and state preservation'
output=$(printf 'd\nu\n0006\nh\ns\nq\n' | "$exe")
expect '0000: B8 00 00 | MOV AX, 0000h'
expect '0003: B9 05 00 | MOV CX, 0005h'
expect '0006: 01 C8 | ADD AX, CX'
expect '0008: 49 | DEC CX'
expect '0009: 75 FB | JNE 0006h'
expect '000B: 50 | PUSH AX'
expect '000C: 5B | POP BX'
expect '000D: F4 | HLT'
expect '(empty)'
expect 'IP=0003  FLAGS=0002  COUNT=00000001'

name='breakpoint before instruction and one-check resume'
output=$(printf 'b\n0006\nl\nr\nr\nh\nq\n' | "$exe")
expect 'Breakpoint set at 0006'
expect 'BREAKPOINTS:'
expect '  0006'
equal "$(printf '%s\n' "$output" | grep -c 'BREAKPOINT HIT at IP=0006')" 2
expect 'IP=0006  FLAGS=0002  COUNT=00000002'
expect 'IP=0006  FLAGS=0002  COUNT=00000005'
expect 'AX=0005  CX=0004'
expect 'TRACE COUNT=00000003 IP=0006 OP=01 -> IP=0008 CHANGES: AX=0000->0005'

name='step bypass and toggle off'
output=$(printf 'b\n0000\nr\ns\nb\n0000\nl\nr\nq\n' | "$exe")
expect 'BREAKPOINT HIT at IP=0000'
expect 'IP=0000  FLAGS=0002  COUNT=00000000'
expect 'IP=0003  FLAGS=0002  COUNT=00000001'
expect 'Breakpoint removed at 0000'
expect '(none)'
expect 'STATUS=HALTED'
expect 'AX=000F  CX=0000  DX=0000  BX=000F'

name='multiple breakpoints and clear'
output=$(printf 'b\n0009\nb\n0003\nr\nr\nl\nc\nl\nr\nq\n' | "$exe")
expect 'BREAKPOINT HIT at IP=0003'
expect 'BREAKPOINT HIT at IP=0009'
expect 'All breakpoints cleared.'
expect '(none)'
expect 'STATUS=HALTED'

name='reset retains breakpoints, clears trace and resume'
output=$(printf 'b\n0000\nr\nr\nx\nh\nl\nr\nq\n' | "$exe")
expect '(empty)'
expect '  0000'
equal "$(printf '%s\n' "$output" | grep -c 'BREAKPOINT HIT at IP=0000')" 2

name='invalid addresses and empty list'
output=$(printf 'b\nFFFF\nb\nZZ\nu\nFFFF\nl\nq\n' | "$exe")
expect 'Breakpoint address outside loaded code.'
expect 'Invalid address; enter 1-4 hex digits.'
expect 'Disassembly address outside loaded code.'
expect '(none)'

name='history ring, no records for inactive step'
# A self-loop makes the execution budget expire. Last 32 chronological entries.
printf '\353\376' > "$tmp/loop.bin"
output=$(printf 'r\nh\nq\n' | "$exe" "$tmp/loop.bin")
expect 'Run budget reached'
equal "$(printf '%s\n' "$output" | grep -c '^TRACE COUNT=')" 32
expect 'TRACE COUNT=000026F1 IP=0000 OP=EB -> IP=0000'
expect 'TRACE COUNT=00002710 IP=0000 OP=EB -> IP=0000'
reject 'TRACE COUNT=000026F0'

name='halt and fault records'
printf '\364' > "$tmp/halt.bin"
output=$(printf 's\ns\nr\nh\nq\n' | "$exe" "$tmp/halt.bin")
equal "$(printf '%s\n' "$output" | grep -c '^TRACE COUNT=')" 1
expect 'TRACE COUNT=00000001 IP=0000 OP=F4 -> IP=0001 CHANGES: (none) HALTED'
printf '\270' > "$tmp/trunc.bin"
output=$(printf 'd\ns\nh\nq\n' | "$exe" "$tmp/trunc.bin")
expect '0000: B8 | DB B8h ; unsupported or truncated instruction'
expect 'STATUS=FAULT  instruction fetch outside loaded code'
expect 'TRACE COUNT=00000000 IP=0000 OP=B8 -> IP=0000 CHANGES: (none) FAULT=02'

name='ModR/M forms, immediate sign extension and moffs'
printf '\307\000\064\022\212\163\376\213\216\000\377\306\006\000\040\252\203\300\377\241\126\064\243\126\064\364' > "$tmp/operands.bin"
output=$(printf 'd\nq\n' | "$exe" "$tmp/operands.bin")
expect 'MOV WORD [BX+SI], 1234h'
expect 'MOV DH, BYTE [BP+DI-02h]'
expect 'MOV CX, WORD [BP-0100h]'
expect 'MOV BYTE [2000h], AAh'
expect 'ADD AX, FFFFh'
expect 'MOV AX, WORD [3456h]'
expect 'MOV WORD [3456h], AX'

name='group extensions and direction bit'
printf '\003\303\205\310\366\300\017\367\330\366\343\366\363\377\106\000\364' > "$tmp/groups.bin"
output=$(printf 'd\nq\n' | "$exe" "$tmp/groups.bin")
expect 'ADD AX, BX'
expect 'TEST AX, CX'
expect 'TEST AL, 0Fh'
expect 'NEG AX'
expect 'MUL BL'
expect 'DIV BL'
expect 'INC WORD [BP]'

name='relative 16-bit target and invalid extensions'
printf '\350\003\000\351\372\377\307\310\000\000\364' > "$tmp/branches.bin"
output=$(printf 'd\nq\n' | "$exe" "$tmp/branches.bin")
expect '0000: E8 03 00 | CALL 0006h'
expect '0003: E9 FA FF | JMP 0000h'
expect '0006: C7 | DB C7h ; unsupported or truncated instruction'

name='read current guest memory, not original image'
# MOV BYTE [0005h],F4h; NOP originally at 0005h. Decode rewritten code.
printf '\306\006\005\000\364\220' > "$tmp/selfmod.bin"
output=$(printf 's\nd\nr\nh\nq\n' | "$exe" "$tmp/selfmod.bin")
expect '0005: F4 | HLT'
expect 'TRACE COUNT=00000002 IP=0005 OP=F4 -> IP=0006'
expect 'STATUS=HALTED'

name='16 short conditions and wraparound target'
printf '\160\374\161\000\162\000\163\000\164\000\165\000\166\000\167\000\170\000\171\000\172\000\173\000\174\000\175\000\176\000\177\000' > "$tmp/jcc.bin"
output=$(printf 'd\nu\n0010\nq\n' | "$exe" "$tmp/jcc.bin")
expect 'JO FFFEh'
for ins in JNO JB JAE JE JNE JBE JA JS JNS JP JNP JL JGE JLE JG; do expect "| $ins "; done

echo 'PASS: all 13 debugger test groups'
