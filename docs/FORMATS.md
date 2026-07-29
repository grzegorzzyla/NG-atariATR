# Formaty obrazów i systemów plików Atari 8-bit

Notatki techniczne zebrane ze specyfikacji i referencyjnych implementacji.
Wszystkie liczby szesnastkowe z prefiksem `$`. Sektory numerowane od 1.

## 1. Kontener ATR

Nagłówek 16 bajtów, potem ciągłe dane sektorów.

| Ofs | Rozm | Pole | Znaczenie |
|-----|------|------|-----------|
| 0-1 | word | magic | `$0296` (LE: `96 02`) — suma kontrolna "NICKATARI" |
| 2-3 | word | pars_lo | rozmiar danych w paragrafach (16 B), dolne 16 bitów |
| 4-5 | word | secsize | 128 (`$80`), 256 (`$100`), rzadziej 512 |
| 6   | byte | pars_hi | bity 16-23 licznika paragrafów (REV 3.00+) — to on daje >1 MB |
| 7-10| dword| crc | CRC32, dodawane przez APE; zwykle 0 |
| 11-14| dword| unused | zarezerwowane |
| 15  | byte | flags | bit 0 = obraz tylko do odczytu (APE) |

`image_data_size = (pars_lo | pars_hi<<16) * 16`, czyli:
`(b[2] << 4) | (b[3] << 12) | (b[6] << 20)`.

Maksimum z 3 bajtów paragrafów to 256 MB, więc 16 MB nie wymaga żadnych sztuczek.
Praktyczny limit narzuca sam Atari/DOS: **65535 sektorów** (numer sektora to word),
czyli 65535 × 256 B ≈ 16 MB — największy sensowny obraz.

### Krótkie sektory bootu (kluczowa pułapka)

W obrazach DD (256 B/sektor) **pierwsze 3 sektory są zapisane w pliku po 128 B**,
bo fizycznie na dyskietce sektory bootu są zawsze pojedynczej gęstości.
Dlatego `image_data_size` nie dzieli się równo przez 256.

Rozpoznanie: jeśli `image_data_size mod secsize = 0` → obraz ma pełne sektory bootu
(niektóre narzędzia tak robią, błędnie ale spotykane). W przeciwnym razie sprawdzamy,
czy `(image_data_size + 3*(secsize-128)) mod secsize = 0` → krótkie sektory bootu i
`sector_count = (image_data_size + 3*(secsize-128)) div secsize`.

Przy zapisie trzeba odtworzyć wariant wejściowy, inaczej obraz przestaje być
bajtowo identyczny (i część emulatorów/DOS-ów go nie wczyta).

W pamięci trzymamy postać znormalizowaną: każdy sektor zajmuje `secsize` bajtów,
sektory 1-3 dopełnione zerami. Kod systemu plików musi jednak pamiętać, że
użyteczna część sektorów bootu to 128 B.

### Typowe geometrie

| Nazwa | Sekt. | B/sekt | Rozmiar | Uwagi |
|-------|-------|--------|---------|-------|
| SD | 720 | 128 | 90 K | DOS 2.0S |
| ED / Medium | 1040 | 128 | 130 K | DOS 2.5, drugi VTOC w sekt. 1024 |
| DD | 720 | 256 | 180 K | |
| DD 2-stronna | 1440 | 256 | 360 K | |
| HD | 2048…65535 | 256 | 512 K … 16 M | MyDOS / SpartaDOS |

Standardowe rozmiary "dysków twardych" (z mkatr): 2048, 4096, 8192, 16384, 32768,
65535 sektorów po 256 B.

### Niejednoznaczność krótkich sektorów bootu w praktyce

Część obrazów ma nagłówek niespójny z faktycznym układem. Pomiar na korpusie
1705 obrazów (377 z sektorami 256 B):

| Przypadek | Liczba |
|-----------|--------|
| rozmiar spójny z krótkimi sektorami bootu | 372 |
| rozmiar spójny tylko z pełnymi, ale układ danych jest "krótki" | 3 |
| rozmiar niespójny z żadnym wariantem | 2 |

Wniosek: samego rozmiaru nie wystarczy. Kontener (`Atari.Atr`) wybiera wariant
po rozmiarze (dzięki temu zapis niezmodyfikowanego obrazu jest bajtowo
identyczny), a warstwa `Atari.Fs.Detect` w razie nierozpoznania systemu plików
wczytuje obraz ponownie z przeciwną interpretacją i sprawdza, w której
strukturę systemu plików faktycznie da się odczytać.

### Obrazy nieplikowe

Duża część obrazów (w korpusie testowym 770 z 1705, czyli ~45%) **nie zawiera
żadnego systemu plików**: w sektorach bootu siedzi własny loader, który wczytuje
dane wprost po sektorach. Dotyczy to dem, gier i obrazów przygotowanych pod
kartridże (przykład: `!a8pico_level.atr`, który działa tylko ze specjalnego
kartridża, nie ze stacji dysków).

Takich obrazów nie da się przeglądać plikowo i nie jest to usterka narzędzia —
detekcja musi je odrzucać jednoznacznie i komunikować jako informację, nie błąd.
Dlatego rdzeń zgłasza dla nich osobny wyjątek `EAtariFsNoFileSystem`, żeby GUI
i plugin Total Commandera mogły pokazać sensowny komunikat, a nie "błąd odczytu".

### XFD

To samo co ATR, ale bez nagłówka — geometria wyłącznie z rozmiaru pliku.
Sektory bootu zawsze pełnowymiarowe.

## 2. DOS 2.0 / 2.5 / MyDOS (rodzina "DOS 2.x")

### Rozkład dysku

- sektory 1-3: boot
- sektor 360: VTOC (bitmapa wolnych sektorów)
- sektory 361-368: katalog główny (8 sektorów × 8 wpisów = 64 wpisy)
- DOS 2.5: dodatkowy VTOC w sektorze 1024
- MyDOS: VTOC rozszerzony **w dół** od 360 (359, 358, …)

### VTOC (sektor 360)

| Ofs | Znaczenie |
|-----|-----------|
| 0 | kod typu DOS (patrz niżej) |
| 1-2 | całkowita liczba sektorów dostępnych dla danych |
| 3-4 | liczba wolnych sektorów |
| 5-9 | nieużywane |
| 10.. | bitmapa: **bit ustawiony = sektor wolny** |

Bitmapa jest adresowana liniowo: dla sektora `s`
```
bit_index  = 128 >> (s and 7)
byte_index = (s shr 3) + 10          { indeks w wirtualnej przestrzeni bitmapy }
vtoc_nr    = byte_index div secsize  { 0 = sektor 360 }
vtoc_sect  = 360 - vtoc_nr           { kolejne VTOC-i w dół }
offset     = byte_index mod secsize
```
Bit 7 bajtu 10 odpowiada sektorowi 0 (nieistniejącemu) — dlatego numeracja wychodzi
naturalnie od sektora 1.

Liczba sektorów VTOC w MyDOS:
```
num_vtoc = 1 + (num_sectors + 80) div (secsize * 8)
```
Dla SD (128 B) przy `num_vtoc > 1` MyDOS alokuje VTOC-i **parami**, więc nieparzyste
`num_vtoc` zaokrągla się w górę do parzystego.

Bajt 0 VTOC (kod DOS):
- DOS 2.x (SD/DD 720 sekt., ED): `2`
- MyDOS, DD, `num_sectors < 1024`: `2`
- MyDOS, DD, większe: `2 + num_vtoc`
- MyDOS, SD, `num_vtoc > 1`: `(num_vtoc+1) div 2 + 2`

Wartość > 2 jest jednocześnie znacznikiem "to MyDOS z wieloma VTOC-ami".

DOS 2.5 (ED): VTOC w 360 opisuje sektory do 1023, a VTOC2 w sektorze 1024 trzyma
bitmapę sektorów 720-1023 (bajty 0-121, `byte = (s shr 3) - 6`) oraz licznik wolnych
sektorów w bajtach 122-123.

### Linki sektorów

Ostatnie 3 bajty każdego sektora danych:

| Bajt | 10-bitowe linki (DOS 2.x) | 16-bitowe linki (MyDOS) |
|------|---------------------------|--------------------------|
| `secsize-3` | bity 7-2: numer wpisu katalogu; bity 1-0: górne bity nr sektora | górny bajt numeru następnego sektora |
| `secsize-2` | dolny bajt numeru następnego sektora | dolny bajt |
| `secsize-1` | liczba użytych bajtów danych (bit 7 = short sector w DOS 2.5) | liczba użytych bajtów |

Zapis linku 10-bitowego: `next := (next and 1023) or (entry_num shl 10)`.
`next = 0` oznacza koniec pliku.

**Kiedy 16 bitów:** MyDOS przechodzi na linki 16-bitowe gdy dysk ma więcej niż
1023 sektory (dokładniej: gdy `num_vtoc > 1`). Wtedy nie ma numeru wpisu w linku,
czyli tracimy kontrolę spójności — trzeba to obsłużyć w walidatorze.

Liczba sektorów potrzebna na plik o długości `len`:
```
sect_count = (len + secsize - 4) div (secsize - 3)   { min. 1 }
```

### Wpis katalogu (16 bajtów)

| Ofs | Rozm | Znaczenie |
|-----|------|-----------|
| 0 | 1 | flagi statusu |
| 1-2 | 2 | liczba sektorów pliku |
| 3-4 | 2 | pierwszy sektor pliku (lub pierwszy sektor katalogu) |
| 5-15 | 11 | nazwa 8 + rozszerzenie 3, ATASCII, dopełnione spacjami |

Flagi statusu:
- `$00` — wpis nigdy nieużywany (koniec katalogu)
- `$80` — plik usunięty
- `$40` — plik utworzony przez DOS 2
- `$20` — plik zablokowany (read-only)
- `$10` — **podkatalog** (MyDOS)
- `$04` — plik z linkami 16-bitowymi (MyDOS)
- `$02` — plik w użyciu / poprawnie zamknięty
- `$01` — plik używa sektorów > 720 (DOS 2.5)

Typowe wartości zapisywane przez `dir2atr`: plik `$42`, plik z 16-bit linkami `$46`,
podkatalog `$10`, plik DOS 2.5 sięgający ponad sektor 720: `$03`.

### Podkatalogi MyDOS

Podkatalog to 8 kolejnych sektorów (zawsze 8, niezależnie od gęstości), których
pierwszy numer siedzi w polu "pierwszy sektor" wpisu, a pole "liczba sektorów"
zawiera 8. Zawartość ma identyczny format jak katalog główny → rekurencja jest
naturalna. Maksimum 64 wpisy na katalog.

### Rekord bootowy DOS 2.x (wspólny dla DOS 2.0S/2.5 i MyDOS)

Potwierdzony źródłami MyDOS 4.51 (`MDOS1.ASM`) oraz pomiarem na obrazach
referencyjnych:

| Ofs | Pole | Znaczenie |
|-----|------|-----------|
| 0 | — | `$4D` (`'M'`) w MyDOS 4.5+, w Atari DOS 2 bajt flag |
| 1 | BOOTL | liczba sektorów bootu (3) |
| 2-3 | BOOTAD | adres ładowania (`$0700`) |
| 14 | DFSFLG | 0 = brak DOS-a, 1 = sektory 128 B, 2 = sektory 256 B |
| 15-16 | DFLINK | numer pierwszego sektora `DOS.SYS` |
| 17 | BLDISP | offset pola linku: 125 (128 B) albo 253 (256 B) |
| kod | ANDCD | operand instrukcji `AND #imm`: `$03` = linki 10-bit, `$FF` = 16-bit |

Ostatnia pozycja decyduje o działaniu dużych dysków: MyDOS przy zapisie DOS-a
podmienia tę maskę zależnie od szerokości linków (`MDOS4.ASM`, etykieta
`ANDCD`). Boot skopiowany z dyskietki SD na obraz 16 MB bez tej poprawki
zatrzyma się po pierwszym sektorze powyżej 1023.

Pozycja instrukcji różni się między wersjami DOS-a (mierzone: 51, 55, 61), więc
szukamy jej po wzorcu bajtowym `29 03` / `29 FF`, wymagając jednoznacznego
trafienia.

### Rozróżnienie MyDOS od Atari DOS 2 na małym dysku

Przy dysku do 1023 sektorów oba systemy zapisują w VTOC kod 2, więc sam kod nie
wystarcza. Rozstrzygają dwie różnice:

- MyDOS włącza do systemu plików **sektor 720** (pusta dyskietka SD ma 708
  wolnych sektorów zamiast 707) — czyli `VTOC[1..2] = liczba_sektorów - 11 - n_vtoc`,
- tylko MyDOS ma podkatalogi, więc wpis ze statusem `$10` w katalogu głównym
  przesądza sprawę.

Uwaga praktyczna: MyDOS potrafi też formatować w trybie zgodności z DOS 2
(707 sektorów) — wtedy obraz jest nierozróżnialny i traktujemy go jak DOS 2,
co jest zachowaniem poprawnym. Tak jest np. na oryginalnej dyskietce
`Mydos 4.50.atr`.

## 3. SpartaDOS / SDFS (także BW-DOS)

Cztery rodzaje sektorów: boot (1-3, zawsze 128 B), bitmapy, sector mapy, dane.
Detekcja: bajt 7 sektora bootu = `$80`.

### Sektor bootu / superblok (sektor 1)

| Ofs | Rozm | Znaczenie |
|-----|------|-----------|
| 7 | 1 | `$80` — identyfikator SDFS |
| 9 | 2 | pierwsza sector mapa katalogu głównego |
| 11 | 2 | całkowita liczba sektorów |
| 13 | 2 | liczba wolnych sektorów |
| 15 | 1 | liczba sektorów bitmapy |
| 16 | 2 | pierwszy sektor bitmapy |
| 18 | 2 | pierwszy sektor do alokacji danych (podpowiedź) |
| 20 | 2 | pierwszy sektor do alokacji katalogów (podpowiedź) |
| 22 | 8 | nazwa wolumenu |
| 30 | 1 | liczba ścieżek; bit 7 = dwustronny |
| 31 | 1 | rozmiar sektora: 128 lub 0 dla 256 |
| 32 | 1 | wersja formatu: `$20` = 2.x i nowsze |
| 38 | 1 | numer sekwencyjny (inkrementowany przy zapisie) |
| 39 | 1 | liczba losowa z czasu formatowania |
| 40 | 2 | pierwsza sector mapa pliku bootującego |

### Bitmapa

Ciągły blok sektorów. Jeden bit na sektor, **bit ustawiony = wolny**, bit 7 bajtu
odpowiada pierwszemu sektorowi grupy (odwrotna kolejność bitów niż intuicyjna).

### Sector mapy

Lista fizycznych numerów sektorów (po 2 bajty):
- wpis 0: następna sector mapa (0 = ostatnia)
- wpis 1: poprzednia sector mapa (0 = pierwsza)
- dalej: numery sektorów danych — 62 dla sektorów 128 B, 126 dla 256 B

Wartość 0 w miejscu sektora danych = dziura (sparse file).

### Wpis katalogu (23 bajty)

| Ofs | Rozm | Znaczenie |
|-----|------|-----------|
| 0 | 1 | status |
| 1 | 2 | pierwsza sector mapa |
| 3 | 3 | długość pliku w bajtach (24-bitowa!) |
| 6 | 11 | nazwa 8 + rozszerzenie 3 |
| 17 | 3 | data: dzień, miesiąc, rok (2-cyfrowy) |
| 20 | 3 | czas: godzina, minuta, sekunda |

Status:
- bit 0 (`$01`) — plik chroniony
- bit 3 (`$08`) — wpis w użyciu
- bit 4 (`$10`) — plik usunięty
- bit 5 (`$20`) — podkatalog
- `$00` — koniec katalogu

Katalogi są zwykłymi plikami (mają własne sector mapy), więc rosną dynamicznie —
brak limitu 64 wpisów. Wpisy mogą przekraczać granice sektorów.

**Pierwszy wpis katalogu jest specjalny:** ofs 1 = sektor katalogu nadrzędnego,
ofs 3 = długość katalogu w bajtach, ofs 6 = 8-bajtowa nazwa katalogu.
Status tego wpisu to `$28` (w użyciu + katalog). Dla katalogu głównego
wskaźnik na katalog nadrzędny wynosi 0.

### Zapis: co trzeba utrzymać w spójności

Wyliczenia przy formatowaniu (zgodne z `mkatr`):
```
liczba_sektorów_bitmapy = ((liczba_sektorów + 8) div 8 + rozmiar_sektora - 1)
                          div rozmiar_sektora
pierwszy_sektor_bitmapy = 4                { zaraz za sektorami bootu }
pierwszy_sektor_alokowalny = 4 + liczba_sektorów_bitmapy
wolne_sektory = liczba_sektorów - pierwszy_sektor_alokowalny + 1
```

Adresowanie bitu w bitmapie (bitmapa jest ciągła przez kolejne sektory):
```
bajt   = numer_sektora div 8
sektor = pierwszy_sektor_bitmapy + bajt div rozmiar_sektora
offset = bajt mod rozmiar_sektora
maska  = $80 shr (numer_sektora mod 8)      { bit ustawiony = wolny }
```

Przy każdej modyfikacji trzeba zaktualizować:
- bitmapę,
- licznik wolnych sektorów (bajty 13-14 bloku bootowego),
- numer sekwencyjny (bajt 38) — po nim DOS poznaje, że dysk się zmienił,
- rozmiar katalogu **w dwóch miejscach**: w jego własnym pierwszym wpisie
  i we wpisie w katalogu nadrzędnym.

Rozmiar pliku bierze się wyłącznie z wpisu katalogu (24 bity) — w SDFS nie ma
liczników bajtów w sektorach, więc ostatni sektor pliku jest częściowo
wykorzystany bez żadnego znacznika.

Kasowanie: wpis zostaje w katalogu z ustawionym bitem `$10` i wyzerowanym `$08`;
katalog nie jest skracany, a zwolniony wpis jest przy kolejnym zapisie
używany ponownie.

Praktyczna obserwacja z testów: dopisanie pliku do obrazu utworzonego przez
prawdziwy SpartaDOS X 4.48 zmienia w sektorach bootu **wyłącznie** 5 bajtów
(13-14 licznik wolnych, 18-19 podpowiedź alokacji, 38 numer sekwencyjny).
Kod bootowy pozostaje nietknięty, więc obraz nadal się uruchamia.

## 4. Źródła

- ATR: <https://www.atarimax.com/jindroush.atari.org/afmtatr.html>
- SpartaDOS: <https://www.atariarchives.org/cfn/05/07/0067.php>
- MyDOS 4.50 Technical Manual:
  <http://seriouscomputerist.altervista.org/media/pdf/manual/MyDOS%204.50%20-%20Technical%20Manual.pdf>
- `atarisio` / `dir2atr` (Matthias Reichl) — `Dos2xUtils.cpp`: tworzenie MyDOS
  z wielosektorowym VTOC-em, 16-bitowymi linkami i podkatalogami. GPL-2.
- `mkatr` (Daniel Serpell) — `spartafs.c`: tworzenie SDFS. GPL-2.
- `atrfs` (Piotr Kaczorowski) — Python, autodetekcja FS, integracja z MC extfs.
- `atrcopy` / `atrip` (Rob McMullen) — Python.

Kod referencyjny jest na GPL-2 — implementujemy ze specyfikacji, bez kopiowania kodu.
