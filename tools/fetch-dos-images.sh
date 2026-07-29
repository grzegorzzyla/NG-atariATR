#!/bin/sh
# Pobiera obrazy referencyjne DOS-ów oraz źródła MyDOS 4.51 (z oryginalnym
# TECH.DOC) do Library/dos/.
#
#   tools/fetch-dos-images.sh
#
# Pliki nie są trzymane w repozytorium, bo należą do osób trzecich - SpartaDOS X
# jest zresztą do dziś sprzedawany komercyjnie. Wszystko pochodzi z publicznych
# załączników AtariWiki i służy jako materiał do testów oraz jako wzorce DOS-a
# dla "atrtool installdos".

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/Library/dos"
WIKI="https://atariwiki.org/wiki/attach"

mkdir -p "$OUT"
cd "$OUT" || exit 1

FAILED=0

fetch() {
    PAGE="$1"
    NAME="$2"
    TARGET="$3"
    if [ -f "$TARGET" ]; then
        printf '  = %s\n' "$TARGET"
        return 0
    fi
    if curl -sfSL -o "$TARGET" "$WIKI/$PAGE/$NAME"; then
        printf '  + %s\n' "$TARGET"
    else
        printf '  ! nie pobrano: %s\n' "$TARGET" >&2
        rm -f "$TARGET"
        FAILED=$((FAILED + 1))
    fi
}

echo "Atari DOS 2.x:"
D2="Atari%20DOS%202"
fetch "$D2" "Atari%20DOS%20II%20Vers.%202.0S.atr" "Atari DOS II Vers. 2.0S.atr"
fetch "$D2" "Atari%20DOS%20II%20Vers.%202.0D.atr" "Atari DOS II Vers. 2.0D.atr"
fetch "$D2" "Atari%20DOS%20II%20Vers.%202.5.atr"  "Atari DOS II Vers. 2.5.atr"
fetch "$D2" "DOS%202.0S%20enhanced.atr"           "DOS 2.0S enhanced.atr"
fetch "$D2" "DOS_2.75_SD.atr"                     "DOS_2.75_SD.atr"
fetch "$D2" "DOS_2.75_MD.atr"                     "DOS_2.75_MD.atr"
fetch "$D2" "SSDD128%20DOS%20XE.atr"              "SSDD128 DOS XE.atr"
fetch "$D2" "SSDD256%20DOS%20XE.atr"              "SSDD256 DOS XE.atr"
fetch "$D2" "90KB.atr"                            "90KB.atr"
fetch "$D2" "130KB.atr"                           "130KB.atr"
fetch "$D2" "180KB.atr"                           "180KB.atr"
fetch "$D2" "360KB.atr"                           "360KB.atr"

echo "MyDOS:"
fetch "MyDOS" "720K%20MyDOS-2.atr" "720K MyDOS-2.atr"
fetch "MyDOS" "Mydos451.zip"       "Mydos451.zip"
if [ -f "Mydos451.zip" ] && [ ! -d "mydos451" ]; then
    if unzip -o -q "Mydos451.zip" -d mydos451; then
        echo "  + mydos451/ (źródła i TECH.DOC)"
    fi
fi

echo "SpartaDOS:"
SD="SpartaDOS"
fetch "$SD" "SpartaDOS_3.2g_with_DOS.atr"      "SpartaDOS_3.2g_with_DOS.atr"
fetch "$SD" "Spartados_3.2g.atr"               "Spartados_3.2g.atr"
fetch "$SD" "SpartaDOS_3.2g_720K.atr"          "SpartaDOS_3.2g_720K.atr"
fetch "$SD" "SpartaDOS_3.2g_720K_empty.atr"    "SpartaDOS_3.2g_720K_empty.atr"
fetch "$SD" "SpartaDOS_X_4.48_92K_empty.atr"   "SpartaDOS_X_4.48_92K_empty.atr"
fetch "$SD" "SpartaDOS_X_4.48_720K_empty.atr"  "SpartaDOS_X_4.48_720K_empty.atr"

echo
if [ "$FAILED" -gt 0 ]; then
    echo "Nie pobrano $FAILED plików - AtariWiki mogła zmienić nazwy załączników." >&2
    exit 1
fi
echo "Gotowe. Obrazy w $OUT"
echo "Wzorzec DOS-a dla obrazów bootowalnych, np.:"
echo "  bin/atrtool installdos nowy.atr \"$OUT/SpartaDOS_3.2g_720K.atr\""
