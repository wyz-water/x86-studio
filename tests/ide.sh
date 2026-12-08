#!/bin/sh
# Integration tests of the in-process assembler + line editor + debugger.
set -eu
cd "$(dirname "$0")/.."
exe=./build/x86studio
asm=./build/x86asm
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
count=0
name=initial
pass() { count=$((count+1)); }
fail() { printf 'FAIL [IDE: %s]: %s\n%s\n' "$name" "$*" "${output:-}" >&2; exit 1; }
expect() { printf '%s\n' "$output" | grep -F -- "$1" >/dev/null || fail "expected $1"; }
reject() { if printf '%s\n' "$output" | grep -F -- "$1" >/dev/null; then fail "unexpected $1"; fi; }
run() { output=$(printf '%b' "$1" | timeout 15s "$exe" --ide ${2:-}); }

name='append, list, assemble, export, save and run'
run "a\nbits 16\nmov ax,5\nmov bx,3\nadd ax,bx\nhlt\n.end\nl\n\nb\nm\ns\n$tmp/new source.asm\nz\n$tmp/new.bin\nr\nq\n"
expect '1: bits 16'
expect '4: add ax,bx'
expect 'OK: assembled guest machine code. Bytes=9'
expect '0000: B8 05 00 BB 03 00 01 D8 F4'
expect 'Source saved.'
expect 'Machine code exported.'
expect 'STATUS=HALTED'
expect 'AX=0008'
expect 'Goodbye.'
"$asm" "$tmp/new source.asm" "$tmp/cli.bin" >/dev/null
cmp "$tmp/new.bin" "$tmp/cli.bin" || fail 'CLI and in-process encoding differ'
pass

name='recover from parser failures and reject stale machine code'
run 'a\nmov al,999\nhlt\n.end\nb\nm\ne\n1\nmov al,7\nb\nm\ne\n1\nmov al,8\nm\nr\nq\ny\n'
expect 'Error at line 1: invalid number or immediate out of range'
expect 'No current machine code. Assemble source first (b).'
expect '0000: B0 07 F4'
expect 'AX=0008'
expect 'STATUS=HALTED'
pass

name='duplicate label error unwinds and symbol state resets between passes/builds'
run 'a\nstart: mov cx,1\nstart: hlt\n.end\nb\ne\n2\nhlt\nb\nb\nn\ny\na\njmp start\nhlt\n.end\nb\ne\n1\nstart: mov ax,2\nb\nr\nq\ny\n'
expect 'Error at line 2: invalid or duplicate label'
expect 'Error at line 1: undefined label'
expect 'AX=0002'
[ "$(printf '%s\n' "$output" | grep -c 'OK: assembled guest machine code')" -ge 4 ] || fail 'repeat build failed'
pass

name='replace and delete line, blank lines, invalid line numbers, paged listing'
run 'a\nmov ax,1\nmov bx,2\nadd ax,bx\nhlt\n.end\nd\n99\ne\n1\nmov ax,7\nd\n2\ne\n2\n\nl\n2\nb\nr\nq\ny\n'
expect 'Invalid line number.'
expect '2: '
expect '3: hlt'
expect 'AX=0007'
pass

name='CRLF source normalization, missing final LF and spaces in paths'
printf 'bits 16\r\nmov ax,42\r\nhlt' > "$tmp/in source.asm"
run "o\n$tmp/in source.asm\nl\n1\ns\n$tmp/normalized.asm\nr\nq\n"
expect 'Source opened.'
expect '2: mov ax,42'
expect 'AX=002A'
printf 'bits 16\nmov ax,42\nhlt\n' > "$tmp/expected.asm"
cmp "$tmp/expected.asm" "$tmp/normalized.asm" || fail 'normalization failed'
pass

name='reject NUL, control character, oversized file, FIFO and missing file without losing source'
printf 'mov ax,9\n\000hlt\n' > "$tmp/bad.asm"
printf '\033[2Jhlt\n' > "$tmp/control.asm"
head -c 262145 /dev/zero > "$tmp/large.asm"
mkfifo "$tmp/fifo"
run "o\n$tmp/in source.asm\no\n$tmp/bad.asm\no\n$tmp/control.asm\no\n$tmp/large.asm\no\n$tmp/fifo\no\n$tmp/missing.asm\nr\nq\n"
[ "$(printf '%s\n' "$output" | grep -c 'Source unchanged')" -eq 5 ] || fail 'invalid sources accepted'
expect 'AX=002A'
pass

name='confirm overwrite, atomic replacement, refuse symlink and preserve target'
printf 'keep-me\n' > "$tmp/existing.asm"
ln -s "$tmp/existing.asm" "$tmp/symlink.asm"
run "a\nmov ax,123\nhlt\n.end\ns\n$tmp/existing.asm\nn\ns\n$tmp/symlink.asm\nq\nq\ny\n"
expect 'File exists. Replace regular file?'
expect 'Cancelled.'
expect 'Error: cannot save file'
[ "$(cat "$tmp/existing.asm")" = keep-me ] || fail 'file overwritten without confirmation'
[ -L "$tmp/symlink.asm" ] || fail 'symlink modified'
run "a\nmov ax,123\nhlt\n.end\ns\n$tmp/existing.asm\ny\nq\nq\n"
expect 'Source saved.'
printf 'mov ax,123\nhlt\n' > "$tmp/expected-overwrite.asm"
cmp "$tmp/existing.asm" "$tmp/expected-overwrite.asm" || fail 'overwrite failed'
[ -z "$(find "$tmp" -name '*.x86studio.tmp' -print)" ] || fail 'temporary file leaked'
pass

name='unsaved change confirmation, cancel new/open, source persists across views'
run "a\nmov ax,9\nhlt\n.end\nn\nn\no\nn\nq\ni\nl\n1\nq\nq\nn\nr\nq\ny\n"
expect 'Unsaved source changes. Discard?'
expect '1: mov ax,9'
expect 'Unsaved source changes. Quit application?'
expect 'AX=000F' # q returned without replacing the original guest
pass

name='failed build leaves loaded guest, successful build clears old breakpoints and resets state'
output=$(printf 'b\n0006\nr\ni\na\nmov al,999\nhlt\n.end\ng\nq\nl\ns\ni\ne\n1\nmov ax,42\ng\nl\nr\nq\ny\n' | timeout 15s "$exe")
expect 'BREAKPOINT HIT at IP=0006'
expect 'Error at line 1:'
expect '  0006'
expect 'AX=0005'
expect 'OK: loaded assembled guest image; CPU and breakpoints reset.'
expect '  (none)'
expect 'AX=002A'
pass

name='embedded library: all examples build in one process and match independent assembler'
# A clean directory demonstrates that built-in source does not rely on cwd.
root=$(pwd)
# Match the fixed IDE menu order, not user-created files in examples/.
builtin_examples='examples/bios_hello.asm examples/branch.asm examples/dos_greet.asm examples/factorial.asm examples/flags.asm examples/keyboard.asm examples/memory.asm examples/muldiv.asm examples/segments.asm examples/segstack.asm examples/signed.asm examples/strings.asm examples/sum.asm'
mkdir "$tmp/other"
{
  n=0
  for src in $builtin_examples; do
    n=$((n+1))
    printf 'f\n'
    [ "$n" -eq 1 ] || printf 'y\n'
    printf '%s\nb\nz\n%s/%s.bin\n' "$n" "$tmp/other" "$(basename "$src" .asm)"
  done
  printf 'q\nq\ny\n'
} > "$tmp/commands"
output=$(cd "$tmp/other" && timeout 15s "$root/build/x86studio" --ide < "$tmp/commands")
expect '13: sum.asm'
for src in $builtin_examples; do
    base=$(basename "$src" .asm)
    cmp "$tmp/other/$base.bin" "build/self/$base.bin" || fail "$base mismatch"
done
pass

name='in-process assembly and segmented guest keyboard/display interaction'
run 'f\n3\nr\nv\nk\nStudent\nr\nv\nq\ny\n' '--segmented'
expect 'STATUS=WAIT_INPUT'
expect 'Name: Student'
expect 'Hello, Student'
expect 'GUEST EXIT CODE=00'
pass

name='line length rejection, bounded listing and capacity protection'
# A long comment can be loaded but the listing is clipped; a pasted line >1024 is rejected.
{ printf ';'; head -c 262141 /dev/zero | tr '\000' a; printf '\n'; } > "$tmp/nearmax.asm"
run "o\n$tmp/nearmax.asm\nl\n\na\nhlt\n.end\nq\nq\n"
expect 'Source capacity reached'
expect ' ...'
expect 'SOURCE bytes=262143'
output=$({ printf 'a\n'; head -c 1025 /dev/zero | tr '\000' x; printf '\nhlt\n.end\nb\nm\nq\nq\ny\n'; } | timeout 15s "$exe" --ide)
expect 'Invalid input (ASCII text, max 1024 bytes per input line).'
expect '0000: F4'
pass

name='TUI and IDE switch in actual PTY'
esc=$(printf '\033')
raw=$(printf 'a\nmov ax,5\nhlt\n.end\ng\ns\ni\nl\n1\nq\nr\nq\ny\n' | timeout 15s script -q -e -c 'stty rows 25 cols 100; ./build/x86studio --ide --tui' /dev/null)
output=$(printf '%s' "$raw" | sed "s/${esc}\\[[0-9;]*[mHJK]//g" | tr -d '\r')
expect 'SOURCE IDE'
expect 'x86 STUDIO / v0.8.0 / 8086 DEBUGGER'
expect 'AX=*0005'
expect '1: mov ax,5'
expect 'STATUS=HALTED'
expect 'Goodbye.'
pass

printf 'PASS: all %s IDE test groups\n' "$count"
