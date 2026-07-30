# atariATR

Narzędzia do obrazów dyskietek Atari 8-bit — w tym obrazów **16 MB**
(65535 × 256 B) w formacie **MyDOS** i **SpartaDOS**, z pełną obsługą
podkatalogów.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![Free Pascal](https://img.shields.io/badge/Free%20Pascal-3.2.2-orange.svg)
![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-lightgrey.svg)

*[English version](README.md)*

## Pobieranie

Do każdego [wydania](../../releases) dołączone są gotowe binarki:

| Plik | Co to jest |
|------|------------|
| `atrtool-X.Y-windows-x64.exe` | narzędzie konsolowe, Windows 64-bit |
| `atrtool-X.Y-macos-arm64` | narzędzie konsolowe, Apple Silicon |
| `AtrWcx-X.Y.zip` | wtyczka **pakująca** do Total Commandera — przeciągnij na TC |
| `AtrWfx-X.Y.zip` | wtyczka **systemu plików** do TC — tak samo, osobna paczka |
| `AtrWcx-X.Y-macos-arm64.wcx` | wtyczka pakująca do Double Commandera, Apple Silicon |
| `AtrWfx-X.Y-macos-arm64.wfx` | wtyczka systemu plików do DC, Apple Silicon |
| `AtrWcx-X.Y-linux-x86_64.wcx`, `AtrWfx-X.Y-linux-x86_64.wfx` | te same dwie dla Linuksa |

Wydania buduje GitHub Actions osobno na każdej platformie, więc binarki dla Maca
z Intelem i Linuksa powstają natywnie. 32-bitowej `.wcx` w wydaniach nie ma —
patrz [Budowanie](#budowanie).

macOS nie uruchamia niepodpisanych plików z internetu, więc raz trzeba zdjąć
kwarantannę:

```sh
xattr -d com.apple.quarantine atrtool-*-macos-arm64
chmod +x atrtool-*-macos-arm64
```

## Co jest w środku

Dwie rzeczy na jednym silniku:

- **`atrtool`** — narzędzie konsolowe do tworzenia, przeglądania i modyfikowania
  obrazów ATR/XFD: formatowanie, dodawanie i usuwanie plików, podkatalogi oraz
  zrobienie z obrazu dysku bootowalnego przez przeniesienie DOS-a z obrazu
  wzorcowego.
- **Dwie wtyczki do Total Commandera i Double Commandera** (Windows, macOS,
  Linux):
  - **pakująca (WCX)** — plik `.atr` otwierany jak archiwum: przeglądanie drzewa
    katalogów, kopiowanie w obie strony, tworzenie katalogów, usuwanie;
  - **systemu plików (WFX)** — wszystko powyżej plus to, na co interfejs
    archiwów nie ma funkcji: zmiana nazwy, przenoszenie w obrębie obrazu,
    atrybuty, daty plików i dodatkowe kolumny w panelu.

Rdzeń to czysty Object Pascal bez zależności od bibliotek graficznych, więc ten
sam kod kompiluje się we Free Pascalu (macOS, Linux, Windows) i w Delphi.

## Po co

Duże obrazy Atari to miejsce, w którym większość narzędzi się zatrzymuje. Jedne
czytają obraz MyDOS, ale nie wchodzą w jego podkatalogi, inne zapisują tylko
w katalogu głównym dysku SpartaDOS, jeszcze inne potrafią obraz utworzyć, ale
już nie zmodyfikować. Ten projekt obsługuje pełną macierz: **odczyt i zapis,
razem z podkatalogami, do granicy 16 MB świata 8-bitowego** — i jest sprawdzany
na prawdziwych dyskach, a nie na własnych założeniach (patrz
[Jak to jest sprawdzone](#jak-to-jest-sprawdzone)).

## Obsługiwane formaty

| Kontener | Uwagi |
|----------|-------|
| ATR | sektory 128, 256 i 512 B; do 65535 sektorów (~16 MB) |
| XFD | bez nagłówka, geometria wyliczana z rozmiaru pliku |

| System plików | Odczyt | Zapis | Uwagi |
|---------------|:------:|:-----:|-------|
| Atari DOS 2.0S | tak | tak | 720 sektorów, linki 10-bitowe |
| Atari DOS 2.5 | tak | tak | podwyższona gęstość, drugi VTOC w sektorze 1024 |
| MyDOS | tak | tak | podkatalogi, linki 16-bitowe, wielosektorowy VTOC, do 16 MB |
| SpartaDOS / SDFS | tak | tak | sector mapy, zagnieżdżone podkatalogi, daty, do 16 MB |
| BW-DOS, SpartaDOS X, RealDOS | tak | tak | wszystkie używają SDFS, więc obsługa jak wyżej |

Powyżej 1023 sektorów istnieją tylko MyDOS i rodzina SDFS — Atari DOS 2.0S
kończy się na 720 sektorach, a DOS 2.5 na 1040. To ograniczenie platformy,
nie tych narzędzi.

Standardowe geometrie: `sd` (90K), `ed` (130K), `dd` (180K), `qd` (360K),
`512k`, `1m`, `2m`, `4m`, `8m`, `16m`, a także zapisy dowolne, np. `65535x256`,
`1040s`, `180K`.

## atrtool

```sh
atrtool info obraz.atr                    # geometria, nagłówek, ostrzeżenia
atrtool list obraz.atr -r                 # zawartość, rekurencyjnie

atrtool create nowy.atr 16m               # pusty obraz 16 MB
atrtool format nowy.atr mydos             # mydos | dos2 | dos25
atrtool format nowy.atr sparta MOJDYSK    # SpartaDOS z nazwą wolumenu

atrtool add obraz.atr gra.xex GRA.XEX     # dodanie pliku (nazwa opcjonalna)
atrtool extract obraz.atr GRA.XEX out.xex
atrtool del obraz.atr GRA.XEX
atrtool mkdir obraz.atr GAMES             # podkatalog (MyDOS / SpartaDOS)
atrtool rmdir obraz.atr GAMES

atrtool installdos nowy.atr wzorzec.atr   # uczynienie obrazu bootowalnym
atrtool dump obraz.atr 360                # zrzut heksadecymalny sektora
atrtool roundtrip obraz.atr               # test wierności zapisu
```

Bootowalny dysk MyDOS 16 MB od zera:

```sh
atrtool create hd.atr 16m
atrtool format hd.atr mydos
atrtool installdos hd.atr "Mydos 4.50.atr"    # kopiuje boot + DOS.SYS/DUP.SYS
atrtool add hd.atr moja_gra.xex
```

Projekt nie dystrybuuje żadnych plików DOS-a. `installdos` bierze sektory bootu
i pliki systemowe z obrazu, który już masz, i poprawia pola zależne od dysku
docelowego: numer pierwszego sektora `DOS.SYS`, flagę gęstości, offset pola
linku oraz — najważniejsze dla dużych dysków — **maskę linków sektorów**, którą
MyDOS przy 16-bitowych linkach zmienia z `AND #$03` na `AND #$FF`. Bez tej
poprawki loader skopiowany z dyskietki zatrzymuje się na pierwszym sektorze
powyżej 1023.

Nazwy plików z dysku hosta są zamieniane na 8.3 według reguł **docelowego**
systemu plików, z transliteracją polskich liter:

| Na dysku | MyDOS | SpartaDOS |
|---|---|---|
| `my-file v2.txt` | `MYFILEV2.TXT` | `MYFILEV2.TXT` |
| `2ndfile.dat` | `X2NDFILE.DAT` | `2NDFILE.DAT` |
| `moj_plik-2.dat` | `MOJPLIK2.DAT` | `MOJ_PLI2.DAT` |
| `ŻÓŁW.TXT` | `ZOLW.TXT` | `ZOLW.TXT` |
| `zmienne_01.wav` | `ZMIENN01.WAV` | `ZMIENN01.WAV` |
| `file_1234567890.wav` | `FILE7890.WAV` | `FILE7890.WAV` |
| `bardzo dluga nazwa pliku.dokument` | `BARDZOD8.DOK` | `BARDZOD8.DOK` |

DOS 2 wymaga litery na pierwszej pozycji i nie dopuszcza podkreślenia — stąd
różnica w kolumnie MyDOS.

Skracanie nigdy nie wyrzuca cyfr z końca nazwy, bo to one odróżniają pliki
serii: `zmienne_01`, `zmienne_02`, `zmienne_03` obcięte do ośmiu znaków dałyby
wszystkie `ZMIENNE0`. Ustępują litery, więc numeracja zostaje, a skopiowanie
całej serii o nic nie pyta.

Gdy cyfr do zachowania nie ma, ostatni znak staje się indeksem szesnastkowym
wyliczonym z nazwy źródłowej — `BARDZOD8` powyżej. Wygląda przypadkowo i jest
przypadkowy: `bardzo dluga nazwa pliku.dokument` i `bardzo dluga nazwa pliku bo
czemu nie.dokument` mają identycznych osiem pierwszych znaków, więc żaden
algorytm nie wciśnie tej różnicy w nazwę 8.3. Indeks daje coś innego —
**nazwa 8.3 jest czystą funkcją nazwy z dysku**: ten sam plik zawsze trafia
w to samo miejsce, więc skopiowany ponownie nadpisuje własny plik, a nie sąsiada
o podobnej nazwie. Nazwy katalogów działają tak samo, co nie pozwala dwóm długim
katalogom cicho zlać się w jeden.

Obie wtyczki zgłaszają każdą zamianę, więc widać, co czym się stało: wtyczka
systemu plików pisze to do okna logu menedżera, pakująca do własnego logu,
a `atrtool add` wypisuje na ekran.

## Wtyczki do menedżerów plików

Dwie wtyczki na jednym rdzeniu, do różnych potrzeb:

| | Pakująca (WCX) | System plików (WFX) |
|---|---|---|
| Wejście w `.atr` kliknięty w panelu | tak | nie — obrazy bierze z listy |
| Przeglądanie, kopiowanie, usuwanie | tak | tak |
| Tworzenie katalogu | tak | tak |
| **Zmiana nazwy** (`F2`) | nie | tak |
| **Przenoszenie w obrębie obrazu** | nie | tak |
| **Atrybuty** (blokada Atari ↔ tylko do odczytu) | nie | tak |
| **Daty plików** (SpartaDOS) | nie | tak |
| **Dodatkowe kolumny w panelu** | nie | tak |

Jeśli chcesz tylko zajrzeć do klikniętego `.atr`, wystarczy wtyczka pakująca.
Jeśli chcesz zarządzać zawartością obrazu jak dyskiem, dołóż wtyczkę systemu
plików — nie kolidują ze sobą.

### Wtyczka pakująca

Weź `AtrWcx-X.Y.zip` ze strony [Releases](../../releases) (albo zbuduj sam — patrz
[Budowanie](#budowanie)) i przeciągnij na okno Total Commandera: dołączony
`pluginst.inf` sprawi, że TC sam zaproponuje instalację. Potem `Ctrl+PgDn` na
pliku `.atr` wchodzi do obrazu, `F5`/`F6` kopiują pliki w obie strony,
`F7` tworzy katalog, a `F8` usuwa — katalog razem z całą zawartością.

Skopiowanie całego katalogu do obrazu zachowuje jego strukturę: każdy człon
ścieżki jest zamieniany na poprawną nazwę 8.3 docelowego systemu plików
(`Moje Gry/Level 1/dane.dat` → `MOJEGRY/LEVEL1/DANE.DAT`), a brakujące katalogi
powstają po drodze — także puste.

Wtyczka pokazuje pełne drzewo podkatalogów obrazów MyDOS i SpartaDOS, wypakowuje
i dodaje pliki (także do podkatalogów), usuwa je oraz rozpoznaje obrazy
**po zawartości**, a nie po rozszerzeniu — więc plik `.atr`, który jest
w rzeczywistości dyskiem sektorowym, nie udaje pustego archiwum.

**Nie tworzy obrazów**: nowy obraz wymaga decyzji o geometrii, systemie plików
i DOS-ie, a to należy do `atrtool`, nie do okienka pakowania. Total Commander
pokazuje `.atr` w okienku pakowania, bo odebranie wtyczce `PK_CAPS_NEW` odbiera
jej także możliwość dodawania plików do istniejącego obrazu — więc tworzenie jest
odrzucane czytelnym błędem.

Jeśli coś nie działa tak, jak powinno, utwórz pusty plik `AtrWcx.log` w katalogu
z obrazem `.atr`. Wtyczka dopisuje wtedy wiersz przy każdej operacji, o którą
została poproszona — a to odpowiada na pierwsze sensowne pytanie: czy menedżer
plików w ogóle ją wywołał.

> **Wymaga 64-bitowego Total Commandera.** Wersja 32-bitowa w ogóle nie wczytuje
> plików `.wcx64`, więc paczka nie zostanie rozpoznana jako wtyczka — TC po
> prostu wejdzie w ZIP-a. Zbuduj `AtrWcx.wcx` na Windows (patrz niżej), dorzuć
> do tej samej paczki i ustaw na niego `file=`; wtedy 64-bitowy TC sam wybierze
> `.wcx64` z tego archiwum.

### Wtyczka systemu plików

`AtrWfx-X.Y.zip` instaluje się tak samo jak paczka wtyczki pakującej (ma własny
`pluginst.inf`; do Double Commandera bierzesz natywną `AtrWfx-*.wfx`). Pojawia się
jako **Atari ATR** wśród połączeń sieciowych i nie jest przypisana do żadnego
konkretnego pliku.

Dodatkowe kolumny pokazują to, na co w sztywnej liście archiwum nie ma miejsca:
sektor startowy, liczbę sektorów, system plików obrazu, flagę 16-bitowych linków
i atrybuty atarowskie — sortowalne jak każda inna kolumna.

Daty plików działają tam, gdzie format je ma: SpartaDOS przechowuje datę i czas
każdego pliku, więc kopiowanie do takiego obrazu zachowuje datę z dysku. MyDOS
nie ma pola daty w ogóle i wtyczka to zgłasza, zamiast udawać, że się udało.

Wtyczka systemu plików nie jest przyklejona do klikniętego pliku, więc musi
wiedzieć, które obrazy pokazać. Po wejściu znajdziesz w niej jeden plik,
`_LISTA-OBRAZOW.TXT`: `F3` podgląda go (w pierwszym wierszu jest jego ścieżka na
dysku), `F4` edytuje. Po zapisaniu odśwież panel. Jedna pozycja na wiersz — plik
obrazu albo katalog, wtedy pokazane zostaną wszystkie `.atr`/`.xfd` z niego:

```
C:\Atari\obrazy
C:\Atari\gry\labyrinth.atr
```

Zmienna `ATRWFX_CONFIG` pozwala trzymać tę listę gdzie indziej.

Ścieżek nie musisz wpisywać ręcznie. **Skopiuj obraz `.atr` na korzeń wtyczki
klawiszem `F5`** i jego ścieżka dopisze się do listy — plik zostaje na swoim
miejscu, zapisujemy sam odnośnik, więc nic się nie duplikuje. Powtórzenie nic nie
zmienia, a to, co nie jest obrazem dyskietki, zostaje odrzucone. `F6`
(przenoszenie) też odmawia: nic nie skopiowaliśmy, więc „przeniesienie" mogłoby
znaczyć tylko usunięcie Twojego obrazu.

**`F8` na obrazie w korzeniu wypisuje go z listy**, nie ruszając ani pliku, ani
jego zawartości. Wymaga to ostrożności, bo menedżer plików nie ma w API
rekurencyjnego usuwania: przed usunięciem czegoś, co wygląda na katalog, sam
kasuje zawartość, plik po pliku. Bez zabezpieczenia ten gest czyści obraz
dyskietki do zera, razem z DOS-em — zmierzone w Double Commanderze. Dlatego
wtyczka słucha `FsStatusInfo`, które podaje katalog rozpoczęcia operacji:

- usuwanie zaczęte na liście obrazów, cel wewnątrz obrazu → pominięcie bez
  ruszania czegokolwiek, a końcowe `FsRemoveDir` wypisuje zamiast tego wpis
  z listy. Pominięcie zgłaszamy jako sukces świadomie: obraz chwilę później
  znika z panelu, więc nic nie pokaże stanu, który by temu przeczył, a zgłaszanie
  niepowodzenia dawało okno błędu na każdy plik osobno — przy obrazie
  z kilkunastoma plikami gest zamieniał się w klikanie „pomiń wszystkie";
- usuwanie zaczęte wewnątrz obrazu → przepuszczone, więc usuwanie plików
  i niepustych katalogów z dyskietki działa jak dotąd.

Jeśli menedżer plików tego kontekstu nie zgłasza, nic się nie włącza: kasowanie
działa jak zawsze, a wypisanie wpisu odmawia komunikatem wskazującym `F4`. Wygoda
pojawia się tylko tam, gdzie zabezpieczenie faktycznie chroni.

Obraz pokazywany przez wpis **katalogowy** nie ma własnej linii, więc `F8` na nim
odmawia, zamiast usuwać ten wpis — obsługuje on także inne obrazy.

Utwórz plik `AtrWfx.log` obok listy, a wtyczka będzie dopisywać kolejność
wywołań, które dostaje; przydaje się do sprawdzenia, co robi konkretny menedżer.

Katalogi przenosi sam menedżer plików (tworzy, przenosi zawartość, usuwa), więc
przeniesienie całego katalogu jednym wywołaniem zgłasza „nieobsługiwane" —
efekt jest ten sam.

### Double Commander (macOS, Linux)

Ta sama wtyczka działa w [Double Commanderze](https://doublecmd.github.io/), który
korzysta z tego samego interfejsu wtyczek i — co sprawdziłem w jego źródłach —
na każdej platformie woła warianty Unicode, konwertując swoje napisy z UTF-8 na
UTF-16. Nie trzeba więc osobnego kodu, wystarczy natywny build:

```sh
build/build-wcx-native.sh          # -> bin/AtrWcx.wcx (biblioteka natywna)
```

Potem w Double Commanderze: *Konfiguracja → Opcje → Wtyczki → Wtyczki
archiwizujące → Dodaj*, wskaż `AtrWcx.wcx` i przypisz rozszerzenie `atr`
(oraz `xfd`, jeśli chcesz). Double Commander trzyma natywne wtyczki w układzie
`plugins/wcx/<nazwa>/<nazwa>.wcx`, więc skopiowanie jej tam jest zgodne z jego
konwencją.

> **Pułapka warta zapamiętania, jeśli sam pisujesz wtyczki.** Na macOS symbole
> wyszukiwane są przez `dlsym`, które dokleja do nazwy podkreślenie zgodnie
> z konwencją C, a Free Pascal eksportuje `OpenArchiveW`, nie `_OpenArchiveW`.
> Awaria jest cicha: biblioteka wczytuje się bez błędu i ani jedna funkcja nie
> zostaje znaleziona. Ten projekt eksportuje nazwy z podkreśleniem pod
> `{$IFDEF DARWIN}`, a pilnuje tego `tests/wcx-loadcheck`, który wczytuje
> zbudowaną wtyczkę dokładnie tak, jak robi to menedżer plików.

## Budowanie

### Rdzeń i `atrtool` (macOS, Linux, Windows)

```sh
brew install fpc          # albo pakiet fpc z dystrybucji
./build/build.sh          # -> bin/atrtool
```

### Wtyczki

Na Windows wystarczy Free Pascal albo Lazarus:

```sh
build/build-wcx.sh win64      # wtyczka pakująca      -> AtrWcx.wcx64
build/build-wfx.sh win64      # wtyczka systemu plików -> AtrWfx.wfx64
```

Na macOS i Linuksie natywne wersje dla Double Commandera:

```sh
build/build-wcx-native.sh     # -> bin/AtrWcx.wcx
build/build-wfx-native.sh     # -> bin/AtrWfx.wfx
```

Na macOS i Linuksie potrzebny jest cross-kompilator FPC na Windows. Buduje się
go raz:

```sh
curl -LO https://sourceforge.net/projects/freepascal/files/Source/3.2.2/fpc-3.2.2.source.tar.gz/download
tar xzf fpc-3.2.2.source.tar.gz && cd fpc-3.2.2
SDK=$(xcrun --show-sdk-path)          # tylko macOS
make -j8 crossall CPU_TARGET=x86_64 OS_TARGET=win64 \
     OPT="-XR$SDK -Fl$SDK/usr/lib" CROSSOPT="-O2"
make crossinstall CPU_TARGET=x86_64 OS_TARGET=win64 INSTALL_PREFIX=~/fpc-cross

FPC_CROSS_ROOT=~/fpc-cross build/build-wcx.sh win64
FPC_CROSS_ROOT=~/fpc-cross build/build-wfx.sh win64
```

Flagi `-XR`/`-Fl` są na macOS konieczne, bo `make` woła kompilator z `-n`,
co pomija `fpc.cfg`, a razem z nim ścieżki do SDK.

Wersji 32-bitowej (`.wcx`/`.wfx`) **nie da się cross-kompilować na Macu z ARM**: FPC odmawia
budowania na i386 z platformy bez 80-bitowego typu zmiennoprzecinkowego. Nie buduje
jej też CI — Free Pascal na runnerze Windows celuje wyłącznie w x86_64. Jeśli jej
potrzebujesz, zbuduj ją na Windows z **32-bitową** instalacją FPC albo Lazarusa:
`build/build-wcx.sh win32`.

### Testy

```sh
tools/fetch-dos-images.sh     # obrazy referencyjne DOS-ów z AtariWiki (raz)
tests/make-boot-images.sh     # obrazy bootowalne do testów w emulatorze
tests/run-tests.sh [katalog_z_obrazami]
```

`run-tests.sh` skanuje katalog z prawdziwymi plikami `.atr` (domyślnie
`~/Downloads`), raportuje wierność round-tripu, a potem sprawdza oba systemy
plików i wtyczkę.

Czy Atari naprawdę wystartuje z utworzonego obrazu, to jedyna rzecz, której
żaden test nie rozstrzygnie — [`docs/EMULATOR-TESTING.md`](docs/EMULATOR-TESTING.md)
opisuje, co sprawdzić w emulatorze i jak rozpoznać poszczególne tryby awarii.

`make-boot-images.sh` potrzebuje obrazu MyDOS z `DOS.SYS` jako wzorca dla zestawu
MyDOS; AtariWiki udostępnia źródła MyDOS-a, ale nie gotowej dyskietki bootowalnej,
więc wskaż własną: `MYDOS_TEMPLATE=/ścieżka/do/mydos.atr tests/make-boot-images.sh`.
Bez niej powstaje tylko zestaw SpartaDOS.

## Jak to jest sprawdzone

Poprawność nie jest tu deklaracją — każdy punkt poniżej wynika z
`tests/run-tests.sh` albo z niezależnej implementacji.

- **Round-trip na 1705 prawdziwych obrazach**: 1689 zapisywanych bajtowo
  identycznie. 14 ma nagłówek niespójny z rozmiarem pliku (jest to raportowane;
  dopełniamy do pełnej geometrii, co naprawia nagłówek), 2 są uszkodzone albo
  wcale nie są obrazami ATR.
- **Odczyt tego samego korpusu**: 943 obrazy czytane jako systemy plików,
  z pełnym drzewem podkatalogów i bez ani jednego wyjątku. Pozostałe 760 nie ma
  żadnego systemu plików — patrz [obrazy nieplikowe](#obrazy-nieplikowe).
- **Walidacja krzyżowa w obie strony**: obrazy 16 MB utworzone i zapełnione tym
  kodem — zarówno MyDOS, jak i SpartaDOS — są czytane, listowane i bajtowo
  wypakowywane przez niezależną implementację, `lsatr` z
  [mkatr](https://github.com/dmsc/mkatr) (C), przy zgodnych co do jednego
  licznikach wolnych sektorów. W drugą stronę: czytamy obrazy zapisane
  prawdziwym MyDOS-em i prawdziwym SpartaDOS-em, razem z podkatalogami.
- **Zapis do prawdziwego obrazu SpartaDOS X 4.48**: po dodaniu pliku 300 kB
  i podkatalogu zmieniło się dokładnie 5 bajtów sektorów bootu — licznik wolnych
  sektorów, podpowiedź alokacji i numer sekwencyjny. Kod bootowy nietknięty,
  więc dysk nadal się uruchamia, a wynik przyjmują oba niezależne czytniki.
- **Zgodność z oryginalną dokumentacją**: parametry formatowania MyDOS-a zgadzają
  się z `TECH.DOC` ze źródeł MyDOS 4.51, do takich szczegółów jak 708 wolnych
  sektorów na pustej dyskietce SD — MyDOS włącza sektor 720 do systemu plików,
  zwykły DOS 2 zostawia 707.
- **Obraz z 16-bitowymi linkami naprawdę się uruchamia**: obraz MyDOS 8 MB
  utworzony tym kodem (17 sektorów VTOC, załatana maska linków) bootuje się na
  prawdziwym MyDOS-ie w emulatorze, z podkatalogiem widocznym w menu DOS-a.
- **Obie wtyczki testowane bez Windows**: `tests/wcx-harness` (67 sprawdzeń)
  i `tests/wfx-harness` (57 sprawdzeń) wołają funkcje wtyczek dokładnie
  w kolejności używanej przez menedżer plików, na obrazach MyDOS i SpartaDOS
  16 MB — razem z operacjami, które umie tylko wtyczka systemu plików: zmianą
  nazwy, przenoszeniem w obrębie obrazu, atrybutami, datami i własnymi
  kolumnami. `tests/wcx-loadcheck` i `tests/wfx-loadcheck` sprawdzają, że każda
  funkcja jest odnajdywalna przez `dlopen`/`dlsym` — to ta kontrola wyłapała
  pułapkę z podkreśleniem w nazwach symboli na macOS.
- **Zapis w systemach plików** sprawdzany na geometriach SD, DD, 8 MB i 16 MB
  w obu systemach: dane wracają bajtowo identyczne, a licznik wolnych sektorów
  wraca dokładnie do wartości po formatowaniu, gdy wszystko zostanie usunięte.
  Dla SDFS dochodzą do tego pliki na 10 połączonych sector mapach, katalogi
  rosnące przez granice sektorów i ponowne użycie skasowanych wpisów.

## Obrazy nieplikowe

Około 45% korpusu testowego (760 z 1705 obrazów) **nie zawiera żadnego systemu
plików**: w sektorach bootu siedzi własny loader czytający dane wprost po
sektorach. To normalne dla dem, gier i obrazów przygotowanych pod kartridże —
i żadne narzędzie nie pokaże ich zawartości jako plików.

Rdzeń zgłasza taki przypadek jako osobny stan (`EAtariFsNoFileSystem`), a nie
jako błąd odczytu — i oba interfejsy to wykorzystują, zamiast odbijać użytkownika:

- `atrtool list` wypisuje, co o obrazie wiadomo: geometrię, czy nagłówek zgadza
  się z rozmiarem pliku oraz zdekodowany rekord bootowy Atari (ile sektorów
  wczytuje loader, pod jaki adres i gdzie skacze),
- wtyczka **otwiera taki obraz** i pokazuje w nim jeden wirtualny plik tylko do
  odczytu, `INFO-DYSK.TXT`, z tym samym opisem. Wejście w taki `.atr` w Total
  Commanderze albo Double Commanderze wyjaśnia więc, co to jest, zamiast kończyć
  się błędem. Zapis na takich obrazach jest odmawiany — nie ma katalogu ani mapy
  wolnych sektorów, więc nadpisałby dane loadera.

## Struktura projektu

```
src/core/                 rdzeń — czysty Pascal, bez zależności graficznych
  Atari.Atr.pas             kontener ATR/XFD, dostęp do sektorów
  Atari.Geometry.pas        standardowe geometrie, parsowanie rozmiarów
  Atari.FileSystem.pas      interfejs FS, nazwy 8.3, ATASCII, ścieżki
  Atari.Fs.Dos2.pas         Atari DOS 2.0S / 2.5 / MyDOS
  Atari.Fs.Sparta.pas       SpartaDOS / SDFS
  Atari.Fs.Detect.pas       rozpoznawanie FS, ujednoznacznianie sektorów bootu
  Atari.RawInfo.pas         opis obrazów, w których nie ma systemu plików
  Atari.DosInstall.pas      przeniesienie DOS-a z obrazu wzorcowego
src/cli/atrtool.dpr       narzędzie konsolowe
src/plugin/               wtyczki do Total Commandera / Double Commandera
  WcxHead.pas, AtrWcxImpl.pas, AtrWcx.lpr      wtyczka pakująca
  WfxHead.pas, AtrWfxImpl.pas, AtrWfx.lpr      wtyczka systemu plików
docs/FORMATS.md           notatki o formatach ze specyfikacji i pomiarów
build/                    skrypty budowania, w tym make-release.sh
.github/workflows/        CI i budowanie wydań na każdą platformę
tests/                    zestaw testów, harness wtyczki i test wczytania dynamicznego
tools/fetch-dos-images.sh pobieranie obrazów referencyjnych z AtariWiki
```

[`docs/FORMATS.md`](docs/FORMATS.md) warto przejrzeć, jeśli sam pracujesz z tymi
formatami: opisuje niejednoznaczność sektorów bootu ATR z pomiarami na korpusie
1705 obrazów, układ VTOC-a MyDOS-a i reguły linków, pola rekordu bootowego DOS 2
oraz struktury SDFS — razem z uzasadnieniem każdej decyzji.

## Obecne ograniczenia

- Zapis SDFS obsługuje sektory 128 i 256 B; sektory 512 B (które pozwoliłyby na
  obrazy 32 MB pod SpartaDOS X) są czytane, ale nie zapisywane — znaczenie
  jednego pola superbloku dla tego przypadku jest nieudokumentowane i nie dało
  się go tutaj zweryfikować.
- 32-bitową wtyczkę `.wcx` trzeba zbudować na Windows albo na x86 (patrz wyżej).
- Nie ma jeszcze GUI — front end w Lazarusie jest następnym krokiem.

## Źródła i podziękowania

Wykorzystane specyfikacje wraz z implementacjami, do których zaglądałem, są
wypisane w [`docs/FORMATS.md`](docs/FORMATS.md). Najważniejsze:

- [Specyfikacja formatu ATR](https://www.atarimax.com/jindroush.atari.org/afmtatr.html) (Jindroush)
- [Format dysku SpartaDOS](https://www.atariarchives.org/cfn/05/07/0067.php)
- Źródła MyDOS 4.51 z oryginalnym `TECH.DOC` ([AtariWiki](https://atariwiki.org/wiki/Wiki.jsp?page=MyDOS))
- [atarisio / dir2atr](https://github.com/HiassofT/AtariSIO) Matthiasa Reichla — wzorzec tworzenia MyDOS-a
- [mkatr](https://github.com/dmsc/mkatr) Daniela Serpella — wzorzec tworzenia SDFS,
  a jego `lsatr` posłużył do walidacji krzyżowej obrazów tworzonych tutaj

Narzędzia referencyjne są na licencji GPL-2. Ta implementacja powstała ze
specyfikacji i z obserwacji prawdziwych obrazów; kod nie był kopiowany.

## Licencja

[MIT](LICENSE)
