{
  Atari.FileSystem - wspólny interfejs systemów plików na obrazach Atari.

  Ta warstwa jest kontraktem, z którego korzystają: CLI, GUI w Delphi oraz
  plugin WCX do Total Commandera. Konkretne implementacje (DOS 2.x/MyDOS,
  SpartaDOS) dziedziczą po TAtariFileSystem.

  Ścieżki wewnątrz obrazu zapisujemy z '/' jako separatorem, katalog główny to
  pusty string. Nazwy zwracane są w postaci "NAZWA.EXT".
}
unit Atari.FileSystem;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, Atari.Atr;

type
  EAtariFsError = class(Exception);
  { Osobny wyjątek dla "brak miejsca" - GUI i plugin muszą to rozpoznać. }
  EAtariFsFull = class(EAtariFsError);
  EAtariFsNotFound = class(EAtariFsError);
  EAtariFsExists = class(EAtariFsError);
  { Obraz bez systemu plików: nieplikowy obraz z własnym loaderem w sektorach
    bootu. Osobna klasa, bo GUI i plugin TC muszą to pokazać jako informację,
    a nie jako błąd. }
  EAtariFsNoFileSystem = class(EAtariFsError);

  TAtariFileAttr = (
    afLocked,      { plik zablokowany / chroniony }
    afDeleted,     { wpis skasowany }
    afDirectory,
    af16BitLinks,  { MyDOS: linki sektorów 16-bitowe }
    afHidden,      { SpartaDOS X }
    afArchived     { SpartaDOS X }
  );
  TAtariFileAttrs = set of TAtariFileAttr;

  TAtariDirEntry = record
    Name: string;              { "NAZWA.EXT" }
    RawName: array [0 .. 10] of Byte;  { 11 bajtów dokładnie jak na dysku }
    Size: Int64;               { rozmiar w bajtach }
    SizeSectors: LongWord;
    Attrs: TAtariFileAttrs;
    Timestamp: TDateTime;      { 0 gdy FS nie przechowuje daty }
    HasTimestamp: Boolean;
    FirstSector: LongWord;     { pierwszy sektor danych / sector mapa }
    EntryIndex: Integer;       { numer wpisu w katalogu - istotny dla DOS 2 }
    IsDirectory: Boolean;
  end;

  TAtariDirEntries = array of TAtariDirEntry;

  TAtariFileSystem = class
  private
    FImage: TAtrImage;
    FOwnsImage: Boolean;
  protected
    { Sprawdzenie, czy operacja zapisu jest dopuszczalna. }
    procedure CheckWritable;
    function ImageRef: TAtrImage;
  public
    { Wirtualny, bo obiekty tworzone są przez referencję do klasy
      (TAtariFileSystemClass) w Atari.Fs.Detect. }
    constructor Create(AImage: TAtrImage; AOwnsImage: Boolean = False); virtual;
    destructor Destroy; override;

    { Rozpoznanie systemu plików w obrazie - nadpisywane w potomkach. }
    class function Detect(AImage: TAtrImage): Boolean; virtual;

    { --- informacje --- }
    function TypeName: string; virtual; abstract;
    function VolumeName: string; virtual;
    function FreeSectors: LongWord; virtual; abstract;
    function FreeBytes: Int64; virtual;
    function TotalBytes: Int64; virtual;
    { Ile bajtów danych wchodzi w jeden sektor tego FS. }
    function DataBytesPerSector: Integer; virtual; abstract;
    function SupportsDirectories: Boolean; virtual;
    function SupportsTimestamps: Boolean; virtual;
    function MaxEntriesPerDirectory: Integer; virtual;
    function Describe: string; virtual;
    { Nazwa z dysku hosta przerobiona na taką, którą ten system plików
      przyjmie. Reguły różnią się między systemami (SpartaDOS dopuszcza '_'
      i cyfrę na początku, DOS 2 nie), dlatego decyduje o tym FS, a nie
      wywołujący. }
    function MakeValidName(const AHostName: string): string; virtual;

    { --- odczyt --- }
    function ListDirectory(const APath: string): TAtariDirEntries;
      virtual; abstract;
    function FindEntry(const APath: string; out AEntry: TAtariDirEntry): Boolean;
      virtual; abstract;
    function Exists(const APath: string): Boolean;
    function ReadFile(const APath: string): TBytes; virtual; abstract;
    procedure ExtractToStream(const APath: string; AStream: TStream); virtual;

    { --- zapis --- }
    procedure WriteFile(const APath: string; const AData: TBytes;
      AOverwrite: Boolean = False); virtual;
    procedure DeleteFile(const APath: string); virtual;
    procedure CreateDirectory(const APath: string); virtual;
    procedure RemoveDirectory(const APath: string); virtual;
    procedure Rename(const AOldPath, ANewPath: string); virtual;
    procedure SetLocked(const APath: string; ALocked: Boolean); virtual;
    { Ustawienie daty i czasu pliku. Zwraca False, gdy system plików ich nie
      przechowuje - DOS 2.x nie ma w ogóle pola daty, SpartaDOS ma. }
    function SetTimestamp(const APath: string; ATimestamp: TDateTime): Boolean;
      virtual;

    { Zapisanie zmodyfikowanego obrazu na dysk. }
    procedure Save(const AFileName: string = '');

    property Image: TAtrImage read FImage;
  end;

  TAtariFileSystemClass = class of TAtariFileSystem;

{ --- pomocnicze: nazwy plików --- }

{ 11 bajtów z katalogu -> "NAZWA.EXT" }
function RawNameToString(const ARaw: array of Byte): string;
{ "nazwa.ext" -> 11 bajtów (wielkie litery, dopełnione spacjami).
  Zwraca False, gdy nazwa jest nieprzedstawialna w 8.3.
  Reguły DOS 2: pierwszy znak musi być literą, dalej litery i cyfry. }
function StringToRawName(const AName: string; out ARaw: array of Byte): Boolean;
{ Wariant z luźniejszymi regułami - SpartaDOS dopuszcza podkreślenie i cyfrę
  na pierwszej pozycji. }
function StringToRawNameEx(const AName: string; AAllowUnderscore,
  AAllowDigitFirst: Boolean; out ARaw: array of Byte): Boolean;
{ Zamiana dowolnej nazwy z dysku hosta na poprawną nazwę 8.3.
  Reguły DOS 2: znaki niedozwolone są pomijane, nie podmieniane na '_' -
  podkreślenie samo jest w DOS 2 niedozwolone i taka nazwa zostałaby potem
  odrzucona przy zapisie. Polskie litery są transliterowane. }
function MakeAtariName(const AHostName: string): string;
{ Wariant z regułami luźniejszymi (SpartaDOS): dopuszcza '_' i cyfrę na
  pierwszej pozycji. }
function MakeAtariNameEx(const AHostName: string; AAllowUnderscore,
  AAllowDigitFirst: Boolean): string;
function IsValidAtariNameChar(AChar: Char; AFirst: Boolean): Boolean;
function AtariNameHash(const AText: string): LongWord;
function AtariNameWithIndex(const ABase: string; AValue: LongWord;
  AWidth: Integer): string;

{ --- pomocnicze: ścieżki --- }
function NormalizePath(const APath: string): string;
function SplitPathParent(const APath: string; out AParent, AName: string): Boolean;
function CombineAtariPath(const APath, AName: string): string;

{ --- pomocnicze: ATASCII --- }
function AtasciiToUtf8(const AData: TBytes): string;
function Utf8ToAtascii(const AText: string): TBytes;

implementation

function IsValidAtariNameChar(AChar: Char; AFirst: Boolean): Boolean;
begin
  { DOS 2 wymaga litery na pierwszej pozycji; dalej litery i cyfry. }
  AChar := UpCase(AChar);
  Result := (AChar >= 'A') and (AChar <= 'Z');
  if not Result and not AFirst then
    Result := (AChar >= '0') and (AChar <= '9');
end;

function RawNameToString(const ARaw: array of Byte): string;
var
  I: Integer;
  Base, Ext: string;
  Ch: Char;
begin
  Base := '';
  Ext := '';
  for I := 0 to 7 do
  begin
    Ch := Chr(ARaw[I] and $7F);
    if Ch <> ' ' then
      Base := Base + Ch;
  end;
  for I := 8 to 10 do
  begin
    if I > High(ARaw) then
      Break;
    Ch := Chr(ARaw[I] and $7F);
    if Ch <> ' ' then
      Ext := Ext + Ch;
  end;
  Result := Trim(Base);
  if Ext <> '' then
    Result := Result + '.' + Trim(Ext);
end;

function StringToRawName(const AName: string; out ARaw: array of Byte): Boolean;
begin
  Result := StringToRawNameEx(AName, False, False, ARaw);
end;

function StringToRawNameEx(const AName: string; AAllowUnderscore,
  AAllowDigitFirst: Boolean; out ARaw: array of Byte): Boolean;
var
  Base, Ext, S: string;
  DotPos, I: Integer;

  function Allowed(AChar: Char; AFirst: Boolean): Boolean;
  begin
    Result := IsValidAtariNameChar(AChar, AFirst and not AAllowDigitFirst);
    if not Result and AAllowUnderscore and (AChar = '_') then
      Result := True;
  end;

begin
  Result := False;
  for I := 0 to 10 do
    ARaw[I] := Ord(' ');

  S := UpperCase(Trim(AName));
  if S = '' then
    Exit;

  DotPos := LastDelimiter('.', S);
  if DotPos > 0 then
  begin
    Base := Copy(S, 1, DotPos - 1);
    Ext := Copy(S, DotPos + 1, MaxInt);
  end
  else
  begin
    Base := S;
    Ext := '';
  end;

  if (Base = '') or (Length(Base) > 8) or (Length(Ext) > 3) then
    Exit;

  for I := 1 to Length(Base) do
    if not Allowed(Base[I], I = 1) then
      Exit;
  for I := 1 to Length(Ext) do
    if not Allowed(Ext[I], False) then
      Exit;

  for I := 1 to Length(Base) do
    ARaw[I - 1] := Ord(Base[I]);
  for I := 1 to Length(Ext) do
    ARaw[7 + I] := Ord(Ext[I]);
  Result := True;
end;

{ Transliteracja polskich liter. Bez tego "ŻÓŁW.TXT" zostałby po odsianiu
  znaków spoza ASCII zredukowany do "W.TXT". }
function TransliteratePolish(const AText: string): string;
const
  Sources: array [0 .. 17] of string = ('ą', 'ć', 'ę', 'ł', 'ń', 'ó', 'ś', 'ź',
    'ż', 'Ą', 'Ć', 'Ę', 'Ł', 'Ń', 'Ó', 'Ś', 'Ź', 'Ż');
  Targets: array [0 .. 17] of string = ('A', 'C', 'E', 'L', 'N', 'O', 'S', 'Z',
    'Z', 'A', 'C', 'E', 'L', 'N', 'O', 'S', 'Z', 'Z');
var
  I: Integer;
begin
  Result := AText;
  for I := Low(Sources) to High(Sources) do
    Result := StringReplace(Result, Sources[I], Targets[I], [rfReplaceAll]);
end;

{ Skrót nazwy źródłowej - FNV-1a, 32-bit. Potrzebny, żeby nazwa 8.3 była czystą
  funkcją nazwy z dysku: ten sam plik zawsze trafia w to samo miejsce, niezależnie
  od kolejności kopiowania i od tego, co już leży w obrazie. Bez tego przypisanie
  zależałoby od kolejności, a wtedy powtórne skopiowanie jednego pliku z serii
  potrafi nadpisać sąsiada. }
function AtariNameHash(const AText: string): LongWord;
var
  I: Integer;
begin
  Result := 2166136261;
  for I := 1 to Length(AText) do
  begin
    Result := Result xor LongWord(Ord(UpCase(AText[I])));
    Result := Result * 16777619;
  end;
end;

{ Indeks szesnastkowy o zadanej szerokości - litery A-F są legalne w DOS 2
  i w SDFS, a indeks tylko doklejamy, więc wymóg litery na pierwszej pozycji
  zostaje spełniony. }
function AtariNameIndex(AValue: LongWord; AWidth: Integer): string;
const
  Digits = '0123456789ABCDEF';
var
  I: Integer;
begin
  Result := '';
  for I := 1 to AWidth do
  begin
    Result := Digits[(AValue and $0F) + 1] + Result;
    AValue := AValue shr 4;
  end;
end;

{ Dokleja indeks do bazy nazwy, obcinając ją tak, żeby zmieścić się w ośmiu
  znakach. }
function AtariNameWithIndex(const ABase: string; AValue: LongWord;
  AWidth: Integer): string;
begin
  Result := Copy(ABase, 1, 8 - AWidth) + AtariNameIndex(AValue, AWidth);
end;

function MakeAtariNameEx(const AHostName: string; AAllowUnderscore,
  AAllowDigitFirst: Boolean): string;
var
  Name, Base, Ext, HostBase: string;
  DotPos: Integer;
  Ch: Char;

  { Skrócenie bazy do ośmiu znaków. Zwykłe obcięcie z prawej kasuje najbardziej
    znaczący fragment nazwy: "zmienne_01" po odfiltrowaniu podkreślenia daje
    ZMIENNE01, a obcięcie zabiera właśnie tę cyfrę, która odróżnia pliki serii.
    Dlatego:

      - gdy nazwa kończy się cyframi, zachowujemy je (do czterech, a gdy liter
        jest mało - więcej), a obcinamy litery: ZMIENNE01 -> ZMIENN01;
      - gdy cyfr nie ma, obcinamy do siedmiu znaków i doklejamy indeks ze skrótu
        nazwy źródłowej. Nazwa jest wtedy nadal czystą funkcją nazwy z dysku,
        więc powtórne skopiowanie pliku nadpisuje jego własny plik, a nie
        sąsiada o podobnej nazwie. }
  function TruncateBase(const ABase: string): string;
  var
    Leading, Digits: string;
    Keep, P: Integer;
  begin
    if Length(ABase) <= 8 then
      Exit(ABase);

    P := Length(ABase);
    while (P > 0) and (ABase[P] >= '0') and (ABase[P] <= '9') do
      Dec(P);
    Leading := Copy(ABase, 1, P);
    Digits := Copy(ABase, P + 1, MaxInt);

    if Digits = '' then
      Exit(AtariNameWithIndex(ABase, AtariNameHash(HostBase), 1));

    { Cyfry dostają najwyżej cztery znaki, żeby literom została połowa nazwy.
      Gdy liter jest mniej, wolne miejsce oddajemy cyfrom - w nazwach typu
      "plik_1234567890" cyfry są całą treścią. Zawsze zostaje co najmniej
      jedna litera. }
    Keep := Length(Digits);
    if Keep > 4 then
      Keep := 4;
    if Length(Leading) < 8 - Keep then
    begin
      Keep := Length(Digits);
      if Keep > 8 - Length(Leading) then
        Keep := 8 - Length(Leading);
    end;
    if Keep > 7 then
      Keep := 7;

    Result := Copy(Leading, 1, 8 - Keep) +
      Copy(Digits, Length(Digits) - Keep + 1, Keep);
  end;

  { Zostawia tylko znaki, które dany system plików rzeczywiście przyjmie. }
  function Filter(const AText: string): string;
  var
    J: Integer;
    C: Char;
  begin
    Result := '';
    for J := 1 to Length(AText) do
    begin
      C := AText[J];
      if IsValidAtariNameChar(C, False) then
        Result := Result + UpCase(C)
      else if AAllowUnderscore and (C = '_') then
        Result := Result + C;
    end;
  end;

begin
  Name := UpperCase(TransliteratePolish(ExtractFileName(AHostName)));

  { Rozszerzenie bierzemy po ostatniej kropce - te w środku nazwy znikają
    razem z innymi niedozwolonymi znakami. }
  DotPos := LastDelimiter('.', Name);
  if DotPos > 0 then
  begin
    Base := Copy(Name, 1, DotPos - 1);
    Ext := Copy(Name, DotPos + 1, MaxInt);
  end
  else
  begin
    Base := Name;
    Ext := '';
  end;

  { Skrót liczymy z nazwy przed filtrowaniem: dwa pliki różniące się tylko
    znakami, które filtr usuwa, to nadal dwa różne pliki i mają dostać różne
    miejsca. }
  HostBase := Base;

  Base := Filter(Base);
  Ext := Filter(Ext);

  if Base = '' then
    Base := 'X';

  { DOS 2 wymaga litery na pierwszej pozycji. }
  if not AAllowDigitFirst then
  begin
    Ch := Base[1];
    if not IsValidAtariNameChar(Ch, True) then
      Base := 'X' + Base;
  end;

  Base := TruncateBase(Base);
  Ext := Copy(Ext, 1, 3);

  Result := Base;
  if Ext <> '' then
    Result := Result + '.' + Ext;
end;

function MakeAtariName(const AHostName: string): string;
begin
  Result := MakeAtariNameEx(AHostName, False, False);
end;

function NormalizePath(const APath: string): string;
var
  I: Integer;
begin
  Result := APath;
  for I := 1 to Length(Result) do
    if Result[I] = '\' then
      Result[I] := '/';
  while (Result <> '') and (Result[1] = '/') do
    Delete(Result, 1, 1);
  while (Result <> '') and (Result[Length(Result)] = '/') do
    Delete(Result, Length(Result), 1);
  Result := UpperCase(Result);
end;

function SplitPathParent(const APath: string; out AParent, AName: string): Boolean;
var
  P: string;
  SlashPos: Integer;
begin
  P := NormalizePath(APath);
  if P = '' then
  begin
    AParent := '';
    AName := '';
    Exit(False);
  end;
  SlashPos := LastDelimiter('/', P);
  if SlashPos > 0 then
  begin
    AParent := Copy(P, 1, SlashPos - 1);
    AName := Copy(P, SlashPos + 1, MaxInt);
  end
  else
  begin
    AParent := '';
    AName := P;
  end;
  Result := AName <> '';
end;

function CombineAtariPath(const APath, AName: string): string;
begin
  if APath = '' then
    Result := AName
  else
    Result := APath + '/' + AName;
end;

function AtasciiToUtf8(const AData: TBytes): string;
var
  I: Integer;
  B: Byte;
begin
  Result := '';
  for I := 0 to High(AData) do
  begin
    B := AData[I];
    case B of
      $9B: Result := Result + sLineBreak;
    else
      { Bez pełnej tablicy znaków graficznych - te trafiają jako '.'.
        Pełne mapowanie ATASCII dojdzie razem z podglądem plików. }
      if (B and $7F) >= 32 then
        Result := Result + Chr(B and $7F)
      else
        Result := Result + '.';
    end;
  end;
end;

function Utf8ToAtascii(const AText: string): TBytes;
var
  I, Len: Integer;
  Ch: Char;
begin
  Result := nil;
  SetLength(Result, Length(AText));
  Len := 0;
  I := 1;
  while I <= Length(AText) do
  begin
    Ch := AText[I];
    if Ch = #13 then
    begin
      Result[Len] := $9B;
      Inc(Len);
      if (I < Length(AText)) and (AText[I + 1] = #10) then
        Inc(I);
    end
    else if Ch = #10 then
    begin
      Result[Len] := $9B;
      Inc(Len);
    end
    else
    begin
      Result[Len] := Ord(Ch) and $FF;
      Inc(Len);
    end;
    Inc(I);
  end;
  SetLength(Result, Len);
end;

{ TAtariFileSystem }

constructor TAtariFileSystem.Create(AImage: TAtrImage; AOwnsImage: Boolean);
begin
  inherited Create;
  if AImage = nil then
    raise EAtariFsError.Create('Brak obrazu dyskietki');
  FImage := AImage;
  FOwnsImage := AOwnsImage;
end;

destructor TAtariFileSystem.Destroy;
begin
  if FOwnsImage then
    FImage.Free;
  inherited Destroy;
end;

class function TAtariFileSystem.Detect(AImage: TAtrImage): Boolean;
begin
  Result := False;
end;

function TAtariFileSystem.ImageRef: TAtrImage;
begin
  Result := FImage;
end;

procedure TAtariFileSystem.CheckWritable;
begin
  if FImage.WriteProtected then
    raise EAtariFsError.Create('Obraz jest oznaczony jako tylko do odczytu');
end;

function TAtariFileSystem.VolumeName: string;
begin
  Result := '';
end;

function TAtariFileSystem.FreeBytes: Int64;
begin
  Result := Int64(FreeSectors) * DataBytesPerSector;
end;

function TAtariFileSystem.TotalBytes: Int64;
begin
  Result := Int64(FImage.SectorCount) * DataBytesPerSector;
end;

function TAtariFileSystem.SupportsDirectories: Boolean;
begin
  Result := False;
end;

function TAtariFileSystem.SupportsTimestamps: Boolean;
begin
  Result := False;
end;

function TAtariFileSystem.MaxEntriesPerDirectory: Integer;
begin
  Result := 0; { 0 = bez limitu }
end;

function TAtariFileSystem.MakeValidName(const AHostName: string): string;
begin
  { Domyślnie reguły DOS 2 - najbardziej restrykcyjne z obsługiwanych. }
  Result := MakeAtariNameEx(AHostName, False, False);
end;

function TAtariFileSystem.Describe: string;
begin
  Result := Format('%s, wolne %d sektorów (%d B)',
    [TypeName, FreeSectors, FreeBytes]);
  if VolumeName <> '' then
    Result := Result + ', wolumen "' + VolumeName + '"';
end;

function TAtariFileSystem.Exists(const APath: string): Boolean;
var
  Entry: TAtariDirEntry;
begin
  Result := FindEntry(APath, Entry);
end;

procedure TAtariFileSystem.ExtractToStream(const APath: string; AStream: TStream);
var
  Data: TBytes;
begin
  Data := ReadFile(APath);
  if Length(Data) > 0 then
    AStream.WriteBuffer(Data[0], Length(Data));
end;

procedure TAtariFileSystem.WriteFile(const APath: string; const AData: TBytes;
  AOverwrite: Boolean);
begin
  raise EAtariFsError.CreateFmt('%s: zapis plików nie jest obsługiwany',
    [TypeName]);
end;

procedure TAtariFileSystem.DeleteFile(const APath: string);
begin
  raise EAtariFsError.CreateFmt('%s: usuwanie plików nie jest obsługiwane',
    [TypeName]);
end;

procedure TAtariFileSystem.CreateDirectory(const APath: string);
begin
  raise EAtariFsError.CreateFmt('%s: katalogi nie są obsługiwane', [TypeName]);
end;

procedure TAtariFileSystem.RemoveDirectory(const APath: string);
begin
  raise EAtariFsError.CreateFmt('%s: katalogi nie są obsługiwane', [TypeName]);
end;

procedure TAtariFileSystem.Rename(const AOldPath, ANewPath: string);
begin
  raise EAtariFsError.CreateFmt('%s: zmiana nazwy nie jest obsługiwana',
    [TypeName]);
end;

procedure TAtariFileSystem.SetLocked(const APath: string; ALocked: Boolean);
begin
  raise EAtariFsError.CreateFmt('%s: atrybuty nie są obsługiwane', [TypeName]);
end;

function TAtariFileSystem.SetTimestamp(const APath: string;
  ATimestamp: TDateTime): Boolean;
begin
  { Domyślnie: system plików nie przechowuje dat. }
  Result := False;
end;

procedure TAtariFileSystem.Save(const AFileName: string);
begin
  FImage.SaveToFile(AFileName);
end;

end.
