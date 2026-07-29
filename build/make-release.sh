#!/bin/sh
# Składa pakiet wydania do release/: binarki atrtool i wtyczkę WCX.
#
#   FPC_CROSS_ROOT=~/fpc-cross build/make-release.sh [wersja]
#
# Bez FPC_CROSS_ROOT powstaną tylko binarki dla systemu, na którym stoisz -
# wersje dla Windows wymagają cross-kompilatora FPC (patrz README, "Building").
#
# Wersję domyślnie czytamy ze stałej ToolVersion w src/cli/atrtool.dpr, żeby
# nazwa pliku nie rozjechała się z tym, co pokazuje "atrtool" bez argumentów.
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/release"

VERSION="$1"
if [ -z "$VERSION" ]; then
    VERSION="$(sed -n "s/^  ToolVersion = '\([^']*\)';/\1/p" "$ROOT/src/cli/atrtool.dpr")"
fi
if [ -z "$VERSION" ]; then
    echo "Nie udało się ustalić wersji - podaj ją argumentem." >&2
    exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"

echo "Wydanie $VERSION"
echo

# --- binarka dla systemu, na którym budujemy --------------------------------
"$ROOT/build/build.sh" >/dev/null
case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)  HOST_NAME="atrtool-$VERSION-macos-arm64" ;;
    Darwin-x86_64) HOST_NAME="atrtool-$VERSION-macos-x86_64" ;;
    Linux-x86_64)  HOST_NAME="atrtool-$VERSION-linux-x86_64" ;;
    Linux-aarch64) HOST_NAME="atrtool-$VERSION-linux-arm64" ;;
    *)             HOST_NAME="atrtool-$VERSION-$(uname -s)-$(uname -m)" ;;
esac
cp "$ROOT/bin/atrtool" "$OUT/$HOST_NAME"
chmod +x "$OUT/$HOST_NAME"
echo "  + $HOST_NAME"

# --- natywna wtyczka dla Double Commandera ----------------------------------
"$ROOT/build/build-wcx-native.sh" >/dev/null 2>&1
case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)  WCX_NAME="AtrWcx-$VERSION-macos-arm64.wcx" ;;
    Darwin-x86_64) WCX_NAME="AtrWcx-$VERSION-macos-x86_64.wcx" ;;
    Linux-x86_64)  WCX_NAME="AtrWcx-$VERSION-linux-x86_64.wcx" ;;
    *)             WCX_NAME="AtrWcx-$VERSION-$(uname -s)-$(uname -m).wcx" ;;
esac
if [ -f "$ROOT/bin/AtrWcx.wcx" ]; then
    # Sprawdzamy, czy wtyczka jest odnajdywalna dynamicznie - bez tego menedżer
    # plików wczyta bibliotekę, ale nie znajdzie w niej ani jednej funkcji.
    if "$ROOT/bin/wcx-loadcheck" "$ROOT/bin/AtrWcx.wcx" >/dev/null 2>&1; then
        cp "$ROOT/bin/AtrWcx.wcx" "$OUT/$WCX_NAME"
        echo "  + $WCX_NAME (wtyczka do Double Commandera)"
    else
        echo "  ! natywna wtyczka nie przechodzi wcx-loadcheck - pomijam" >&2
    fi
fi

# --- Windows: atrtool i wtyczka ---------------------------------------------
if [ -n "$FPC_CROSS_ROOT" ]; then
    CROSS="$(find "$FPC_CROSS_ROOT" -name ppcrossx64 -type f 2>/dev/null | head -1)"
    UNITS="$(find "$FPC_CROSS_ROOT" -type d -name rtl -path "*x86_64-win64*" 2>/dev/null | head -1)"
    if [ -n "$CROSS" ] && [ -n "$UNITS" ]; then
        UNIT_BASE="$(dirname "$UNITS")"
        UNIT_FLAGS=""
        for D in "$UNIT_BASE"/*; do
            [ -d "$D" ] && UNIT_FLAGS="$UNIT_FLAGS -Fu$D"
        done

        mkdir -p "$ROOT/units/win64-cli"
        # shellcheck disable=SC2086
        "$CROSS" -Twin64 -Mdelphi -Sh -O2 -vew $UNIT_FLAGS \
            -Fu"$ROOT/src/core" -FU"$ROOT/units/win64-cli" -FE"$ROOT/bin" \
            -oatrtool.exe "$ROOT/src/cli/atrtool.dpr" >/dev/null
        cp "$ROOT/bin/atrtool.exe" "$OUT/atrtool-$VERSION-windows-x64.exe"
        echo "  + atrtool-$VERSION-windows-x64.exe"

        "$ROOT/build/build-wcx.sh" win64 >/dev/null
        cp "$ROOT/bin/AtrWcx.wcx64" "$ROOT/dist/"
        (cd "$ROOT/dist" && rm -f "AtrWcx-$VERSION.zip" &&
         zip -q "AtrWcx-$VERSION.zip" AtrWcx.wcx64 pluginst.inf)
        cp "$ROOT/dist/AtrWcx-$VERSION.zip" "$OUT/"
        echo "  + AtrWcx-$VERSION.zip (wtyczka do Total Commandera)"
    else
        echo "  ! w $FPC_CROSS_ROOT nie ma cross-kompilatora na win64 - pomijam Windows" >&2
    fi
else
    echo "  ! FPC_CROSS_ROOT nie ustawione - pomijam binarki dla Windows" >&2
fi

# --- sumy kontrolne ----------------------------------------------------------
cd "$OUT"
if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 * >SHA256SUMS.txt
elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum * >SHA256SUMS.txt
fi

echo
echo "Zawartość $OUT:"
ls -1 "$OUT" | sed 's/^/  /'
echo
echo "Wrzuć te pliki jako załączniki wydania $VERSION na GitHubie."
