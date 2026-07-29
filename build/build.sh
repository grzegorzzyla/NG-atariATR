#!/bin/sh
# Budowanie atrtool przez Free Pascal (macOS/Linux) - do testów rdzenia.
# Wersja Delphi (GUI + plugin TC) budowana jest osobno na Windows.
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/bin"
UNITS="$ROOT/units"

mkdir -p "$OUT" "$UNITS"

fpc \
  -Mdelphi \
  -Sh \
  -O2 \
  -gl \
  -vewnh \
  -Fu"$ROOT/src/core" \
  -FU"$UNITS" \
  -FE"$OUT" \
  -o"atrtool" \
  "$ROOT/src/cli/atrtool.dpr"

echo "Zbudowano: $OUT/atrtool"
