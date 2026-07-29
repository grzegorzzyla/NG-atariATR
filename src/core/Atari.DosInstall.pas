{
  Atari.DosInstall - uczynienie obrazu bootowalnym przez przeniesienie DOS-a
  z obrazu wzorcowego.

  Nie dystrybuujemy żadnego kodu DOS-a: bierzemy go z obrazu, który użytkownik
  ma u siebie (np. z Library/dos/). Kopiujemy sektory bootu oraz pliki systemowe
  i poprawiamy w bootcie te pola, które zależą od konkretnego dysku.

  DOS 2.x / MyDOS
  ---------------
  Rekord bootowy DOS 2 (wspólny dla DOS 2.0S, 2.5 i MyDOS, potwierdzony
  źródłami MyDOS 4.51, MDOS1.ASM):

    +0      $4D ('M') w MyDOS 4.5+, w Atari DOS 2 bajt flag
    +1      liczba sektorów bootu (3)
    +14     DFSFLG  - 0 = brak DOS-a, 1 = sektory 128 B, 2 = sektory 256 B
    +15..16 DFLINK  - numer pierwszego sektora DOS.SYS
    +17     BLDISP  - offset pola linku w sektorze: 125 (128 B) lub 253 (256 B)
    kod     AND #$03 / AND #$FF - maska górnego bajtu linku sektorów

  Ostatnia pozycja jest kluczowa dla dużych obrazów: MyDOS na dysku powyżej
  1023 sektorów używa 16-bitowych linków i sam podmienia tę maskę na $FF przy
  zapisie DOS-a (MDOS4.ASM, etykieta ANDCD). Bez tej poprawki obraz 16 MB
  z bootem skopiowanym z dyskietki SD nie wystartuje. Instrukcji szukamy po
  wzorcu bajtowym, bo jej pozycja różni się między wersjami DOS-a.

  SpartaDOS
  ---------
  Prościej: superblok trzyma sector mapę pliku bootowego w bajtach 40-41,
  więc wystarczy skopiować kod bootowy, przenieść plik DOS-a i wpisać nową mapę.
}
unit Atari.DosInstall;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, Atari.Atr, Atari.FileSystem, Atari.Fs.Dos2, Atari.Fs.Sparta;

const
  { Offsety w rekordzie bootowym DOS 2.x. }
  Dos2BootMyDosMarker = 0;
  Dos2BootDfsFlag = 14;
  Dos2BootDosLink = 15;
  Dos2BootLinkDisp = 17;

  { Opcode 6502 "AND #immediate". }
  Opcode6502AndImmediate = $29;

type
  TDosInstallReport = record
    TargetType: string;
    SourceType: string;
    BootSectorsCopied: Integer;
    CopiedFiles: TStringList;   { własność wywołującego - zwalnia go sam }
    Warnings: TStringList;
    DosStartSector: LongWord;
    LinkMaskPatched: Boolean;
  end;

{ Przenosi DOS z obrazu wzorcowego na docelowy system plików.
  ACopyAllFiles = True kopiuje wszystkie pliki z katalogu głównego wzorca,
  False tylko pliki systemowe (*.SYS w rodzinie DOS 2, plik bootowy w SDFS). }
function InstallDosFromTemplate(ATarget: TAtariFileSystem;
  const ATemplateFileName: string; ACopyAllFiles: Boolean = False)
  : TDosInstallReport;

implementation

uses
  Atari.Fs.Detect;

function IsSystemFileName(const AName: string): Boolean;
begin
  Result := SameText(ExtractFileExt(AName), '.SYS');
end;

{ Znajduje w kodzie bootowym instrukcję maskującą górny bajt linku sektora.
  Zwraca offset operandu albo -1. }
function FindLinkMaskOffset(const ABoot: TBytes): Integer;
var
  I, Found: Integer;
begin
  Result := -1;
  Found := -1;
  for I := 20 to Length(ABoot) - 2 do
    if (ABoot[I] = Opcode6502AndImmediate) and
      ((ABoot[I + 1] = $03) or (ABoot[I + 1] = $FF)) then
    begin
      if Found >= 0 then
        { Więcej niż jedna kandydatka - nie zgadujemy, którą łatać. }
        Exit(-1);
      Found := I + 1;
    end;
  Result := Found;
end;

function ReadBootSectors(AImage: TAtrImage): TBytes;
var
  I: Integer;
  Size: Integer;
begin
  Result := nil;
  SetLength(Result, BootSectorCount * BootSectorSize);
  FillChar(Result[0], Length(Result), 0);
  for I := 0 to BootSectorCount - 1 do
  begin
    if not AImage.IsValidSector(LongWord(I) + 1) then
      Break;
    Size := AImage.SectorDataSize(LongWord(I) + 1);
    if Size > BootSectorSize then
      Size := BootSectorSize;   { z sektora DD bierzemy tylko część bootową }
    Move(AImage.SectorPtr(LongWord(I) + 1)^, Result[I * BootSectorSize], Size);
  end;
end;

procedure WriteBootSectors(AImage: TAtrImage; const ABoot: TBytes);
var
  I: Integer;
begin
  for I := 0 to BootSectorCount - 1 do
  begin
    if not AImage.IsValidSector(LongWord(I) + 1) then
      Break;
    AImage.ClearSector(LongWord(I) + 1);
    Move(ABoot[I * BootSectorSize], AImage.SectorPtr(LongWord(I) + 1)^,
      BootSectorSize);
  end;
  AImage.Modified := True;
end;

{ Przeniesienie kodu bootowego SDFS z pominięciem obszaru superbloku (bajty
  7-47 sektora 1), który opisuje geometrię konkretnego dysku. }
procedure CopySpartaBootCode(AImage: TAtrImage; const ABoot: TBytes);
const
  SuperblockFirst = 7;
  SuperblockLast = 47;
var
  I: Integer;
  P: PByte;
begin
  P := AImage.SectorPtr(1);
  for I := 0 to BootSectorSize - 1 do
    if (I < SuperblockFirst) or (I > SuperblockLast) then
      PByte(NativeUInt(P) + NativeUInt(I))^ := ABoot[I];

  { Sektory 2 i 3 to już sam kod. }
  for I := 1 to BootSectorCount - 1 do
  begin
    if not AImage.IsValidSector(LongWord(I) + 1) then
      Break;
    AImage.ClearSector(LongWord(I) + 1);
    Move(ABoot[I * BootSectorSize], AImage.SectorPtr(LongWord(I) + 1)^,
      BootSectorSize);
  end;
  AImage.Modified := True;
end;

{ Kopiuje pliki z katalogu głównego wzorca. DOS.SYS idzie pierwszy, żeby trafił
  na możliwie niski sektor - tak samo robi każdy DOS przy zapisie systemu. }
procedure CopyRootFiles(ATarget, ASource: TAtariFileSystem;
  ACopyAllFiles: Boolean; AReport: TDosInstallReport);
var
  Entries: TAtariDirEntries;
  Order: array of Integer;
  I, J, Count: Integer;
  Data: TBytes;
begin
  Entries := ASource.ListDirectory('');

  SetLength(Order, Length(Entries));
  Count := 0;
  { Najpierw DOS.SYS. }
  for I := 0 to High(Entries) do
    if not Entries[I].IsDirectory and SameText(Entries[I].Name, 'DOS.SYS') then
    begin
      Order[Count] := I;
      Inc(Count);
    end;
  for I := 0 to High(Entries) do
  begin
    if Entries[I].IsDirectory then
      Continue;
    if SameText(Entries[I].Name, 'DOS.SYS') then
      Continue;
    if not ACopyAllFiles and not IsSystemFileName(Entries[I].Name) then
      Continue;
    Order[Count] := I;
    Inc(Count);
  end;

  for J := 0 to Count - 1 do
  begin
    I := Order[J];
    try
      Data := ASource.ReadFile(Entries[I].Name);
      ATarget.WriteFile(Entries[I].Name, Data, True);
      AReport.CopiedFiles.Add(Format('%s (%d B)',
        [Entries[I].Name, Length(Data)]));
    except
      on E: Exception do
        AReport.Warnings.Add(Format('nie skopiowano %s: %s',
          [Entries[I].Name, E.Message]));
    end;
  end;
end;

procedure InstallDos2(ATarget, ASource: TDos2FileSystem;
  ACopyAllFiles: Boolean; var AReport: TDosInstallReport);
var
  Boot: TBytes;
  Entry: TAtariDirEntry;
  MaskOffset: Integer;
  WantMask: Byte;
  IsMyDos: Boolean;
begin
  Boot := ReadBootSectors(ASource.Image);
  IsMyDos := Boot[Dos2BootMyDosMarker] = Ord('M');

  if not IsMyDos and ATarget.Uses16BitLinks then
    AReport.Warnings.Add(
      'wzorzec ma boot Atari DOS 2, a obraz docelowy wymaga 16-bitowych ' +
      'linków - taki dysk nie wystartuje; użyj wzorca MyDOS');

  if ASource.Image.SectorSize <> ATarget.Image.SectorSize then
    AReport.Warnings.Add(Format(
      'wzorzec ma sektory %d B, a obraz docelowy %d B - pola bootu poprawiono, ' +
      'ale reszta kodu DOS-a może zakładać inną geometrię',
      [ASource.Image.SectorSize, ATarget.Image.SectorSize]));

  CopyRootFiles(ATarget, ASource, ACopyAllFiles, AReport);

  if not ATarget.FindEntry('DOS.SYS', Entry) then
  begin
    AReport.Warnings.Add(
      'we wzorcu nie ma DOS.SYS - skopiowano sam kod bootowy, obraz nie ' +
      'wystartuje');
    Entry.FirstSector := 0;
  end;

  { Pola zależne od docelowego dysku. }
  if ATarget.Image.SectorSize = 128 then
  begin
    Boot[Dos2BootDfsFlag] := 1;
    Boot[Dos2BootLinkDisp] := 125;
  end
  else
  begin
    Boot[Dos2BootDfsFlag] := 2;
    Boot[Dos2BootLinkDisp] := 253;
  end;
  if Entry.FirstSector = 0 then
    Boot[Dos2BootDfsFlag] := 0;   { 0 = na dysku nie ma DOS-a }

  Boot[Dos2BootDosLink] := Byte(Entry.FirstSector and $FF);
  Boot[Dos2BootDosLink + 1] := Byte(Entry.FirstSector shr 8);
  AReport.DosStartSector := Entry.FirstSector;

  { Maska linków - tylko MyDOS potrafi 16-bitowe. }
  if IsMyDos then
  begin
    if ATarget.Uses16BitLinks then
      WantMask := $FF
    else
      WantMask := $03;
    MaskOffset := FindLinkMaskOffset(Boot);
    if MaskOffset < 0 then
      AReport.Warnings.Add(
        'nie znaleziono jednoznacznie instrukcji maskującej link sektora - ' +
        'maska pozostała bez zmian')
    else if Boot[MaskOffset] <> WantMask then
    begin
      Boot[MaskOffset] := WantMask;
      AReport.LinkMaskPatched := True;
    end;
  end;

  WriteBootSectors(ATarget.Image, Boot);
  AReport.BootSectorsCopied := BootSectorCount;
end;

procedure InstallSparta(ATarget, ASource: TSpartaFileSystem;
  ACopyAllFiles: Boolean; var AReport: TDosInstallReport);
var
  Boot: TBytes;
  SourceEntries: TAtariDirEntries;
  I: Integer;
  SourceBootMap: LongWord;
  BootFileName: string;
  Entry: TAtariDirEntry;
  Data: TBytes;
begin
  Boot := ReadBootSectors(ASource.Image);

  if ASource.Image.SectorSize <> ATarget.Image.SectorSize then
    AReport.Warnings.Add(Format(
      'wzorzec ma sektory %d B, a obraz docelowy %d B - kod bootowy ' +
      'SpartaDOS-a może zakładać inną geometrię',
      [ASource.Image.SectorSize, ATarget.Image.SectorSize]));

  { Plik bootowy wzorca rozpoznajemy po sector mapie zapisanej w superbloku. }
  SourceBootMap := ASource.BootFileMap;
  BootFileName := '';
  SourceEntries := ASource.ListDirectory('');
  for I := 0 to High(SourceEntries) do
    if not SourceEntries[I].IsDirectory and
      (SourceEntries[I].FirstSector = SourceBootMap) then
    begin
      BootFileName := SourceEntries[I].Name;
      Break;
    end;

  if BootFileName = '' then
    AReport.Warnings.Add(
      'we wzorcu nie ma pliku bootowego wskazanego w superbloku - ' +
      'skopiowano sam kod bootowy')
  else
  begin
    Data := ASource.ReadFile(BootFileName);
    ATarget.WriteFile(BootFileName, Data, True);
    AReport.CopiedFiles.Add(Format('%s (%d B, plik bootowy)',
      [BootFileName, Length(Data)]));
  end;

  if ACopyAllFiles then
    for I := 0 to High(SourceEntries) do
    begin
      if SourceEntries[I].IsDirectory then
        Continue;
      if SameText(SourceEntries[I].Name, BootFileName) then
        Continue;
      try
        Data := ASource.ReadFile(SourceEntries[I].Name);
        ATarget.WriteFile(SourceEntries[I].Name, Data, True);
        AReport.CopiedFiles.Add(Format('%s (%d B)',
          [SourceEntries[I].Name, Length(Data)]));
      except
        on E: Exception do
          AReport.Warnings.Add(Format('nie skopiowano %s: %s',
            [SourceEntries[I].Name, E.Message]));
      end;
    end;

  { W SDFS sektor 1 jest jednocześnie kodem bootowym i superblokiem opisującym
    geometrię dysku. Przenosimy więc wyłącznie części kodowe (nagłówek bootu
    i kod od bajtu 48 w górę), zostawiając bajty 7-47 obrazu docelowego. }
  CopySpartaBootCode(ATarget.Image, Boot);
  AReport.BootSectorsCopied := BootSectorCount;

  if BootFileName <> '' then
  begin
    if ATarget.FindEntry(BootFileName, Entry) then
    begin
      ATarget.SetBootFileMap(Entry.FirstSector);
      AReport.DosStartSector := Entry.FirstSector;
    end
    else
      AReport.Warnings.Add('nie odnaleziono skopiowanego pliku bootowego');
  end
  else
    ATarget.SetBootFileMap(0);
end;

function InstallDosFromTemplate(ATarget: TAtariFileSystem;
  const ATemplateFileName: string; ACopyAllFiles: Boolean): TDosInstallReport;
var
  Source: TAtariFileSystem;
begin
  Result.TargetType := ATarget.TypeName;
  Result.SourceType := '';
  Result.BootSectorsCopied := 0;
  Result.DosStartSector := 0;
  Result.LinkMaskPatched := False;
  Result.CopiedFiles := TStringList.Create;
  Result.Warnings := TStringList.Create;

  Source := OpenFileSystemFromFile(ATemplateFileName);
  try
    Result.SourceType := Source.TypeName;

    if (ATarget is TDos2FileSystem) and (Source is TDos2FileSystem) then
      InstallDos2(TDos2FileSystem(ATarget), TDos2FileSystem(Source),
        ACopyAllFiles, Result)
    else if (ATarget is TSpartaFileSystem) and (Source is TSpartaFileSystem) then
      InstallSparta(TSpartaFileSystem(ATarget), TSpartaFileSystem(Source),
        ACopyAllFiles, Result)
    else
      raise EAtariFsError.CreateFmt(
        'Wzorzec ma system plików %s, a obraz docelowy %s - DOS można ' +
        'przenieść tylko między obrazami tej samej rodziny',
        [Source.TypeName, ATarget.TypeName]);
  finally
    Source.Free;
  end;
end;

end.
