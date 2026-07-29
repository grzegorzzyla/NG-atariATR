#!/bin/sh
# Buduje natywną wtyczkę WCX dla Double Commandera (macOS/Linux) oraz programy
# testowe: wcx-harness (logika wtyczki, linkowana statycznie) i wcx-loadcheck
# (wczytanie dynamiczne tą samą drogą, którą idzie menedżer plików).
#
# Wynikiem jest bin/AtrWcx.wcx - Double Commander używa rozszerzenia .wcx także
# dla bibliotek natywnych, tak jak własne wtyczki (plugins/wcx/zip/zip.wcx).
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/bin"
UNITS="$ROOT/units/native"

mkdir -p "$OUT" "$UNITS"

fpc -Mdelphi -Sh -O2 -vewnh \
    -Fu"$ROOT/src/core" -Fu"$ROOT/src/plugin" \
    -FU"$UNITS" -FE"$OUT" -o"AtrWcx.wcx" \
    "$ROOT/src/plugin/AtrWcx.lpr"

fpc -Mdelphi -Sh -O2 -vewnh \
    -Fu"$ROOT/src/core" -Fu"$ROOT/src/plugin" \
    -FU"$UNITS" -FE"$OUT" -o"wcx-harness" \
    "$ROOT/tests/wcx-harness.lpr"

fpc -Mdelphi -Sh -O2 -vewnh \
    -Fu"$ROOT/src/plugin" \
    -FU"$UNITS" -FE"$OUT" -o"wcx-loadcheck" \
    "$ROOT/tests/wcx-loadcheck.lpr"

echo "Zbudowano: $OUT/AtrWcx.wcx, $OUT/wcx-harness, $OUT/wcx-loadcheck"
