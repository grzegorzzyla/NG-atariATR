#!/bin/sh
# Buduje wtyczkę WCX jako bibliotekę natywną (macOS/Linux) razem z harnessem
# testowym. Sama wtyczka działa docelowo jako DLL na Windows, ale logika jest
# ta sama - dzięki natywnej wersji można ją przetestować tutaj.
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/bin"
UNITS="$ROOT/units/native"

mkdir -p "$OUT" "$UNITS"

case "$(uname -s)" in
    Darwin) SUFFIX=dylib ;;
    *)      SUFFIX=so ;;
esac

fpc -Mdelphi -Sh -O2 -vewnh \
    -Fu"$ROOT/src/core" -Fu"$ROOT/src/plugin" \
    -FU"$UNITS" -FE"$OUT" -o"AtrWcx.$SUFFIX" \
    "$ROOT/src/plugin/AtrWcx.lpr"

fpc -Mdelphi -Sh -O2 -vewnh \
    -Fu"$ROOT/src/core" -Fu"$ROOT/src/plugin" \
    -FU"$UNITS" -FE"$OUT" -o"wcx-harness" \
    "$ROOT/tests/wcx-harness.lpr"

echo "Zbudowano: $OUT/AtrWcx.$SUFFIX oraz $OUT/wcx-harness"
