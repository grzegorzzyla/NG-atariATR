{
  Atari.Fs.Dos2 - system plików rodziny DOS 2.x: Atari DOS 2.0S, DOS 2.5 oraz
  MyDOS (podkatalogi, 16-bitowe linki sektorów, obrazy do 65535 sektorów = 16 MB).

  Szczegóły formatu opisane są w docs/FORMATS.md, rozdział 2. Najważniejsze
  różnice względem "gołego" DOS 2:
    - VTOC rośnie w dół od sektora 360 (359, 358, ...), liczba sektorów VTOC
      wynika z geometrii,
    - dla większych dysków linki sektorów są 16-bitowe (bez numeru wpisu),
    - podkatalogi to 8 kolejnych sektorów o formacie katalogu głównego.
}
unit Atari.Fs.Dos2;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, Atari.Atr, Atari.FileSystem;

const
  { Stałe położenia struktur DOS 2.x. }
  Dos2VtocSector = 360;
  Dos2Vtoc2Sector = 1024;   { DOS 2.5, bitmapa sektorów 720-1023 }
  Dos2DirSector = 361;
  Dos2DirSectorCount = 8;
  Dos2EntriesPerSector = 8;
  Dos2MaxEntries = Dos2DirSectorCount * Dos2EntriesPerSector;  { 64 }
  Dos2EntrySize = 16;
  Dos2FirstDataSector = 4;

  { Bity statusu wpisu katalogu. }
  esDeleted = $80;
  esInUse = $40;
  esLocked = $20;
  esDirectory = $10;
  es16BitLinks = $04;
  esCreatedByDos2 = $02;
  esAbove720 = $01;

type
  TDos2Variant = (dvDos2, dvDos25, dvMyDos);

  TSectorList = array of LongWord;

  { Wynik przejścia łańcucha sektorów pliku. }
  TChainInfo = record
    SectorCount: LongWord;
    TotalBytes: Int64;
    Sectors: TSectorList;
  end;

  TDos2FileSystem = class(TAtariFileSystem)
  private
    FVariant: TDos2Variant;
    FNumVtoc: LongWord;
    FUse16BitLinks: Boolean;
    FLastDataSector: LongWord;

    procedure DetermineLayout;
    function LooksLikeMyDosSmallDisk: Boolean;

    { --- bitmapa VTOC --- }
    procedure LocateBit(ASector: LongWord; out AVtocSector: LongWord;
      out AOffset: Integer; out AMask: Byte);
    function IsSectorFree(ASector: LongWord): Boolean;
    procedure MarkSector(ASector: LongWord; AFree: Boolean);
    function ReadFreeCount: LongWord;
    procedure WriteFreeCount(AValue: LongWord);
    procedure AdjustFreeCount(ADelta: Integer);

    { --- alokacja --- }
    function AllocateSectors(ACount: LongWord): TSectorList;
    function AllocateContiguous(ACount: LongWord): LongWord;
    procedure ReleaseSectors(const ASectors: TSectorList);

    { --- katalogi --- }
    function ResolveDirSector(const APath: string): LongWord;
    function ReadEntryAt(ADirSector: LongWord; AIndex: Integer;
      out AEntry: TAtariDirEntry): Boolean;
    procedure StoreEntry(ADirSector: LongWord; AIndex: Integer;
      AStatus: Byte; ASectorCount, AFirstSector: LongWord;
      const ARaw: array of Byte);
    procedure SetEntryStatus(ADirSector: LongWord; AIndex: Integer; AStatus: Byte);
    function FindFreeEntryIndex(ADirSector: LongWord; out AIndex: Integer): Boolean;
    function FindInDirectory(ADirSector: LongWord; const AName: string;
      out AEntry: TAtariDirEntry): Boolean;
    function EntryUses16BitLinks(AStatus: Byte): Boolean;

    { --- łańcuchy sektorów --- }
    function ScanChain(AStart: LongWord; A16Bit: Boolean; AData: TMemoryStream;
      ACollectSectors: Boolean): TChainInfo;
    procedure WriteChain(const ASectors: TSectorList; const AData: TBytes;
      AEntryIndex: Integer; A16Bit: Boolean);
  public
    class function Detect(AImage: TAtrImage): Boolean; override;
    { Inicjalizacja pustego systemu plików na istniejącym obrazie. }
    class procedure FormatDisk(AImage: TAtrImage; AVariant: TDos2Variant;
      APreserveBootSectors: Boolean = False);

    constructor Create(AImage: TAtrImage; AOwnsImage: Boolean = False); override;

    function TypeName: string; override;
    function FreeSectors: LongWord; override;
    function DataBytesPerSector: Integer; override;
    function SupportsDirectories: Boolean; override;
    function MaxEntriesPerDirectory: Integer; override;
    function Describe: string; override;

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

    property Variant: TDos2Variant read FVariant;
    property NumberOfVtocSectors: LongWord read FNumVtoc;
    property Uses16BitLinks: Boolean read FUse16BitLinks;
    property LastDataSector: LongWord read FLastDataSector;
  end;

{ Liczba sektorów VTOC dla danej geometrii - dokładnie jak liczy to MyDOS. }
function CalcVtocCount(ASectorSize: Word; ASectorCount: LongWord): LongWord;

implementation

function CalcVtocCount(ASectorSize: Word; ASectorCount: LongWord): LongWord;
begin
  Result := 1 + (ASectorCount + 80) div (LongWord(ASectorSize) * 8);
  { W pojedynczej gęstości MyDOS alokuje sektory VTOC parami. }
  if (ASectorSize = 128) and (Result > 1) and (Result and 1 <> 0) then
    Inc(Result);
end;

{ TDos2FileSystem }

constructor TDos2FileSystem.Create(AImage: TAtrImage; AOwnsImage: Boolean);
begin
  inherited Create(AImage, AOwnsImage);
  if AImage.SectorCount < Dos2DirSector + Dos2DirSectorCount then
    raise EAtariFsError.Create(
      'Obraz jest za mały na system plików DOS 2.x (potrzeba min. 369 sektorów)');
  DetermineLayout;
end;

function TDos2FileSystem.LooksLikeMyDosSmallDisk: Boolean;
var
  VtocTotal: LongWord;
  I: Integer;
  Entry: PByte;
begin
  { Na dysku do 1023 sektorów MyDOS i Atari DOS 2 mają w VTOC ten sam kod 2,
    ale różnią się dwiema rzeczami:
      - MyDOS włącza do systemu plików sektor 720 (o jeden sektor więcej),
      - tylko MyDOS potrafi mieć podkatalogi.
    Rozróżnienie jest istotne, bo od niego zależy, czy wolno zakładać
    podkatalogi i czy ostatni sektor dyskietki jest używany. }
  VtocTotal := Image.GetSectorWord(Dos2VtocSector, 1);
  if VtocTotal = Image.SectorCount - 11 - FNumVtoc then
    Exit(True);

  for I := 0 to Dos2MaxEntries - 1 do
  begin
    Entry := Image.SectorPtr(Dos2DirSector + LongWord(I div Dos2EntriesPerSector));
    Inc(Entry, (I mod Dos2EntriesPerSector) * Dos2EntrySize);
    if (Entry^ <> 0) and ((Entry^ and esDeleted) = 0) and
      ((Entry^ and esDirectory) <> 0) then
      Exit(True);
  end;

  Result := False;
end;

procedure TDos2FileSystem.DetermineLayout;
var
  Code: Byte;
  Img: TAtrImage;
begin
  Img := Image;
  Code := Img.SectorPtr(Dos2VtocSector)^;
  FNumVtoc := 1;

  if Code > 2 then
    FVariant := dvMyDos
  else if (Img.SectorSize = 128) and (Img.SectorCount > 720) and
    (Img.SectorCount <= 1040) then
    { Pojedyncza gęstość powyżej 720 sektorów z kodem 2 to DOS 2.5. }
    FVariant := dvDos25
  else if Img.SectorCount > 1023 then
    { Kod 2 na dużym dysku - obraz MyDOS-a zapisany innym narzędziem. }
    FVariant := dvMyDos
  else if LooksLikeMyDosSmallDisk then
    FVariant := dvMyDos
  else
    FVariant := dvDos2;

  case FVariant of
    dvDos2:
      begin
        FNumVtoc := 1;
        FUse16BitLinks := False;
        FLastDataSector := 719;
      end;
    dvDos25:
      begin
        FNumVtoc := 1;
        FUse16BitLinks := False;
        FLastDataSector := 1023;
      end;
    dvMyDos:
      begin
        FNumVtoc := CalcVtocCount(Img.SectorSize, Img.SectorCount);
        if Img.SectorSize = 128 then
          FUse16BitLinks := FNumVtoc > 1
        else
          FUse16BitLinks := Img.SectorCount >= 1024;
        FLastDataSector := Img.SectorCount;
      end;
  end;

  if FLastDataSector > Img.SectorCount then
    FLastDataSector := Img.SectorCount;
  { Nie alokujemy w sektorach, których w pliku fizycznie nie było (obrazy
    z niespójnym nagłówkiem). }
  if (Img.SectorsPresent > 0) and (FLastDataSector > Img.SectorsPresent) then
    FLastDataSector := Img.SectorsPresent;
end;

class function TDos2FileSystem.Detect(AImage: TAtrImage): Boolean;
var
  Vtoc: PByte;
  Total, Free_, Start: LongWord;
  Sector: LongWord;
  Index, I: Integer;
  Entry: PByte;
  Status: Byte;
  B: Byte;
begin
  Result := False;
  if AImage.SectorCount < Dos2DirSector + Dos2DirSectorCount then
    Exit;
  if AImage.SectorSize < 128 then
    Exit;

  Vtoc := AImage.SectorPtr(Dos2VtocSector);
  Total := PByte(NativeUInt(Vtoc) + 1)^ or (LongWord(PByte(NativeUInt(Vtoc) + 2)^) shl 8);
  Free_ := PByte(NativeUInt(Vtoc) + 3)^ or (LongWord(PByte(NativeUInt(Vtoc) + 4)^) shl 8);

  { VTOC musi opisywać sensowną liczbę sektorów tego obrazu. }
  if (Total = 0) or (Total > AImage.SectorCount) then
    Exit;
  if Free_ > Total then
    Exit;

  { Katalog główny musi dać się przeczytać: wpisy w użyciu mają poprawne nazwy
    i numery sektorów. To odsiewa dyskietki bez DOS-a (własne ładowarki). }
  for Sector := Dos2DirSector to Dos2DirSector + Dos2DirSectorCount - 1 do
  begin
    if Sector > AImage.SectorCount then
      Exit;
    for Index := 0 to Dos2EntriesPerSector - 1 do
    begin
      Entry := PByte(NativeUInt(AImage.SectorPtr(Sector)) +
        NativeUInt(Index * Dos2EntrySize));
      Status := Entry^;
      if (Status = 0) or ((Status and esDeleted) <> 0) then
        Continue;
      { Wpis w użyciu - sprawdzamy sektor startowy i nazwę. }
      Start := PByte(NativeUInt(Entry) + 3)^ or
        (LongWord(PByte(NativeUInt(Entry) + 4)^) shl 8);
      if (Start < 1) or (Start > AImage.SectorCount) then
        Exit;
      for I := 5 to 15 do
      begin
        B := PByte(NativeUInt(Entry) + NativeUInt(I))^ and $7F;
        if (B < 32) or (B > 126) then
          Exit;
      end;
    end;
  end;

  Result := True;
end;

function TDos2FileSystem.TypeName: string;
begin
  case FVariant of
    dvDos2: Result := 'DOS 2.0S';
    dvDos25: Result := 'DOS 2.5';
  else
    Result := 'MyDOS';
  end;
end;

function TDos2FileSystem.DataBytesPerSector: Integer;
begin
  Result := Image.SectorSize - 3;
end;

function TDos2FileSystem.SupportsDirectories: Boolean;
begin
  { Podkatalogi to cecha MyDOS-a, ale czytamy je na każdym obrazie tej rodziny. }
  Result := FVariant = dvMyDos;
end;

function TDos2FileSystem.MaxEntriesPerDirectory: Integer;
begin
  Result := Dos2MaxEntries;
end;

function TDos2FileSystem.Describe: string;
var
  LinkBits: Integer;
begin
  if FUse16BitLinks then
    LinkBits := 16
  else
    LinkBits := 10;
  Result := inherited Describe;
  Result := Result + Format(', VTOC: %d sekt., linki %d-bit, dane do sektora %d',
    [FNumVtoc, LinkBits, FLastDataSector]);
end;

{ --- bitmapa VTOC ------------------------------------------------------------ }

procedure TDos2FileSystem.LocateBit(ASector: LongWord;
  out AVtocSector: LongWord; out AOffset: Integer; out AMask: Byte);
var
  ByteIndex: LongWord;
  VtocIndex: LongWord;
begin
  AMask := Byte($80 shr (ASector and 7));

  if (FVariant = dvDos25) and (ASector >= 720) then
  begin
    { DOS 2.5: sektory 720-1023 opisuje druga bitmapa w sektorze 1024. }
    AVtocSector := Dos2Vtoc2Sector;
    AOffset := Integer(ASector shr 3) - 6;
    Exit;
  end;

  ByteIndex := (ASector shr 3) + 10;
  VtocIndex := ByteIndex div Image.SectorSize;
  AVtocSector := Dos2VtocSector - VtocIndex;
  AOffset := Integer(ByteIndex mod Image.SectorSize);
end;

function TDos2FileSystem.IsSectorFree(ASector: LongWord): Boolean;
var
  VtocSector: LongWord;
  Offset: Integer;
  Mask: Byte;
  P: PByte;
begin
  if (ASector < 1) or (ASector > FLastDataSector) then
    Exit(False);
  LocateBit(ASector, VtocSector, Offset, Mask);
  if not Image.IsValidSector(VtocSector) then
    Exit(False);
  P := Image.SectorPtr(VtocSector);
  Inc(P, Offset);
  Result := (P^ and Mask) <> 0;
end;

procedure TDos2FileSystem.MarkSector(ASector: LongWord; AFree: Boolean);
var
  VtocSector: LongWord;
  Offset: Integer;
  Mask: Byte;
  P: PByte;

  procedure Apply(ASectorNo: LongWord; AOfs: Integer);
  var
    Q: PByte;
  begin
    if not Image.IsValidSector(ASectorNo) then
      Exit;
    if (AOfs < 0) or (AOfs >= Image.SectorSize) then
      Exit;
    Q := Image.SectorPtr(ASectorNo);
    Inc(Q, AOfs);
    if AFree then
      Q^ := Q^ or Mask
    else
      Q^ := Q^ and not Mask;
  end;

begin
  LocateBit(ASector, VtocSector, Offset, Mask);
  Apply(VtocSector, Offset);

  { DOS 2.5 duplikuje część bitmapy: sektory 48-719 są opisane w obu VTOC-ach. }
  if (FVariant = dvDos25) and (ASector < 720) and ((ASector shr 3) >= 6) then
    Apply(Dos2Vtoc2Sector, Integer(ASector shr 3) - 6);

  P := Image.SectorPtr(Dos2VtocSector);   { wymuszenie flagi modyfikacji }
  if P <> nil then
    Image.Modified := True;
end;

function TDos2FileSystem.ReadFreeCount: LongWord;
var
  P: PByte;
begin
  Result := Image.GetSectorWord(Dos2VtocSector, 3);
  if (FVariant = dvDos25) and Image.IsValidSector(Dos2Vtoc2Sector) then
  begin
    P := Image.SectorPtr(Dos2Vtoc2Sector);
    Inc(P, 122);
    Inc(Result, P^ or (LongWord(PByte(NativeUInt(P) + 1)^) shl 8));
  end;
end;

procedure TDos2FileSystem.WriteFreeCount(AValue: LongWord);
begin
  Image.SetSectorWord(Dos2VtocSector, 3, Word(AValue));
end;

procedure TDos2FileSystem.AdjustFreeCount(ADelta: Integer);
var
  Current: Int64;
begin
  { DOS 2.5 trzyma dwa liczniki; dla prostoty korygujemy ten w VTOC 1, a przy
    obrazach 2.5 nie pozwalamy alokować powyżej sektora 719 (patrz
    AllocateSectors), więc drugi licznik pozostaje spójny. }
  Current := Int64(Image.GetSectorWord(Dos2VtocSector, 3)) + ADelta;
  if Current < 0 then
    Current := 0;
  if Current > $FFFF then
    Current := $FFFF;
  Image.SetSectorWord(Dos2VtocSector, 3, Word(Current));
end;

function TDos2FileSystem.FreeSectors: LongWord;
begin
  Result := ReadFreeCount;
end;

{ --- alokacja --------------------------------------------------------------- }

function TDos2FileSystem.AllocateSectors(ACount: LongWord): TSectorList;
var
  Sector, Found: LongWord;
  Limit: LongWord;
begin
  Result := nil;
  if ACount = 0 then
    Exit;
  SetLength(Result, ACount);
  Found := 0;

  Limit := FLastDataSector;
  { DOS 2.0 nie używa sektora 720, DOS 2.5 nie pozwala mieszać obu bitmap. }
  if FVariant = dvDos25 then
    Limit := 719;

  Sector := Dos2FirstDataSector;
  while (Sector <= Limit) and (Found < ACount) do
  begin
    if IsSectorFree(Sector) then
    begin
      Result[Found] := Sector;
      Inc(Found);
    end;
    Inc(Sector);
  end;

  if Found < ACount then
  begin
    SetLength(Result, 0);
    raise EAtariFsFull.CreateFmt(
      'Brak miejsca: potrzeba %d sektorów, wolnych %d', [ACount, Found]);
  end;

  for Sector := 0 to ACount - 1 do
    MarkSector(Result[Sector], False);
  AdjustFreeCount(-Integer(ACount));
end;

function TDos2FileSystem.AllocateContiguous(ACount: LongWord): LongWord;
var
  Sector, Run, Start, Limit, I: LongWord;
begin
  Limit := FLastDataSector;
  if FVariant = dvDos25 then
    Limit := 719;

  Start := 0;
  Run := 0;
  Sector := Dos2FirstDataSector;
  while Sector <= Limit do
  begin
    if IsSectorFree(Sector) then
    begin
      if Run = 0 then
        Start := Sector;
      Inc(Run);
      if Run = ACount then
        Break;
    end
    else
      Run := 0;
    Inc(Sector);
  end;

  if Run < ACount then
    raise EAtariFsFull.CreateFmt(
      'Brak %d kolejnych wolnych sektorów na katalog', [ACount]);

  for I := Start to Start + ACount - 1 do
    MarkSector(I, False);
  AdjustFreeCount(-Integer(ACount));
  Result := Start;
end;

procedure TDos2FileSystem.ReleaseSectors(const ASectors: TSectorList);
var
  I: Integer;
begin
  for I := 0 to High(ASectors) do
    if (ASectors[I] >= 1) and (ASectors[I] <= Image.SectorCount) then
      MarkSector(ASectors[I], True);
  AdjustFreeCount(Length(ASectors));
end;

{ --- łańcuchy sektorów ------------------------------------------------------ }

function TDos2FileSystem.EntryUses16BitLinks(AStatus: Byte): Boolean;
begin
  { Flaga we wpisie ma pierwszeństwo, ale nie wszystkie narzędzia ją ustawiają. }
  Result := FUse16BitLinks or ((AStatus and es16BitLinks) <> 0);
end;

function TDos2FileSystem.ScanChain(AStart: LongWord; A16Bit: Boolean;
  AData: TMemoryStream; ACollectSectors: Boolean): TChainInfo;
var
  Sector, Next: LongWord;
  LinkOfs, Count: Integer;
  P: PByte;
  Visited: TBytes;
  Capacity: Integer;
begin
  Result.SectorCount := 0;
  Result.TotalBytes := 0;
  Result.Sectors := nil;
  if (AStart < 1) or (AStart > Image.SectorCount) then
    Exit;

  { Znacznik odwiedzenia dla każdego sektora - jedyny pewny sposób wykrycia
    zapętlonego łańcucha w uszkodzonym obrazie. }
  Visited := nil;
  SetLength(Visited, Image.SectorCount + 1);
  Capacity := 0;
  LinkOfs := Image.SectorSize - 3;
  Sector := AStart;

  while Sector <> 0 do
  begin
    if (Sector < 1) or (Sector > Image.SectorCount) then
      raise EAtariFsError.CreateFmt('Uszkodzony łańcuch sektorów: link do %d',
        [Sector]);
    if Visited[Sector] <> 0 then
      raise EAtariFsError.CreateFmt(
        'Uszkodzony łańcuch sektorów: pętla na sektorze %d', [Sector]);
    Visited[Sector] := 1;

    P := Image.SectorPtr(Sector);
    Count := PByte(NativeUInt(P) + NativeUInt(LinkOfs) + 2)^;
    { Uszkodzony licznik nie może nas wyprowadzić za obszar danych sektora. }
    if Count > LinkOfs then
      Count := LinkOfs;

    Next := (LongWord(PByte(NativeUInt(P) + NativeUInt(LinkOfs))^) shl 8) or
      PByte(NativeUInt(P) + NativeUInt(LinkOfs) + 1)^;
    if not A16Bit then
      Next := Next and $3FF;

    if AData <> nil then
      AData.WriteBuffer(P^, Count);
    if ACollectSectors then
    begin
      if Integer(Result.SectorCount) >= Capacity then
      begin
        if Capacity = 0 then
          Capacity := 16
        else
          Capacity := Capacity * 2;
        SetLength(Result.Sectors, Capacity);
      end;
      Result.Sectors[Result.SectorCount] := Sector;
    end;

    Inc(Result.SectorCount);
    Inc(Result.TotalBytes, Count);
    Sector := Next;
  end;

  if ACollectSectors then
    SetLength(Result.Sectors, Result.SectorCount);
end;

procedure TDos2FileSystem.WriteChain(const ASectors: TSectorList;
  const AData: TBytes; AEntryIndex: Integer; A16Bit: Boolean);
var
  I, LinkOfs, PerSector, Count, Offset: Integer;
  Next: LongWord;
  P: PByte;
begin
  LinkOfs := Image.SectorSize - 3;
  PerSector := LinkOfs;

  for I := 0 to High(ASectors) do
  begin
    Image.ClearSector(ASectors[I]);
    P := Image.SectorPtr(ASectors[I]);

    Offset := I * PerSector;
    Count := Length(AData) - Offset;
    if Count > PerSector then
      Count := PerSector;
    if Count < 0 then
      Count := 0;
    if Count > 0 then
      Move(AData[Offset], P^, Count);

    if I < High(ASectors) then
      Next := ASectors[I + 1]
    else
      Next := 0;

    if not A16Bit then
      { W trybie 10-bitowym górne 6 bitów to numer wpisu katalogu. }
      Next := (Next and $3FF) or (LongWord(AEntryIndex) shl 10);

    PByte(NativeUInt(P) + NativeUInt(LinkOfs))^ := Byte(Next shr 8);
    PByte(NativeUInt(P) + NativeUInt(LinkOfs) + 1)^ := Byte(Next and $FF);
    PByte(NativeUInt(P) + NativeUInt(LinkOfs) + 2)^ := Byte(Count);
  end;
  Image.Modified := True;
end;

{ --- katalogi --------------------------------------------------------------- }

function TDos2FileSystem.ReadEntryAt(ADirSector: LongWord; AIndex: Integer;
  out AEntry: TAtariDirEntry): Boolean;
var
  Sector: LongWord;
  P: PByte;
  Status: Byte;
  I: Integer;
  Raw: array [0 .. 10] of Byte;
begin
  Result := False;
  FillChar(AEntry, SizeOf(AEntry), 0);

  Sector := ADirSector + LongWord(AIndex div Dos2EntriesPerSector);
  if not Image.IsValidSector(Sector) then
    Exit;

  P := Image.SectorPtr(Sector);
  Inc(P, (AIndex mod Dos2EntriesPerSector) * Dos2EntrySize);
  Status := P^;

  AEntry.EntryIndex := AIndex;
  if Status = 0 then
    Exit;   { koniec katalogu / wpis nigdy nieużywany }

  AEntry.SizeSectors := PByte(NativeUInt(P) + 1)^ or
    (LongWord(PByte(NativeUInt(P) + 2)^) shl 8);
  AEntry.FirstSector := PByte(NativeUInt(P) + 3)^ or
    (LongWord(PByte(NativeUInt(P) + 4)^) shl 8);
  for I := 0 to 10 do
    Raw[I] := PByte(NativeUInt(P) + 5 + NativeUInt(I))^;
  Move(Raw[0], AEntry.RawName[0], 11);
  AEntry.Name := RawNameToString(Raw);

  AEntry.IsDirectory := (Status and esDirectory) <> 0;
  if AEntry.IsDirectory then
    Include(AEntry.Attrs, afDirectory);
  if (Status and esLocked) <> 0 then
    Include(AEntry.Attrs, afLocked);
  if (Status and esDeleted) <> 0 then
    Include(AEntry.Attrs, afDeleted);
  if (Status and es16BitLinks) <> 0 then
    Include(AEntry.Attrs, af16BitLinks);

  AEntry.HasTimestamp := False;
  AEntry.Timestamp := 0;

  { Wpis "w użyciu": widoczny plik, katalog albo plik DOS 2.5 z sektorami >720. }
  Result := ((Status and esDeleted) = 0) and
    (((Status and esInUse) <> 0) or AEntry.IsDirectory or
    ((Status and esAbove720) <> 0));

  if Result and not AEntry.IsDirectory and (AEntry.FirstSector >= 1) then
  begin
    { Dokładny rozmiar znamy tylko po przejściu łańcucha (licznik bajtów jest
      w każdym sektorze). Obraz jest w pamięci, więc to tanie. }
    try
      AEntry.Size := ScanChain(AEntry.FirstSector,
        EntryUses16BitLinks(Status), nil, False).TotalBytes;
    except
      on E: EAtariFsError do
        { Uszkodzony łańcuch - podajemy oszacowanie z liczby sektorów. }
        AEntry.Size := Int64(AEntry.SizeSectors) * DataBytesPerSector;
    end;
  end
  else
    AEntry.Size := 0;
end;

procedure TDos2FileSystem.StoreEntry(ADirSector: LongWord; AIndex: Integer;
  AStatus: Byte; ASectorCount, AFirstSector: LongWord;
  const ARaw: array of Byte);
var
  Sector: LongWord;
  P: PByte;
  I: Integer;
begin
  Sector := ADirSector + LongWord(AIndex div Dos2EntriesPerSector);
  P := Image.SectorPtr(Sector);
  Inc(P, (AIndex mod Dos2EntriesPerSector) * Dos2EntrySize);

  P^ := AStatus;
  PByte(NativeUInt(P) + 1)^ := Byte(ASectorCount and $FF);
  PByte(NativeUInt(P) + 2)^ := Byte(ASectorCount shr 8);
  PByte(NativeUInt(P) + 3)^ := Byte(AFirstSector and $FF);
  PByte(NativeUInt(P) + 4)^ := Byte(AFirstSector shr 8);
  for I := 0 to 10 do
    PByte(NativeUInt(P) + 5 + NativeUInt(I))^ := ARaw[I];
  Image.Modified := True;
end;

procedure TDos2FileSystem.SetEntryStatus(ADirSector: LongWord; AIndex: Integer;
  AStatus: Byte);
var
  Sector: LongWord;
  P: PByte;
begin
  Sector := ADirSector + LongWord(AIndex div Dos2EntriesPerSector);
  P := Image.SectorPtr(Sector);
  Inc(P, (AIndex mod Dos2EntriesPerSector) * Dos2EntrySize);
  P^ := AStatus;
  Image.Modified := True;
end;

function TDos2FileSystem.FindFreeEntryIndex(ADirSector: LongWord;
  out AIndex: Integer): Boolean;
var
  I: Integer;
  Sector: LongWord;
  P: PByte;
  Status: Byte;
begin
  Result := False;
  for I := 0 to Dos2MaxEntries - 1 do
  begin
    Sector := ADirSector + LongWord(I div Dos2EntriesPerSector);
    if not Image.IsValidSector(Sector) then
      Exit;
    P := Image.SectorPtr(Sector);
    Inc(P, (I mod Dos2EntriesPerSector) * Dos2EntrySize);
    Status := P^;
    if (Status = 0) or ((Status and esDeleted) <> 0) then
    begin
      AIndex := I;
      Exit(True);
    end;
  end;
end;

function TDos2FileSystem.FindInDirectory(ADirSector: LongWord;
  const AName: string; out AEntry: TAtariDirEntry): Boolean;
var
  I: Integer;
  Entry: TAtariDirEntry;
begin
  Result := False;
  for I := 0 to Dos2MaxEntries - 1 do
    if ReadEntryAt(ADirSector, I, Entry) then
      if SameText(Entry.Name, AName) then
      begin
        AEntry := Entry;
        Exit(True);
      end;
end;

function TDos2FileSystem.ResolveDirSector(const APath: string): LongWord;
var
  Path, Part: string;
  SlashPos: Integer;
  Entry: TAtariDirEntry;
begin
  Result := Dos2DirSector;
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

    if not FindInDirectory(Result, Part, Entry) then
      raise EAtariFsNotFound.CreateFmt('Nie ma katalogu "%s"', [Part]);
    if not Entry.IsDirectory then
      raise EAtariFsError.CreateFmt('"%s" nie jest katalogiem', [Part]);
    Result := Entry.FirstSector;
    if not Image.IsValidSector(Result) then
      raise EAtariFsError.CreateFmt(
        'Katalog "%s" wskazuje na nieprawidłowy sektor %d', [Part, Result]);
  end;
end;

{ --- API publiczne ---------------------------------------------------------- }

function TDos2FileSystem.ListDirectory(const APath: string): TAtariDirEntries;
var
  DirSector: LongWord;
  I, Count: Integer;
  Entry: TAtariDirEntry;
begin
  Result := nil;
  DirSector := ResolveDirSector(APath);
  SetLength(Result, Dos2MaxEntries);
  Count := 0;
  for I := 0 to Dos2MaxEntries - 1 do
    if ReadEntryAt(DirSector, I, Entry) then
    begin
      Result[Count] := Entry;
      Inc(Count);
    end;
  SetLength(Result, Count);
end;

function TDos2FileSystem.FindEntry(const APath: string;
  out AEntry: TAtariDirEntry): Boolean;
var
  Parent, Name: string;
  DirSector: LongWord;
begin
  Result := False;
  if not SplitPathParent(APath, Parent, Name) then
    Exit;
  DirSector := ResolveDirSector(Parent);
  Result := FindInDirectory(DirSector, Name, AEntry);
end;

function TDos2FileSystem.ReadFile(const APath: string): TBytes;
var
  Entry: TAtariDirEntry;
  Stream: TMemoryStream;
  Use16: Boolean;
begin
  Result := nil;
  if not FindEntry(APath, Entry) then
    raise EAtariFsNotFound.CreateFmt('Nie ma pliku "%s"', [APath]);
  if Entry.IsDirectory then
    raise EAtariFsError.CreateFmt('"%s" jest katalogiem', [APath]);

  Use16 := FUse16BitLinks or (af16BitLinks in Entry.Attrs);
  Stream := TMemoryStream.Create;
  try
    ScanChain(Entry.FirstSector, Use16, Stream, False);
    SetLength(Result, Stream.Size);
    if Stream.Size > 0 then
      Move(Stream.Memory^, Result[0], Stream.Size);
  finally
    Stream.Free;
  end;
end;

procedure TDos2FileSystem.WriteFile(const APath: string; const AData: TBytes;
  AOverwrite: Boolean);
var
  Parent, Name: string;
  DirSector: LongWord;
  Existing: TAtariDirEntry;
  Raw: array [0 .. 10] of Byte;
  Needed: LongWord;
  Sectors: TSectorList;
  EntryIndex: Integer;
  Status: Byte;
  PerSector: Integer;
begin
  CheckWritable;
  if not SplitPathParent(APath, Parent, Name) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka docelowa');
  if not StringToRawName(Name, Raw) then
    raise EAtariFsError.CreateFmt(
      'Nazwa "%s" nie jest poprawną nazwą 8.3 dla Atari', [Name]);

  DirSector := ResolveDirSector(Parent);

  if FindInDirectory(DirSector, Name, Existing) then
  begin
    if not AOverwrite then
      raise EAtariFsExists.CreateFmt('Plik "%s" już istnieje', [APath]);
    if Existing.IsDirectory then
      raise EAtariFsError.CreateFmt('"%s" jest katalogiem', [APath]);
    DeleteFile(APath);
  end;

  PerSector := DataBytesPerSector;
  Needed := (LongWord(Length(AData)) + LongWord(PerSector) - 1) div
    LongWord(PerSector);
  if Needed = 0 then
    Needed := 1;   { pusty plik zajmuje jeden sektor }

  if not FindFreeEntryIndex(DirSector, EntryIndex) then
    raise EAtariFsFull.CreateFmt('Katalog jest pełny (maks. %d wpisów)',
      [Dos2MaxEntries]);

  Sectors := AllocateSectors(Needed);
  try
    WriteChain(Sectors, AData, EntryIndex, FUse16BitLinks);
  except
    ReleaseSectors(Sectors);
    raise;
  end;

  Status := esInUse or esCreatedByDos2;
  if FUse16BitLinks then
    Status := Status or es16BitLinks;
  StoreEntry(DirSector, EntryIndex, Status, Needed, Sectors[0], Raw);
end;

procedure TDos2FileSystem.DeleteFile(const APath: string);
var
  Parent, Name: string;
  DirSector: LongWord;
  Entry: TAtariDirEntry;
  Sectors: TSectorList;
begin
  CheckWritable;
  if not SplitPathParent(APath, Parent, Name) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka');
  DirSector := ResolveDirSector(Parent);
  if not FindInDirectory(DirSector, Name, Entry) then
    raise EAtariFsNotFound.CreateFmt('Nie ma pliku "%s"', [APath]);
  if Entry.IsDirectory then
    raise EAtariFsError.CreateFmt('"%s" jest katalogiem - użyj usuwania katalogu',
      [APath]);
  if afLocked in Entry.Attrs then
    raise EAtariFsError.CreateFmt('Plik "%s" jest zablokowany', [APath]);

  Sectors := ScanChain(Entry.FirstSector,
    FUse16BitLinks or (af16BitLinks in Entry.Attrs), nil, True).Sectors;
  ReleaseSectors(Sectors);
  SetEntryStatus(DirSector, Entry.EntryIndex, esDeleted);
end;

procedure TDos2FileSystem.CreateDirectory(const APath: string);
var
  Parent, Name: string;
  DirSector, NewDir, I: LongWord;
  Existing: TAtariDirEntry;
  Raw: array [0 .. 10] of Byte;
  EntryIndex: Integer;
begin
  CheckWritable;
  if FVariant <> dvMyDos then
    raise EAtariFsError.CreateFmt('%s nie obsługuje podkatalogów', [TypeName]);
  if not SplitPathParent(APath, Parent, Name) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka katalogu');
  if not StringToRawName(Name, Raw) then
    raise EAtariFsError.CreateFmt('Nazwa "%s" nie jest poprawna dla Atari', [Name]);

  DirSector := ResolveDirSector(Parent);
  if FindInDirectory(DirSector, Name, Existing) then
    raise EAtariFsExists.CreateFmt('"%s" już istnieje', [APath]);
  if not FindFreeEntryIndex(DirSector, EntryIndex) then
    raise EAtariFsFull.CreateFmt('Katalog jest pełny (maks. %d wpisów)',
      [Dos2MaxEntries]);

  { Podkatalog MyDOS-a musi zajmować 8 kolejnych sektorów. }
  NewDir := AllocateContiguous(Dos2DirSectorCount);
  for I := NewDir to NewDir + Dos2DirSectorCount - 1 do
    Image.ClearSector(I);

  StoreEntry(DirSector, EntryIndex, esDirectory, Dos2DirSectorCount, NewDir, Raw);
end;

procedure TDos2FileSystem.RemoveDirectory(const APath: string);
var
  Parent, Name: string;
  DirSector: LongWord;
  Entry: TAtariDirEntry;
  Content: TAtariDirEntries;
  Sectors: TSectorList;
  I: Integer;
begin
  CheckWritable;
  if not SplitPathParent(APath, Parent, Name) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka');
  DirSector := ResolveDirSector(Parent);
  if not FindInDirectory(DirSector, Name, Entry) then
    raise EAtariFsNotFound.CreateFmt('Nie ma katalogu "%s"', [APath]);
  if not Entry.IsDirectory then
    raise EAtariFsError.CreateFmt('"%s" nie jest katalogiem', [APath]);

  Content := ListDirectory(APath);
  if Length(Content) > 0 then
    raise EAtariFsError.CreateFmt('Katalog "%s" nie jest pusty (%d wpisów)',
      [APath, Length(Content)]);

  SetLength(Sectors, Dos2DirSectorCount);
  for I := 0 to Dos2DirSectorCount - 1 do
    Sectors[I] := Entry.FirstSector + LongWord(I);
  ReleaseSectors(Sectors);
  SetEntryStatus(DirSector, Entry.EntryIndex, esDeleted);
end;

procedure TDos2FileSystem.Rename(const AOldPath, ANewPath: string);
var
  OldParent, OldName, NewParent, NewName: string;
  DirSector: LongWord;
  Entry, Existing: TAtariDirEntry;
  Raw: array [0 .. 10] of Byte;
  Sector: LongWord;
  P: PByte;
  I: Integer;
begin
  CheckWritable;
  if not SplitPathParent(AOldPath, OldParent, OldName) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka źródłowa');
  if not SplitPathParent(ANewPath, NewParent, NewName) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka docelowa');
  if NormalizePath(OldParent) <> NormalizePath(NewParent) then
    raise EAtariFsError.Create(
      'Zmiana nazwy nie może przenosić między katalogami');
  if not StringToRawName(NewName, Raw) then
    raise EAtariFsError.CreateFmt('Nazwa "%s" nie jest poprawna dla Atari',
      [NewName]);

  DirSector := ResolveDirSector(OldParent);
  if not FindInDirectory(DirSector, OldName, Entry) then
    raise EAtariFsNotFound.CreateFmt('Nie ma "%s"', [AOldPath]);
  if FindInDirectory(DirSector, NewName, Existing) then
    raise EAtariFsExists.CreateFmt('"%s" już istnieje', [NewName]);

  Sector := DirSector + LongWord(Entry.EntryIndex div Dos2EntriesPerSector);
  P := Image.SectorPtr(Sector);
  Inc(P, (Entry.EntryIndex mod Dos2EntriesPerSector) * Dos2EntrySize);
  for I := 0 to 10 do
    PByte(NativeUInt(P) + 5 + NativeUInt(I))^ := Raw[I];
  Image.Modified := True;
end;

procedure TDos2FileSystem.SetLocked(const APath: string; ALocked: Boolean);
var
  Parent, Name: string;
  DirSector, Sector: LongWord;
  Entry: TAtariDirEntry;
  P: PByte;
  Status: Byte;
begin
  CheckWritable;
  if not SplitPathParent(APath, Parent, Name) then
    raise EAtariFsError.Create('Nieprawidłowa ścieżka');
  DirSector := ResolveDirSector(Parent);
  if not FindInDirectory(DirSector, Name, Entry) then
    raise EAtariFsNotFound.CreateFmt('Nie ma "%s"', [APath]);

  Sector := DirSector + LongWord(Entry.EntryIndex div Dos2EntriesPerSector);
  P := Image.SectorPtr(Sector);
  Inc(P, (Entry.EntryIndex mod Dos2EntriesPerSector) * Dos2EntrySize);
  Status := P^;
  if ALocked then
    Status := Status or esLocked
  else
    Status := Status and not esLocked;
  P^ := Status;
  Image.Modified := True;
end;

{ --- formatowanie ----------------------------------------------------------- }

class procedure TDos2FileSystem.FormatDisk(AImage: TAtrImage;
  AVariant: TDos2Variant; APreserveBootSectors: Boolean);
var
  NumVtoc, LastSec, Sector, Available: LongWord;
  Code: Byte;
  Fs: TDos2FileSystem;
  P: PByte;
begin
  if AImage.WriteProtected then
    raise EAtariFsError.Create('Obraz jest oznaczony jako tylko do odczytu');
  if AImage.SectorCount < 720 then
    raise EAtariFsError.Create(
      'Formatowanie DOS 2.x wymaga co najmniej 720 sektorów');
  if (AVariant <> dvMyDos) and (AImage.SectorSize <> 128) and
    (AImage.SectorCount > 720) then
    raise EAtariFsError.Create(
      'DOS 2.0S/2.5 obsługuje tylko dyskietki SD/ED lub DD 720 sektorów');
  if (AImage.SectorSize <> 128) and (AImage.SectorSize <> 256) then
    raise EAtariFsError.Create(
      'DOS 2.x/MyDOS obsługuje sektory 128 lub 256 bajtów');

  { 1. Czyszczenie obszaru danych. }
  Sector := 1;
  if APreserveBootSectors then
    Sector := BootSectorCount + 1;
  while Sector <= AImage.SectorCount do
  begin
    AImage.ClearSector(Sector);
    Inc(Sector);
  end;

  { 2. Geometria VTOC. }
  case AVariant of
    dvDos2:
      begin
        NumVtoc := 1;
        LastSec := 719;
        Code := 2;
      end;
    dvDos25:
      begin
        NumVtoc := 1;
        LastSec := 1023;
        if LastSec > AImage.SectorCount then
          LastSec := AImage.SectorCount;
        Code := 2;
      end;
  else
    NumVtoc := CalcVtocCount(AImage.SectorSize, AImage.SectorCount);
    LastSec := AImage.SectorCount;
    if AImage.SectorSize = 128 then
    begin
      if NumVtoc = 1 then
        Code := 2
      else
        Code := Byte((NumVtoc + 1) div 2 + 2);
    end
    else
    begin
      if AImage.SectorCount < 1024 then
        Code := 2
      else
        Code := Byte(2 + NumVtoc);
    end;
  end;

  if LastSec > AImage.SectorCount then
    LastSec := AImage.SectorCount;

  { 3. Nagłówek VTOC: kod, liczba sektorów dostępnych, liczba wolnych.
       Zajęte są: 3 sektory bootu, sektory VTOC i 8 sektorów katalogu. }
  Available := LastSec - 11 - NumVtoc;
  P := AImage.SectorPtr(Dos2VtocSector);
  P^ := Code;
  AImage.SetSectorWord(Dos2VtocSector, 1, Word(Available));
  AImage.SetSectorWord(Dos2VtocSector, 3, Word(Available));

  { 4. Bitmapa: zwalniamy obszar danych, resztę zostawiamy zajętą. }
  Fs := TDos2FileSystem.Create(AImage);
  try
    for Sector := Dos2FirstDataSector to Dos2VtocSector - NumVtoc do
      Fs.MarkSector(Sector, True);
    for Sector := Dos2DirSector + Dos2DirSectorCount to LastSec do
    begin
      if (AVariant = dvDos2) and (Sector >= 720) then
        Break;
      Fs.MarkSector(Sector, True);
    end;

    if AVariant = dvDos25 then
    begin
      { DOS 2.5: drugi licznik wolnych sektorów dla obszaru 720-1023. }
      if AImage.IsValidSector(Dos2Vtoc2Sector) then
      begin
        AImage.SetSectorWord(Dos2VtocSector, 1, 1010);
        AImage.SetSectorWord(Dos2VtocSector, 3, 707);
        AImage.SetSectorWord(Dos2Vtoc2Sector, 122, 303);
      end;
    end;
  finally
    Fs.Free;
  end;

  AImage.Modified := True;
end;

end.
