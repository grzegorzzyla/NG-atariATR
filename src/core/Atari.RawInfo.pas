{
  Atari.RawInfo - opis obrazu, w którym nie ma systemu plików.

  Takie obrazy to zwykle zrzuty dyskietek z własnym loaderem: w sektorach bootu
  siedzi kod, który wczytuje dalsze dane wprost po sektorach, bez katalogu.
  Nie da się ich przeglądać plikowo, ale można powiedzieć o nich sporo
  konkretów - i to lepiej niż samo "nieznany format".

  Tekst z DescribeUnknownImage trafia w dwa miejsca: wypisuje go atrtool oraz
  wtyczka WCX jako wirtualny plik widoczny po wejściu w taki obraz.
}
unit Atari.RawInfo;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Atari.Atr, Atari.Geometry;

{ Opis obrazu bez systemu plików: geometria, zgodność z nagłówkiem, analiza
  rekordu bootowego i wyjaśnienie, czego szukaliśmy. ALineEnding pozwala
  wygenerować wersję z zakończeniami linii wymaganymi przez odbiorcę
  (wtyczka na Windows chce CRLF). }
function DescribeUnknownImage(AImage: TAtrImage; const AFileName: string;
  const ALineEnding: string = sLineBreak): string;

{ Sama nazwa wirtualnego pliku - żeby wtyczka i dokumentacja nie rozjechały się. }
const
  RawInfoFileName = 'INFO-DYSK.TXT';

implementation

function IfThenStr(ACondition: Boolean; const ATrue, AFalse: string): string;
begin
  if ACondition then
    Result := ATrue
  else
    Result := AFalse;
end;

function HexByte(AValue: Byte): string;
const
  Digits = '0123456789ABCDEF';
begin
  Result := Digits[(AValue shr 4) + 1] + Digits[(AValue and $0F) + 1];
end;

function HexWord(AValue: Word): string;
begin
  Result := '$' + HexByte(AValue shr 8) + HexByte(AValue and $FF);
end;

function HexByteStr(AValue: Byte): string;
begin
  Result := '$' + HexByte(AValue);
end;

{ Rekord bootowy Atari: bajt 1 to liczba sektorów do wczytania, bajty 2-3 adres
  ładowania, 4-5 adres inicjalizacji. Bajt 6 zwykle zaczyna kod (JMP = $4C). }
function DescribeBootRecord(AImage: TAtrImage; const ALineEnding: string): string;
var
  P: PByte;
  I: Integer;
  Flags, Count, First: Byte;
  LoadAddr, InitAddr: Word;
  AllZero: Boolean;
  HexLine: string;

  function ByteAt(AOffset: Integer): Byte;
  var
    Q: PByte;
  begin
    Q := P;
    Inc(Q, AOffset);
    Result := Q^;
  end;

begin
  P := AImage.SectorPtr(1);

  AllZero := True;
  for I := 0 to AImage.SectorDataSize(1) - 1 do
    if ByteAt(I) <> 0 then
    begin
      AllZero := False;
      Break;
    end;

  if AllZero then
  begin
    Result := 'Sektor bootu jest pusty (same zera), więc obraz nie zawiera' +
      ALineEnding + 'ani systemu plików, ani programu ładującego.' + ALineEnding;
    Exit;
  end;

  Flags := ByteAt(0);
  Count := ByteAt(1);
  LoadAddr := ByteAt(2) or (Word(ByteAt(3)) shl 8);
  InitAddr := ByteAt(4) or (Word(ByteAt(5)) shl 8);
  First := ByteAt(6);

  HexLine := '';
  for I := 0 to 15 do
    HexLine := HexLine + HexByte(ByteAt(I)) + ' ';

  Result :=
    'Rekord bootowy (sektor 1):' + ALineEnding +
    '  flagi                 : ' + HexByteStr(Flags) + ALineEnding +
    '  sektorów do wczytania : ' + IntToStr(Count) + ALineEnding +
    '  adres ładowania       : ' + HexWord(LoadAddr) + ALineEnding +
    '  adres inicjalizacji   : ' + HexWord(InitAddr) + ALineEnding +
    '  pierwsze 16 bajtów    : ' + Trim(HexLine) + ALineEnding;

  if First = $4C then
    Result := Result + '  kod zaczyna się skokiem (JMP) - typowy własny loader' +
      ALineEnding
  else
    Result := Result + '  pierwszy bajt kodu    : ' + HexByteStr(First) + ALineEnding;

  if (Count = 0) or (Count > 32) then
    Result := Result +
      '  UWAGA: liczba sektorów bootu jest nietypowa - rekord może być' +
      ALineEnding + '  uszkodzony albo to nie jest dysk bootowalny.' + ALineEnding;
end;

function DescribeUnknownImage(AImage: TAtrImage; const AFileName: string;
  const ALineEnding: string): string;
var
  Geometry: TDiskGeometry;
  Standard: Boolean;
  I: Integer;
  Present: LongWord;
begin
  Standard := False;
  for I := Low(StandardGeometries) to High(StandardGeometries) do
    if (StandardGeometries[I].SectorSize = AImage.SectorSize) and
      (StandardGeometries[I].SectorCount = AImage.SectorCount) then
    begin
      Geometry := StandardGeometries[I];
      Standard := True;
      Break;
    end;

  Result :=
    'OBRAZ BEZ SYSTEMU PLIKÓW' + ALineEnding +
    '========================' + ALineEnding + ALineEnding +
    'Plik: ' + ExtractFileName(AFileName) + ALineEnding + ALineEnding;

  Result := Result +
    'PARAMETRY DYSKU' + ALineEnding +
    '  kontener              : ' +
      IfThenStr(AImage.Kind = ckAtr, 'ATR', 'XFD (bez nagłówka)') + ALineEnding +
    '  rozmiar sektora       : ' + IntToStr(AImage.SectorSize) + ' B' + ALineEnding +
    '  sektorów wg nagłówka  : ' + IntToStr(AImage.SectorCount) + ALineEnding;

  Present := AImage.SectorsPresent;
  if (Present > 0) and (Present < AImage.SectorCount) then
    Result := Result +
      '  sektorów w pliku      : ' + IntToStr(Present) +
        '  <-- plik jest krótszy!' + ALineEnding
  else
    Result := Result +
      '  sektorów w pliku      : ' + IntToStr(Present) + ALineEnding;

  Result := Result +
    '  rozmiar danych        : ' + IntToStr(AImage.ImageDataSize) + ' B' + ALineEnding;

  if Standard then
    Result := Result + '  geometria             : ' + Geometry.Description +
      ALineEnding
  else
    Result := Result + '  geometria             : niestandardowa, ' +
      IntToStr((Int64(AImage.SectorCount) * AImage.SectorSize) div 1024) + ' KB' +
      ALineEnding;

  if AImage.ShortBootSectors then
    Result := Result +
      '  sektory bootu         : krótkie, po 128 B (standard dla DD)' + ALineEnding;

  Result := Result + ALineEnding;

  if AImage.Truncated then
    Result := Result +
      'NAGŁÓWEK NIE ZGADZA SIĘ Z PLIKIEM' + ALineEnding +
      'Nagłówek zapowiada ' + IntToStr(AImage.SectorCount) +
        ' sektorów, a w pliku jest ich ' + IntToStr(Present) + '.' + ALineEnding +
      'Brakujące sektory czytamy jako zera. Taki obraz bywa niepełnym zrzutem' +
        ALineEnding +
      'dyskietki albo ma nagłówek zapisany błędnie przez narzędzie, które go' +
        ALineEnding +
      'utworzyło. Część programów wylicza geometrię z rozmiaru pliku i pokaże' +
        ALineEnding +
      'wtedy ' + IntToStr(Present) + ' sektorów zamiast ' +
        IntToStr(AImage.SectorCount) + '.' + ALineEnding + ALineEnding;

  Result := Result + DescribeBootRecord(AImage, ALineEnding) + ALineEnding;

  Result := Result +
    'DLACZEGO NIE MA LISTY PLIKÓW' + ALineEnding +
    'Sprawdziliśmy dwie rodziny systemów plików i żadnej tu nie ma:' + ALineEnding +
    '  - DOS 2.0S / DOS 2.5 / MyDOS: VTOC w sektorze 360 i katalog' + ALineEnding +
    '    w sektorach 361-368 nie zawierają sensownych danych,' + ALineEnding +
    '  - SpartaDOS / SDFS: w sektorze bootu brakuje sygnatury $80' + ALineEnding +
    '    na pozycji 7.' + ALineEnding + ALineEnding +
    'To normalne i najczęściej zamierzone. Dema, gry i obrazy pod kartridże' +
      ALineEnding +
    'zwykle mają własny program ładujący w sektorach bootu, który czyta dane' +
      ALineEnding +
    'wprost po sektorach - bez katalogu, więc nie ma czego wypisać. W korpusie' +
      ALineEnding +
    '1705 obrazów testowych takich było 760, czyli około 45%.' + ALineEnding +
      ALineEnding;

  Result := Result +
    'CO MOŻNA Z TYM ZROBIĆ' + ALineEnding +
    '  - uruchomić obraz w emulatorze albo na prawdziwym Atari,' + ALineEnding +
    '  - obejrzeć zawartość sektor po sektorze: atrtool dump <obraz> <sektor>,' +
      ALineEnding +
    '  - NIE dodawać ani nie usuwać tu plików: nie ma katalogu ani mapy wolnych' +
      ALineEnding +
    '    sektorów, więc każdy zapis nadpisze dane loadera i zniszczy obraz.' +
      ALineEnding + ALineEnding +
    'Ten plik jest generowany na bieżąco i nie istnieje na dyskietce.' +
      ALineEnding;
end;


end.
