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

{ Lokalna kopia pliku - żeby nie poszerzać publicznego API wtyczki na potrzeby
  testu. }
procedure CopyImageFile(const ASource, ATarget: string);
var
  Src, Dst: TFileStream;
begin
  Src := TFileStream.Create(ASource, fmOpenRead or fmShareDenyWrite);
  try
    Dst := TFileStream.Create(ATarget, fmCreate);
    try
      Dst.CopyFrom(Src, Src.Size);
    finally
      Dst.Free;
    end;
  finally
    Src.Free;
  end;
end;

{ Rejestrowanie obrazów przez skopiowanie ich na korzeń wtyczki, oraz - co
  ważniejsze - granice wypisywania z listy. Wpis katalogowy pokazuje wiele
  obrazów naraz, więc F8 na jednym z nich nie może go ruszyć. }
procedure TestImageRegistration(const AImage: string);
var
  ConfigPath, DirEntry, Copy1, Copy2, NotImage: string;
  Config: TStringList;
  Entries: TStringList;
  Res: Integer;
  Size: Int64;
  Attr: Integer;

  function ConfigLines: TStringList;
  begin
    Result := TStringList.Create;
    if FileExists(ConfigPath) then
      Result.LoadFromFile(ConfigPath);
  end;

  function CountRealEntries: Integer;
  var
    L: TStringList;
    I: Integer;
    Line: string;
  begin
    Result := 0;
    L := ConfigLines;
    try
      for I := 0 to L.Count - 1 do
      begin
        Line := Trim(L[I]);
        if (Line <> '') and (Line[1] <> '#') then
          Inc(Result);
      end;
    finally
      L.Free;
    end;
  end;

  function ConfigHasLine(const AWanted: string): Boolean;
  var
    L: TStringList;
    I: Integer;
  begin
    Result := False;
    L := ConfigLines;
    try
      for I := 0 to L.Count - 1 do
        if SameText(Trim(L[I]), AWanted) then
          Exit(True);
    finally
      L.Free;
    end;
  end;

  procedure ResetConfig(const AContent: string);
  begin
    Config := TStringList.Create;
    try
      Config.Add('# lista na potrzeby testu');
      if AContent <> '' then
        Config.Add(AContent);
      Config.SaveToFile(ConfigPath);
    finally
      Config.Free;
    end;
  end;

begin
  WriteLn;
  WriteLn('== Rejestrowanie obrazów na liście: ', ExtractFileName(AImage));
  ConfigPath := ResolveConfigPath;

  { --- Kopiowanie obrazu na korzeń dopisuje ścieżkę --- }
  ResetConfig('');
  Res := FsPutFileW(PWideChar(WideString(AImage)),
    PWideChar(WideString('\' + ExtractFileName(AImage))), 0);
  Check(Res = FS_FILE_OK, Format('kopia obrazu na korzeń zwraca OK (%d)', [Res]));
  Check(ConfigHasLine(AImage), 'ścieżka obrazu trafiła do listy');
  Check(FileExists(AImage), 'plik źródłowy został na swoim miejscu');

  Entries := TStringList.Create;
  try
    Check(ListDir('\', Entries), 'korzeń daje się wylistować po dopisaniu');
    Check(HasEntry(Entries, ExtractFileName(AImage), Size, Attr),
      'dopisany obraz widać w korzeniu');
  finally
    Entries.Free;
  end;

  { --- Powtórka nie dubluje wpisu --- }
  Res := FsPutFileW(PWideChar(WideString(AImage)),
    PWideChar(WideString('\' + ExtractFileName(AImage))), 0);
  Check(Res = FS_FILE_OK, 'powtórne dopisanie tego samego obrazu zwraca OK');
  Check(CountRealEntries = 1, Format('lista ma nadal 1 wpis (%d)',
    [CountRealEntries]));

  { --- Co nie jest obrazem, na listę nie wchodzi --- }
  NotImage := ChangeFileExt(ConfigPath, '.nieobraz.txt');
  Config := TStringList.Create;
  try
    Config.Add('to nie jest obraz dyskietki');
    Config.SaveToFile(NotImage);
  finally
    Config.Free;
  end;
  Res := FsPutFileW(PWideChar(WideString(NotImage)),
    PWideChar(WideString('\' + ExtractFileName(NotImage))), 0);
  Check(Res = FS_FILE_NOTSUPPORTED,
    Format('plik nie-obraz odrzucony (%d)', [Res]));
  Check(CountRealEntries = 1, 'lista bez zmian po odrzuceniu');

  { --- Przenoszenie odmawia, bo nic nie kopiujemy: plik musi przeżyć --- }
  Res := FsPutFileW(PWideChar(WideString(AImage)),
    PWideChar(WideString('\' + ExtractFileName(AImage))), FS_COPYFLAGS_MOVE);
  Check(Res = FS_FILE_NOTSUPPORTED,
    Format('przeniesienie obrazu na listę odmówione (%d)', [Res]));
  Check(FileExists(AImage), 'obraz NIE został usunięty przy odmowie przeniesienia');

  { --- F8 na obrazie w korzeniu musi ODMAWIAĆ ---
    Nie dlatego, że wypisanie z listy byłoby złe samo w sobie, ale dlatego, że
    menedżer plików przed usunięciem katalogu kasuje jego zawartość: ten gest
    wyczyściłby dyskietkę. Odmowa to jedyne bezpieczne zachowanie. }
  Check(not FsRemoveDirW(PWideChar(WideString('\' + ExtractFileName(AImage)))),
    'F8 na obrazie w korzeniu odmawia (chroni zawartość dyskietki)');
  Check(ConfigHasLine(AImage), 'wpis w liście nietknięty po odmowie');
  Check(FileExists(AImage), 'plik .atr na dysku nietknięty');

  { --- Sedno: obraz pokazywany przez wpis katalogowy --- }
  DirEntry := IncludeTrailingPathDelimiter(ExtractFilePath(ConfigPath)) +
    'katalog-testowy';
  ForceDirectories(DirEntry);
  Copy1 := IncludeTrailingPathDelimiter(DirEntry) + 'pierwszy.atr';
  Copy2 := IncludeTrailingPathDelimiter(DirEntry) + 'drugi.atr';
  CopyImageFile(AImage, Copy1);
  CopyImageFile(AImage, Copy2);
  ResetConfig(DirEntry);

  Entries := TStringList.Create;
  try
    Check(ListDir('\', Entries), 'korzeń z wpisu katalogowego daje się wylistować');
    Check(HasEntry(Entries, 'pierwszy.atr', Size, Attr) and
      HasEntry(Entries, 'drugi.atr', Size, Attr),
      'oba obrazy z katalogu widać w korzeniu');
  finally
    Entries.Free;
  end;

  { Obraz bez własnego wpisu: tu odmowa jest na miejscu, bo nic się nie zmieni.
    Dotyczy to także kasowań w środku - użytkownik ma prawo zobaczyć, że
    operacja się nie udała. }
  FsStatusInfoW(PWideChar(WideString('\')), FS_STATUS_START,
    FS_STATUS_OP_DELETE);
  Check(not FsDeleteFileW(PWideChar(WideString('\pierwszy.atr\DOS.SYS'))),
    'kasowanie w obrazie bez własnego wpisu ODMAWIA (nic się nie zmieni)');
  Check(not FsRemoveDirW(PWideChar(WideString('\pierwszy.atr'))),
    'F8 na obrazie z wpisu katalogowego też odmawia');
  FsStatusInfoW(PWideChar(WideString('\')), FS_STATUS_END, FS_STATUS_OP_DELETE);
  Check(ConfigHasLine(DirEntry),
    'wpis katalogowy nadal w liście - cała ścieżka ocalała');
  Check(CountRealEntries = 1, 'lista ma nadal dokładnie 1 wpis');
  Check(FileExists(Copy1) and FileExists(Copy2),
    'oba pliki .atr na dysku nietknięte');

  Entries := TStringList.Create;
  try
    Check(ListDir('\', Entries), 'korzeń nadal działa po odmowie');
    Check(HasEntry(Entries, 'pierwszy.atr', Size, Attr) and
      HasEntry(Entries, 'drugi.atr', Size, Attr),
      'oba obrazy nadal widoczne po odmowie');
  finally
    Entries.Free;
  end;

  DeleteFile(Copy1);
  DeleteFile(Copy2);
  RemoveDir(DirEntry);
  DeleteFile(NotImage);
end;


{ Symulacja tego, co robi menedżer plików przy F8 na obrazie w korzeniu:
  zgłasza początek usuwania, listuje "katalog", kasuje jego zawartość plik po
  pliku, na koniec woła FsRemoveDir. Wcześniejszy harness wołał funkcje wprost
  i tej sekwencji nie odtwarzał - dlatego nie wyłapał, że taki gest czyści
  dyskietkę do zera. }
procedure TestManagerRecursion(const AImage: string);
var
  Before, After: TStringList;
  I, Confirmed: Integer;
  HasSubdir: Boolean;
  Name, Path: string;
  Removed: Boolean;

  procedure SetConfigTo(const AEntry: string);
  var
    L: TStringList;
  begin
    L := TStringList.Create;
    try
      L.Add('# lista na potrzeby testu');
      L.Add(AEntry);
      L.SaveToFile(ResolveConfigPath);
    finally
      L.Free;
    end;
  end;

  function ConfigHasImage: Boolean;
  var
    L: TStringList;
    J: Integer;
  begin
    Result := False;
    L := TStringList.Create;
    try
      L.LoadFromFile(ResolveConfigPath);
      for J := 0 to L.Count - 1 do
        if SameText(Trim(L[J]), AImage) then
          Exit(True);
    finally
      L.Free;
    end;
  end;

begin
  WriteLn;
  WriteLn('== Rekurencja menedżera na obrazie w korzeniu: ',
    ExtractFileName(AImage));
  Name := ExtractFileName(AImage);
  SetConfigTo(AImage);

  Before := TStringList.Create;
  After := TStringList.Create;
  try
    Check(ListDir('\' + Name, Before), 'wnętrze obrazu daje się wylistować');
    Check(Before.Count > 0, Format('obraz ma zawartość do ochrony (%d pozycji)',
      [Before.Count]));
    HasSubdir := False;
    for I := 0 to Before.Count - 1 do
      if Pos('TESTDIR|', Before[I]) = 1 then
        HasSubdir := True;

    { Menedżer zgłasza: usuwam, operacja zaczyna się w korzeniu wtyczki. }
    FsStatusInfoW(PWideChar(WideString('\')), FS_STATUS_START,
      FS_STATUS_OP_DELETE);

    { Kasowania mają być POTWIERDZONE, choć nic nie ruszają: obraz ma własny
      wpis, więc zaraz zniknie z panelu. Odmowa dawała okno błędu na każdy plik
      osobno - użytkownik zgłosił to z DC jako "klikanie pomiń wszystkie". }
    Confirmed := 0;
    for I := 0 to Before.Count - 1 do
    begin
      Path := '\' + Name + '\' + Copy(Before[I], 1, Pos('|', Before[I]) - 1);
      if FsDeleteFileW(PWideChar(WideString(Path))) then
        Inc(Confirmed);
    end;
    Check(Confirmed = Before.Count,
      Format('kasowania potwierdzone bez ruszania plików (%d z %d)',
        [Confirmed, Before.Count]));

    { Menedżer schodzi też w podkatalogi - one nie mogą sypać okienkami. }
    Check(FsRemoveDirW(PWideChar(WideString('\' + Name + '\TESTDIR'))) or
      not HasSubdir, 'podkatalog w obrazie też pominięty bez błędu');

    Removed := FsRemoveDirW(PWideChar(WideString('\' + Name)));
    Check(Removed, 'FsRemoveDir wypisuje obraz z listy');
    Check(not ConfigHasImage, 'wpis zniknął z listy');

    FsStatusInfoW(PWideChar(WideString('\')), FS_STATUS_END,
      FS_STATUS_OP_DELETE);

    { Sedno: zawartość dyskietki musi być nietknięta. }
    Check(FileExists(AImage), 'plik .atr na dysku istnieje');
    SetConfigTo(AImage);
    Check(ListDir('\' + Name, After), 'obraz nadal daje się wylistować');
    Check(After.Count = Before.Count,
      Format('zawartość obrazu NIETKNIĘTA (%d pozycji, było %d)',
        [After.Count, Before.Count]));
  finally
    Before.Free;
    After.Free;
  end;
end;

{ Kontrola, czy tarcza nie jest za szeroka: usuwanie rozpoczęte WEWNĄTRZ obrazu
  musi działać dalej - to zachowanie użytkownik potwierdził w DC. }
procedure TestDeleteInsideImage(const AImage: string);
var
  Name: string;
  Entries: TStringList;
  Size: Int64;
  Attr: Integer;
  L: TStringList;
begin
  WriteLn;
  WriteLn('== Usuwanie rozpoczęte wewnątrz obrazu: ', ExtractFileName(AImage));
  Name := ExtractFileName(AImage);
  L := TStringList.Create;
  try
    L.Add(AImage);
    L.SaveToFile(ResolveConfigPath);
  finally
    L.Free;
  end;

  { Plik do usunięcia zakładamy tak, jak robi to panel. }
  Check(FsPutFileW(PWideChar(WideString(ParamStr(0))),
    PWideChar(WideString('\' + Name + '\DOKASA.TXT')), 0) = FS_FILE_OK,
    'plik testowy wgrany do obrazu');

  { Menedżer zgłasza usuwanie rozpoczęte w obrazie - tarcza nie może zadziałać. }
  FsStatusInfoW(PWideChar(WideString('\' + Name)), FS_STATUS_START,
    FS_STATUS_OP_DELETE);
  Check(FsDeleteFileW(PWideChar(WideString('\' + Name + '\DOKASA.TXT'))),
    'usunięcie pliku wybranego przez użytkownika DZIAŁA');
  FsStatusInfoW(PWideChar(WideString('\' + Name)), FS_STATUS_END,
    FS_STATUS_OP_DELETE);

  Entries := TStringList.Create;
  try
    Check(ListDir('\' + Name, Entries), 'obraz daje się wylistować po usunięciu');
    Check(not HasEntry(Entries, 'DOKASA.TXT', Size, Attr),
      'usuniętego pliku już nie ma');
  finally
    Entries.Free;
  end;

  { Bez żadnego sygnału FsStatusInfo obraz w korzeniu musi odmówić - to jedyny
    bezpieczny domyślny stan dla menedżera, który kontekstu nie zgłasza. }
  Check(not FsRemoveDirW(PWideChar(WideString('\' + Name))),
    'bez sygnału FsStatusInfo wypisanie z listy odmawia');
end;

{ Kopiowanie serii plików - sedno zgłoszenia z Double Commandera. Nazwy typu
  zmienne_01.wav skracały się wszystkie do ZMIENNE0.WAV, więc menedżer pytał
  o nadpisanie przy każdym kolejnym pliku. Osiemnaście plików, a nie pięć, żeby
  przekroczyć granicę szesnastu wariantów indeksu. }
procedure TestNameSeries(const AImage: string);
var
  Name, Dir, HostFile, Target: string;
  I, Ok, Exists: Integer;
  Res: Integer;
  Entries: TStringList;
  Size: Int64;
  Attr: Integer;
  L: TStringList;
  Distinct: TStringList;

  function HostPath(const AFileName: string): string;
  begin
    Result := IncludeTrailingPathDelimiter(Dir) + AFileName;
  end;

  procedure MakeHostFile(const AFileName: string);
  var
    F: TStringList;
  begin
    F := TStringList.Create;
    try
      F.Add('dane ' + AFileName);
      F.SaveToFile(HostPath(AFileName));
    finally
      F.Free;
    end;
  end;

begin
  WriteLn;
  WriteLn('== Kopiowanie serii plików: ', ExtractFileName(AImage));
  Name := ExtractFileName(AImage);
  Dir := IncludeTrailingPathDelimiter(ExtractFilePath(ResolveConfigPath)) +
    'seria';
  ForceDirectories(Dir);

  L := TStringList.Create;
  try
    L.Add(AImage);
    L.SaveToFile(ResolveConfigPath);
  finally
    L.Free;
  end;

  { Menedżer woła FsPutFile raz na plik - dokładnie tak jak przy F5 na panelu. }
  Ok := 0;
  Exists := 0;
  for I := 1 to 18 do
  begin
    HostFile := Format('zmienne_%.2d.wav', [I]);
    MakeHostFile(HostFile);
    Res := FsPutFileW(PWideChar(WideString(HostPath(HostFile))),
      PWideChar(WideString('\' + Name + '\' + HostFile)), 0);
    if Res = FS_FILE_OK then
      Inc(Ok)
    else if Res = FS_FILE_EXISTS then
      Inc(Exists);
  end;
  Check(Ok = 18, Format('wszystkie 18 plików serii wgrane (%d)', [Ok]));
  Check(Exists = 0,
    Format('ANI JEDNEGO pytania o nadpisanie (%d)', [Exists]));

  Entries := TStringList.Create;
  Distinct := TStringList.Create;
  try
    Distinct.Sorted := True;
    Distinct.Duplicates := dupIgnore;
    Check(ListDir('\' + Name, Entries), 'obraz daje się wylistować');
    for I := 0 to Entries.Count - 1 do
      Distinct.Add(Copy(Entries[I], 1, Pos('|', Entries[I]) - 1));
    Check(Distinct.Count >= 18,
      Format('w obrazie jest 18 różnych nazw (%d)', [Distinct.Count]));

    { Numeracja ma się zgadzać ze źródłem - to jest cała wartość tej zmiany. }
    Check(HasEntry(Entries, 'ZMIENN01.WAV', Size, Attr) and
      HasEntry(Entries, 'ZMIENN02.WAV', Size, Attr) and
      HasEntry(Entries, 'ZMIENN18.WAV', Size, Attr),
      'numery zgodne ze źródłem: ZMIENN01, ZMIENN02, ZMIENN18');
  finally
    Distinct.Free;
    Entries.Free;
  end;

  { Powtórne skopiowanie tego samego pliku musi trafić w ten sam plik w obrazie,
    czyli spytać o nadpisanie - a nie zrobić kolejnej kopii pod nowym numerem. }
  Res := FsPutFileW(PWideChar(WideString(HostPath('zmienne_01.wav'))),
    PWideChar(WideString('\' + Name + '\zmienne_01.wav')), 0);
  Check(Res = FS_FILE_EXISTS,
    Format('powtórka tego samego pliku pyta o nadpisanie (%d)', [Res]));

  { Nadpisanie po zgodzie użytkownika działa. }
  Res := FsPutFileW(PWideChar(WideString(HostPath('zmienne_01.wav'))),
    PWideChar(WideString('\' + Name + '\zmienne_01.wav')),
    FS_COPYFLAGS_OVERWRITE);
  Check(Res = FS_FILE_OK, Format('nadpisanie po zgodzie działa (%d)', [Res]));

  { Para .wav/.tap o tej samej bazie ma dostać ten sam indeks - inaczej pliki,
    które na dysku idą w parach, rozjechałyby się w obrazie. }
  MakeHostFile('zmienne_07.tap');
  Res := FsPutFileW(PWideChar(WideString(HostPath('zmienne_07.tap'))),
    PWideChar(WideString('\' + Name + '\zmienne_07.tap')), 0);
  Check(Res = FS_FILE_OK, 'plik .tap z pary wgrany');
  Entries := TStringList.Create;
  try
    ListDir('\' + Name, Entries);
    Check(HasEntry(Entries, 'ZMIENN07.TAP', Size, Attr),
      'para trzyma się razem: ZMIENN07.WAV i ZMIENN07.TAP');
  finally
    Entries.Free;
  end;

  { Nazwy różniące się dopiero za ósmym znakiem, bez cyfr: indeksu nie da się
    wziąć z nazwy, więc bierzemy go ze skrótu. Muszą wyjść różne pliki i - co
    ważniejsze - to samo przypisanie za każdym razem. }
  MakeHostFile('bardzo dluga nazwa pliku.dokument');
  MakeHostFile('bardzo dluga nazwa pliku bo czemu nie.dokument');
  Check(FsPutFileW(PWideChar(WideString(
      HostPath('bardzo dluga nazwa pliku.dokument'))),
    PWideChar(WideString('\' + Name +
      '\bardzo dluga nazwa pliku.dokument')), 0) = FS_FILE_OK,
    'pierwsza długa nazwa bez cyfr wgrana');
  Check(FsPutFileW(PWideChar(WideString(
      HostPath('bardzo dluga nazwa pliku bo czemu nie.dokument'))),
    PWideChar(WideString('\' + Name +
      '\bardzo dluga nazwa pliku bo czemu nie.dokument')), 0) = FS_FILE_OK,
    'druga długa nazwa bez cyfr wgrana BEZ pytania (inny indeks)');

  { Determinizm: ta druga nazwa skopiowana ponownie musi trafić w siebie. }
  Res := FsPutFileW(PWideChar(WideString(
      HostPath('bardzo dluga nazwa pliku bo czemu nie.dokument'))),
    PWideChar(WideString('\' + Name +
      '\bardzo dluga nazwa pliku bo czemu nie.dokument')), 0);
  Check(Res = FS_FILE_EXISTS,
    'powtórka długiej nazwy trafia w SWÓJ plik, nie w sąsiada');
end;

{ Wydajność: menedżer pyta o każdą komórkę kolumn osobnym wywołaniem, więc
  wejście do katalogu nie może kosztować jednego wczytania obrazu na komórkę.
  Sprawdzamy licznik wczytań, a nie czas - czas na maszynie CI potrafi skakać,
  a licznik jest deterministyczny. Obraz 16 MB czytany 120 razy to prawie dwa
  gigabajty na jedno wejście do katalogu; tak było przed wprowadzeniem cache'u. }
procedure TestColumnEfficiency(const AImage: string);
var
  Name: string;
  Entries: TStringList;
  L: TStringList;
  Before, After: Int64;
  I, F: Integer;
  Buf: array [0 .. 1023] of Byte;
  W: WideString;
  Cells: Integer;
begin
  WriteLn;
  WriteLn('== Koszt kolumn: ', ExtractFileName(AImage));
  Name := ExtractFileName(AImage);
  L := TStringList.Create;
  try
    L.Add(AImage);
    L.SaveToFile(ResolveConfigPath);
  finally
    L.Free;
  end;

  Entries := TStringList.Create;
  try
    Check(ListDir('\' + Name, Entries), 'katalog wylistowany');
    Before := ImageLoadCount;
    Cells := 0;
    for I := 0 to Entries.Count - 1 do
      for F := 0 to 4 do
      begin
        W := WideString('\' + Name + '\' +
          Copy(Entries[I], 1, Pos('|', Entries[I]) - 1));
        FsContentGetValueW(PWideChar(W), F, 0, @Buf[0], SizeOf(Buf), 0);
        Inc(Cells);
      end;
    After := ImageLoadCount;
    Check(Cells > 0, Format('zapytano o %d komórek kolumn', [Cells]));
    Check(After - Before <= 2,
      Format('obraz wczytany najwyżej 2 razy na %d komórek (%d)',
        [Cells, After - Before]));
  finally
    Entries.Free;
  end;
end;

{ Świeżo założony katalog jest pusty i musi dać się w niego wejść. Total
  Commander rozpoznaje pusty katalog po kodzie ostatniego błędu - bez niego nie
  wchodzi w ogóle, milcząc. Double Commander sam uznaje nieprawidłowy uchwyt za
  pusty katalog, dlatego wada była widoczna tylko w TC. }
procedure TestEmptyDirectory(const AImage: string);
var
  Name, Dir: string;
  Hdl: TWfxHandle;
  FindData: tWin32FindDataW;
  W: WideString;
  L: TStringList;
  Entries: TStringList;
  Size: Int64;
  Attr: Integer;
  Err: Integer;
begin
  WriteLn;
  WriteLn('== Pusty katalog: ', ExtractFileName(AImage));
  Name := ExtractFileName(AImage);
  L := TStringList.Create;
  try
    L.Add(AImage);
    L.SaveToFile(ResolveConfigPath);
  finally
    L.Free;
  end;

  Dir := '\' + Name + '\PUSTY';
  Check(FsMkDirW(PWideChar(WideString(Dir))), 'katalog założony');

  { Wejście do pustego katalogu: uchwyt jest nieprawidłowy, bo nie ma pierwszego
    wpisu do zwrócenia - ale kod błędu musi mówić "pusto", nie "błąd". }
  W := WideString(Dir);
  Hdl := FsFindFirstW(PWideChar(W), FindData);
  Err := GetLastOSError;
  Check(Hdl = WfxInvalidHandle, 'pusty katalog nie daje uchwytu');
{$IFDEF WINDOWS}
  { ERROR_NO_MORE_FILES = 18 }
  Check(Err = 18, Format('kod błędu mówi "pusto", nie "błąd" (%d)', [Err]));
{$ELSE}
  { Na Uniksach SetLastError nie istnieje - sprawdzamy tylko to, co ma znaczenie
    dla Double Commandera. }
  Check(True, 'kod błędu sprawdzany na Windows (tu nie dotyczy)');
{$ENDIF}

  { I najważniejsze: do pustego katalogu musi dać się wgrać plik. }
  Check(FsPutFileW(PWideChar(WideString(ParamStr(0))),
    PWideChar(WideString(Dir + '\WEWNATRZ.TXT')), 0) = FS_FILE_OK,
    'plik wgrany do pustego katalogu');

  Entries := TStringList.Create;
  try
    Check(ListDir(Dir, Entries), 'katalog z jednym plikiem daje się wylistować');
    Check(HasEntry(Entries, 'WEWNATRZ.TXT', Size, Attr),
      'wgrany plik widać w katalogu');
  finally
    Entries.Free;
  end;

  { Sprzątanie, żeby kolejne przebiegi zaczynały od tego samego stanu. }
  FsDeleteFileW(PWideChar(WideString(Dir + '\WEWNATRZ.TXT')));
  FsRemoveDirW(PWideChar(WideString(Dir)));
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

  { Rejestrowanie listy sprawdzamy raz - nie zależy od systemu plików obrazu. }
  TestImageRegistration(ExpandFileName(ParamStr(1)));
  TestManagerRecursion(ExpandFileName(ParamStr(1)));
  TestDeleteInsideImage(ExpandFileName(ParamStr(1)));
  TestNameSeries(ExpandFileName(ParamStr(1)));
  TestColumnEfficiency(ExpandFileName(ParamStr(1)));
  TestEmptyDirectory(ExpandFileName(ParamStr(1)));

  WriteLn;
  WriteLn(Format('Sprawdzeń: %d, niepowodzeń: %d', [Checks, Failures]));
  if Failures > 0 then
    Halt(1);
end.
