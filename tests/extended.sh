#!/bin/sh
# Machine-code regression tests for v0.2.0, independent of guest NASM encoding choices.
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

name='byte aliases'
printf '\270\064\022\264\253\260\315\267\200\000\330\210\345\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=ABCD  CX=AB00  DX=0000  BX=8000'

name='byte overflow'
printf '\270\177\000\004\001\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=0080'
expect 'FLAGS=0892'

name='byte carry'
printf '\260\377\004\001\264\022\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'AX=1200'
expect 'FLAGS=0057'

name='effective addresses'
printf '\273\000\020\276\020\000\275\000\040\277\040\000\307\000\064\022\213\000\306\103\376\253\212\163\376\307\200\000\001\170\126\213\210\000\001\243\126\064\241\126\064\364' > "$tmp/program.bin"
output=$(printf 'r\nm\n1010\nm\n201e\nm\n1110\nm\n3456\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=1234  CX=5678  DX=AB00  BX=1000'
expect 'MEM[1010]: 34  12'
expect 'MEM[201E]: AB'
expect 'MEM[1110]: 78  56'
expect 'MEM[3456]: 34  12'

name='wrap and reset'
printf '\270\064\022\243\377\377\241\377\377\364' > "$tmp/program.bin"
output=$(printf 'r\nm\nFFFF\nx\nm\n0000\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=1234'
expect 'MEM[FFFF]: 34  12'
expect 'MEM[0000]: B8  34  12'

name='memory ALU'
printf '\307\006\000\040\377\000\203\006\000\040\001\376\016\001\040\241\000\040\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=0000'
expect 'FLAGS=0046'

name='signed immediate and carry'
printf '\270\001\000\203\300\376\203\320\000\203\330\001\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=FFFE'
expect 'FLAGS=0082'

name='logical unary'
printf '\270\360\360\045\377\000\015\000\001\065\360\000\251\000\001\367\320\367\330\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=0101'
expect 'FLAGS=0013'

name='multiply divide word'
printf '\270\000\001\273\000\001\367\343\273\000\002\367\363\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=0080  CX=0000  DX=0000  BX=0200'
expect 'FLAGS=0803'

name='multiply divide byte'
printf '\260\020\263\020\366\343\263\021\366\363\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=010F'
expect 'BX=0011'

name='divide zero'
printf '\270\064\022\367\363\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=FAULT  divide error'
expect 'AX=1234'
expect 'IP=0003'
expect 'COUNT=00000001'

name='divide overflow'
printf '\270\000\000\272\001\000\273\001\000\367\363\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=FAULT  divide error'
expect 'AX=0000  CX=0000  DX=0001  BX=0001'
expect 'IP=0009'
expect 'COUNT=00000003'

name='call ret'
printf '\270\004\000\350\001\000\364\100\303' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=0005'
expect 'SP=FFFE'
expect 'IP=0007'
expect 'COUNT=00000005'

name='loop'
printf '\270\000\000\271\003\000\100\342\375\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=0003  CX=0000'
expect 'COUNT=00000009'

name='truncated displacement'
printf '\307\206\000' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=FAULT  instruction fetch outside loaded code'
expect 'IP=0000'
expect 'COUNT=00000000'

name='truncated immediate'
printf '\307\006\000\040\064' > "$tmp/program.bin"
output=$(printf 'r\nm\n2000\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=FAULT  instruction fetch outside loaded code'
expect 'IP=0000'
expect 'MEM[2000]: 00  00'

name='memory invalid'
printf '\364' > "$tmp/program.bin"
output=$(printf 'm\n10000\nm\nG12\nm\n0000\nq\n' | "$exe" "$tmp/program.bin")
expect 'Invalid address; enter 1-4 hex digits.'
expect 'MEM[0000]: F4'

name='all address bases'
printf '\273\000\020\275\000\040\276\000\001\277\000\002\306\000\021\306\001\042\306\002\063\306\003\104\306\004\125\306\005\146\306\106\000\167\306\007\210\364' > "$tmp/program.bin"
output=$(printf 'r\nm\n1100\nm\n1200\nm\n2100\nm\n2200\nm\n0100\nm\n0200\nm\n2000\nm\n1000\nq\n' | "$exe" "$tmp/program.bin")
expect 'MEM[1100]: 11'
expect 'MEM[1200]: 22'
expect 'MEM[2100]: 33'
expect 'MEM[2200]: 44'
expect 'MEM[0100]: 55'
expect 'MEM[0200]: 66'
expect 'MEM[2000]: 77'
expect 'MEM[1000]: 88'

name='signed condition'
printf '\270\000\200\075\001\000\174\003\273\255\336\177\003\273\064\022\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'BX=1234'

name='near jump'
printf '\351\003\000\273\255\336\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'BX=0000'
expect 'IP=0007'

name='test and inc flags'
printf '\260\377\004\001\376\304\260\360\366\300\017\364' > "$tmp/program.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/program.bin")
expect 'STATUS=HALTED'
expect 'AX=01F0'
expect 'FLAGS=0046'

name='assembled memory demo'
output=$(printf 'r\nm\n2000\nm\n2010\nq\n' | "$exe" build/examples/memory.bin)
expect 'STATUS=HALTED'
expect 'AX=001E  CX=0000  DX=0000  BX=2000'
expect 'SP=FFFE'
expect 'MEM[2000]: 01  00  02  00  03  00  04  00  05  00'
expect 'MEM[2010]: 1E  00'

name='assembled MUL/DIV demo'
output=$(printf 'r\nq\n' | "$exe" build/examples/muldiv.bin)
expect 'STATUS=HALTED'
expect 'AX=010F'
expect 'AL=0F  AH=01'

echo 'PASS: all 23 extended instruction tests'
