#!/bin/sh
# Generuje zestaw obrazów bootowalnych do ręcznej weryfikacji w emulatorze.
# Wynik ląduje w test-images/ i nie jest częścią testów automatycznych -
# tego, czy Atari faktycznie wystartuje, nie da się sprawdzić skryptem.
#
#   tests/make-boot-images.sh

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOL="$ROOT/bin/atrtool"
LIB="$ROOT/Library/dos"
OUT="$ROOT/test-images"

MYDOS_TEMPLATE="${MYDOS_TEMPLATE:-$HOME/Downloads/Mydos 4.50.atr}"
SPARTA_TEMPLATE="$LIB/SpartaDOS_3.2g_720K.atr"
SPARTA_SD_TEMPLATE="$LIB/SpartaDOS_3.2g_with_DOS.atr"

mkdir -p "$OUT"
rm -f "$OUT"/*.atr

# AtariWiki udostępnia źródła MyDOS-a, ale nie obraz z zainstalowanym DOS-em,
# więc wzorzec MyDOS musi dostarczyć użytkownik. Bez niego generujemy tylko
# zestaw SpartaDOS - to lepsze niż przerwanie całego skryptu.
HAVE_MYDOS=1
if [ ! -f "$MYDOS_TEMPLATE" ]; then
    HAVE_MYDOS=0
    echo "UWAGA: brak wzorca MyDOS ($MYDOS_TEMPLATE)." >&2
    echo "       Obrazy MyDOS zostaną pominięte. Wskaż własny obraz przez:" >&2
    echo "       MYDOS_TEMPLATE=/ścieżka/do/mydos.atr tests/make-boot-images.sh" >&2
    echo >&2
fi

# Plik przykładowy, żeby było widać, że dysk ma treść.
printf 'Test obrazu ATR\233' >"$OUT/readme.txt"

make_image() {
    NAME="$1"; GEO="$2"; FS="$3"; TEMPLATE="$4"
    IMG="$OUT/$NAME"
    "$TOOL" create "$IMG" "$GEO" >/dev/null || return 1
    if [ "$FS" = "sparta" ]; then
        "$TOOL" format "$IMG" sparta "$(echo "$NAME" | cut -c1-8)" >/dev/null
    else
        "$TOOL" format "$IMG" mydos >/dev/null
    fi
    "$TOOL" installdos "$IMG" "$TEMPLATE" >"$OUT/$NAME.log" 2>&1
    "$TOOL" add "$IMG" "$OUT/readme.txt" README.TXT >/dev/null 2>&1
    "$TOOL" mkdir "$IMG" TESTDIR >/dev/null 2>&1
    "$TOOL" add "$IMG" "$OUT/readme.txt" TESTDIR/INSIDE.TXT >/dev/null 2>&1
    printf '%-26s %s\n' "$NAME" "$("$TOOL" list "$IMG" | head -1 | sed 's/^[^:]*: //')"
}

if [ "$HAVE_MYDOS" = "1" ]; then echo "Wzorzec MyDOS:     $MYDOS_TEMPLATE"; fi
echo "Wzorzec SpartaDOS: $SPARTA_TEMPLATE"
echo

# Dyskietki o standardowej geometrii służą jako próba kontrolna: jeśli one nie
# startują, problem jest w przenoszeniu DOS-a, a nie w obsłudze dużych dysków.
if [ "$HAVE_MYDOS" = "1" ]; then
    make_image "mydos-sd-90k.atr"    sd  mydos  "$MYDOS_TEMPLATE"
    make_image "mydos-dd-180k.atr"   dd  mydos  "$MYDOS_TEMPLATE"
    make_image "mydos-8m.atr"        8m  mydos  "$MYDOS_TEMPLATE"
    make_image "mydos-16m.atr"       16m mydos  "$MYDOS_TEMPLATE"
fi

make_image "sparta-sd-90k.atr"   sd  sparta "$SPARTA_SD_TEMPLATE"
make_image "sparta-dd-180k.atr"  dd  sparta "$SPARTA_TEMPLATE"
make_image "sparta-8m.atr"       8m  sparta "$SPARTA_TEMPLATE"
make_image "sparta-16m.atr"      16m sparta "$SPARTA_TEMPLATE"

rm -f "$OUT/readme.txt"
echo
echo "Obrazy w $OUT (logi instalacji DOS-a w plikach .log)"
echo "Co sprawdzić w emulatorze: docs/EMULATOR-TESTING.md"
