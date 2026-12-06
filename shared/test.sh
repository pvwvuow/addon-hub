#!/bin/sh
# Aurelia CI (generic repos): static checks, then the fake-client smoke test and every
# tests/t*.lua, each once with the Retail API set and once with the Classic/Forever API set.
set -e
HUB=$(cd "$(dirname "$0")" && pwd)
LUA=${LUA:-lua}
python3 "$HUB/check.py"
for flavor in retail classic; do
  FLAVOR=$flavor $LUA "$HUB/wow.lua" smoke
  for t in tests/t[0-9]*.lua; do
    [ -f "$t" ] || continue
    FLAVOR=$flavor $LUA "$HUB/wow.lua" "$t"
  done
done
echo "all tests passed"
