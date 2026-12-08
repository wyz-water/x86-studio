#!/bin/sh
# Integration tests: pseudo-terminal, real ANSI frames, and non-TTY fallback.
# script and stty are standard Linux tools; they are only test dependencies.
set -eu
cd "$(dirname "$0")/.."
exe=./build/x86studio
command -v script >/dev/null || { echo 'FAIL: util-linux script required for TUI tests' >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
esc=$(printf '\033')
name=initial
expect() {
    if ! printf '%s\n' "$output" | grep -F -- "$1" >/dev/null; then
        printf 'FAIL (%s): expected %s\n%s\n' "$name" "$1" "$output" >&2
        exit 1
    fi
}
reject() {
    if printf '%s\n' "$output" | grep -F -- "$1" >/dev/null; then
        printf 'FAIL (%s): unexpected %s\n' "$name" "$1" >&2; exit 1
    fi
}
pty() {
    # stdin is scripted; the guest still gets a real tty for window-size ioctl.
    printf '%b' "$1" | timeout 10s script -q -e -c "$2" /dev/null > "$tmp/tty.log"
    raw=$(cat "$tmp/tty.log")
    output=$(printf '%s' "$raw" | sed "s/${esc}\\[[0-9;]*[mHJK]//g" | tr -d '\r')
}
ansi_present() {
    printf '%s' "$raw" | grep -F "${esc}[2J" >/dev/null || { echo "FAIL ($name): ANSI clear absent" >&2; exit 1; }
}

name='dashboard, current instruction and initial state'
pty 'q\n' 'stty rows 24 cols 80; ./build/x86studio --tui'
ansi_present
expect 'x86 STUDIO / v0.9.0 / 8086 DEBUGGER'
expect '01  DISASSEMBLY / from IP'
expect '>0000: B8 00 00 | MOV AX, 0000h'
expect '02  REGISTERS (* changed)'
expect 'AX= 0000'
expect 'CF=0'
expect '03  MEMORY WATCH / DS:offset / 32 bytes'
expect '04  EXECUTION TRACE / last 2 attempts'
expect '(no execution yet)'
expect 'Goodbye.'

name='breakpoint, step, history, redraw, continue and halt'
pty 'b\n0006\nr\ns\nh\nt\nb\n0006\nr\nq\n' 'stty rows 24 cols 80; ./build/x86studio --tui'
expect 'Breakpoint set at 0006'
expect 'STATUS=BREAKPOINT'
expect '*>0006: 01 C8 | ADD AX, CX'
expect 'BREAKPOINT HIT at IP=0006'
expect 'CX=*0005'
expect 'AX=*0005'
expect 'FLAGS=*0006'
expect 'PF=1'
expect '>0008: 49 | DEC CX'
expect 'COUNT=00000003 IP=0006 -> 0008 OP=01 | changed: AX FLAGS'
expect 'TRACE COUNT=00000003 IP=0006 OP=01 -> IP=0008 CHANGES: AX=0000->0005 FLAGS=0002->0006'
expect 'Breakpoint removed at 0006'
expect 'STATUS=HALTED'
expect 'AX= 000F'
expect 'BX= 000F'
expect 'COUNT=00000014'

name='memory watch and reset'
pty 'r\nm\n2000\nx\nq\n' 'stty rows 26 cols 100; ./build/x86studio --tui build/examples/memory.bin'
expect 'AX= 001E'
expect '2000: 01 00 02 00 03 00 04 00 05 00'
expect '2010: 1E 00'
expect '2000: 00 00 00 00 00 00 00 00'
expect 'COUNT=00000000'

name='memory watch wraps at FFFF'
pty 'm\nFFFF\nq\n' 'stty rows 24 cols 80; ./build/x86studio --tui'
expect 'FFFF: 00 B8 00 00 B9 05 00 01 C8'
expect '000F:'

name='invalid input, invalid breakpoint, detail and plain modes'
pty 'm\nxyz\nb\nFFFF\nd\nt\np\nr\nq\n' 'stty rows 24 cols 80; ./build/x86studio --tui'
expect 'Invalid address; enter 1-4 hex digits.'
expect 'Breakpoint address outside loaded code.'
expect 'x86 STUDIO / DETAILS'
expect '000D: F4 | HLT'
expect 'AX=000F  CX=0000  DX=0000  BX=000F'

name='fault, long disassembly clipping and details'
printf '\270' > "$tmp/fault.bin"
pty 'd\nt\ns\nh\nq\n' "stty rows 24 cols 80; ./build/x86studio --tui '$tmp/fault.bin'"
expect 'unsupported or truncated instruction'
expect 'STATUS=FAULT 02'
expect 'Guest fault.'
expect 'FAULT=02'

name='execution budget and history after run'
printf '\353\376' > "$tmp/loop.bin"
pty 'r\nh\nq\n' "stty rows 24 cols 80; ./build/x86studio --tui '$tmp/loop.bin'"
expect 'Run budget reached (10000 instructions)'
expect 'COUNT=00002710'
expect 'TRACE COUNT=00002710 IP=0000 OP=EB -> IP=0000'

name='small terminal fallback'
pty 'r\nq\n' 'stty rows 23 cols 79; ./build/x86studio --tui'
expect 'TUI needs an interactive terminal'
expect 'AX=000F  CX=0000  DX=0000  BX=000F'
if printf '%s' "$raw" | grep -F "${esc}[2J" >/dev/null; then echo 'FAIL: ANSI screen in undersized terminal' >&2; exit 1; fi

name='nonterminal fallback and argument parsing'
output=$(printf 'r\nq\n' | "$exe" --tui)
expect 'TUI needs an interactive terminal'
expect 'AX=000F  CX=0000  DX=0000  BX=000F'
reject "${esc}["
if output=$("$exe" --tui build/examples/sum.bin extra </dev/null); then echo 'FAIL: extra argument accepted' >&2; exit 1; fi
expect 'Usage: ./build/x86studio [--tui] [--segmented] [--ide] [program.bin]'
if output=$("$exe" --tui "$tmp/missing.bin" </dev/null); then echo 'FAIL: missing file accepted' >&2; exit 1; fi
expect 'Error: cannot load a nonempty binary'

name='enter dashboard from plain, no state changes on redraw'
pty 's\nt\nt\np\nh\nq\n' 'stty rows 24 cols 80; ./build/x86studio'
expect 'x86 STUDIO / v0.9.0 / 8086 DEBUGGER'
expect 'IP=0003'
expect 'TRACE COUNT=00000001 IP=0000 OP=B8 -> IP=0003'
reject 'TRACE COUNT=00000002'
echo 'PASS: all 10 TUI test groups'
