{
  atrtool - narzędzie konsolowe do obrazów dyskietek Atari 8-bit.

  Służy przede wszystkim jako testowa "twarz" rdzenia: wszystko, co robi GUI
  i plugin Total Commandera, musi dać się tu wywołać i sprawdzić skryptem.

  Kompilacja: build/build.sh (FPC) albo dowolna wersja Delphi (Win32/Win64).
}
program atrtool;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}
{$APPTYPE CONSOLE}

uses
  SysUtils,
  Classes,
  {$IFDEF WINDOWS}Windows,{$ENDIF}
  Atari.Atr,
  Atari.Geometry,
  Atari.FileSystem,
  Atari.Fs.Dos2,
  Atari.Fs.Sparta,
  Atari.Fs.Detect,
  Atari.RawInfo,
  Atari.DosInstall;

const
  ToolVersion = '1.7';

var
  ExitStatus: Integer = 0;

procedure Usage;
begin
  WriteLn('atrtool ', ToolVersion, ' - obrazy dyskietek Atari 8-bit');
  WriteLn;
  WriteLn('Użycie: atrtool <komenda> [argumenty]');
  WriteLn;
  WriteLn('Komendy:');
  WriteLn('  info <obraz>...            geometria i nagłówek obrazu');
  WriteLn('  create <obraz> <geometria> nowy, wyzerowany obraz');
  WriteLn('  format <obraz> [dos] [wolumen]  system plików: mydos (domyślnie),');
  WriteLn('                             dos2, dos25, sparta');
  WriteLn('  list <obraz> [ścieżka] [-r]  zawartość obrazu');
  WriteLn('  extract <obraz> <plik> [cel] wyciągnięcie pliku ("-" = stdout)');
  WriteLn('  add <obraz> <plik> [nazwa]   dodanie pliku z dysku');
  WriteLn('  del <obraz> <plik>           usunięcie pliku');
  WriteLn('  mkdir <obraz> <ścieżka>      nowy podkatalog (MyDOS/SpartaDOS)');
  WriteLn('  rmdir <obraz> <ścieżka>      usunięcie pustego podkatalogu');
  WriteLn('  installdos <obraz> <wzorzec.atr> [--all]');
  WriteLn('                             przeniesienie DOS-a z obrazu wzorcowego');
  WriteLn('  dump <obraz> <sektor> [n]  zrzut heksadecymalny sektorów');
  WriteLn('  roundtrip <obraz>...       test: wczytanie i zapis bez zmian bajtów');
  WriteLn;
  WriteLn('Geometrie:');
  Write(ListGeometryAliases);
  WriteLn('    Można też podać "65535x256", "1040s", "180K", "16M".');
end;

procedure Error(const AMessage: string);
begin
  WriteLn(ErrOutput, 'BŁĄD: ', AMessage);
  ExitStatus := 1;
end;

function HexByte(AValue: Byte): string;
const
  Digits = '0123456789ABCDEF';
begin
  Result := Digits[(AValue shr 4) + 1] + Digits[(AValue and $0F) + 1];
end;

function Printable(AValue: Byte): Char;
begin
  { Widok "surowy": interesuje nas ASCII, ATASCII pokażemy w warstwie FS. }
  if (AValue >= 32) and (AValue < 127) then
    Result := Chr(AValue)
  else
    Result := '.';
end;

procedure HexDump(AData: PByte; ASize: Integer; ABaseOffset: Integer);
var
  Row, Col: Integer;
  Line, Chars: string;
  B: Byte;
  P: PByte;
begin
  Row := 0;
  while Row < ASize do
  begin
    Line := '';
    Chars := '';
    for Col := 0 to 15 do
    begin
      if Row + Col < ASize then
      begin
        P := AData;
        Inc(P, Row + Col);
        B := P^;
        Line := Line + HexByte(B) + ' ';
        Chars := Chars + Printable(B);
      end
      else
        Line := Line + '   ';
      if Col = 7 then
        Line := Line + ' ';
    end;
    WriteLn(Format('%04x  %s |%s|', [ABaseOffset + Row, Line, Chars]));
    Inc(Row, 16);
  end;
end;

function FileSizeOf(const AFileName: string): Int64;
var
  Rec: TSearchRec;
begin
  Result := -1;
  { Kwalifikacja jednostką jest konieczna: na Windows jednostka Windows ma
    własne FindFirst/FindClose operujące na uchwytach, nie na TSearchRec. }
  if SysUtils.FindFirst(AFileName, faAnyFile, Rec) = 0 then
  begin
    Result := Rec.Size;
    SysUtils.FindClose(Rec);
  end;
end;

procedure CmdInfo(const AFileName: string);
var
  Image: TAtrImage;
  Hdr: string;
  I: Integer;
  Header: TBytes;
begin
  Image := TAtrImage.CreateFromFile(AFileName);
  try
    WriteLn(ExtractFileName(AFileName), ':');
    WriteLn('  kontener      : ', Image.Describe);
    WriteLn('  geometria     : ', DescribeGeometry(Image.SectorSize,
      Image.SectorCount));
    WriteLn('  rozmiar pliku : ', Image.FileSize, ' B (na dysku ',
      FileSizeOf(AFileName), ' B)');
    if Image.Kind = ckAtr then
    begin
      Header := Image.HeaderBytes;
      Hdr := '';
      for I := 0 to AtrHeaderSize - 1 do
        Hdr := Hdr + HexByte(Header[I]) + ' ';
      WriteLn('  nagłówek      : ', Hdr);
    end;
    if Image.Truncated then
      WriteLn('  UWAGA: plik jest krótszy niż zapowiada nagłówek');
  finally
    Image.Free;
  end;
end;

procedure CmdCreate(const AFileName, AGeometryText: string);
var
  Geometry: TDiskGeometry;
  Image: TAtrImage;
begin
  if not ParseGeometry(AGeometryText, Geometry) then
  begin
    Error(Format('nie rozpoznano geometrii "%s"', [AGeometryText]));
    Exit;
  end;
  if FileExists(AFileName) then
  begin
    Error(Format('plik "%s" już istnieje', [AFileName]));
    Exit;
  end;

  Image := TAtrImage.CreateNew(Geometry.SectorSize, Geometry.SectorCount);
  try
    Image.SaveToFile(AFileName);
    WriteLn('Utworzono ', AFileName, ': ', GeometryToString(Geometry),
      ', plik ', Image.FileSize, ' B');
  finally
    Image.Free;
  end;
end;

procedure CmdDump(const AFileName: string; AFirst, ACount: LongWord);
var
  Image: TAtrImage;
  Sector: LongWord;
begin
  Image := TAtrImage.CreateFromFile(AFileName);
  try
    for Sector := AFirst to AFirst + ACount - 1 do
    begin
      if not Image.IsValidSector(Sector) then
      begin
        Error(Format('sektor %d poza zakresem 1..%d',
          [Sector, Image.SectorCount]));
        Exit;
      end;
      WriteLn(Format('--- sektor %d (%d B) ---', [Sector,
        Image.SectorDataSize(Sector)]));
      HexDump(Image.SectorPtr(Sector), Image.SectorDataSize(Sector), 0);
    end;
  finally
    Image.Free;
  end;
end;

procedure CmdRoundtrip(const AFileName, AOutFileName: string);
var
  Image: TAtrImage;
  Original, Rewritten: TMemoryStream;
  Identical, Truncated: Boolean;
  FirstDiff: Int64;
  Common, Index: Int64;
  A, B: PByte;
begin
  Original := TMemoryStream.Create;
  Rewritten := TMemoryStream.Create;
  try
    Original.LoadFromFile(AFileName);
    Image := TAtrImage.CreateFromFile(AFileName);
    try
      Truncated := Image.Truncated;
      Image.SaveToStream(Rewritten);
    finally
      Image.Free;
    end;

    if AOutFileName <> '' then
      Rewritten.SaveToFile(AOutFileName);

    Identical := (Original.Size = Rewritten.Size) and
      ((Original.Size = 0) or CompareMem(Original.Memory, Rewritten.Memory,
      Original.Size));

    if Identical then
      WriteLn(Format('OK      %s (%d B)', [ExtractFileName(AFileName),
        Original.Size]))
    else if Truncated then
      { Obraz krótszy niż zapowiada nagłówek - dopełnienie zerami jest
        zamierzone, więc to nie błąd round-tripu. }
      WriteLn(Format('UCIĘTY  %s: plik %d B, pełna geometria %d B',
        [ExtractFileName(AFileName), Original.Size, Rewritten.Size]))
    else
    begin
      FirstDiff := -1;
      if Original.Size < Rewritten.Size then
        Common := Original.Size
      else
        Common := Rewritten.Size;
      A := PByte(Original.Memory);
      B := PByte(Rewritten.Memory);
      Index := 0;
      while (FirstDiff < 0) and (Index < Common) do
      begin
        if A^ <> B^ then
          FirstDiff := Index
        else
        begin
          Inc(A);
          Inc(B);
          Inc(Index);
        end;
      end;
      WriteLn(Format('RÓŻNI   %s: wejście %d B, wyjście %d B, 1. różnica @%d',
        [ExtractFileName(AFileName), Original.Size, Rewritten.Size, FirstDiff]));
      ExitStatus := 1;
    end;
  finally
    Original.Free;
    Rewritten.Free;
  end;
end;

{ --- warstwa systemu plików ------------------------------------------------- }

{ Otwiera obraz i rozpoznaje system plików. Obraz jest własnością zwróconego
  obiektu, więc wystarczy zwolnić FS. }
function OpenFileSystem(const AFileName: string; AForWriting: Boolean)
  : TAtariFileSystem;
begin
  Result := OpenFileSystemFromFile(AFileName);
  if LastOpenUsedAlternateBootMode then
    WriteLn(ErrOutput, 'UWAGA: nagłówek obrazu jest niespójny z układem ',
      'sektorów bootu - użyto interpretacji wynikającej z zawartości');
  if AForWriting then
    Result.Image.FileName := AFileName;
end;

function AttrsToString(const AAttrs: TAtariFileAttrs): string;
begin
  Result := '';
  if afDirectory in AAttrs then
    Result := Result + 'd'
  else
    Result := Result + '-';
  if afLocked in AAttrs then
    Result := Result + 'l'
  else
    Result := Result + '-';
  if af16BitLinks in AAttrs then
    Result := Result + '6'
  else
    Result := Result + '-';
end;

procedure ListRecursive(AFs: TAtariFileSystem; const APath: string;
  ARecursive: Boolean; var AFileCount, ADirCount: Integer;
  var ATotalBytes: Int64);
var
  Entries: TAtariDirEntries;
  I: Integer;
  Full, Shown, Stamp: string;
begin
  Entries := AFs.ListDirectory(APath);
  for I := 0 to High(Entries) do
  begin
    Full := CombineAtariPath(APath, Entries[I].Name);
    if APath = '' then
      Shown := Entries[I].Name
    else
      Shown := Full;

    if Entries[I].HasTimestamp then
      Stamp := FormatDateTime('yyyy-mm-dd hh:nn', Entries[I].Timestamp)
    else
      Stamp := '                ';

    if Entries[I].IsDirectory then
    begin
      Inc(ADirCount);
      WriteLn(Format('  %s %10s  %s  %-30s sekt. %d',
        [AttrsToString(Entries[I].Attrs), '<KAT>', Stamp, Shown,
        Entries[I].FirstSector]));
      if ARecursive then
        ListRecursive(AFs, Full, True, AFileCount, ADirCount, ATotalBytes);
    end
    else
    begin
      Inc(AFileCount);
      Inc(ATotalBytes, Entries[I].Size);
      WriteLn(Format('  %s %10d  %s  %-30s %d sekt. od %d',
        [AttrsToString(Entries[I].Attrs), Entries[I].Size, Stamp, Shown,
        Entries[I].SizeSectors, Entries[I].FirstSector]));
    end;
  end;
end;

{ Obrazy bez systemu plików nie są błędem - wypisujemy, co o nich wiemy.
  Wtyczka WCX pokazuje ten sam tekst jako wirtualny plik. }
procedure ShowRawImageInfo(const AFileName: string);
var
  Image: TAtrImage;
begin
  Image := TAtrImage.CreateFromFile(AFileName);
  try
    Write(DescribeUnknownImage(Image, AFileName));
  finally
    Image.Free;
  end;
end;

procedure CmdList(const AFileName, APath: string; ARecursive: Boolean);
var
  Fs: TAtariFileSystem;
  FileCount, DirCount: Integer;
  TotalBytes: Int64;
begin
  try
    Fs := OpenFileSystem(AFileName, False);
  except
    on E: EAtariFsNoFileSystem do
    begin
      ShowRawImageInfo(AFileName);
      Exit;
    end;
  end;
  try
    WriteLn(ExtractFileName(AFileName), ': ', Fs.Describe);
    FileCount := 0;
    DirCount := 0;
    TotalBytes := 0;
    ListRecursive(Fs, APath, ARecursive, FileCount, DirCount, TotalBytes);
    WriteLn(Format('  --- plików: %d, katalogów: %d, razem %d B, wolne %d B',
      [FileCount, DirCount, TotalBytes, Fs.FreeBytes]));
  finally
    Fs.Free;
  end;
end;

procedure CmdExtract(const AFileName, APath, ADestination: string);
var
  Fs: TAtariFileSystem;
  Data: TBytes;
  Stream: TFileStream;
  Dest: string;
begin
  Fs := OpenFileSystem(AFileName, False);
  try
    Data := Fs.ReadFile(APath);
    if ADestination = '-' then
    begin
      { Zrzut na stdout - przydatne w skryptach testowych. }
      if Length(Data) > 0 then
        System.Write(StringOf(Data));
      Exit;
    end;

    Dest := ADestination;
    if Dest = '' then
      Dest := ExtractFileName(StringReplace(APath, '/', PathDelim, [rfReplaceAll]));
    Stream := TFileStream.Create(Dest, fmCreate);
    try
      if Length(Data) > 0 then
        Stream.WriteBuffer(Data[0], Length(Data));
    finally
      Stream.Free;
    end;
    WriteLn(Format('Zapisano %s (%d B)', [Dest, Length(Data)]));
  finally
    Fs.Free;
  end;
end;

procedure CmdAdd(const AFileName, AHostFile, ATargetPath: string);
var
  Fs: TAtariFileSystem;
  Stream: TFileStream;
  Data: TBytes;
  Target: string;
begin
  Fs := OpenFileSystem(AFileName, True);
  try
    Stream := TFileStream.Create(AHostFile, fmOpenRead or fmShareDenyWrite);
    try
      Data := nil;
      SetLength(Data, Stream.Size);
      if Stream.Size > 0 then
        Stream.ReadBuffer(Data[0], Stream.Size);
    finally
      Stream.Free;
    end;

    Target := ATargetPath;
    if Target = '' then
      { Reguły nazw zna system plików - SpartaDOS dopuszcza więcej niż DOS 2. }
      Target := Fs.MakeValidName(AHostFile);

    Fs.WriteFile(Target, Data, True);
    Fs.Save;
    WriteLn(Format('Dodano %s -> %s (%d B), wolne %d B',
      [ExtractFileName(AHostFile), Target, Length(Data), Fs.FreeBytes]));
  finally
    Fs.Free;
  end;
end;

procedure CmdDelete(const AFileName, APath: string);
var
  Fs: TAtariFileSystem;
begin
  Fs := OpenFileSystem(AFileName, True);
  try
    Fs.DeleteFile(APath);
    Fs.Save;
    WriteLn(Format('Usunięto %s, wolne %d B', [APath, Fs.FreeBytes]));
  finally
    Fs.Free;
  end;
end;

procedure CmdMkDir(const AFileName, APath: string);
var
  Fs: TAtariFileSystem;
begin
  Fs := OpenFileSystem(AFileName, True);
  try
    Fs.CreateDirectory(APath);
    Fs.Save;
    WriteLn(Format('Utworzono katalog %s, wolne %d B', [APath, Fs.FreeBytes]));
  finally
    Fs.Free;
  end;
end;

procedure CmdRmDir(const AFileName, APath: string);
var
  Fs: TAtariFileSystem;
begin
  Fs := OpenFileSystem(AFileName, True);
  try
    Fs.RemoveDirectory(APath);
    Fs.Save;
    WriteLn(Format('Usunięto katalog %s, wolne %d B', [APath, Fs.FreeBytes]));
  finally
    Fs.Free;
  end;
end;

procedure CmdFormat(const AFileName, ADosName, AVolumeName: string);
var
  Image: TAtrImage;
  Variant: TDos2Variant;
  Fs: TAtariFileSystem;
  Name: string;
  IsSparta: Boolean;
begin
  Name := LowerCase(ADosName);
  IsSparta := (Name = 'sparta') or (Name = 'spartados') or (Name = 'sdfs');
  Variant := dvMyDos;
  if not IsSparta then
  begin
    if (Name = 'mydos') or (Name = '') then
      Variant := dvMyDos
    else if Name = 'dos2' then
      Variant := dvDos2
    else if Name = 'dos25' then
      Variant := dvDos25
    else
    begin
      Error(Format('nieznany system plików "%s" (mydos, dos2, dos25, sparta)',
        [ADosName]));
      Exit;
    end;
  end;

  Image := TAtrImage.CreateFromFile(AFileName);
  try
    if IsSparta then
      TSpartaFileSystem.FormatDisk(Image, AVolumeName)
    else
      TDos2FileSystem.FormatDisk(Image, Variant);
    Image.SaveToFile(AFileName);

    if IsSparta then
      Fs := TSpartaFileSystem.Create(Image)
    else
      Fs := TDos2FileSystem.Create(Image);
    try
      WriteLn(Format('Sformatowano %s: %s', [ExtractFileName(AFileName),
        Fs.Describe]));
    finally
      Fs.Free;
    end;
  finally
    Image.Free;
  end;
end;

procedure CmdInstallDos(const AFileName, ATemplate: string; AAllFiles: Boolean);
var
  Fs: TAtariFileSystem;
  Report: TDosInstallReport;
  I: Integer;
begin
  Fs := OpenFileSystem(AFileName, True);
  try
    Report := InstallDosFromTemplate(Fs, ATemplate, AAllFiles);
    try
      Fs.Save;
      WriteLn(Format('Zainstalowano DOS z %s (%s) na %s (%s):',
        [ExtractFileName(ATemplate), Report.SourceType,
        ExtractFileName(AFileName), Report.TargetType]));
      WriteLn(Format('  sektory bootu    : %d', [Report.BootSectorsCopied]));
      if Report.DosStartSector > 0 then
        WriteLn(Format('  DOS od sektora   : %d', [Report.DosStartSector]));
      if Report.LinkMaskPatched then
        WriteLn('  maska linków     : poprawiona na 16-bitową');
      for I := 0 to Report.CopiedFiles.Count - 1 do
        WriteLn('  skopiowano       : ', Report.CopiedFiles[I]);
      for I := 0 to Report.Warnings.Count - 1 do
        WriteLn(ErrOutput, '  UWAGA: ', Report.Warnings[I]);
      WriteLn(Format('  wolne            : %d B', [Fs.FreeBytes]));
    finally
      Report.CopiedFiles.Free;
      Report.Warnings.Free;
    end;
  finally
    Fs.Free;
  end;
end;

procedure Run;
var
  Command, Path, Volume: string;
  I: Integer;
  First, Count: LongWord;
  Recursive: Boolean;
begin
  if ParamCount < 1 then
  begin
    Usage;
    ExitStatus := 2;
    Exit;
  end;

  Command := LowerCase(ParamStr(1));

  if (Command = 'info') and (ParamCount >= 2) then
  begin
    for I := 2 to ParamCount do
      CmdInfo(ParamStr(I));
  end
  else if (Command = 'create') and (ParamCount = 3) then
    CmdCreate(ParamStr(2), ParamStr(3))
  else if (Command = 'dump') and (ParamCount >= 3) then
  begin
    First := StrToInt64(ParamStr(3));
    if ParamCount >= 4 then
      Count := StrToInt64(ParamStr(4))
    else
      Count := 1;
    CmdDump(ParamStr(2), First, Count);
  end
  else if (Command = 'roundtrip') and (ParamCount = 3) and
    (Copy(ParamStr(3), 1, 6) = '--out=') then
    CmdRoundtrip(ParamStr(2), Copy(ParamStr(3), 7, MaxInt))
  else if (Command = 'roundtrip') and (ParamCount >= 2) then
  begin
    for I := 2 to ParamCount do
      CmdRoundtrip(ParamStr(I), '');
  end
  else if (Command = 'list') and (ParamCount >= 2) then
  begin
    Path := '';
    Recursive := False;
    for I := 3 to ParamCount do
      if ParamStr(I) = '-r' then
        Recursive := True
      else
        Path := ParamStr(I);
    CmdList(ParamStr(2), Path, Recursive);
  end
  else if (Command = 'extract') and (ParamCount >= 3) then
  begin
    if ParamCount >= 4 then
      Path := ParamStr(4)
    else
      Path := '';
    CmdExtract(ParamStr(2), ParamStr(3), Path);
  end
  else if (Command = 'add') and (ParamCount >= 3) then
  begin
    if ParamCount >= 4 then
      Path := ParamStr(4)
    else
      Path := '';
    CmdAdd(ParamStr(2), ParamStr(3), Path);
  end
  else if (Command = 'installdos') and (ParamCount >= 3) then
    CmdInstallDos(ParamStr(2), ParamStr(3),
      (ParamCount >= 4) and (ParamStr(4) = '--all'))
  else if (Command = 'del') and (ParamCount = 3) then
    CmdDelete(ParamStr(2), ParamStr(3))
  else if (Command = 'mkdir') and (ParamCount = 3) then
    CmdMkDir(ParamStr(2), ParamStr(3))
  else if (Command = 'rmdir') and (ParamCount = 3) then
    CmdRmDir(ParamStr(2), ParamStr(3))
  else if (Command = 'format') and (ParamCount >= 2) then
  begin
    if ParamCount >= 3 then
      Path := ParamStr(3)
    else
      Path := 'mydos';
    if ParamCount >= 4 then
      Volume := ParamStr(4)
    else
      Volume := '';
    CmdFormat(ParamStr(2), Path, Volume);
  end
  else
  begin
    Usage;
    ExitStatus := 2;
  end;
end;

begin
{$IFDEF WINDOWS}
  { Konsola Windows domyślnie pracuje na stronie kodowej 852/1250, a komunikaty
    i nazwy plików wypisujemy w UTF-8 - bez tego polskie znaki byłyby krzaczkami. }
  SetConsoleOutputCP(65001);
{$ENDIF}
  try
    Run;
  except
    on E: Exception do
      Error(E.Message);
  end;
  ExitCode := ExitStatus;
end.
