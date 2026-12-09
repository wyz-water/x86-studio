#!/bin/sh
# Close the desktop client before running (make clean removes its temp guest files).
set -eu
cd "$(dirname "$0")/.."
make clean
make test
if command -v node >/dev/null 2>&1; then
    node --test desktop/bridge.test.cjs desktop/release.test.cjs
else
    printf '%s\n' 'Node not found inside WSL. Run npm test from desktop/ in Windows CMD.'
fi
