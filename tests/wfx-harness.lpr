{
  wfx-harness - "udawany menedżer plików" do testowania wtyczki systemu plików.

  Woła funkcje WFX w tej samej kolejności co Total Commander i Double Commander:
  FsInit, listowanie korzenia, wejście w obraz, listowanie katalogu, pobranie
  pliku, wysłanie pliku, zmiana nazwy, przeniesienie, atrybuty, data, katalogi,
  usuwanie. Sprawdza też własne kolumny.

  Testuje dokładnie te operacje, których wtyczka pakująca (WCX) nie potrafi -
  zmianę nazwy, przenoszenie w obrębie obrazu, atrybuty i daty.
}
program wfxharness;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}
{$APPTYPE CONSOLE}

uses
  SysUtils, Classes, WfxHead, AtrWfxImpl;

var
  Failures: Integer = 0;
  Checks: Integer = 0;
  ImageName: string;

procedure Check(ACondition: Boolean; const AMessage: string);
begin
  Inc(Checks);
  if ACondition then
    WriteLn('  OK   ', AMessage)
  else
  begin
    WriteLn('  BŁĄD ', AMessage);
    Inc(Failures);
  end;
end;

{ Listowanie katalogu tak, jak robi to menedżer plików. }
function ListDir(const APath: string; AEntries: TStrings): Boolean;
var
  FindData: tWin32FindDataW;
  Hdl: TWfxHandle;
  Wide: WideString;
  Attrs: Integer;
begin
  AEntries.Clear;
  Wide := WideString(APath);
  Hdl := FsFindFirstW(PWideChar(Wide), FindData);
  if Hdl = WfxInvalidHandle then
    Exit(False);
  try
    repeat
      Attrs := Integer(FindData.dwFileAttributes);
      AEntries.Add(Format('%s|%d|%d', [string(WideString(FindData.cFileName)),
        FindData.nFileSizeLow, Attrs]));
    until not FsFindNextW(Hdl, FindData);
    Result := True;
  finally
    FsFindClose(Hdl);
  end;
end;

function HasEntry(AEntries: TStrings; const AName: string;
  out ASize: Int64; out AAttr: Integer): Boolean;
var
  I: Integer;
  Parts: TStringList;
begin
  Result := False;
  ASize := 0;
  AAttr := 0;
  Parts := TStringList.Create;
  try
    Parts.Delimiter := '|';
    Parts.StrictDelimiter := True;
    for I := 0 to AEntries.Count - 1 do
    begin
      Parts.DelimitedText := AEntries[I];
      if (Parts.Count = 3) and SameText(Parts[0], AName) then
      begin
        ASize := StrToInt64Def(Parts[1], 0);
        AAttr := StrToIntDef(Parts[2], 0);
        Exit(True);
      end;
    end;
  finally
    Parts.Free;
  end;
end;

function ReadWholeFile(const AFileName: string): TBytes;
var
  Stream: TFileStream;
begin
  Result := nil;
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, Stream.Size);
    if Stream.Size > 0 then
      Stream.ReadBuffer(Result[0], Stream.Size);
  finally
    Stream.Free;
  end;
end;

procedure WriteWholeFile(const AFileName: string; ASize: Integer);
var
  Stream: TFileStream;
  Data: TBytes;
  I: Integer;
begin
  Data := nil;
  SetLength(Data, ASize);
  for I := 0 to ASize - 1 do
    Data[I] := Byte(I and $FF);
  Stream := TFileStream.Create(AFileName, fmCreate);
  try
    Stream.WriteBuffer(Data[0], ASize);
  finally
    Stream.Free;
  end;
end;

procedure RunScenario(const AImageFile: string);
var
  Entries: TStringList;
  Root, Dir, TempDir, LocalFile, Extracted: string;
  Size: Int64;
  Attr, Res, FieldType: Integer;
  Found: Boolean;
  Wide, WideTarget: WideString;
  FieldValue: array [0 .. 1023] of Byte;
  FieldName, FieldUnits: array [0 .. 255] of AnsiChar;
  Stamp: TWfxFileTime;
  Reference: TDateTime;
begin
  WriteLn;
  WriteLn('== ', ExtractFileName(AImageFile));

  ImageName := ExtractFileName(AImageFile);
  Root := '\' + ImageName;
  TempDir := IncludeTrailingPathDelimiter(GetTempDir) + 'wfxtest';
  ForceDirectories(TempDir);

  Entries := TStringList.Create;
  try
    { Korzeń wtyczki: lista obrazów z pliku konfiguracyjnego. }
    Check(ListDir('\', Entries), 'listowanie korzenia wtyczki');
    Found := HasEntry(Entries, ImageName, Size, Attr);
    Check(Found, 'obraz widoczny w korzeniu jako ' + ImageName);
    Check(Found and ((Attr and FILE_ATTRIBUTE_DIRECTORY) <> 0),
      'obraz pokazany jako katalog');

    { Katalog główny obrazu. }
    Check(ListDir(Root, Entries), 'listowanie katalogu głównego obrazu');
    Check(Entries.Count > 0, Format('wpisów w obrazie: %d', [Entries.Count]));

    { Wysłanie pliku do obrazu (F5 z panelu na obraz). }
    LocalFile := IncludeTrailingPathDelimiter(TempDir) + 'wfx-test.dat';
    WriteWholeFile(LocalFile, 3000);
    Wide := WideString(LocalFile);
    WideTarget := WideString(Root + '\WFXTEST.DAT');
    Res := FsPutFileW(PWideChar(Wide), PWideChar(WideTarget),
      FS_COPYFLAGS_OVERWRITE);
    Check(Res = FS_FILE_OK, Format('FsPutFileW zwróciło %d', [Res]));

    ListDir(Root, Entries);
    Found := HasEntry(Entries, 'WFXTEST.DAT', Size, Attr);
    Check(Found and (Size = 3000),
      Format('plik w obrazie ma poprawny rozmiar (%d)', [Size]));

    { Pobranie pliku z obrazu. }
    Extracted := IncludeTrailingPathDelimiter(TempDir) + 'wfx-out.dat';
    if FileExists(Extracted) then
      SysUtils.DeleteFile(Extracted);
    Wide := WideString(Root + '\WFXTEST.DAT');
    WideTarget := WideString(Extracted);
    Res := FsGetFileW(PWideChar(Wide), PWideChar(WideTarget),
      FS_COPYFLAGS_OVERWRITE, nil);
    Check(Res = FS_FILE_OK, Format('FsGetFileW zwróciło %d', [Res]));
    Check(FileExists(Extracted) and (Length(ReadWholeFile(Extracted)) = 3000),
      'plik wrócił z obrazu w całości');

    { Bez flagi nadpisania druga próba musi zgłosić, że plik istnieje. }
    Res := FsGetFileW(PWideChar(Wide), PWideChar(WideTarget), 0, nil);
    Check(Res = FS_FILE_EXISTS,
      Format('FsGetFileW bez nadpisania zgłasza istnienie (%d)', [Res]));

    { ZMIANA NAZWY - tego wtyczka pakująca nie potrafi w ogóle. }
    Wide := WideString(Root + '\WFXTEST.DAT');
    WideTarget := WideString(Root + '\RENAMED.DAT');
    Res := FsRenMovFileW(PWideChar(Wide), PWideChar(WideTarget), True, True, nil);
    Check(Res = FS_FILE_OK, Format('FsRenMovFileW (zmiana nazwy) zwróciło %d',
      [Res]));
    ListDir(Root, Entries);
    Check(HasEntry(Entries, 'RENAMED.DAT', Size, Attr) and (Size = 3000),
      'plik ma nową nazwę i zachowany rozmiar');
    Check(not HasEntry(Entries, 'WFXTEST.DAT', Size, Attr),
      'stara nazwa zniknęła');

    { Katalog i PRZENIESIENIE do niego - też niedostępne przez WCX. }
    Wide := WideString(Root + '\WFXDIR');
    Check(FsMkDirW(PWideChar(Wide)), 'FsMkDirW tworzy katalog');
    ListDir(Root, Entries);
    Check(HasEntry(Entries, 'WFXDIR', Size, Attr) and
      ((Attr and FILE_ATTRIBUTE_DIRECTORY) <> 0), 'katalog widoczny w panelu');

    Wide := WideString(Root + '\RENAMED.DAT');
    WideTarget := WideString(Root + '\WFXDIR\RENAMED.DAT');
    Res := FsRenMovFileW(PWideChar(Wide), PWideChar(WideTarget), True, True, nil);
    Check(Res = FS_FILE_OK, Format('FsRenMovFileW (przeniesienie) zwróciło %d',
      [Res]));
    ListDir(Root + '\WFXDIR', Entries);
    Check(HasEntry(Entries, 'RENAMED.DAT', Size, Attr) and (Size = 3000),
      'plik przeniesiony do podkatalogu');
    ListDir(Root, Entries);
    Check(not HasEntry(Entries, 'RENAMED.DAT', Size, Attr),
      'plik zniknął z katalogu głównego');

    { ATRYBUTY - atarowska blokada pliku. }
    Wide := WideString(Root + '\WFXDIR\RENAMED.DAT');
    Check(FsSetAttrW(PWideChar(Wide), FILE_ATTRIBUTE_READONLY),
      'FsSetAttrW ustawia blokadę pliku');
    ListDir(Root + '\WFXDIR', Entries);
    Found := HasEntry(Entries, 'RENAMED.DAT', Size, Attr);
    Check(Found and ((Attr and FILE_ATTRIBUTE_READONLY) <> 0),
      'blokada widoczna jako atrybut tylko do odczytu');
    Check(FsSetAttrW(PWideChar(Wide), 0), 'FsSetAttrW zdejmuje blokadę');

    { DATA PLIKU - SpartaDOS ją przechowuje, DOS 2.x nie. }
    Reference := EncodeDate(1987, 6, 15) + EncodeTime(21, 30, 0, 0);
    Stamp := DateTimeToWfxFileTime(Reference);
    Res := Ord(FsSetTimeW(PWideChar(Wide), nil, nil, @Stamp));
    if Pos('sparta', LowerCase(ImageName)) > 0 then
    begin
      Check(Res <> 0, 'FsSetTimeW ustawia datę w SpartaDOS');
      ListDir(Root + '\WFXDIR', Entries);
      Check(HasEntry(Entries, 'RENAMED.DAT', Size, Attr),
        'plik nadal widoczny po ustawieniu daty');
    end
    else
      Check(Res = 0,
        'FsSetTimeW zgłasza, że MyDOS nie przechowuje dat (poprawnie)');

    { WŁASNE KOLUMNY. }
    FillChar(FieldName, SizeOf(FieldName), 0);
    FillChar(FieldUnits, SizeOf(FieldUnits), 0);
    FieldType := FsContentGetSupportedField(0, @FieldName[0], @FieldUnits[0],
      SizeOf(FieldName));
    Check((FieldType = ft_numeric_32) and (FieldName[0] <> #0),
      'pierwsza kolumna: ' + string(PAnsiChar(@FieldName[0])));
    FillChar(FieldValue, SizeOf(FieldValue), 0);
    FieldType := FsContentGetValueW(PWideChar(Wide), 0, 0, @FieldValue,
      SizeOf(FieldValue), 0);
    Check((FieldType = ft_numeric_32) and (PInteger(@FieldValue)^ > 0),
      Format('kolumna "sektor startowy" = %d', [PInteger(@FieldValue)^]));

    FillChar(FieldValue, SizeOf(FieldValue), 0);
    FieldType := FsContentGetValueW(PWideChar(Wide), 2, 0, @FieldValue,
      SizeOf(FieldValue), 0);
    Check(FieldType = ft_stringw, 'kolumna "system plików" zwraca tekst: ' +
      string(WideString(PWideChar(@FieldValue))));

    { USUWANIE. }
    Check(FsDeleteFileW(PWideChar(Wide)), 'FsDeleteFileW usuwa plik');
    Wide := WideString(Root + '\WFXDIR');
    Check(FsRemoveDirW(PWideChar(Wide)), 'FsRemoveDirW usuwa pusty katalog');
    ListDir(Root, Entries);
    Check(not HasEntry(Entries, 'WFXDIR', Size, Attr),
      'katalog zniknął z obrazu');
  finally
    Entries.Free;
  end;
end;

var
  I: Integer;
  ConfigPath: string;
  Config: TStringList;

begin
  if ParamCount < 1 then
  begin
    WriteLn('Użycie: wfx-harness <obraz.atr> [...]');
    WriteLn;
    WriteLn('Obrazy są dopisywane do listy wskazanej przez ATRWFX_CONFIG.');
    Halt(2);
  end;

  { Wtyczka bierze listę obrazów z pliku konfiguracyjnego - test przygotowuje
    go sam, wskazując go zmienną środowiskową. }
  ConfigPath := GetEnvironmentVariable('ATRWFX_CONFIG');
  if ConfigPath = '' then
  begin
    WriteLn('Ustaw ATRWFX_CONFIG na ścieżkę pliku z listą obrazów.');
    Halt(2);
  end;

  Config := TStringList.Create;
  try
    for I := 1 to ParamCount do
      Config.Add(ExpandFileName(ParamStr(I)));
    Config.SaveToFile(ConfigPath);
  finally
    Config.Free;
  end;

  FsInitW(1, nil, nil, nil);
  WriteLn('Lista obrazów: ', ResolveConfigPath);

  for I := 1 to ParamCount do
    RunScenario(ExpandFileName(ParamStr(I)));

  WriteLn;
  WriteLn(Format('Sprawdzeń: %d, niepowodzeń: %d', [Checks, Failures]));
  if Failures > 0 then
    Halt(1);
end.
