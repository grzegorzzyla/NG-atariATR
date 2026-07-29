{
  Atari.Fs.Sparta - system plików SpartaDOS / SDFS (obsługiwany także przez
  BW-DOS i SpartaDOS X).

  Szczegóły formatu: docs/FORMATS.md, rozdział 3. Różnice koncepcyjne wobec
  DOS 2.x, które kształtują ten kod:
    - nie ma linków w sektorach danych; kolejność sektorów pliku opisują
      "sector mapy" (łańcuch sektorów zawierających listy numerów sektorów),
    - katalogi są zwykłymi plikami (mają własne sector mapy), więc nie ma
      limitu 64 wpisów, a wpisy 23-bajtowe mogą przechodzić przez granice
      sektorów,
    - rozmiar pliku jest zapisany dokładnie (24 bity) we wpisie katalogu,
    - bitmapa wolnych sektorów jest ciągła i zaczyna się w sektorze wskazanym
      w bloku bootowym.
}
unit Atari.Fs.Sparta;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, Atari.Atr, Atari.FileSystem;

const
  { Pola bloku bootowego (sektor 1). }
  SfsSignatureOffset = 7;
  SfsSignature = $80;
  SfsRootMapOffset = 9;
  SfsTotalSectorsOffset = 11;
  SfsFreeSectorsOffset = 13;
  SfsBitmapCountOffset = 15;
  SfsFirstBitmapOffset = 16;
  SfsDataHintOffset = 18;
  SfsDirHintOffset = 20;
  SfsVolumeNameOffset = 22;
  SfsVolumeNameLength = 8;
  SfsTracksOffset = 30;
  SfsSectorSizeOffset = 31;
  SfsVersionOffset = 32;
  SfsSequenceOffset = 38;
  SfsRandomOffset = 39;
  SfsBootMapOffset = 40;

  { Wpis katalogu. }
  SfsEntrySize = 23;
  SfsEntryStatus = 0;
  SfsEntryMap = 1;
  SfsEntrySize24 = 3;
  SfsEntryName = 6;
  SfsEntryNameLength = 11;
  SfsEntryDate = 17;
  SfsEntryTime = 20;

  { Bity statusu wpisu. }
  sfsProtected = $01;
  sfsHidden = $02;
  sfsArchived = $04;
  sfsInUse = $08;
  sfsDeleted = $10;
  sfsDirectory = $20;

  { Pierwsze 4 bajty sector mapy to wskaźniki na następną i poprzednią mapę. }
  SfsMapHeaderSize = 4;

type
  TSpartaSectorList = array of LongWord;

  TSpartaFileSystem = class(TAtariFileSystem)
  private
    FRootDirMap: LongWord;
    FTotalSectors: LongWord;
    FBitmapCount: LongWord;
    FFirstBitmapSector: LongWord;
    FVolumeName: string;
    FVersion: Byte;
    procedure ReadSuperblock;
    function BootByte(AOffset: Integer): Byte;
    function BootWord(AOffset: Integer): Word;
    function DataSectorsPerMap: Integer;

    { Lista sektorów danych pliku w kolejności odczytu (0 = dziura). }
    function ReadDataSectors(AFirstMap: LongWord): TSpartaSectorList;
    { Lista samych sector map pliku. }
    function ReadMapSectors(AFirstMap: LongWord): TSpartaSectorList;
    { Zawartość pliku obcięta do ASize bajtów; ASize < 0 = całe sektory. }
    function ReadContent(AFirstMap: LongWord; ASize: Int64): TBytes;

    function ResolveDirMap(const APath: string): LongWord;
    function EntriesOf(ADirMap: LongWord): TAtariDirEntries;
    function FindInDir(ADirMap: LongWord; const AName: string;
      out AEntry: TAtariDirEntry): Boolean;
    function DecodeTimestamp(APtr: PByte; out ATimestamp: TDateTime): Boolean;

    { --- zapis: bitmapa i alokacja --- }
    procedure SetBootByte(AOffset: Integer; AValue: Byte);
    procedure SetBootWord(AOffset: Integer; AValue: Word);
    procedure BumpSequence;
    procedure LocateBit(ASector: LongWord; out ABitmapSector: LongWord;
      out AOffset: Integer; out AMask: Byte);
    function IsSectorFree(ASector: LongWord): Boolean;
    procedure SetSectorState(ASector: LongWord; AFree: Boolean);
    function FirstAllocatableSector: LongWord;
    function HighestUsableSector: LongWord;
    function AllocateSector: LongWord;
    procedure FreeSector(ASector: LongWord);
    procedure CheckWriteSupported;

    { --- zapis: pliki jako łańcuchy sector map --- }
    function MapForBlock(AFirstMap: LongWord; ABlock: Integer;
      AAllocate: Boolean; out ASlot: Integer): LongWord;
    function DataSectorForBlock(AFirstMap: LongWord; ABlock: Integer;
      AAllocate: Boolean): LongWord;
    procedure EnsureCapacity(AFirstMap: LongWord; ASize: Int64);
    procedure WriteAt(AFirstMap: LongWord; AOffset: Int64; const AData: TBytes;
      ALength: Integer);
    function BuildFile(const AData: TBytes): LongWord;
    procedure FreeFileChain(AFirstMap: LongWord);

    { --- zapis: katalogi --- }
    function DirContentSize(ADirMap: LongWord): Int64;
    function DirParentMap(ADirMap: LongWord): LongWord;
    procedure SetDirContentSize(ADirMap: LongWord; ASize: Int64);
    function EntryOffsetByMap(ADirMap, ATargetMap: LongWord): Int64;
    function EntryOffsetByName(ADirMap: LongWord; const AName: string;
      out AStatus: Byte; out AMap: LongWord): Int64;
    procedure StoreEntryAt(ADirMap: LongWord; AOffset: Int64; AStatus: Byte;
      AMap: LongWord; ASize: Int64; const ARaw: array of Byte;
      ATimestamp: TDateTime);
    procedure AddEntry(ADirMap: LongWord; AStatus: Byte; AMap: LongWord;
      ASize: Int64; const ARaw: array of Byte; ATimestamp: TDateTime);
    procedure SetEntryStatusAt(ADirMap: LongWord; AOffset: Int64; AStatus: Byte);
    function EntryStatusAt(ADirMap: LongWord; AOffset: Int64): Byte;
  public
    class function Detect(AImage: TAtrImage): Boolean; override;
    { Inicjalizacja pustego SDFS na istniejącym obrazie. Zachowanie kodu
      bootowego pozwala zrobić z obrazu wzorcowego dysk bootowalny - polami
      superbloku i tak nadpisujemy geometrię. }
    class procedure FormatDisk(AImage: TAtrImage; const AVolumeName: string = '';
      APreserveBootCode: Boolean = False);

    constructor Create(AImage: TAtrImage; AOwnsImage: Boolean = False); override;

    function TypeName: string; override;
    function VolumeName: string; override;
    function FreeSectors: LongWord; override;
    function DataBytesPerSector: Integer; override;
    function SupportsDirectories: Boolean; override;
    function SupportsTimestamps: Boolean; override;
    function Describe: string; override;
    function MakeValidName(const AHostName: string): string; override;

    function ListDirectory(const APath: string): TAtariDirEntries; override;
    function FindEntry(const APath: string; out AEntry: TAtariDirEntry): Boolean;
      override;
    function ReadFile(const APath: string): TBytes; override;

    procedure WriteFile(const APath: string; const AData: TBytes;
      AOverwrite: Boolean = False); override;
    procedure DeleteFile(const APath: string); override;
    procedure CreateDirectory(const APath: string); override;
    procedure RemoveDirectory(const APath: string); override;
    procedure Rename(const AOldPath, ANewPath: string); override;
    procedure SetLocked(const APath: string; ALocked: Boolean); override;
    function SetTimestamp(const APath: string; ATimestamp: TDateTime): Boolean;
      override;

    { Sector mapa pliku ładowanego przy starcie systemu. SDFS trzyma ją wprost
      w superbloku, więc uczynienie obrazu bootowalnym sprowadza się do
      skopiowania kodu bootowego i ustawienia tego wskaźnika. }
    function BootFileMap: LongWord;
    procedure SetBootFileMap(AMap: LongWord);

    property RootDirectoryMap: LongWord read FRootDirMap;
    property TotalSectors: LongWord read FTotalSectors;
    property BitmapSectorCount: LongWord read FBitmapCount;
    property FirstBitmapSector: LongWord read FFirstBitmapSector;
    property FormatVersion: Byte read FVersion;
  end;

{ Liczba sektorów bitmapy dla danej geometrii - tak jak liczy to SpartaDOS. }
function CalcBitmapSectors(ASectorSize: Word; ASectorCount: LongWord): LongWord;

implementation

function CalcBitmapSectors(ASectorSize: Word; ASectorCount: LongWord): LongWord;
var
  Bytes: LongWord;
begin
  { Bit na każdy sektor, plus bit dla nieistniejącego sektora 0. }
  Bytes := (ASectorCount + 8) div 8;
  Result := (Bytes + ASectorSize - 1) div ASectorSize;
end;

{ TSpartaFileSystem }

constructor TSpartaFileSystem.Create(AImage: TAtrImage; AOwnsImage: Boolean);
begin
  inherited Create(AImage, AOwnsImage);
  ReadSuperblock;
end;

function TSpartaFileSystem.BootByte(AOffset: Integer): Byte;
var
  P: PByte;
begin
  P := Image.SectorPtr(1);
  Inc(P, AOffset);
  Result := P^;
end;

function TSpartaFileSystem.BootWord(AOffset: Integer): Word;
begin
  Result := BootByte(AOffset) or (Word(BootByte(AOffset + 1)) shl 8);
end;

procedure TSpartaFileSystem.ReadSuperblock;
var
  I: Integer;
  B: Byte;
begin
  FRootDirMap := BootWord(SfsRootMapOffset);
  FTotalSectors := BootWord(SfsTotalSectorsOffset);
  FBitmapCount := BootByte(SfsBitmapCountOffset);
  FFirstBitmapSector := BootWord(SfsFirstBitmapOffset);
  FVersion := BootByte(SfsVersionOffset);

  FVolumeName := '';
  for I := 0 to SfsVolumeNameLength - 1 do
  begin
    B := BootByte(SfsVolumeNameOffset + I) and $7F;
    if (B >= 32) and (B < 127) then
      FVolumeName := FVolumeName + Chr(B);
  end;
  FVolumeName := Trim(FVolumeName);

  if FRootDirMap = 0 then
    raise EAtariFsError.Create(
      'SpartaDOS: blok bootowy nie wskazuje katalogu głównego');
  if not Image.IsValidSector(FRootDirMap) then
    raise EAtariFsError.CreateFmt(
      'SpartaDOS: nieprawidłowy sektor katalogu głównego (%d)', [FRootDirMap]);
end;

class function TSpartaFileSystem.Detect(AImage: TAtrImage): Boolean;
var
  P: PByte;
  Total, Free_, RootMap, BitmapCount, FirstBitmap: LongWord;

  function Word16(AOffset: Integer): LongWord;
  var
    Q: PByte;
  begin
    Q := P;
    Inc(Q, AOffset);
    Result := Q^;
    Inc(Q);
    Result := Result or (LongWord(Q^) shl 8);
  end;

begin
  Result := False;
  if AImage.SectorCount < 8 then
    Exit;

  P := AImage.SectorPtr(1);

  { Sygnatura SDFS. }
  if Word16(SfsSignatureOffset) and $FF <> SfsSignature then
    Exit;

  Total := Word16(SfsTotalSectorsOffset);
  Free_ := Word16(SfsFreeSectorsOffset);
  RootMap := Word16(SfsRootMapOffset);
  FirstBitmap := Word16(SfsFirstBitmapOffset);
  P := AImage.SectorPtr(1);
  Inc(P, SfsBitmapCountOffset);
  BitmapCount := P^;
  P := AImage.SectorPtr(1);

  { Liczba sektorów z bloku bootowego musi zgadzać się z obrazem. Dopuszczamy
    obrazy nieco większe (np. dopełnione), ale nie mniejsze - inaczej
    struktury wskazywałyby poza obraz. }
  if (Total = 0) or (Total > AImage.SectorCount) then
    Exit;
  if Free_ > Total then
    Exit;
  if (RootMap < 1) or (RootMap > Total) then
    Exit;
  if (FirstBitmap < 1) or (FirstBitmap > Total) then
    Exit;
  if (BitmapCount = 0) or (FirstBitmap + BitmapCount - 1 > Total) then
    Exit;

  { Bitmapa musi mieć rozsądny rozmiar dla tej geometrii - to odsiewa obrazy,
    w których bajt 7 przypadkiem ma wartość $80. }
  if BitmapCount > CalcBitmapSectors(AImage.SectorSize, Total) + 1 then
    Exit;

  Result := True;
end;

function TSpartaFileSystem.TypeName: string;
begin
  { Wersja $11 to SpartaDOS 1.1, $20 i wyżej to 2.x/SDX/BW-DOS. }
  if FVersion = $11 then
    Result := 'SpartaDOS 1.1'
  else
    Result := 'SpartaDOS';
end;

function TSpartaFileSystem.VolumeName: string;
begin
  Result := FVolumeName;
end;

function TSpartaFileSystem.FreeSectors: LongWord;
begin
  Result := BootWord(SfsFreeSectorsOffset);
end;

function TSpartaFileSystem.DataBytesPerSector: Integer;
begin
  { W SDFS cały sektor danych jest danymi - nie ma bajtów linków. }
  Result := Image.SectorSize;
end;

function TSpartaFileSystem.SupportsDirectories: Boolean;
begin
  Result := True;
end;

function TSpartaFileSystem.SupportsTimestamps: Boolean;
begin
  Result := True;
end;

function TSpartaFileSystem.Describe: string;
begin
  Result := inherited Describe;
  Result := Result + Format(', bitmapa: %d sekt. od %d, katalog główny: mapa %d',
    [FBitmapCount, FFirstBitmapSector, FRootDirMap]);
end;

function TSpartaFileSystem.MakeValidName(const AHostName: string): string;
begin
  { SDFS jest łagodniejszy od DOS 2: dopuszcza podkreślenie i cyfrę na
    pierwszej pozycji, więc mniej znaków z nazwy hosta przepada. }
  Result := MakeAtariNameEx(AHostName, True, True);
end;

function TSpartaFileSystem.DataSectorsPerMap: Integer;
begin
  Result := (Image.SectorSize - SfsMapHeaderSize) div 2;
end;

function TSpartaFileSystem.ReadMapSectors(AFirstMap: LongWord): TSpartaSectorList;
var
  Map: LongWord;
  Count: Integer;
  Visited: TBytes;
  P: PByte;
begin
  Result := nil;
  if AFirstMap = 0 then
    Exit;

  Visited := nil;
  SetLength(Visited, Image.SectorCount + 1);
  Count := 0;
  Map := AFirstMap;

  while Map <> 0 do
  begin
    if not Image.IsValidSector(Map) then
      raise EAtariFsError.CreateFmt(
        'SpartaDOS: sector mapa wskazuje nieprawidłowy sektor %d', [Map]);
    if Visited[Map] <> 0 then
      raise EAtariFsError.CreateFmt(
        'SpartaDOS: pętla w łańcuchu sector map na sektorze %d', [Map]);
    Visited[Map] := 1;

    if Count >= Length(Result) then
      SetLength(Result, Count + 16);
    Result[Count] := Map;
    Inc(Count);

    { Bajty 0-1: następna mapa. }
    P := Image.SectorPtr(Map);
    Map := P^;
    Inc(P);
    Map := Map or (LongWord(P^) shl 8);
  end;

  SetLength(Result, Count);
end;

function TSpartaFileSystem.ReadDataSectors(AFirstMap: LongWord): TSpartaSectorList;
var
  Maps: TSpartaSectorList;
  I, J, PerMap, Count: Integer;
  P: PByte;
  Sector: LongWord;
begin
  Result := nil;
  Maps := ReadMapSectors(AFirstMap);
  PerMap := DataSectorsPerMap;
  SetLength(Result, Length(Maps) * PerMap);
  Count := 0;

  for I := 0 to High(Maps) do
  begin
    P := Image.SectorPtr(Maps[I]);
    Inc(P, SfsMapHeaderSize);
    for J := 0 to PerMap - 1 do
    begin
      Sector := P^;
      Inc(P);
      Sector := Sector or (LongWord(P^) shl 8);
      Inc(P);
      Result[Count] := Sector;
      Inc(Count);
    end;
  end;

  { Końcowe zera to niewykorzystane wpisy ostatniej mapy - obcinamy je.
    Zera w środku listy są istotne: to dziury w pliku (sparse). }
  while (Count > 0) and (Result[Count - 1] = 0) do
    Dec(Count);
  SetLength(Result, Count);
end;

function TSpartaFileSystem.ReadContent(AFirstMap: LongWord; ASize: Int64): TBytes;
var
  Sectors: TSpartaSectorList;
  I: Integer;
  Offset, Remaining, Chunk: Int64;
  Total: Int64;
begin
  Result := nil;
  Sectors := ReadDataSectors(AFirstMap);
  Total := Int64(Length(Sectors)) * Image.SectorSize;

  if (ASize < 0) or (ASize > Total) then
    { Rozmiar z katalogu bywa niespójny z liczbą sektorów - nie czytamy poza
      to, co faktycznie jest przydzielone. }
    ASize := Total;

  SetLength(Result, ASize);
  Offset := 0;
  Remaining := ASize;

  for I := 0 to High(Sectors) do
  begin
    if Remaining <= 0 then
      Break;
    Chunk := Image.SectorSize;
    if Chunk > Remaining then
      Chunk := Remaining;

    if Sectors[I] = 0 then
      { Dziura w pliku - w SDFS czyta się ją jako zera. }
      FillChar(Result[Offset], Chunk, 0)
    else
    begin
      if not Image.IsValidSector(Sectors[I]) then
        raise EAtariFsError.CreateFmt(
          'SpartaDOS: plik wskazuje nieprawidłowy sektor %d', [Sectors[I]]);
      Move(Image.SectorPtr(Sectors[I])^, Result[Offset], Chunk);
    end;

    Inc(Offset, Chunk);
    Dec(Remaining, Chunk);
  end;
end;

function TSpartaFileSystem.DecodeTimestamp(APtr: PByte;
  out ATimestamp: TDateTime): Boolean;
var
  Day, Month, Year, Hour, Minute, Second: Byte;
  FullYear: Word;
begin
  ATimestamp := 0;
  Result := False;

  Day := APtr^;
  Inc(APtr);
  Month := APtr^;
  Inc(APtr);
  Year := APtr^;
  Inc(APtr);
  Hour := APtr^;
  Inc(APtr);
  Minute := APtr^;
  Inc(APtr);
  Second := APtr^;

  if (Day < 1) or (Day > 31) or (Month < 1) or (Month > 12) then
    Exit;
  if (Hour > 23) or (Minute > 59) or (Second > 59) then
    Exit;

  { Rok dwucyfrowy: Atari 8-bit to lata 80. i 90., więc granicę stawiamy na 80. }
  if Year < 80 then
    FullYear := 2000 + Year
  else
    FullYear := 1900 + Year;

  Result := TryEncodeDate(FullYear, Month, Day, ATimestamp);
  if Result then
    ATimestamp := ATimestamp + EncodeTime(Hour, Minute, Second, 0);
end;

function TSpartaFileSystem.EntriesOf(ADirMap: LongWord): TAtariDirEntries;
var
  Data: TBytes;
  Offset, Count, I: Integer;
  Status: Byte;
  Name: string;
  Entry: TAtariDirEntry;
  P: PByte;
  Raw: array [0 .. 10] of Byte;
begin
  Result := nil;
  { Katalog jest plikiem - czytamy go w całości, więc wpisy przechodzące przez
    granice sektorów obsługują się same. }
  Data := ReadContent(ADirMap, -1);
  if Length(Data) < SfsEntrySize then
    Exit;

  SetLength(Result, Length(Data) div SfsEntrySize);
  Count := 0;

  { Wpis 0 opisuje sam katalog (nazwa, rozmiar, katalog nadrzędny) - pomijamy. }
  Offset := SfsEntrySize;
  while Offset + SfsEntrySize <= Length(Data) do
  begin
    P := PByte(@Data[Offset]);
    Status := P^;

    if Status = 0 then
      Break;   { koniec katalogu }

    if ((Status and sfsInUse) <> 0) and ((Status and sfsDeleted) = 0) then
    begin
      FillChar(Entry, SizeOf(Entry), 0);

      for I := 0 to SfsEntryNameLength - 1 do
        Raw[I] := Data[Offset + SfsEntryName + I];
      Move(Raw[0], Entry.RawName[0], SfsEntryNameLength);
      Name := RawNameToString(Raw);

      Entry.Name := Name;
      Entry.FirstSector := Data[Offset + SfsEntryMap] or
        (LongWord(Data[Offset + SfsEntryMap + 1]) shl 8);
      Entry.Size := Int64(Data[Offset + SfsEntrySize24]) or
        (Int64(Data[Offset + SfsEntrySize24 + 1]) shl 8) or
        (Int64(Data[Offset + SfsEntrySize24 + 2]) shl 16);
      Entry.IsDirectory := (Status and sfsDirectory) <> 0;
      Entry.EntryIndex := Offset div SfsEntrySize;

      if Entry.IsDirectory then
        Include(Entry.Attrs, afDirectory);
      if (Status and sfsProtected) <> 0 then
        Include(Entry.Attrs, afLocked);
      if (Status and sfsHidden) <> 0 then
        Include(Entry.Attrs, afHidden);
      if (Status and sfsArchived) <> 0 then
        Include(Entry.Attrs, afArchived);

      Entry.HasTimestamp := DecodeTimestamp(PByte(@Data[Offset + SfsEntryDate]),
        Entry.Timestamp);

      { Liczba sektorów nie jest przechowywana - wyliczamy z rozmiaru. }
      if Entry.Size > 0 then
        Entry.SizeSectors := LongWord((Entry.Size + Image.SectorSize - 1) div
          Image.SectorSize)
      else
        Entry.SizeSectors := 0;

      if (Name <> '') then
      begin
        Result[Count] := Entry;
        Inc(Count);
      end;
    end;

    Inc(Offset, SfsEntrySize);
  end;

  SetLength(Result, Count);
end;

function TSpartaFileSystem.FindInDir(ADirMap: LongWord; const AName: string;
  out AEntry: TAtariDirEntry): Boolean;
var
  Entries: TAtariDirEntries;
  I: Integer;
begin
  Result := False;
  Entries := EntriesOf(ADirMap);
  for I := 0 to High(Entries) do
    if SameText(Entries[I].Name, AName) then
    begin
      AEntry := Entries[I];
      Exit(True);
    end;
end;

function TSpartaFileSystem.ResolveDirMap(const APath: string): LongWord;
var
  Path, Part: string;
  SlashPos: Integer;
  Entry: TAtariDirEntry;
begin
  Result := FRootDirMap;
  Path := NormalizePath(APath);
  while Path <> '' do
  begin
    SlashPos := Pos('/', Path);
    if SlashPos > 0 then
    begin
      Part := Copy(Path, 1, SlashPos - 1);
      Path := Copy(Path, SlashPos + 1, MaxInt);
    end
    else
    begin
      Part := Path;
      Path := '';
    end;

    if not FindInDir(Result, Part, Entry) then
      raise EAtariFsNotFound.CreateFmt('Nie ma katalogu "%s"', [Part]);
    if not Entry.IsDirectory then
      raise EAtariFsError.CreateFmt('"%s" nie jest katalogiem', [Part]);
    Result := Entry.FirstSector;
  end;
end;

function TSpartaFileSystem.ListDirectory(const APath: string): TAtariDirEntries;
begin
  Result := EntriesOf(ResolveDirMap(APath));
end;

function TSpartaFileSystem.FindEntry(const APath: string;
  out AEntry: TAtariDirEntry): Boolean;
var
  Parent, Name: string;
begin
  Result := False;
  if not SplitPathParent(APath, Parent, Name) then
    Exit;
  Result := FindInDir(ResolveDirMap(Parent), Name, AEntry);
end;

function TSpartaFileSystem.ReadFile(const APath: string): TBytes;
var
  Entry: TAtariDirEntry;
begin
  if not FindEntry(APath, Entry) then
    raise EAtariFsNotFound.CreateFmt('Nie ma pliku "%s"', [APath]);
  if Entry.IsDirectory then
    raise EAtariFsError.CreateFmt('"%s" jest katalogiem', [APath]);
  Result := ReadContent(Entry.FirstSector, Entry.Size);
end;

function TSpartaFileSystem.BootFileMap: LongWord;
begin
  Result := BootWord(SfsBootMapOffset);
end;

procedure TSpartaFileSystem.SetBootFileMap(AMap: LongWord);
begin
  SetBootWord(SfsBootMapOffset, Word(AMap));
  BumpSequence;
end;

{ ===========================================================================
  ZAPIS
  =========================================================================== }

procedure TSpartaFileSystem.CheckWriteSupported;
begin
  CheckWritable;
  if (Image.SectorSize <> 128) and (Image.SectorSize <> 256) then
    raise EAtariFsError.CreateFmt(
      'Zapis SDFS obsługujemy dla sektorów 128 i 256 B (obraz ma %d B)',
      [Image.SectorSize]);
end;

procedure TSpartaFileSystem.SetBootByte(AOffset: Integer; AValue: Byte);
var
  P: PByte;
begin
  P := Image.SectorPtr(1);
  Inc(P, AOffset);
  P^ := AValue;
  Image.Modified := True;
end;

procedure TSpartaFileSystem.SetBootWord(AOffset: Integer; AValue: Word);
begin
  SetBootByte(AOffset, AValue and $FF);
  SetBootByte(AOffset + 1, AValue shr 8);
end;

procedure TSpartaFileSystem.BumpSequence;
begin
  { SpartaDOS inkrementuje ten licznik przy każdej modyfikacji dysku - dzięki
    temu DOS wie, że musi odświeżyć swoje bufory. }
  SetBootByte(SfsSequenceOffset, Byte(BootByte(SfsSequenceOffset) + 1));
end;

procedure TSpartaFileSystem.LocateBit(ASector: LongWord;
  out ABitmapSector: LongWord; out AOffset: Integer; out AMask: Byte);
var
  ByteIndex: LongWord;
begin
  { Bitmapa jest ciągła: bit dla sektora N to bit (7 - N mod 8) bajtu N div 8,
    licząc od początku pierwszego sektora bitmapy. }
  ByteIndex := ASector shr 3;
  ABitmapSector := FFirstBitmapSector + ByteIndex div Image.SectorSize;
  AOffset := Integer(ByteIndex mod Image.SectorSize);
  AMask := Byte($80 shr (ASector and 7));
end;

function TSpartaFileSystem.IsSectorFree(ASector: LongWord): Boolean;
var
  BitmapSector: LongWord;
  Offset: Integer;
  Mask: Byte;
  P: PByte;
begin
  Result := False;
  if (ASector < 1) or (ASector > HighestUsableSector) then
    Exit;
  LocateBit(ASector, BitmapSector, Offset, Mask);
  if not Image.IsValidSector(BitmapSector) then
    Exit;
  P := Image.SectorPtr(BitmapSector);
  Inc(P, Offset);
  Result := (P^ and Mask) <> 0;
end;

procedure TSpartaFileSystem.SetSectorState(ASector: LongWord; AFree: Boolean);
var
  BitmapSector: LongWord;
  Offset: Integer;
  Mask: Byte;
  P: PByte;
begin
  LocateBit(ASector, BitmapSector, Offset, Mask);
  if not Image.IsValidSector(BitmapSector) then
    raise EAtariFsError.CreateFmt(
      'SpartaDOS: bitmapa dla sektora %d leży poza obrazem (sektor %d)',
      [ASector, BitmapSector]);
  P := Image.SectorPtr(BitmapSector);
  Inc(P, Offset);
  if AFree then
    P^ := P^ or Mask
  else
    P^ := P^ and not Mask;
  Image.Modified := True;
end;

function TSpartaFileSystem.FirstAllocatableSector: LongWord;
begin
  { Za bitmapą - sektory 1-3 to boot, potem bitmapa. }
  Result := FFirstBitmapSector + FBitmapCount;
end;

function TSpartaFileSystem.HighestUsableSector: LongWord;
begin
  Result := FTotalSectors;
  if Result > Image.SectorCount then
    Result := Image.SectorCount;
  { Nie alokujemy w sektorach, których w pliku nie było. }
  if (Image.SectorsPresent > 0) and (Result > Image.SectorsPresent) then
    Result := Image.SectorsPresent;
end;

function TSpartaFileSystem.AllocateSector: LongWord;
var
  Sector, Limit, Hint: LongWord;
  Free_: LongWord;
begin
  Limit := HighestUsableSector;
  { Podpowiedź z superbloku pozwala pominąć już zajęty początek dysku. }
  Hint := BootWord(SfsDataHintOffset);
  if (Hint < FirstAllocatableSector) or (Hint > Limit) then
    Hint := FirstAllocatableSector;

  Sector := Hint;
  while (Sector <= Limit) and not IsSectorFree(Sector) do
    Inc(Sector);

  if Sector > Limit then
  begin
    { Podpowiedź mogła nas przenieść za wolne miejsce - szukamy od początku. }
    Sector := FirstAllocatableSector;
    while (Sector <= Limit) and not IsSectorFree(Sector) do
      Inc(Sector);
  end;

  if Sector > Limit then
    raise EAtariFsFull.Create('Brak wolnych sektorów na obrazie');

  SetSectorState(Sector, False);
  SetBootWord(SfsDataHintOffset, Word(Sector + 1));

  Free_ := BootWord(SfsFreeSectorsOffset);
  if Free_ > 0 then
    SetBootWord(SfsFreeSectorsOffset, Word(Free_ - 1));

  Result := Sector;
end;

procedure TSpartaFileSystem.FreeSector(ASector: LongWord);
var
  Free_, Hint: LongWord;
begin
  if (ASector < FirstAllocatableSector) or (ASector > HighestUsableSector) then
    Exit;
  if IsSectorFree(ASector) then
    Exit;   { już wolny - nie podbijamy licznika drugi raz }

  SetSectorState(ASector, True);
  Free_ := BootWord(SfsFreeSectorsOffset);
  SetBootWord(SfsFreeSectorsOffset, Word(Free_ + 1));

  { Zwolniony sektor powinien być widoczny dla alokatora. }
  Hint := BootWord(SfsDataHintOffset);
  if ASector < Hint then
    SetBootWord(SfsDataHintOffset, Word(ASector));
end;

function TSpartaFileSystem.MapForBlock(AFirstMap: LongWord; ABlock: Integer;
  AAllocate: Boolean; out ASlot: Integer): LongWord;
var
  PerMap, MapIndex, I: Integer;
  Map, Next: LongWord;
  P: PByte;
begin
  PerMap := DataSectorsPerMap;
  MapIndex := ABlock div PerMap;
  ASlot := ABlock mod PerMap;

  Map := AFirstMap;
  for I := 1 to MapIndex do
  begin
    P := Image.SectorPtr(Map);
    Next := P^;
    Inc(P);
    Next := Next or (LongWord(P^) shl 8);

    if Next = 0 then
    begin
      if not AAllocate then
        Exit(0);
      { Plik przekroczył pojemność mapy - dołączamy kolejną i wiążemy ją
        w obie strony (SDFS trzyma wskaźnik next i prev). }
      Next := AllocateSector;
      Image.ClearSector(Next);
      P := Image.SectorPtr(Map);
      P^ := Byte(Next and $FF);
      Inc(P);
      P^ := Byte(Next shr 8);
      P := Image.SectorPtr(Next);
      Inc(P, 2);
      P^ := Byte(Map and $FF);
      Inc(P);
      P^ := Byte(Map shr 8);
    end;
    Map := Next;
  end;

  Result := Map;
end;

function TSpartaFileSystem.DataSectorForBlock(AFirstMap: LongWord;
  ABlock: Integer; AAllocate: Boolean): LongWord;
var
  Map: LongWord;
  Slot: Integer;
  P: PByte;
begin
  Result := 0;
  Map := MapForBlock(AFirstMap, ABlock, AAllocate, Slot);
  if Map = 0 then
    Exit;

  P := Image.SectorPtr(Map);
  Inc(P, SfsMapHeaderSize + Slot * 2);
  Result := P^;
  Inc(P);
  Result := Result or (LongWord(P^) shl 8);

  if (Result = 0) and AAllocate then
  begin
    Result := AllocateSector;
    Image.ClearSector(Result);
    P := Image.SectorPtr(Map);
    Inc(P, SfsMapHeaderSize + Slot * 2);
    P^ := Byte(Result and $FF);
    Inc(P);
    P^ := Byte(Result shr 8);
  end;
end;

procedure TSpartaFileSystem.EnsureCapacity(AFirstMap: LongWord; ASize: Int64);
var
  Blocks, I: Integer;
begin
  Blocks := Integer((ASize + Image.SectorSize - 1) div Image.SectorSize);
  for I := 0 to Blocks - 1 do
    DataSectorForBlock(AFirstMap, I, True);
end;

procedure TSpartaFileSystem.WriteAt(AFirstMap: LongWord; AOffset: Int64;
  const AData: TBytes; ALength: Integer);
var
  Position, Remaining: Int64;
  Block, InBlock, Chunk, SourceOfs: Integer;
  Sector: LongWord;
  P: PByte;
begin
  Position := AOffset;
  Remaining := ALength;
  SourceOfs := 0;

  while Remaining > 0 do
  begin
    Block := Integer(Position div Image.SectorSize);
    InBlock := Integer(Position mod Image.SectorSize);
    Chunk := Image.SectorSize - InBlock;
    if Chunk > Remaining then
      Chunk := Integer(Remaining);

    Sector := DataSectorForBlock(AFirstMap, Block, True);
    P := Image.SectorPtr(Sector);
    Inc(P, InBlock);
    Move(AData[SourceOfs], P^, Chunk);

    Inc(Position, Chunk);
    Inc(SourceOfs, Chunk);
    Dec(Remaining, Chunk);
  end;
  Image.Modified := True;
end;

function TSpartaFileSystem.BuildFile(const AData: TBytes): LongWord;
begin
  { Każdy plik ma co najmniej jedną sector mapę - także plik zerowej długości. }
  Result := AllocateSector;
  Image.ClearSector(Result);
  if Length(AData) > 0 then
    WriteAt(Result, 0, AData, Length(AData));
end;

procedure TSpartaFileSystem.FreeFileChain(AFirstMap: LongWord);
var
  Maps, Data: TSpartaSectorList;
  I: Integer;
begin
  if AFirstMap = 0 then
    Exit;
  { Kolejność ma znaczenie: najpierw czytamy strukturę, potem zwalniamy. }
  Maps := ReadMapSectors(AFirstMap);
  Data := ReadDataSectors(AFirstMap);

  for I := 0 to High(Data) do
    if Data[I] <> 0 then
      FreeSector(Data[I]);
  for I := 0 to High(Maps) do
    FreeSector(Maps[I]);
end;

{ --- katalogi --------------------------------------------------------------- }

function TSpartaFileSystem.DirContentSize(ADirMap: LongWord): Int64;
var
  Sector: LongWord;
  P: PByte;
begin
  { Rozmiar katalogu siedzi w jego własnym pierwszym wpisie (bajty 3-5). }
  Sector := DataSectorForBlock(ADirMap, 0, False);
  if Sector = 0 then
    Exit(0);
  P := Image.SectorPtr(Sector);
  Inc(P, SfsEntrySize24);
  Result := P^;
  Inc(P);
  Result := Result or (Int64(P^) shl 8);
  Inc(P);
  Result := Result or (Int64(P^) shl 16);
end;

function TSpartaFileSystem.DirParentMap(ADirMap: LongWord): LongWord;
var
  Sector: LongWord;
  P: PByte;
begin
  Sector := DataSectorForBlock(ADirMap, 0, False);
  if Sector = 0 then
    Exit(0);
  P := Image.SectorPtr(Sector);
  Inc(P, SfsEntryMap);
  Result := P^;
  Inc(P);
  Result := Result or (LongWord(P^) shl 8);
end;

procedure TSpartaFileSystem.SetDirContentSize(ADirMap: LongWord; ASize: Int64);
var
  Buffer: TBytes;
  ParentMap: LongWord;
  EntryOffset: Int64;
begin
  Buffer := nil;
  SetLength(Buffer, 3);
  Buffer[0] := Byte(ASize and $FF);
  Buffer[1] := Byte((ASize shr 8) and $FF);
  Buffer[2] := Byte((ASize shr 16) and $FF);

  { Rozmiar katalogu trzymany jest w dwóch miejscach: w jego pierwszym wpisie
    i we wpisie w katalogu nadrzędnym. Muszą się zgadzać. }
  WriteAt(ADirMap, SfsEntrySize24, Buffer, 3);

  ParentMap := DirParentMap(ADirMap);
  if ParentMap <> 0 then
  begin
    EntryOffset := EntryOffsetByMap(ParentMap, ADirMap);
    if EntryOffset >= 0 then
      WriteAt(ParentMap, EntryOffset + SfsEntrySize24, Buffer, 3);
  end;
end;

function TSpartaFileSystem.EntryOffsetByMap(ADirMap, ATargetMap: LongWord): Int64;
var
  Data: TBytes;
  Offset: Int64;
  Size: Int64;
  Map: LongWord;
  Status: Byte;
begin
  Result := -1;
  Data := ReadContent(ADirMap, -1);
  Size := DirContentSize(ADirMap);
  if (Size <= 0) or (Size > Length(Data)) then
    Size := Length(Data);

  Offset := SfsEntrySize;
  while Offset + SfsEntrySize <= Size do
  begin
    Status := Data[Offset + SfsEntryStatus];
    Map := Data[Offset + SfsEntryMap] or
      (LongWord(Data[Offset + SfsEntryMap + 1]) shl 8);
    if (Status <> 0) and ((Status and sfsDeleted) = 0) and (Map = ATargetMap) then
      Exit(Offset);
    Inc(Offset, SfsEntrySize);
  end;
end;

function TSpartaFileSystem.EntryOffsetByName(ADirMap: LongWord;
  const AName: string; out AStatus: Byte; out AMap: LongWord): Int64;
var
  Data: TBytes;
  Offset, Size: Int64;
  Status: Byte;
  I: Integer;
  Raw: array [0 .. 10] of Byte;
begin
  Result := -1;
  AStatus := 0;
  AMap := 0;
  Data := ReadContent(ADirMap, -1);
  Size := DirContentSize(ADirMap);
  if (Size <= 0) or (Size > Length(Data)) then
    Size := Length(Data);

  Offset := SfsEntrySize;
  while Offset + SfsEntrySize <= Size do
  begin
    Status := Data[Offset + SfsEntryStatus];
    if (Status <> 0) and ((Status and sfsDeleted) = 0) and
      ((Status and sfsInUse) <> 0) then
    begin
      for I := 0 to 10 do
        Raw[I] := Data[Offset + SfsEntryName + I];
      if SameText(RawNameToString(Raw), AName) then
      begin
        AStatus := Status;
        AMap := Data[Offset + SfsEntryMap] or
          (LongWord(Data[Offset + SfsEntryMap + 1]) shl 8);
        Exit(Offset);
      end;
    end;
    Inc(Offset, SfsEntrySize);
  end;
end;

function TSpartaFileSystem.EntryStatusAt(ADirMap: LongWord;
  AOffset: Int64): Byte;
var
  Sector: LongWord;
  P: PByte;
  Block, InBlock: Integer;
begin
  Block := Integer(AOffset div Image.SectorSize);
  InBlock := Integer(AOffset mod Image.SectorSize);
  Sector := DataSectorForBlock(ADirMap, Block, False);
  if Sector = 0 then
    Exit(0);
  P := Image.SectorPtr(Sector);
  Inc(P, InBlock);
  Result := P^;
end;

procedure TSpartaFileSystem.SetEntryStatusAt(ADirMap: LongWord; AOffset: Int64;
  AStatus: Byte);
var
  Buffer: TBytes;
begin
  Buffer := nil;
  SetLength(Buffer, 1);
  Buffer[0] := AStatus;
  WriteAt(ADirMap, AOffset, Buffer, 1);
end;

procedure TSpartaFileSystem.StoreEntryAt(ADirMap: LongWord; AOffset: Int64;
  AStatus: Byte; AMap: LongWord; ASize: Int64; const ARaw: array of Byte;
  ATimestamp: TDateTime);
var
  Entry: TBytes;
  I: Integer;
  Year, Month, Day, Hour, Minute, Second, MSec: Word;
begin
  Entry := nil;
  SetLength(Entry, SfsEntrySize);
  for I := 0 to SfsEntrySize - 1 do
    Entry[I] := 0;

  Entry[SfsEntryStatus] := AStatus;
  Entry[SfsEntryMap] := Byte(AMap and $FF);
  Entry[SfsEntryMap + 1] := Byte(AMap shr 8);
  Entry[SfsEntrySize24] := Byte(ASize and $FF);
  Entry[SfsEntrySize24 + 1] := Byte((ASize shr 8) and $FF);
  Entry[SfsEntrySize24 + 2] := Byte((ASize shr 16) and $FF);
  for I := 0 to SfsEntryNameLength - 1 do
    Entry[SfsEntryName + I] := ARaw[I];

  if ATimestamp <> 0 then
  begin
    DecodeDate(ATimestamp, Year, Month, Day);
    DecodeTime(ATimestamp, Hour, Minute, Second, MSec);
    Entry[SfsEntryDate] := Byte(Day);
    Entry[SfsEntryDate + 1] := Byte(Month);
    Entry[SfsEntryDate + 2] := Byte(Year mod 100);
    Entry[SfsEntryTime] := Byte(Hour);
    Entry[SfsEntryTime + 1] := Byte(Minute);
    Entry[SfsEntryTime + 2] := Byte(Second);
  end;

  WriteAt(ADirMap, AOffset, Entry, SfsEntrySize);
end;

procedure TSpartaFileSystem.AddEntry(ADirMap: LongWord; AStatus: Byte;
  AMap: LongWord; ASize: Int64; const ARaw: array of Byte;
  ATimestamp: TDateTime);
var
  Size, Offset, Target: Int64;
  Status: Byte;
begin
  Size := DirContentSize(ADirMap);
  if Size < SfsEntrySize then
    Size := SfsEntrySize;   { sam nagłówek katalogu }

  { Najpierw szukamy skasowanego wpisu do ponownego użycia - tak robi
    SpartaDOS i dzięki temu katalog nie rośnie w nieskończoność. }
  Target := -1;
  Offset := SfsEntrySize;
  while Offset + SfsEntrySize <= Size do
  begin
    Status := EntryStatusAt(ADirMap, Offset);
    if (Status = 0) or ((Status and sfsDeleted) <> 0) then
    begin
      Target := Offset;
      Break;
    end;
    Inc(Offset, SfsEntrySize);
  end;

  if Target < 0 then
  begin
    { Katalog trzeba wydłużyć o jeden wpis. }
    Target := Size;
    EnsureCapacity(ADirMap, Target + SfsEntrySize);
    SetDirContentSize(ADirMap, Target + SfsEntrySize);
  end;

  StoreEntryAt(ADirMap, Target, AStatus, AMap, ASize, ARaw, ATimestamp);
end;

{ --- operacje publiczne ----------------------------------------------------- }

procedure TSpartaFileSystem.WriteFile(const APath: string; const AData: TBytes;
  AOverwrite: Boolean);
var
  Parent, Name: string;
  DirMap, FileMap: LongWord;
  Raw: array [0 .. 10] of Byte;
  Needed: Int64;
  Existing: TAtariDirEntry;
begin
  CheckWriteSupported;
  if not SplitPathParent(APath, Parent, Name) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka docelowa');
  if not StringToRawNameEx(Name, True, True, Raw) then
    raise EAtariFsError.CreateFmt(
      'Nazwa "%s" nie jest poprawną nazwą 8.3 dla SpartaDOS', [Name]);

  DirMap := ResolveDirMap(Parent);

  if FindInDir(DirMap, Name, Existing) then
  begin
    if not AOverwrite then
      raise EAtariFsExists.CreateFmt('Plik "%s" już istnieje', [APath]);
    if Existing.IsDirectory then
      raise EAtariFsError.CreateFmt('"%s" jest katalogiem', [APath]);
    DeleteFile(APath);
  end;

  { Sektory danych plus co najmniej jedna sector mapa, plus zapas na kolejne
    mapy - sprawdzamy z góry, żeby nie zostawić połowicznego zapisu. }
  Needed := (Int64(Length(AData)) + Image.SectorSize - 1) div Image.SectorSize;
  Needed := Needed + 1 + (Needed div DataSectorsPerMap) + 1;
  if Needed > FreeSectors then
    raise EAtariFsFull.CreateFmt(
      'Brak miejsca: potrzeba około %d sektorów, wolnych %d',
      [Needed, FreeSectors]);

  FileMap := BuildFile(AData);
  AddEntry(DirMap, sfsInUse, FileMap, Length(AData), Raw, Now);
  BumpSequence;
end;

procedure TSpartaFileSystem.DeleteFile(const APath: string);
var
  Parent, Name: string;
  DirMap, Map: LongWord;
  Offset: Int64;
  Status: Byte;
begin
  CheckWriteSupported;
  if not SplitPathParent(APath, Parent, Name) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka');
  DirMap := ResolveDirMap(Parent);

  Offset := EntryOffsetByName(DirMap, Name, Status, Map);
  if Offset < 0 then
    raise EAtariFsNotFound.CreateFmt('Nie ma pliku "%s"', [APath]);
  if (Status and sfsDirectory) <> 0 then
    raise EAtariFsError.CreateFmt(
      '"%s" jest katalogiem - użyj usuwania katalogu', [APath]);
  if (Status and sfsProtected) <> 0 then
    raise EAtariFsError.CreateFmt('Plik "%s" jest chroniony', [APath]);

  FreeFileChain(Map);
  { Wpis zostaje w katalogu, ale oznaczony jako skasowany - tak jak w SDFS. }
  SetEntryStatusAt(DirMap, Offset, (Status and not sfsInUse) or sfsDeleted);
  BumpSequence;
end;

procedure TSpartaFileSystem.CreateDirectory(const APath: string);
var
  Parent, Name: string;
  ParentMap, NewMap: LongWord;
  Raw: array [0 .. 10] of Byte;
  Existing: TAtariDirEntry;
  Stamp: TDateTime;
  Header: TBytes;
  I: Integer;
begin
  CheckWriteSupported;
  if not SplitPathParent(APath, Parent, Name) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka katalogu');
  if not StringToRawNameEx(Name, True, True, Raw) then
    raise EAtariFsError.CreateFmt('Nazwa "%s" nie jest poprawna dla SpartaDOS',
      [Name]);

  ParentMap := ResolveDirMap(Parent);
  if FindInDir(ParentMap, Name, Existing) then
    raise EAtariFsExists.CreateFmt('"%s" już istnieje', [APath]);
  if FreeSectors < 3 then
    raise EAtariFsFull.Create('Brak miejsca na nowy katalog');

  Stamp := Now;

  { Katalog to zwykły plik, którego pierwszy wpis opisuje sam katalog. }
  NewMap := AllocateSector;
  Image.ClearSector(NewMap);
  EnsureCapacity(NewMap, SfsEntrySize);

  Header := nil;
  SetLength(Header, SfsEntrySize);
  for I := 0 to SfsEntrySize - 1 do
    Header[I] := 0;
  WriteAt(NewMap, 0, Header, SfsEntrySize);

  { Pierwszy wpis: status $28 (w użyciu + katalog), wskaźnik na katalog
    nadrzędny, rozmiar samego nagłówka i nazwa katalogu. }
  StoreEntryAt(NewMap, 0, sfsInUse or sfsDirectory, ParentMap, SfsEntrySize,
    Raw, Stamp);

  AddEntry(ParentMap, sfsInUse or sfsDirectory, NewMap, SfsEntrySize, Raw, Stamp);
  BumpSequence;
end;

procedure TSpartaFileSystem.RemoveDirectory(const APath: string);
var
  Parent, Name: string;
  DirMap, Map: LongWord;
  Offset: Int64;
  Status: Byte;
  Content: TAtariDirEntries;
begin
  CheckWriteSupported;
  if not SplitPathParent(APath, Parent, Name) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka');
  DirMap := ResolveDirMap(Parent);

  Offset := EntryOffsetByName(DirMap, Name, Status, Map);
  if Offset < 0 then
    raise EAtariFsNotFound.CreateFmt('Nie ma katalogu "%s"', [APath]);
  if (Status and sfsDirectory) = 0 then
    raise EAtariFsError.CreateFmt('"%s" nie jest katalogiem', [APath]);

  Content := EntriesOf(Map);
  if Length(Content) > 0 then
    raise EAtariFsError.CreateFmt('Katalog "%s" nie jest pusty (%d wpisów)',
      [APath, Length(Content)]);

  FreeFileChain(Map);
  SetEntryStatusAt(DirMap, Offset, (Status and not sfsInUse) or sfsDeleted);
  BumpSequence;
end;

procedure TSpartaFileSystem.Rename(const AOldPath, ANewPath: string);
var
  OldParent, OldName, NewParent, NewName: string;
  DirMap, Map: LongWord;
  Offset: Int64;
  Status: Byte;
  Raw: array [0 .. 10] of Byte;
  Buffer: TBytes;
  I: Integer;
  Existing: TAtariDirEntry;
begin
  CheckWriteSupported;
  if not SplitPathParent(AOldPath, OldParent, OldName) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka źródłowa');
  if not SplitPathParent(ANewPath, NewParent, NewName) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka docelowa');
  if NormalizePath(OldParent) <> NormalizePath(NewParent) then
    raise EAtariFsError.Create(
      'Zmiana nazwy nie może przenosić między katalogami');
  if not StringToRawNameEx(NewName, True, True, Raw) then
    raise EAtariFsError.CreateFmt('Nazwa "%s" nie jest poprawna dla SpartaDOS',
      [NewName]);

  DirMap := ResolveDirMap(OldParent);
  Offset := EntryOffsetByName(DirMap, OldName, Status, Map);
  if Offset < 0 then
    raise EAtariFsNotFound.CreateFmt('Nie ma "%s"', [AOldPath]);
  if FindInDir(DirMap, NewName, Existing) then
    raise EAtariFsExists.CreateFmt('"%s" już istnieje', [NewName]);

  Buffer := nil;
  SetLength(Buffer, SfsEntryNameLength);
  for I := 0 to SfsEntryNameLength - 1 do
    Buffer[I] := Raw[I];
  WriteAt(DirMap, Offset + SfsEntryName, Buffer, SfsEntryNameLength);

  { Katalog trzyma swoją nazwę także w pierwszym wpisie własnej zawartości. }
  if (Status and sfsDirectory) <> 0 then
    WriteAt(Map, SfsEntryName, Buffer, SfsEntryNameLength);

  BumpSequence;
end;

procedure TSpartaFileSystem.SetLocked(const APath: string; ALocked: Boolean);
var
  Parent, Name: string;
  DirMap, Map: LongWord;
  Offset: Int64;
  Status: Byte;
begin
  CheckWriteSupported;
  if not SplitPathParent(APath, Parent, Name) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka');
  DirMap := ResolveDirMap(Parent);
  Offset := EntryOffsetByName(DirMap, Name, Status, Map);
  if Offset < 0 then
    raise EAtariFsNotFound.CreateFmt('Nie ma "%s"', [APath]);

  if ALocked then
    Status := Status or sfsProtected
  else
    Status := Status and not sfsProtected;
  SetEntryStatusAt(DirMap, Offset, Status);
  BumpSequence;
end;

function TSpartaFileSystem.SetTimestamp(const APath: string;
  ATimestamp: TDateTime): Boolean;
var
  Parent, Name: string;
  DirMap, Map: LongWord;
  Offset: Int64;
  Status: Byte;
  Stamp: TBytes;
  Year, Month, Day, Hour, Minute, Second, MSec: Word;
begin
  CheckWriteSupported;
  Result := False;
  if not SplitPathParent(APath, Parent, Name) then
    Exit;
  DirMap := ResolveDirMap(Parent);
  Offset := EntryOffsetByName(DirMap, Name, Status, Map);
  if Offset < 0 then
    raise EAtariFsNotFound.CreateFmt('Nie ma "%s"', [APath]);

  DecodeDate(ATimestamp, Year, Month, Day);
  DecodeTime(ATimestamp, Hour, Minute, Second, MSec);

  Stamp := nil;
  SetLength(Stamp, 6);
  Stamp[0] := Byte(Day);
  Stamp[1] := Byte(Month);
  Stamp[2] := Byte(Year mod 100);
  Stamp[3] := Byte(Hour);
  Stamp[4] := Byte(Minute);
  Stamp[5] := Byte(Second);
  WriteAt(DirMap, Offset + SfsEntryDate, Stamp, 6);
  BumpSequence;
  Result := True;
end;

{ --- formatowanie ----------------------------------------------------------- }

{ Ustawienie bitu "wolny" w świeżo tworzonej bitmapie. Osobna funkcja, bo przy
  formatowaniu nie ma jeszcze instancji systemu plików, a bitmapa zaczyna się
  zawsze w sektorze 4 i jest ciągła. }
procedure MarkFreeInBitmap(AImage: TAtrImage; ASector: LongWord);
var
  ByteIndex: LongWord;
  BitmapSector: LongWord;
  P: PByte;
begin
  ByteIndex := ASector shr 3;
  BitmapSector := 4 + ByteIndex div AImage.SectorSize;
  if not AImage.IsValidSector(BitmapSector) then
    raise EAtariFsError.CreateFmt(
      'SpartaDOS: bitmapa nie mieści się w obrazie (sektor %d)', [BitmapSector]);
  P := AImage.SectorPtr(BitmapSector);
  Inc(P, ByteIndex mod AImage.SectorSize);
  P^ := P^ or Byte($80 shr (ASector and 7));
end;

class procedure TSpartaFileSystem.FormatDisk(AImage: TAtrImage;
  const AVolumeName: string; APreserveBootCode: Boolean);
var
  BitmapCount, FirstData, Sector, Total, FreeCount: LongWord;
  Fs: TSpartaFileSystem;
  Volume: string;
  I: Integer;
  BootCode: array [0 .. 383] of Byte;
  RootMap, RootData: LongWord;
  Raw: array [0 .. 10] of Byte;
  P: PByte;
begin
  if AImage.WriteProtected then
    raise EAtariFsError.Create('Obraz jest oznaczony jako tylko do odczytu');
  if (AImage.SectorSize <> 128) and (AImage.SectorSize <> 256) then
    raise EAtariFsError.Create(
      'Formatowanie SDFS obsługujemy dla sektorów 128 i 256 B');
  if AImage.SectorCount < 16 then
    raise EAtariFsError.Create('Obraz jest za mały na system plików SDFS');

  Total := AImage.SectorCount;
  if (AImage.SectorsPresent > 0) and (Total > AImage.SectorsPresent) then
    Total := AImage.SectorsPresent;
  if Total > MaxAtariSectorCount then
    Total := MaxAtariSectorCount;

  BitmapCount := CalcBitmapSectors(AImage.SectorSize, Total);
  FirstData := 4 + BitmapCount;
  if FirstData + 2 > Total then
    raise EAtariFsError.Create('Obraz jest za mały na bitmapę i katalog SDFS');

  { Kod bootowy zachowujemy na życzenie - dzięki temu z obrazu wzorcowego
    można zrobić bootowalny dysk o innej geometrii. }
  FillChar(BootCode[0], SizeOf(BootCode), 0);
  if APreserveBootCode then
    for I := 0 to 2 do
      Move(AImage.SectorPtr(LongWord(I) + 1)^, BootCode[I * 128], 128);

  for Sector := 1 to AImage.SectorCount do
    AImage.ClearSector(Sector);

  if APreserveBootCode then
    for I := 0 to 2 do
      Move(BootCode[I * 128], AImage.SectorPtr(LongWord(I) + 1)^, 128);

  { Superblok. Pola geometrii nadpisujemy zawsze - także przy zachowanym
    kodzie bootowym. }
  P := AImage.SectorPtr(1);
  if not APreserveBootCode then
  begin
    { Minimalny, niebootujący rekord: 3 sektory bootu. }
    PByte(NativeUInt(P) + 1)^ := 3;
  end;
  PByte(NativeUInt(P) + SfsSignatureOffset)^ := SfsSignature;

  FreeCount := Total - FirstData + 1;

  AImage.SetSectorWord(1, SfsTotalSectorsOffset, Word(Total));
  AImage.SetSectorWord(1, SfsFreeSectorsOffset, Word(FreeCount));
  PByte(NativeUInt(P) + SfsBitmapCountOffset)^ := Byte(BitmapCount);
  AImage.SetSectorWord(1, SfsFirstBitmapOffset, 4);
  AImage.SetSectorWord(1, SfsDataHintOffset, Word(FirstData));
  AImage.SetSectorWord(1, SfsDirHintOffset, Word(FirstData));
  { Pierwszy sektor alokowalny będzie mapą katalogu głównego - alokator
    zaczyna dokładnie tutaj, więc numer jest znany z góry. }
  AImage.SetSectorWord(1, SfsRootMapOffset, Word(FirstData));
  PByte(NativeUInt(P) + SfsTracksOffset)^ := $28;
  if AImage.SectorSize > 128 then
    PByte(NativeUInt(P) + SfsSectorSizeOffset)^ := 0
  else
    PByte(NativeUInt(P) + SfsSectorSizeOffset)^ := 128;
  PByte(NativeUInt(P) + SfsVersionOffset)^ := $20;

  Volume := UpperCase(Trim(AVolumeName));
  if Volume = '' then
    Volume := 'ATR';
  for I := 0 to SfsVolumeNameLength - 1 do
  begin
    if I < Length(Volume) then
      PByte(NativeUInt(P) + SfsVolumeNameOffset + NativeUInt(I))^ :=
        Byte(Volume[I + 1])
    else
      PByte(NativeUInt(P) + SfsVolumeNameOffset + NativeUInt(I))^ := Ord(' ');
  end;

  { Bitmapa: wszystko od pierwszego sektora danych jest wolne. }
  for Sector := FirstData to Total do
    MarkFreeInBitmap(AImage, Sector);

  AImage.Modified := True;

  { Katalog główny tworzymy już przez normalny alokator. }
  Fs := TSpartaFileSystem.Create(AImage);
  try
    RootMap := Fs.AllocateSector;
    if RootMap <> FirstData then
      raise EAtariFsError.CreateFmt(
        'Wewnętrzny błąd formatowania: mapa katalogu głównego to %d, ' +
        'oczekiwano %d', [RootMap, FirstData]);
    AImage.ClearSector(RootMap);
    RootData := Fs.DataSectorForBlock(RootMap, 0, True);
    AImage.ClearSector(RootData);

    StringToRawNameEx(Volume, True, True, Raw);
    { Pierwszy wpis katalogu głównego: brak katalogu nadrzędnego (0). }
    Fs.StoreEntryAt(RootMap, 0, sfsInUse or sfsDirectory, 0, SfsEntrySize,
      Raw, Now);
    Fs.SetBootByte(SfsSequenceOffset, 1);
    Fs.SetBootByte(SfsRandomOffset, Byte(Total and $FF));
  finally
    Fs.Free;
  end;
end;

end.
