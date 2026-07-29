# Ręczna weryfikacja obrazów bootowalnych w emulatorze

Czy Atari faktycznie wystartuje z utworzonego obrazu, nie sprawdzi żaden test
automatyczny - to jedyna część weryfikacji, która wymaga człowieka i emulatora
(albo prawdziwego sprzętu).

Obrazy do tego celu generuje `tests/make-boot-images.sh` do katalogu
`test-images/` (nie jest trzymany w repozytorium). Każdy obraz jest **utworzony od
zera** przez nasz kod (`create` → `format` → `installdos` → `add`/`mkdir`),
a DOS pochodzi z obrazu wzorcowego:

| Obraz | System plików | DOS z wzorca |
|-------|---------------|--------------|
| `mydos-sd-90k.atr` | MyDOS, 720 sekt. × 128 B, linki 10-bit | `Mydos 4.50.atr` (SD) |
| `mydos-dd-180k.atr` | MyDOS, 720 sekt. × 256 B, linki 10-bit | `Mydos 4.50.atr` (SD) |
| `mydos-8m.atr` | MyDOS, 32768 sekt. × 256 B, linki 16-bit, 17 sekt. VTOC | `Mydos 4.50.atr` (SD) |
| `mydos-16m.atr` | MyDOS, 65535 sekt. × 256 B, linki 16-bit, 33 sekt. VTOC | `Mydos 4.50.atr` (SD) |
| `sparta-sd-90k.atr` | SpartaDOS, 720 sekt. × 128 B | `SpartaDOS_3.2g_with_DOS.atr` |
| `sparta-dd-180k.atr` | SpartaDOS, 720 sekt. × 256 B | `SpartaDOS_3.2g_720K.atr` |
| `sparta-8m.atr` | SpartaDOS, 32768 sekt. × 256 B, 17 sekt. bitmapy | `SpartaDOS_3.2g_720K.atr` |
| `sparta-16m.atr` | SpartaDOS, 65535 sekt. × 256 B, 32 sekt. bitmapy | `SpartaDOS_3.2g_720K.atr` |

Na każdym obrazie są dodatkowo: `README.TXT` w katalogu głównym, podkatalog
`TESTDIR` i w nim `INSIDE.TXT`. Pliki `.log` obok obrazów zawierają raport
z instalacji DOS-a (co skopiowano, jakie pola bootu poprawiono).

## Co sprawdzić

**Najpierw próba kontrolna:** `mydos-sd-90k.atr` i `sparta-sd-90k.atr`.
To zwykłe dyskietki o standardowej geometrii. Jeśli **one** nie startują,
problem leży w samym przenoszeniu DOS-a, a nie w obsłudze dużych obrazów —
to zawęża szukanie o połowę.

Potem po kolei: DD → 8 MB → 16 MB. Na każdym warto sprawdzić:

1. czy system w ogóle startuje (MyDOS: menu DUP; SpartaDOS: znak zachęty),
2. czy `DIR` pokazuje `README.TXT` i katalog `TESTDIR`,
3. czy da się wejść do `TESTDIR` i zobaczyć `INSIDE.TXT`,
4. czy `TYPE README.TXT` (SpartaDOS) albo skopiowanie pliku (MyDOS, opcja C)
   pokazuje tekst „Test obrazu ATR",
5. czy zapis z poziomu Atari działa — np. skasowanie pliku i utworzenie nowego.
   To najważniejszy punkt: sprawdza, czy nasze struktury są dla DOS-a spójne,
   a nie tylko „dają się przeczytać".

Po takim teście warto wrócić obraz do `atrtool list -r` i zobaczyć, czy nasz
kod nadal poprawnie czyta dysk zmodyfikowany przez prawdziwy DOS.

## Czego się spodziewać po problemach

- **MyDOS 8/16 MB nie startuje, dyskietki startują** — najpewniej sprawa maski
  linków albo geometrii w rekordzie bootowym. Nasz `installdos` ustawia
  `DFSFLG`, `DFLINK`, `BLDISP` i maskę `AND #$FF`; log obok obrazu mówi, czy
  maska została podmieniona.
- **MyDOS startuje, ale nie widzi plików powyżej pewnego sektora** — to znak,
  że DOS pracuje na 10-bitowych linkach (widziałby wtedy tylko pierwsze 1023
  sektory).
- **SpartaDOS 16 MB nie startuje, 8 MB startuje** — SpartaDOS 3.2g może mieć
  własne ograniczenie rozmiaru partycji. Wtedy wzorcem powinien być
  SpartaDOS X 4.48 (`Library/dos/SpartaDOS_X_4.48_720K_empty.atr` — ale to
  obraz bez DOS-a, więc trzeba go wziąć z pełnej dystrybucji SDX).
- **Altirra nie chce zamontować dużego obrazu** — sprawdź w konfiguracji stacji
  dysków, czy emulacja pozwala na geometrię high-capacity.

Wzorzec MyDOS można podmienić przez zmienną środowiskową:

```sh
MYDOS_TEMPLATE=/ścieżka/do/mydos.atr tests/make-boot-images.sh
```
