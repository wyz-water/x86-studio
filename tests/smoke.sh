#!/bin/sh
# Black-box regression tests. No high-level language runtime required.
set -eu
cd "$(dirname "$0")/.."
exe=./build/x86studio
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

expect() {
    if ! printf '%s\n' "$output" | grep -F -- "$1" >/dev/null; then
        printf 'FAIL: expected %s\n%s\n' "$1" "$output" >&2
        exit 1
    fi
}

output=$(printf 'r\nq\n' | "$exe")
expect 'STATUS=HALTED'
expect 'AX=000F  CX=0000  DX=0000  BX=000F'
expect 'SP=FFFE'
expect 'IP=000E  FLAGS=0046  COUNT=00000014'

output=$(printf 's\nx\nq\n' | "$exe")
expect 'IP=0003  FLAGS=0002  COUNT=00000001'
expect 'IP=0000  FLAGS=0002  COUNT=00000000'

output=$(printf 'r\nq\n' | "$exe" build/examples/sum.bin)
expect 'STATUS=HALTED'
expect 'AX=000F  CX=0000  DX=0000  BX=000F'

output=$(printf 'r\nq\n' | "$exe" build/examples/flags.bin)
expect 'AX=0000'
expect 'FLAGS=0057'

output=$(printf 'r\nq\n' | "$exe" build/examples/branch.bin)
expect 'AX=0000  CX=0000  DX=0007  BX=0003'
expect 'FLAGS=0046'

printf '\140' > "$tmp/opcode.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/opcode.bin")
expect 'STATUS=FAULT  unsupported opcode'
expect 'IP=0000'

printf '\270' > "$tmp/truncated.bin"
output=$(printf 's\nq\n' | "$exe" "$tmp/truncated.bin")
expect 'STATUS=FAULT  instruction fetch outside loaded code'
expect 'IP=0000'

# C7 /1 is unsupported; memory operands themselves are now supported.
printf '\307\310\000\020' > "$tmp/modrm.bin"
output=$(printf 's\nq\n' | "$exe" "$tmp/modrm.bin")
expect 'STATUS=FAULT  unsupported ModR/M extension'
expect 'IP=0000'

printf '\353\376' > "$tmp/loop.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/loop.bin")
expect 'Run budget reached'
expect 'IP=0000  FLAGS=0002  COUNT=00002710'

: > "$tmp/empty.bin"
if output=$("$exe" "$tmp/empty.bin" </dev/null); then
    echo 'FAIL: empty program accepted' >&2
    exit 1
fi
expect 'Error: cannot load a nonempty binary'
dd if=/dev/zero of="$tmp/large.bin" bs=32769 count=1 2>/dev/null
if output=$("$exe" "$tmp/large.bin" </dev/null); then
    echo 'FAIL: oversized program accepted' >&2
    exit 1
fi

expect 'Error: cannot load a nonempty binary'

# Exercise both direction-bit encodings and carry preservation by INC/DEC.
# MOV AX,FFFF; MOV BX,1; ADD AX,BX (03 C3); INC BX; DEC BX;
# MOV CX,AX (8B C8); HLT. CF=1 preserved, ZF=0, PF=0, flags=0003.
printf '\270\377\377\273\001\000\003\303\103\113\213\310\364' > "$tmp/direction.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/direction.bin")
expect 'AX=0000  CX=0000  DX=0000  BX=0001'
expect 'FLAGS=0003'

# Original 8086 PUSH SP, followed by POP AX.
printf '\124\130\364' > "$tmp/pushsp.bin"
output=$(printf 'r\nq\n' | "$exe" "$tmp/pushsp.bin")
expect 'AX=FFFC'
expect 'SP=FFFE'

echo 'PASS: all smoke tests'
