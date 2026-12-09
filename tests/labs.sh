#!/bin/sh
# Execute the same new guest programs built by two independent assemblers.
set -eu
cd "$(dirname "$0")/.."
count=0
check() { printf '%s\n' "$output" | grep -F -- "$1" >/dev/null || { printf 'FAIL [lab %s/%s]: expected %s\n%s\n' "$kind" "$name" "$1" "$output" >&2; exit 1; }; }
run() { output=$(printf '%b' "$2" | ./build/x86studio --segmented "build/$kind/$1.bin"); name=$1; }
pass() { count=$((count+1)); }
for kind in examples self; do
    run bubble_sort 'r\nw\n20200\nq\n'; check 'STATUS=HALTED'; check 'AX=0001'; check 'PHYS[20200]: 01  00  02  00  03  00  04  00  05  00'; pass
    run binary_search 'r\nw\n20220\nq\n'; check 'STATUS=HALTED'; check 'AX=0005'; check 'PHYS[20220]: 05  00'; pass
    run fibonacci 'r\nw\n20200\nw\n20210\nq\n'; check 'STATUS=HALTED'; check 'AX=0037'; check 'PHYS[20200]: 00  00  01  00  01  00  02  00  03  00  05  00  08  00  0D  00'; check 'PHYS[20210]: 15  00  22  00'; pass
    run gcd 'r\nq\n'; check 'STATUS=HALTED'; check 'AX=0015'; pass
    run reverse_string 'r\nv\nw\n20200\nq\n'; check 'STATUS=HALTED'; check 'EDCBA'; check 'PHYS[20200]: 45  44  43  42  41'; pass
    run calculator 'r\nk\n7+8\nr\nv\nq\n'; check 'STATUS=WAIT_INPUT'; check 'GUEST EXIT CODE=00'; check '=15'; pass
    run calculator 'r\nk\n0+0\nr\nv\nq\n'; check 'GUEST EXIT CODE=00'; check '=0'; pass
    run calculator 'r\nk\n9+9\nr\nv\nq\n'; check 'GUEST EXIT CODE=00'; check '=18'; pass
    run calculator 'r\nk\n7*8\nr\nv\nq\n'; check 'GUEST EXIT CODE=01'; pass
    run calculator 'r\nk\n7+8x\nr\nv\nq\n'; check 'GUEST EXIT CODE=01'; pass
done
printf 'PASS: all %s comprehensive lab test groups\n' "$count"
