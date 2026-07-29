#!/bin/sh
# Budowanie wtyczki WFX do Total Commandera.
#
#   build/build-wfx.sh [win64|win32]
#
# Na Windows: wystarczy zainstalowany FPC (albo otwarcie src/plugin/AtrWfx.lpr
# w Lazarusie).
#
# Na macOS/Linux: potrzebny cross-kompilator FPC na Windows. Wskaż jego katalog
# instalacyjny zmienną FPC_CROSS_ROOT, np.
#
#   FPC_CROSS_ROOT=~/fpc-cross build/build-wfx.sh win64
#
# Jak taki cross-kompilator zbudować - patrz README, sekcja "Plugin WFX".
#
# Wynik: bin/AtrWfx.wfx64 albo bin/AtrWfx.wfx. Rozszerzenie ma znaczenie -
# Total Commander 32-bitowy ładuje .wfx, 64-bitowy .wfx64.
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-win64}"
OUT="$ROOT/bin"

case "$TARGET" in
    win64) CPU=x86_64; EXT=wfx64; CROSS_BIN=ppcrossx64 ;;
    win32) CPU=i386;   EXT=wfx;   CROSS_BIN=ppcross386 ;;
    *) echo "Nieznany cel: $TARGET (użyj win64 albo win32)" >&2; exit 2 ;;
esac

UNITS_OUT="$ROOT/units/$TARGET"
mkdir -p "$OUT" "$UNITS_OUT"

UNIT_FLAGS=""

if [ -n "$FPC_CROSS_ROOT" ]; then
    # Katalog z crossinstall: <root>/lib/fpc/<wersja>/
    COMPILER="$(find "$FPC_CROSS_ROOT" -name "$CROSS_BIN" -type f 2>/dev/null | head -1)"
    RTL="$(find "$FPC_CROSS_ROOT" -type d -name rtl -path "*$CPU-$TARGET*" 2>/dev/null | head -1)"
    if [ -z "$COMPILER" ] || [ -z "$RTL" ]; then
        echo "W $FPC_CROSS_ROOT nie ma $CROSS_BIN albo jednostek dla $CPU-$TARGET" >&2
        exit 1
    fi
    UNIT_BASE="$(dirname "$RTL")"
    for D in "$UNIT_BASE"/*; do
        [ -d "$D" ] && UNIT_FLAGS="$UNIT_FLAGS -Fu$D"
    done
elif command -v "$CROSS_BIN" >/dev/null 2>&1; then
    COMPILER="$CROSS_BIN"
elif command -v fpc >/dev/null 2>&1 && [ "$OS" = "Windows_NT" ]; then
    COMPILER=fpc
else
    cat >&2 <<EOF
Nie znaleziono kompilatora dla celu $TARGET.

Windows:      zainstaluj FPC/Lazarus i uruchom ten skrypt ponownie.
macOS/Linux:  zbuduj cross-kompilator i wskaż go zmienną, np.
                FPC_CROSS_ROOT=~/fpc-cross build/build-wfx.sh win64
              (instrukcja w README, sekcja "Plugin WFX")
EOF
    exit 1
fi

echo "Kompilator: $COMPILER"
echo "Cel:        $CPU-$TARGET -> $OUT/AtrWfx.$EXT"

# shellcheck disable=SC2086
"$COMPILER" \
    -T$TARGET \
    -Mdelphi \
    -Sh \
    -O2 \
    -vewnh \
    $UNIT_FLAGS \
    -Fu"$ROOT/src/core" \
    -Fu"$ROOT/src/plugin" \
    -FU"$UNITS_OUT" \
    -FE"$OUT" \
    -o"AtrWfx.$EXT" \
    "$ROOT/src/plugin/AtrWfx.lpr"

echo "Zbudowano: $OUT/AtrWfx.$EXT"
