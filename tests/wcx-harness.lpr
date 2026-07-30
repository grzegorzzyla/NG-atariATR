{
  wcx-harness - "udawany Total Commander" do testowania wtyczki WCX.

  Ładuje wtyczkę zbudowaną natywnie (bin/AtrWcx.dylib / .so) i wywołuje jej
  funkcje w tej samej kolejności, w jakiej robi to Total Commander: otwarcie
  archiwum, przejście po nagłówkach, rozpakowanie, spakowanie, usunięcie.

  Dzięki temu logika wtyczki jest sprawdzona na tej samej maszynie co rdzeń,
  mimo że sama wtyczka docelowo działa jako DLL na Windows. Testuje ABI wtyczki
  (kolejność wywołań, przekazywanie ścieżek, kody błędów), a nie sam format ATR
  - od tego są testy w run-tests.sh.

  Czego ten harness NIE sprawdza: flag zwracanych przez GetPackerCaps. Woła
  funkcje wtyczki wprost, więc nie zauważy, że menedżer plików w ogóle by ich
  nie zawołał. Tak przeszła regresja z wersji 1.1, w której brak PK_CAPS_NEW
  odebrał wtyczce możliwość dodawania plików - wyszło to dopiero w prawdziwym
  Total Commanderze.
}
program wcxharness;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}
{$APPTYPE CONSOLE}

uses
  SysUtils, Classes, WcxHead, AtrWcxImpl, Atari.FileSystem;

const
  { Nazwy, jakie realnie przychodzą z dysku hosta i nie są nazwami 8.3. }
  TrickyNames: array [0 .. 4] of string = (
    'my-file v2.txt',
    '2ndfile.dat',
    'bardzo dluga nazwa pliku.dokument',
    'plik.z.wieloma.kropkami.bin',
    'ŻÓŁW.TXT'
  );

var
  Failures: Integer = 0;
  Checks: Integer = 0;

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

{ Lista nazw w formacie Total Commandera: napisy rozdzielone #0, na końcu
  dodatkowe #0. }
function BuildList(const ANames: array of string): WideString;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(ANames) do
    Result := Result + WideString(ANames[I]) + #0;
  Result := Result + #0;
end;

{ Wypisuje zawartość archiwum tak, jak zrobiłby to panel Total Commandera. }
function ListArchive(const AFileName: string; AEntries: TStrings): Boolean;
var
  OpenData: tOpenArchiveDataW;
  Header: tHeaderDataExW;
  Handle: TArcHandle;
  ArcName: WideString;
  Res: Integer;
begin
  Result := False;
  AEntries.Clear;
  ArcName := WideString(AFileName);

  FillChar(OpenData, SizeOf(OpenData), 0);
  OpenData.ArcName := PWideChar(ArcName);
  OpenData.OpenMode := PK_OM_LIST;

  Handle := OpenArchiveW(OpenData);
  if Handle = 0 then
  begin
    WriteLn('  (OpenArchiveW nie powiodło się, kod ', OpenData.OpenResult, ')');
    Exit;
  end;

  try
    repeat
      Res := ReadHeaderExW(Handle, Header);
      if Res = E_END_ARCHIVE then
        Break;
      if Res <> 0 then
      begin
        WriteLn('  (ReadHeaderExW zwróciło ', Res, ')');
        Exit;
      end;
      AEntries.Add(Format('%s|%d|%d', [string(WideString(Header.FileName)),
        Header.UnpSize, Header.FileAttr]));
      { Total Commander po każdym nagłówku musi wywołać ProcessFile. }
      ProcessFileW(Handle, PK_SKIP, nil, nil);
    until False;
    Result := True;
  finally
    CloseArchive(Handle);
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
    for I := 0 to AEntries.Count - 1 do
    begin
      Parts.Delimiter := '|';
      Parts.StrictDelimiter := True;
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

{ Rozpakowanie jednego pliku - dokładnie jak TC: iterujemy nagłówki i dla
  szukanego wywołujemy PK_EXTRACT, dla pozostałych PK_SKIP. }
function ExtractOne(const AArchive, AEntryName, ADestFile: string): Integer;
var
  OpenData: tOpenArchiveDataW;
  Header: tHeaderDataExW;
  Handle: TArcHandle;
  ArcName, DestName: WideString;
  Res: Integer;
begin
  Result := -1;
  ArcName := WideString(AArchive);
  FillChar(OpenData, SizeOf(OpenData), 0);
  OpenData.ArcName := PWideChar(ArcName);
  OpenData.OpenMode := PK_OM_EXTRACT;

  Handle := OpenArchiveW(OpenData);
  if Handle = 0 then
    Exit(OpenData.OpenResult);

  try
    repeat
      Res := ReadHeaderExW(Handle, Header);
      if Res = E_END_ARCHIVE then
        Break;
      if Res <> 0 then
        Exit(Res);

      if SameText(string(WideString(Header.FileName)), AEntryName) then
      begin
        DestName := WideString(ADestFile);
        Result := ProcessFileW(Handle, PK_EXTRACT, nil, PWideChar(DestName));
        Exit;
      end;
      ProcessFileW(Handle, PK_SKIP, nil, nil);
    until False;
  finally
    CloseArchive(Handle);
  end;
end;

{ Ile wpisów doszło poza tymi, które są na obrazie testowym od początku oraz
  poza plikiem NEWFILE.DAT z poprzedniego kroku. Nazwy po konwersji na 8.3 nie
  są z góry znane, więc liczymy różnicę względem znanego zestawu. }
function CountAddedEntries(AEntries: TStrings): Integer;
const
  Baseline: array [0 .. 7] of string = ('DOS.SYS', 'DUP.SYS', 'X32G.DOS',
    'README.TXT', 'TESTDIR', 'TESTDIR\INSIDE.TXT', 'NEWFILE.DAT',
    'TESTDIR\NEWFILE.DAT');
var
  I, J: Integer;
  Name: string;
  Known: Boolean;
  Parts: TStringList;
begin
  Result := 0;
  Parts := TStringList.Create;
  try
    Parts.Delimiter := '|';
    Parts.StrictDelimiter := True;
    for I := 0 to AEntries.Count - 1 do
    begin
      Parts.DelimitedText := AEntries[I];
      if Parts.Count <> 3 then
        Continue;
      Name := Parts[0];
      Known := False;
      for J := Low(Baseline) to High(Baseline) do
        if SameText(Name, Baseline[J]) then
        begin
          Known := True;
          Break;
        end;
      if not Known then
        Inc(Result);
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

function SameBytes(const A, B: TBytes): Boolean;
var
  I: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then
    Exit;
  for I := 0 to High(A) do
    if A[I] <> B[I] then
      Exit(False);
end;

{ Obrazy bez systemu plików wtyczka też otwiera, ale pokazuje w nich jeden
  wirtualny plik z opisem. Rozpoznajemy taki przypadek po nazwie wpisu. }
function IsRawImage(AEntries: TStrings): Boolean;
var
  Size: Int64;
  Attr: Integer;
begin
  Result := (AEntries.Count = 1) and HasEntry(AEntries, 'INFO-DYSK.TXT', Size, Attr);
end;

procedure RunRawScenario(const AImage: string);
var
  Entries: TStringList;
  TempDir, Extracted: string;
  Size: Int64;
  Attr, Res: Integer;
  Found: Boolean;
  Text: string;
  ArcName, SrcPath, ListText: WideString;
begin
  WriteLn;
  WriteLn('== Obraz bez systemu plików (', ExtractFileName(AImage), ')');

  TempDir := IncludeTrailingPathDelimiter(GetTempDir) + 'wcxraw';
  ForceDirectories(TempDir);

  Entries := TStringList.Create;
  try
    Check(CanYouHandleThisFileW(PWideChar(WideString(AImage))),
      'CanYouHandleThisFileW przyjmuje obraz nieplikowy');
    Check(ListArchive(AImage, Entries), 'archiwum daje się otworzyć');

    { HasEntry musi się wykonać przed zbudowaniem komunikatu - kolejność
      wyliczania argumentów nie jest w Pascalu określona, więc Format czytałby
      Size jeszcze niezainicjowane. }
    Found := HasEntry(Entries, 'INFO-DYSK.TXT', Size, Attr);
    Check(Found and (Size > 0),
      Format('widoczny wirtualny plik z opisem (%d B)', [Size]));
    Check(Found and ((Attr and FILE_ATTRIBUTE_READONLY) <> 0),
      'wirtualny plik jest tylko do odczytu');

    Extracted := IncludeTrailingPathDelimiter(TempDir) + 'info.txt';
    if FileExists(Extracted) then
      SysUtils.DeleteFile(Extracted);
    Res := ExtractOne(AImage, 'INFO-DYSK.TXT', Extracted);
    Check((Res = 0) and FileExists(Extracted), 'opis daje się wypakować');
    if FileExists(Extracted) then
    begin
      Text := StringOf(ReadWholeFile(Extracted));
      Check(Pos('OBRAZ BEZ SYSTEMU PLIKÓW', Text) > 0,
        'opis zawiera wyjaśnienie, dlaczego nie ma listy plików');
      Check(Pos('PARAMETRY DYSKU', Text) > 0, 'opis zawiera parametry dysku');
    end;

    { Zapis na takim obrazie musi być odmówiony - nie ma katalogu ani mapy
      wolnych sektorów, więc każdy zapis nadpisałby dane loadera. }
    ArcName := WideString(AImage);
    SrcPath := WideString(IncludeTrailingPathDelimiter(TempDir));
    ListText := BuildList(['info.txt']);
    Res := PackFilesW(PWideChar(ArcName), nil, PWideChar(SrcPath),
      PWideChar(ListText), 0);
    Check(Res = E_NOT_SUPPORTED,
      Format('dodawanie plików odmówione (kod %d)', [Res]));

    ListText := BuildList(['INFO-DYSK.TXT']);
    Res := DeleteFilesW(PWideChar(ArcName), PWideChar(ListText));
    Check(Res = E_NOT_SUPPORTED, Format('usuwanie odmówione (kod %d)', [Res]));
  finally
    Entries.Free;
  end;
end;

procedure RunScenario(const ATemplate, ALabel: string);
var
  Work, TempDir, Extracted, SourceFile: string;
  Entries: TStringList;
  Size: Int64;
  Attr, Res: Integer;
  Data, Expected: TBytes;
  ArcName, SubPath, SrcPath, ListText: WideString;
  EmptyDirName: string;
begin
  WriteLn;
  WriteLn('== ', ALabel, ' (', ExtractFileName(ATemplate), ')');

  TempDir := IncludeTrailingPathDelimiter(GetTempDir) + 'wcxtest';
  ForceDirectories(TempDir);
  Work := IncludeTrailingPathDelimiter(TempDir) + 'work.atr';
  if FileExists(Work) then
    SysUtils.DeleteFile(Work);

  { Kopia robocza - testy modyfikują obraz. }
  with TFileStream.Create(Work, fmCreate) do
  try
    CopyFrom(TFileStream.Create(ATemplate, fmOpenRead or fmShareDenyWrite), 0);
  finally
    Free;
  end;

  Entries := TStringList.Create;
  try
    Check(CanYouHandleThisFileW(PWideChar(WideString(Work))),
      'CanYouHandleThisFileW rozpoznaje obraz');

    Check(ListArchive(Work, Entries), 'przejście po nagłówkach archiwum');
    Check(Entries.Count > 0, Format('wpisów w archiwum: %d', [Entries.Count]));

    Check(HasEntry(Entries, 'README.TXT', Size, Attr),
      'panel widzi README.TXT');
    Check(HasEntry(Entries, 'TESTDIR', Size, Attr) and
      ((Attr and FILE_ATTRIBUTE_DIRECTORY) <> 0),
      'TESTDIR ma atrybut katalogu');
    Check(HasEntry(Entries, 'TESTDIR\INSIDE.TXT', Size, Attr),
      'plik w podkatalogu widoczny jako TESTDIR\INSIDE.TXT');

    { Rozpakowanie pliku z podkatalogu. }
    Extracted := IncludeTrailingPathDelimiter(TempDir) + 'inside.out';
    if FileExists(Extracted) then
      SysUtils.DeleteFile(Extracted);
    Res := ExtractOne(Work, 'TESTDIR\INSIDE.TXT', Extracted);
    Check(Res = 0, Format('ProcessFileW(PK_EXTRACT) zwróciło %d', [Res]));
    Check(FileExists(Extracted), 'plik wypakowany na dysk');
    if FileExists(Extracted) then
    begin
      Data := ReadWholeFile(Extracted);
      Check(Length(Data) > 0, Format('rozmiar wypakowanego pliku: %d B',
        [Length(Data)]));
    end;

    { Spakowanie nowego pliku do archiwum (F5 w Total Commanderze). }
    SourceFile := IncludeTrailingPathDelimiter(TempDir) + 'NEWFILE.DAT';
    Expected := nil;
    SetLength(Expected, 5000);
    for Res := 0 to High(Expected) do
      Expected[Res] := Byte(Res and $FF);
    with TFileStream.Create(SourceFile, fmCreate) do
    try
      WriteBuffer(Expected[0], Length(Expected));
    finally
      Free;
    end;

    ArcName := WideString(Work);
    SubPath := '';
    SrcPath := WideString(IncludeTrailingPathDelimiter(TempDir));
    ListText := BuildList(['NEWFILE.DAT']);
    Res := PackFilesW(PWideChar(ArcName), PWideChar(SubPath),
      PWideChar(SrcPath), PWideChar(ListText), 0);
    Check(Res = 0, Format('PackFilesW zwróciło %d', [Res]));

    ListArchive(Work, Entries);
    Check(HasEntry(Entries, 'NEWFILE.DAT', Size, Attr) and (Size = 5000),
      'dodany plik widoczny z poprawnym rozmiarem');

    Extracted := IncludeTrailingPathDelimiter(TempDir) + 'newfile.out';
    if FileExists(Extracted) then
      SysUtils.DeleteFile(Extracted);
    Res := ExtractOne(Work, 'NEWFILE.DAT', Extracted);
    Check((Res = 0) and FileExists(Extracted) and
      SameBytes(ReadWholeFile(Extracted), Expected),
      'dodany plik wraca bajtowo identyczny');

    { Pakowanie do podkatalogu. }
    SubPath := 'TESTDIR';
    ListText := BuildList(['NEWFILE.DAT']);
    Res := PackFilesW(PWideChar(ArcName), PWideChar(SubPath),
      PWideChar(SrcPath), PWideChar(ListText), 0);
    Check(Res = 0, Format('PackFilesW do podkatalogu zwróciło %d', [Res]));
    ListArchive(Work, Entries);
    Check(HasEntry(Entries, 'TESTDIR\NEWFILE.DAT', Size, Attr),
      'plik trafił do TESTDIR');

    { Nazwy "hostowe": z myślnikiem, spacją, cyfrą na początku, wielokropkiem
      i za długie. Total Commander podaje je tak, jak leżą na dysku - wtyczka
      musi je sama przerobić na 8.3, a nie odbijać błędem. }
    SubPath := '';
    for Res := 0 to High(TrickyNames) do
    begin
      SourceFile := IncludeTrailingPathDelimiter(TempDir) + TrickyNames[Res];
      with TFileStream.Create(SourceFile, fmCreate) do
      try
        WriteBuffer(Expected[0], 100);
      finally
        Free;
      end;
    end;
    ListText := BuildList(TrickyNames);
    Res := PackFilesW(PWideChar(ArcName), PWideChar(SubPath),
      PWideChar(SrcPath), PWideChar(ListText), 0);
    Check(Res = 0, Format('PackFilesW z trudnymi nazwami zwróciło %d', [Res]));

    ListArchive(Work, Entries);
    Res := CountAddedEntries(Entries);
    Check(Res >= Length(TrickyNames),
      Format('wszystkie trudne nazwy trafiły na obraz (%d z %d)',
      [Res, Length(TrickyNames)]));

    { Kopiowanie katalogu z dysku: menedżer plików podaje ścieżki względne,
      a nie same nazwy. Struktura musi się odtworzyć na obrazie, a nie spłaszczyć
      do katalogu głównego - to był realny błąd, zgłoszony z Total Commandera. }
    ForceDirectories(IncludeTrailingPathDelimiter(TempDir) + 'Moje Gry' +
      PathDelim + 'Level 1');
    ForceDirectories(IncludeTrailingPathDelimiter(TempDir) + 'Pusty Katalog');
    with TFileStream.Create(IncludeTrailingPathDelimiter(TempDir) + 'Moje Gry' +
      PathDelim + 'start.xex', fmCreate) do
    try
      WriteBuffer(Expected[0], 10);
    finally
      Free;
    end;
    with TFileStream.Create(IncludeTrailingPathDelimiter(TempDir) + 'Moje Gry' +
      PathDelim + 'Level 1' + PathDelim + 'dane.dat', fmCreate) do
    try
      WriteBuffer(Expected[0], 20);
    finally
      Free;
    end;

    ListText := BuildList(['Moje Gry' + PathDelim,
      'Moje Gry' + PathDelim + 'start.xex',
      'Moje Gry' + PathDelim + 'Level 1' + PathDelim + 'dane.dat',
      'Pusty Katalog' + PathDelim]);
    Res := PackFilesW(PWideChar(ArcName), nil, PWideChar(SrcPath),
      PWideChar(ListText), 0);
    Check(Res = 0, Format('PackFilesW z drzewem katalogów zwróciło %d', [Res]));

    ListArchive(Work, Entries);
    Check(HasEntry(Entries, 'MOJEGRY', Size, Attr) and
      ((Attr and FILE_ATTRIBUTE_DIRECTORY) <> 0),
      'katalog z dysku odtworzony jako MOJEGRY');
    Check(HasEntry(Entries, 'MOJEGRY\START.XEX', Size, Attr),
      'plik trafił do odtworzonego katalogu, nie do korzenia');
    Check(HasEntry(Entries, 'MOJEGRY\LEVEL1', Size, Attr),
      'zagnieżdżony katalog odtworzony');
    Check(HasEntry(Entries, 'MOJEGRY\LEVEL1\DANE.DAT', Size, Attr),
      'plik w zagnieżdżonym katalogu');
    { Nazwa katalogu też przechodzi przez skracanie: "Pusty Katalog" nie mieści
      się w ośmiu znakach i nie ma końcówki cyfrowej, więc dostaje indeks ze
      skrótu. Wyliczamy go tą samą regułą, bo sprawdzamy istnienie pustego
      katalogu, a nie konkretną wartość skrótu. }
    EmptyDirName := MakeAtariName('Pusty Katalog');
    Check(HasEntry(Entries, EmptyDirName, Size, Attr) and
      ((Attr and FILE_ATTRIBUTE_DIRECTORY) <> 0),
      'pusty katalog też powstał jako ' + EmptyDirName);

    { Usuwanie katalogu z zawartością. Menedżer plików zgłasza to jako
      "KATALOG\*.*" i oczekuje, że wtyczka poradzi sobie z tym, co w środku -
      samo RemoveDirectory wymaga pustego katalogu, więc trzeba rekurencji.
      Bez tego Total Commander pokazywał "CRC error". }
    ListText := BuildList(['MOJEGRY\*.*']);
    Res := DeleteFilesW(PWideChar(ArcName), PWideChar(ListText));
    Check(Res = 0, Format('DeleteFilesW na katalogu z plikami zwróciło %d', [Res]));

    ListArchive(Work, Entries);
    Check(not HasEntry(Entries, 'MOJEGRY', Size, Attr),
      'katalog zniknął razem z zawartością');
    Check(not HasEntry(Entries, 'MOJEGRY\LEVEL1\DANE.DAT', Size, Attr),
      'plik z zagnieżdżonego katalogu też zniknął');
    Check(not HasEntry(Entries, 'MOJEGRY\LEVEL1', Size, Attr),
      'zagnieżdżony katalog też zniknął');

    { Usuwanie (F8). }
    ListText := BuildList(['NEWFILE.DAT']);
    Res := DeleteFilesW(PWideChar(ArcName), PWideChar(ListText));
    Check(Res = 0, Format('DeleteFilesW zwróciło %d', [Res]));
    ListArchive(Work, Entries);
    Check(not HasEntry(Entries, 'NEWFILE.DAT', Size, Attr),
      'usunięty plik zniknął z listy');
    Check(HasEntry(Entries, 'TESTDIR\NEWFILE.DAT', Size, Attr),
      'plik o tej samej nazwie w podkatalogu został nietknięty');
  finally
    Entries.Free;
  end;
end;

var
  I: Integer;
  Images: array of string;
  Probe: TStringList;

begin
  WriteLn('GetPackerCaps = ', GetPackerCaps);

  SetLength(Images, 0);
  for I := 1 to ParamCount do
  begin
    SetLength(Images, Length(Images) + 1);
    Images[High(Images)] := ParamStr(I);
  end;

  if Length(Images) = 0 then
  begin
    WriteLn('Użycie: wcx-harness <obraz.atr> [...]');
    Halt(2);
  end;

  for I := 0 to High(Images) do
  begin
    Probe := TStringList.Create;
    try
      ListArchive(Images[I], Probe);
      if IsRawImage(Probe) then
        RunRawScenario(Images[I])
      else
        RunScenario(Images[I], 'Scenariusz Total Commandera');
    finally
      Probe.Free;
    end;
  end;

  WriteLn;
  WriteLn(Format('Sprawdzeń: %d, niepowodzeń: %d', [Checks, Failures]));
  if Failures > 0 then
    Halt(1);
end.
