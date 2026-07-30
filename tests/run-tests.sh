#!/bin/sh
# Testy rdzenia na prawdziwych obrazach.
#
#   tests/run-tests.sh [katalog_z_obrazami]
#
# Domyślnie skanuje ~/Downloads. Obrazy z niespójnym nagłówkiem (krótsze niż
# zapowiada nagłówek) raportowane są jako UCIĘTY i nie są traktowane jak błąd -
# dopełnianie zerami do pełnej geometrii jest zamierzone.
#
# Bez "set -e": nieudane polecenia są tu częścią testów (np. sprawdzamy, że
# zapis na pełną dyskietkę zgłasza brak miejsca), więc obsługujemy je sami.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORPUS="${1:-$HOME/Downloads}"
TOOL="$ROOT/bin/atrtool"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

"$ROOT/build/build.sh" >/dev/null
echo "atrtool zbudowany"
echo

# --- 1. Tworzenie obrazów dla wszystkich standardowych geometrii -------------
echo "== Test 1: tworzenie obrazów =="
FAIL1=0
for GEO in sd ed dd qd 512k 1m 2m 4m 8m 16m 65535x256 1040s 180K; do
    OUT="$TMP/test-$GEO.atr"
    if ! "$TOOL" create "$OUT" "$GEO" >"$TMP/create.log" 2>&1; then
        echo "  BŁĄD tworzenia $GEO:"; sed 's/^/    /' "$TMP/create.log"
        FAIL1=$((FAIL1 + 1))
        continue
    fi
    # Nowy obraz musi dać się wczytać i wrócić bajt w bajt.
    if ! "$TOOL" roundtrip "$OUT" | grep -q '^OK'; then
        echo "  BŁĄD round-tripu nowego obrazu $GEO"
        FAIL1=$((FAIL1 + 1))
        continue
    fi
    SIZE=$(wc -c <"$OUT" | tr -d ' ')
    printf '  %-10s %10s B  %s\n' "$GEO" "$SIZE" \
        "$("$TOOL" info "$OUT" | sed -n 's/.*kontener      : //p')"
done
echo "  niepowodzenia: $FAIL1"
echo

# --- 2. Round-trip całego korpusu -------------------------------------------
echo "== Test 2: round-trip obrazów z $CORPUS =="
find "$CORPUS" -iname '*.atr' -o -iname '*.xfd' >"$TMP/list.txt" 2>/dev/null || true
TOTAL=$(wc -l <"$TMP/list.txt" | tr -d ' ')
OK=0; TRUNC=0; DIFF=0; ERR=0
while IFS= read -r f; do
    OUT=$("$TOOL" roundtrip "$f" 2>&1) || true
    case "$OUT" in
        OK*)      OK=$((OK + 1)) ;;
        UCIĘTY*)  TRUNC=$((TRUNC + 1)); echo "  $OUT" ;;
        RÓŻNI*)   DIFF=$((DIFF + 1)); echo "  $OUT" ;;
        *)        ERR=$((ERR + 1)); echo "  $f -> $OUT" ;;
    esac
done <"$TMP/list.txt"
echo "  plików: $TOTAL | identyczne: $OK | ucięte: $TRUNC | różne: $DIFF | błędy: $ERR"
echo

# --- 3. Cykl życia systemu plików MyDOS -------------------------------------
echo "== Test 3: MyDOS - format, zapis, odczyt, usuwanie =="
FAIL3=0
check() {
    if [ "$1" = "0" ]; then
        printf '  OK   %s\n' "$2"
    else
        printf '  BŁĄD %s\n' "$2"
        FAIL3=$((FAIL3 + 1))
    fi
}

# Dane testowe: plik wielosektorowy, jednosektorowy i 1-bajtowy.
head -c 300000 /dev/urandom >"$TMP/big.bin"
head -c 100 /dev/urandom >"$TMP/small.bin"
printf 'A' >"$TMP/one.bin"

for GEO in sd dd 8m 16m; do
    IMG="$TMP/fs-$GEO.atr"
    rm -f "$IMG"
    "$TOOL" create "$IMG" "$GEO" >/dev/null
    "$TOOL" format "$IMG" mydos >/dev/null
    FREE0=$("$TOOL" list "$IMG" | sed -n 's/.*wolne \([0-9]*\) sektorów.*/\1/p')

    "$TOOL" add "$IMG" "$TMP/small.bin" SMALL.DAT >/dev/null 2>&1
    check $? "$GEO: dodanie pliku"
    "$TOOL" extract "$IMG" SMALL.DAT "$TMP/out-small.bin" >/dev/null 2>&1
    cmp -s "$TMP/small.bin" "$TMP/out-small.bin"
    check $? "$GEO: odczyt pliku bajtowo zgodny"

    "$TOOL" add "$IMG" "$TMP/one.bin" ONE.DAT >/dev/null 2>&1
    "$TOOL" extract "$IMG" ONE.DAT "$TMP/out-one.bin" >/dev/null 2>&1
    cmp -s "$TMP/one.bin" "$TMP/out-one.bin"
    check $? "$GEO: plik 1-bajtowy"

    # Plik 300 kB nie zmieści się na dyskietce (SD 90K, DD 180K) - tam
    # sprawdzamy, czy brak miejsca jest zgłaszany, a nie cicho ignorowany.
    if [ "$GEO" = "sd" ] || [ "$GEO" = "dd" ]; then
        if "$TOOL" add "$IMG" "$TMP/big.bin" BIG.DAT >/dev/null 2>&1; then
            check 1 "$GEO: brak miejsca powinien być zgłoszony"
        else
            check 0 "$GEO: brak miejsca zgłoszony poprawnie"
        fi
    else
        "$TOOL" add "$IMG" "$TMP/big.bin" BIG.DAT >/dev/null 2>&1
        "$TOOL" extract "$IMG" BIG.DAT "$TMP/out-big.bin" >/dev/null 2>&1
        cmp -s "$TMP/big.bin" "$TMP/out-big.bin"
        check $? "$GEO: plik 300000 B bajtowo zgodny"

        # Podkatalogi: MyDOS wymaga 8 kolejnych sektorów.
        "$TOOL" mkdir "$IMG" GAMES >/dev/null 2>&1
        check $? "$GEO: utworzenie podkatalogu"
        "$TOOL" add "$IMG" "$TMP/big.bin" GAMES/DEEP.DAT >/dev/null 2>&1
        "$TOOL" extract "$IMG" GAMES/DEEP.DAT "$TMP/out-deep.bin" >/dev/null 2>&1
        cmp -s "$TMP/big.bin" "$TMP/out-deep.bin"
        check $? "$GEO: plik w podkatalogu"
        "$TOOL" del "$IMG" GAMES/DEEP.DAT >/dev/null 2>&1
        "$TOOL" rmdir "$IMG" GAMES >/dev/null 2>&1
        check $? "$GEO: usunięcie podkatalogu"
        "$TOOL" del "$IMG" BIG.DAT >/dev/null 2>&1
    fi

    "$TOOL" del "$IMG" SMALL.DAT >/dev/null 2>&1
    "$TOOL" del "$IMG" ONE.DAT >/dev/null 2>&1
    FREE1=$("$TOOL" list "$IMG" | sed -n 's/.*wolne \([0-9]*\) sektorów.*/\1/p')
    if [ "$FREE0" = "$FREE1" ]; then
        check 0 "$GEO: bilans wolnych sektorów po usunięciu ($FREE0)"
    else
        check 1 "$GEO: bilans wolnych sektorów ($FREE0 -> $FREE1)"
    fi
done
echo "  niepowodzenia: $FAIL3"
echo

# --- 3b. Cykl życia systemu plików SpartaDOS ---------------------------------
echo "== Test 3b: SpartaDOS - format, zapis, odczyt, usuwanie =="
FAIL3B=0
checkb() {
    if [ "$1" = "0" ]; then
        printf '  OK   %s\n' "$2"
    else
        printf '  BŁĄD %s\n' "$2"
        FAIL3B=$((FAIL3B + 1))
    fi
}

for GEO in sd dd 8m 16m; do
    IMG="$TMP/sfs-$GEO.atr"
    rm -f "$IMG"
    "$TOOL" create "$IMG" "$GEO" >/dev/null
    "$TOOL" format "$IMG" sparta "T$GEO" >/dev/null 2>&1
    checkb $? "$GEO: formatowanie SDFS"
    FREE0=$("$TOOL" list "$IMG" | sed -n 's/.*wolne \([0-9]*\) sektorów.*/\1/p')

    "$TOOL" add "$IMG" "$TMP/small.bin" SMALL.DAT >/dev/null 2>&1
    "$TOOL" extract "$IMG" SMALL.DAT "$TMP/o-small.bin" >/dev/null 2>&1
    cmp -s "$TMP/small.bin" "$TMP/o-small.bin"
    checkb $? "$GEO: plik 100 B bajtowo zgodny"

    "$TOOL" add "$IMG" "$TMP/one.bin" ONE.DAT >/dev/null 2>&1
    "$TOOL" extract "$IMG" ONE.DAT "$TMP/o-one.bin" >/dev/null 2>&1
    cmp -s "$TMP/one.bin" "$TMP/o-one.bin"
    checkb $? "$GEO: plik 1-bajtowy"

    if [ "$GEO" = "sd" ] || [ "$GEO" = "dd" ]; then
        if "$TOOL" add "$IMG" "$TMP/big.bin" BIG.DAT >/dev/null 2>&1; then
            checkb 1 "$GEO: brak miejsca powinien być zgłoszony"
        else
            checkb 0 "$GEO: brak miejsca zgłoszony poprawnie"
        fi
    else
        # 300000 B to ponad 1100 sektorów danych, czyli kilka połączonych
        # sector map - najbardziej podatne na błędy miejsce SDFS.
        "$TOOL" add "$IMG" "$TMP/big.bin" BIG.DAT >/dev/null 2>&1
        "$TOOL" extract "$IMG" BIG.DAT "$TMP/o-big.bin" >/dev/null 2>&1
        cmp -s "$TMP/big.bin" "$TMP/o-big.bin"
        checkb $? "$GEO: plik 300000 B (łańcuch sector map)"

        "$TOOL" mkdir "$IMG" GAMES >/dev/null 2>&1
        checkb $? "$GEO: utworzenie podkatalogu"
        "$TOOL" add "$IMG" "$TMP/big.bin" GAMES/DEEP.DAT >/dev/null 2>&1
        "$TOOL" extract "$IMG" GAMES/DEEP.DAT "$TMP/o-deep.bin" >/dev/null 2>&1
        cmp -s "$TMP/big.bin" "$TMP/o-deep.bin"
        checkb $? "$GEO: plik w podkatalogu"
        "$TOOL" del "$IMG" GAMES/DEEP.DAT >/dev/null 2>&1
        "$TOOL" rmdir "$IMG" GAMES >/dev/null 2>&1
        checkb $? "$GEO: usunięcie podkatalogu"
        "$TOOL" del "$IMG" BIG.DAT >/dev/null 2>&1
    fi

    "$TOOL" del "$IMG" SMALL.DAT >/dev/null 2>&1
    "$TOOL" del "$IMG" ONE.DAT >/dev/null 2>&1
    FREE1=$("$TOOL" list "$IMG" | sed -n 's/.*wolne \([0-9]*\) sektorów.*/\1/p')
    if [ "$FREE0" = "$FREE1" ]; then
        checkb 0 "$GEO: bilans wolnych sektorów ($FREE0)"
    else
        checkb 1 "$GEO: bilans wolnych sektorów ($FREE0 -> $FREE1)"
    fi
done

# Rozrost katalogu przez granice sektorów: przy 256 B na sektor wpis nr 12
# zaczyna się w jednym sektorze, a kończy w następnym.
IMG="$TMP/sfs-dir.atr"
rm -f "$IMG"
"$TOOL" create "$IMG" dd >/dev/null
"$TOOL" format "$IMG" sparta DIRTEST >/dev/null
printf 'x' >"$TMP/tiny.bin"
i=1
while [ "$i" -le 30 ]; do
    "$TOOL" add "$IMG" "$TMP/tiny.bin" "F$i.TXT" >/dev/null 2>&1 || break
    i=$((i + 1))
done
COUNT=$("$TOOL" list "$IMG" | grep -c 'TXT')
if [ "$COUNT" = "30" ]; then
    checkb 0 "katalog rozrośnięty do 30 wpisów (przez granice sektorów)"
else
    checkb 1 "katalog: oczekiwano 30 wpisów, jest $COUNT"
fi
# Ponowne użycie skasowanego wpisu nie powinno wydłużać katalogu.
"$TOOL" del "$IMG" F5.TXT >/dev/null 2>&1
"$TOOL" add "$IMG" "$TMP/tiny.bin" REUSED.TXT >/dev/null 2>&1
COUNT=$("$TOOL" list "$IMG" | grep -c 'TXT')
if [ "$COUNT" = "30" ]; then
    checkb 0 "ponowne użycie skasowanego wpisu"
else
    checkb 1 "ponowne użycie wpisu: wpisów $COUNT, oczekiwano 30"
fi
echo "  niepowodzenia: $FAIL3B"
echo

# --- 3c. Nazwy 8.3: skracanie i determinizm ----------------------------------
echo "== Test 3c: skracanie nazw =="
FAIL3C=0
checkname() {
    # $1 obraz, $2 nazwa z dysku, $3 oczekiwana nazwa w obrazie
    printf 'dane' >"$TMP/nm-src"
    cp "$TMP/nm-src" "$TMP/$2"
    "$TOOL" add "$1" "$TMP/$2" >/dev/null 2>&1
    if "$TOOL" list "$1" | grep -q "[^A-Z0-9_]$3\( \|$\)"; then
        printf '  OK   %s -> %s\n' "$2" "$3"
    else
        printf '  BŁĄD %s -> %s (nie ma takiej nazwy w obrazie)\n' "$2" "$3"
        FAIL3C=$((FAIL3C + 1))
    fi
}

MIMG="$TMP/names-mydos.atr"
SIMG="$TMP/names-sparta.atr"
"$TOOL" create "$MIMG" 8m >/dev/null && "$TOOL" format "$MIMG" mydos >/dev/null
"$TOOL" create "$SIMG" 8m >/dev/null && "$TOOL" format "$SIMG" sparta TEST >/dev/null

# Sedno zmiany: końcówka cyfrowa przeżywa skracanie, bo to ona odróżnia pliki
# serii. Wcześniej wszystkie trzy dawały ZMIENNE0.WAV.
checkname "$MIMG" "zmienne_01.wav" "ZMIENN01.WAV"
checkname "$MIMG" "zmienne_02.wav" "ZMIENN02.WAV"
checkname "$MIMG" "zmienne_18.wav" "ZMIENN18.WAV"
# Para plików o tej samej bazie dostaje ten sam numer.
checkname "$MIMG" "zmienne_07.tap" "ZMIENN07.TAP"
# Długi ciąg cyfr: litery ustępują, zachowujemy końcowe cyfry.
checkname "$MIMG" "file_1234567890.wav" "FILE7890.WAV"
checkname "$MIMG" "1234567890.dat" "X4567890.DAT"
# Tabelka nazw z README - te muszą zostać bez zmian.
checkname "$MIMG" "my-file v2.txt" "MYFILEV2.TXT"
checkname "$MIMG" "2ndfile.dat" "X2NDFILE.DAT"
checkname "$MIMG" "moj_plik-2.dat" "MOJPLIK2.DAT"
checkname "$MIMG" "ŻÓŁW.TXT" "ZOLW.TXT"
# SpartaDOS ma luźniejsze reguły: podkreślenie i cyfra na starcie przechodzą.
checkname "$SIMG" "moj_plik-2.dat" "MOJ_PLI2.DAT"
checkname "$SIMG" "2ndfile.dat" "2NDFILE.DAT"
checkname "$SIMG" "1234567890.dat" "4567890.DAT"
checkname "$SIMG" "zmienne_01.wav" "ZMIENN01.WAV"

# Nazwy bez cyfr, różniące się dopiero za ósmym znakiem: indeks bierzemy ze
# skrótu nazwy źródłowej, więc muszą wyjść dwie różne nazwy.
DIMG="$TMP/names-det.atr"
"$TOOL" create "$DIMG" 8m >/dev/null && "$TOOL" format "$DIMG" mydos >/dev/null
printf 'dane' >"$TMP/bardzo dluga nazwa pliku.dokument"
printf 'dane' >"$TMP/bardzo dluga nazwa pliku bo czemu nie.dokument"
N1=$("$TOOL" add "$DIMG" "$TMP/bardzo dluga nazwa pliku.dokument" \
     | sed -n 's/.*-> \([A-Z0-9_.]*\).*/\1/p')
N2=$("$TOOL" add "$DIMG" "$TMP/bardzo dluga nazwa pliku bo czemu nie.dokument" \
     | sed -n 's/.*-> \([A-Z0-9_.]*\).*/\1/p')
if [ -n "$N1" ] && [ -n "$N2" ] && [ "$N1" != "$N2" ]; then
    printf '  OK   dwie długie nazwy bez cyfr rozdzielone (%s, %s)\n' "$N1" "$N2"
else
    printf '  BŁĄD długie nazwy bez cyfr: %s / %s\n' "$N1" "$N2"
    FAIL3C=$((FAIL3C + 1))
fi

# Determinizm: ta sama nazwa z dysku w innym obrazie musi dać tę samą nazwę 8.3.
# Bez tego powtórne skopiowanie jednego pliku z serii mogłoby nadpisać sąsiada.
EIMG="$TMP/names-det2.atr"
"$TOOL" create "$EIMG" 8m >/dev/null && "$TOOL" format "$EIMG" mydos >/dev/null
N3=$("$TOOL" add "$EIMG" "$TMP/bardzo dluga nazwa pliku bo czemu nie.dokument" \
     | sed -n 's/.*-> \([A-Z0-9_.]*\).*/\1/p')
if [ "$N2" = "$N3" ]; then
    printf '  OK   przypisanie nie zależy od obrazu ani kolejności (%s)\n' "$N3"
else
    printf '  BŁĄD determinizm: %s vs %s\n' "$N2" "$N3"
    FAIL3C=$((FAIL3C + 1))
fi
echo "  niepowodzenia: $FAIL3C"
echo

# --- 4. Odczyt systemów plików w całym korpusie ------------------------------
# Szukamy wyjątków i awarii, nie tego, że każdy obraz ma system plików -
# obrazy nieplikowe (własny loader w bootsektorach) są normalne i oczekiwane.
echo "== Test 4: odczyt katalogów w korpusie =="
WITHFS=0; NOFS=0; CRASH=0
while IFS= read -r f; do
    OUT=$("$TOOL" list "$f" -r 2>&1)
    RC=$?
    # Obrazy bez systemu plików nie są już błędem - atrtool wypisuje dla nich
    # opis, więc rozpoznajemy je po nagłówku tego opisu, a nie po kodzie wyjścia.
    if echo "$OUT" | grep -q "OBRAZ BEZ SYSTEMU PLIKÓW"; then
        NOFS=$((NOFS + 1))
    elif [ "$RC" = "0" ]; then
        WITHFS=$((WITHFS + 1))
    else
        CRASH=$((CRASH + 1))
        echo "  $(basename "$f"): $(echo "$OUT" | head -1)"
    fi
done <"$TMP/list.txt"
echo "  z systemem plików: $WITHFS | nieplikowe: $NOFS | inne błędy: $CRASH"
echo

# --- 5. Wtyczka WCX (symulacja Total Commandera) -----------------------------
echo "== Test 5: wtyczka WCX =="
FAIL5=0
if [ -d "$ROOT/test-images" ] && ls "$ROOT"/test-images/*.atr >/dev/null 2>&1; then
    "$ROOT/build/build-wcx-native.sh" >/dev/null 2>&1 || FAIL5=1
    if [ "$FAIL5" = "0" ]; then
        # Bierzemy obrazy, które faktycznie powstały - zestaw MyDOS wymaga
        # wzorca DOS-a, którego nie ma w świeżym klonie. Pracujemy na kopiach
        # w $TMP: harness modyfikuje obrazy, a fikstury muszą zostać nietknięte,
        # inaczej przerwany przebieg psuje następny.
        set --
        for IMG in "$ROOT"/test-images/*16m*.atr; do
            [ -f "$IMG" ] && cp "$IMG" "$TMP/" && set -- "$@" "$TMP/$(basename "$IMG")"
        done

        # Obraz bez systemu plików: świeżo utworzony i niesformatowany. Wtyczka
        # ma go otworzyć i pokazać wirtualny plik z opisem, a nie odbić błędem.
        RAW="$TMP/raw-nofs.atr"
        "$TOOL" create "$RAW" sd >/dev/null 2>&1 && set -- "$@" "$RAW"
        if [ "$#" -gt 0 ] && "$ROOT/bin/wcx-harness" "$@" >"$TMP/wcx.log" 2>&1; then
            grep -c '^  OK' "$TMP/wcx.log" | sed 's/^/  sprawdzeń OK: /'
            # Osobno: czy wtyczka daje się wczytać dynamicznie, tak jak robi to
            # menedżer plików. Na macOS to wyłapuje brak podkreślenia w nazwach
            # eksportowanych symboli - biblioteka wczytuje się wtedy bez błędu,
            # ale żadna funkcja nie jest odnajdywalna.
            if "$ROOT/bin/wcx-loadcheck" "$ROOT/bin/AtrWcx.wcx" "$1" \
                    >"$TMP/loadcheck.log" 2>&1; then
                echo "  wczytanie dynamiczne (jak w Double Commanderze): OK"
            else
                FAIL5=$((FAIL5 + 1))
                grep -E '^  BŁĄD|WYNIK' "$TMP/loadcheck.log" | sed 's/^/  /'
            fi
        else
            FAIL5=1
            grep -E '^  BŁĄD|Sprawdzeń' "$TMP/wcx.log" | sed 's/^/  /'
        fi
    fi
else
    echo "  pominięto - brak obrazów w test-images/ (uruchom tests/make-boot-images.sh)"
fi
echo "  niepowodzenia: $FAIL5"
echo

# --- 6. Wtyczka WFX (system plików) -------------------------------------------
echo "== Test 6: wtyczka WFX =="
FAIL6=0
if ls "$ROOT"/test-images/*16m*.atr >/dev/null 2>&1; then
    "$ROOT/build/build-wfx-native.sh" >/dev/null 2>&1 || FAIL6=1
    if [ "$FAIL6" = "0" ]; then
        # Wtyczka bierze listę obrazów z pliku wskazanego zmienną - harness
        # przygotowuje go sam.
        set --
        for IMG in "$ROOT"/test-images/*16m*.atr; do
            cp "$IMG" "$TMP/" && set -- "$@" "$TMP/$(basename "$IMG")"
        done
        if ATRWFX_CONFIG="$TMP/wfx-images.txt" "$ROOT/bin/wfx-harness" "$@" \
                >"$TMP/wfx.log" 2>&1; then
            grep -c '^  OK' "$TMP/wfx.log" | sed 's/^/  sprawdzeń OK: /'
        else
            FAIL6=1
            grep -E '^  BŁĄD|Sprawdzeń' "$TMP/wfx.log" | sed 's/^/  /'
        fi
        if "$ROOT/bin/wfx-loadcheck" "$ROOT/bin/AtrWfx.wfx" \
                >"$TMP/wfxload.log" 2>&1; then
            echo "  wczytanie dynamiczne: OK"
        else
            FAIL6=$((FAIL6 + 1))
            grep -E '^  BŁĄD|WYNIK' "$TMP/wfxload.log" | sed 's/^/  /'
        fi
    fi
else
    echo "  pominięto - brak obrazów w test-images/"
fi
echo "  niepowodzenia: $FAIL6"
echo

if [ "$FAIL1" -gt 0 ] || [ "$DIFF" -gt 0 ] || [ "$FAIL3" -gt 0 ] || \
   [ "$FAIL3B" -gt 0 ] || [ "$FAIL3C" -gt 0 ] || [ "$FAIL5" -gt 0 ] || \
   [ "$FAIL6" -gt 0 ]; then
    echo "WYNIK: NIEPOWODZENIE"
    exit 1
fi
echo "WYNIK: OK"
