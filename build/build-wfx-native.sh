#!/bin/sh
# Buduje natywną wtyczkę systemu plików (WFX) dla Double Commandera na
# macOS/Linux oraz programy testowe do niej.
#
# Wynikiem jest bin/AtrWfx.wfx - Double Commander używa rozszerzenia .wfx także
# dla bibliotek natywnych.
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/bin"
UNITS="$ROOT/units/native"

mkdir -p "$OUT" "$UNITS"

fpc -Mdelphi -Sh -O2 -vewnh \
    -Fu"$ROOT/src/core" -Fu"$ROOT/src/plugin" \
    -FU"$UNITS" -FE"$OUT" -o"AtrWfx.wfx" \
    "$ROOT/src/plugin/AtrWfx.lpr"

fpc -Mdelphi -Sh -O2 -vewnh \
    -Fu"$ROOT/src/core" -Fu"$ROOT/src/plugin" \
    -FU"$UNITS" -FE"$OUT" -o"wfx-harness" \
    "$ROOT/tests/wfx-harness.lpr"

fpc -Mdelphi -Sh -O2 -vewnh \
    -Fu"$ROOT/src/plugin" \
    -FU"$UNITS" -FE"$OUT" -o"wfx-loadcheck" \
    "$ROOT/tests/wfx-loadcheck.lpr"

echo "Zbudowano: $OUT/AtrWfx.wfx, $OUT/wfx-harness, $OUT/wfx-loadcheck"
