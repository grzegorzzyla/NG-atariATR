{
  AtrWcxImpl - logika wtyczki WCX do Total Commandera.

  Cała funkcjonalność siedzi w unicie, a nie w samej bibliotece, z jednego
  powodu: dzięki temu testowy harness (tests/wcx-harness.lpr) może wywoływać
  te funkcje bezpośrednio, bez ładowania biblioteki dynamicznej. To pozwala
  przetestować wtyczkę na macOS/Linux, choć docelowo działa ona jako DLL
  pod Windows.
}
unit AtrWcxImpl;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils,
  Classes,
  WcxHead,
  Atari.Atr,
  Atari.FileSystem,
  Atari.Fs.Detect,
  Atari.RawInfo;

{ --- funkcje wymagane przez interfejs wtyczek pakujących --- }
function OpenArchive(var ArchiveData: tOpenArchiveData): TArcHandle; stdcall;
function OpenArchiveW(var ArchiveData: tOpenArchiveDataW): TArcHandle; stdcall;
function ReadHeader(hArcData: TArcHandle; var HeaderData: tHeaderData): Integer; stdcall;
function ReadHeaderExW(hArcData: TArcHandle; var HeaderData: tHeaderDataExW): Integer; stdcall;
function ProcessFile(hArcData: TArcHandle; Operation: Integer;
  DestPath, DestName: PAnsiChar): Integer; stdcall;
function ProcessFileW(hArcData: TArcHandle; Operation: Integer;
  DestPath, DestName: PWideChar): Integer; stdcall;
function CloseArchive(hArcData: TArcHandle): Integer; stdcall;
procedure SetChangeVolProc(hArcData: TArcHandle; pChangeVolProc: TChangeVolProc); stdcall;
procedure SetChangeVolProcW(hArcData: TArcHandle; pChangeVolProc: TChangeVolProcW); stdcall;
procedure SetProcessDataProc(hArcData: TArcHandle; pProcessDataProc: TProcessDataProc); stdcall;
procedure SetProcessDataProcW(hArcData: TArcHandle; pProcessDataProc: TProcessDataProcW); stdcall;
function PackFiles(PackedFile, SubPath, SrcPath, AddList: PAnsiChar;
  Flags: Integer): Integer; stdcall;
function PackFilesW(PackedFile, SubPath, SrcPath, AddList: PWideChar;
  Flags: Integer): Integer; stdcall;
function DeleteFiles(PackedFile, DeleteList: PAnsiChar): Integer; stdcall;
function DeleteFilesW(PackedFile, DeleteList: PWideChar): Integer; stdcall;
function GetPackerCaps: Integer; stdcall;
function CanYouHandleThisFile(FileName: PAnsiChar): Boolean; stdcall;
function CanYouHandleThisFileW(FileName: PWideChar): Boolean; stdcall;
procedure PackSetDefaultParams(dps: pPackDefaultParamStruct); stdcall;

implementation

type
  { Pojedynczy wpis pokazywany w panelu Total Commandera. }
  TWcxEntry = record
    { Ścieżka w konwencji Total Commandera: 'KATALOG\PLIK.EXT'. }
    DisplayPath: string;
    { Ścieżka w konwencji rdzenia: 'KATALOG/PLIK.EXT'. }
    AtariPath: string;
    Size: Int64;
    IsDirectory: Boolean;
    Attributes: Integer;
    Timestamp: TDateTime;
    HasTimestamp: Boolean;
  end;

  { Stan jednego otwartego archiwum. Uchwyt oddawany Total Commanderowi to
    wskaźnik na taki obiekt.

    Obrazy bez systemu plików (własny loader w sektorach bootu) też otwieramy -
    wtedy Fs jest nil, a jedynym wpisem jest wirtualny plik z opisem obrazu.
    Lepiej pokazać, co to jest, niż odbić użytkownika komunikatem o nieznanym
    formacie. }
  TArchiveSession = class
  public
    FileName: string;
    Fs: TAtariFileSystem;
    Image: TAtrImage;        { właściciel tylko w trybie bez systemu plików }
    RawInfo: string;         { treść wirtualnego pliku }
    Entries: array of TWcxEntry;
    Index: Integer;          { pozycja kursora dla ReadHeader }
    OpenMode: Integer;
    constructor Create(const AFileName: string; AOpenMode: Integer);
    constructor CreateRaw(const AFileName: string; AImage: TAtrImage);
    destructor Destroy; override;
    function IsRaw: Boolean;
    procedure BuildList;
    procedure AddEntriesFrom(const APath: string);
  end;

var
  GProcessDataProcW: TProcessDataProcW = nil;
  GProcessDataProc: TProcessDataProc = nil;

{ --- pomocnicze --------------------------------------------------------------- }

function ToDisplayPath(const AAtariPath: string): string;
var
  I: Integer;
begin
  Result := AAtariPath;
  for I := 1 to Length(Result) do
    if Result[I] = '/' then
      Result[I] := '\';
end;

function ToAtariPath(const ADisplayPath: string): string;
var
  I: Integer;
begin
  Result := ADisplayPath;
  for I := 1 to Length(Result) do
    if Result[I] = '\' then
      Result[I] := '/';
end;

{ Log diagnostyczny. Włącza go samo istnienie pliku AtrWcx.log w katalogu
  obrazu - bez zmiennych środowiskowych i konfiguracji, których w menedżerze
  plików nie ma jak ustawić. Dzięki temu da się sprawdzić, czy menedżer w ogóle
  woła daną funkcję wtyczki, zamiast zgadywać z komunikatu w okienku. }
procedure LogLine(const AArchiveName, AText: string);
var
  Path: string;
  F: TextFile;
begin
  Path := ExtractFilePath(AArchiveName) + 'AtrWcx.log';
  if not FileExists(Path) then
    Exit;
  try
    AssignFile(F, Path);
    Append(F);
    try
      WriteLn(F, FormatDateTime('yyyy-mm-dd hh:nn:ss', Now), '  ', AText);
    finally
      CloseFile(F);
    end;
  except
    on E: Exception do
      { Log nie może przewrócić operacji na plikach. };
  end;
end;

function FileSizeOfPath(const AFileName: string): Int64;
var
  Rec: TSearchRec;
begin
  Result := 0;
  if FindFirst(AFileName, faAnyFile, Rec) = 0 then
  begin
    Result := Rec.Size;
    FindClose(Rec);
  end;
end;

{ Konwersja daty na format DOS-owy używany w nagłówkach Total Commandera. }
function ToDosFileTime(ATimestamp: TDateTime): Integer;
var
  Year, Month, Day, Hour, Minute, Second, MSec: Word;
begin
  if ATimestamp = 0 then
    Exit(0);
  DecodeDate(ATimestamp, Year, Month, Day);
  DecodeTime(ATimestamp, Hour, Minute, Second, MSec);
  if Year < 1980 then
    Year := 1980;
  Result := ((Year - 1980) shl 25) or (Month shl 21) or (Day shl 16) or
    (Hour shl 11) or (Minute shl 5) or (Second div 2);
end;

procedure CopyToBuffer(const AText: string; ADest: PWideChar; AMaxChars: Integer);
var
  Wide: WideString;
  Count: Integer;
begin
  Wide := WideString(AText);
  Count := Length(Wide);
  if Count > AMaxChars - 1 then
    Count := AMaxChars - 1;
  if Count > 0 then
    Move(PWideChar(Wide)^, ADest^, Count * SizeOf(WideChar));
  ADest[Count] := #0;
end;

procedure CopyToBufferA(const AText: string; ADest: PAnsiChar; AMaxChars: Integer);
var
  Ansi: AnsiString;
  Count: Integer;
begin
  Ansi := AnsiString(AText);
  Count := Length(Ansi);
  if Count > AMaxChars - 1 then
    Count := AMaxChars - 1;
  if Count > 0 then
    Move(PAnsiChar(Ansi)^, ADest^, Count);
  ADest[Count] := #0;
end;

{ Zgłoszenie postępu; wynik 0 oznacza, że użytkownik przerwał operację. }
function ReportProgress(const AName: string; ASize: Integer): Boolean;
var
  Wide: WideString;
  Ansi: AnsiString;
begin
  Result := True;
  if Assigned(GProcessDataProcW) then
  begin
    Wide := WideString(AName);
    Result := GProcessDataProcW(PWideChar(Wide), ASize) <> 0;
  end
  else if Assigned(GProcessDataProc) then
  begin
    Ansi := AnsiString(AName);
    Result := GProcessDataProc(PAnsiChar(Ansi), ASize) <> 0;
  end;
end;

{ --- TArchiveSession ---------------------------------------------------------- }

constructor TArchiveSession.Create(const AFileName: string; AOpenMode: Integer);
begin
  inherited Create;
  FileName := AFileName;
  OpenMode := AOpenMode;
  Fs := OpenFileSystemFromFile(AFileName);
  Index := 0;
  BuildList;
end;

constructor TArchiveSession.CreateRaw(const AFileName: string;
  AImage: TAtrImage);
begin
  inherited Create;
  FileName := AFileName;
  OpenMode := PK_OM_LIST;
  Fs := nil;
  Image := AImage;
  { Total Commander i Double Commander działają na Windows i Uniksie, ale plik
    tekstowy z opisem czyta się wygodniej z CRLF w obu przypadkach. }
  RawInfo := DescribeUnknownImage(AImage, AFileName, #13#10);

  SetLength(Entries, 1);
  Entries[0].AtariPath := RawInfoFileName;
  Entries[0].DisplayPath := RawInfoFileName;
  Entries[0].Size := Length(RawInfo);
  Entries[0].IsDirectory := False;
  Entries[0].Attributes := FILE_ATTRIBUTE_READONLY;
  Entries[0].HasTimestamp := False;
  Index := 0;
end;

function TArchiveSession.IsRaw: Boolean;
begin
  Result := Fs = nil;
end;

destructor TArchiveSession.Destroy;
begin
  Fs.Free;
  Image.Free;
  inherited Destroy;
end;

procedure TArchiveSession.AddEntriesFrom(const APath: string);
var
  Items: TAtariDirEntries;
  I, N: Integer;
  Full: string;
begin
  Items := Fs.ListDirectory(APath);
  for I := 0 to High(Items) do
  begin
    Full := CombineAtariPath(APath, Items[I].Name);

    N := Length(Entries);
    SetLength(Entries, N + 1);
    Entries[N].AtariPath := Full;
    Entries[N].DisplayPath := ToDisplayPath(Full);
    Entries[N].Size := Items[I].Size;
    Entries[N].IsDirectory := Items[I].IsDirectory;
    Entries[N].Timestamp := Items[I].Timestamp;
    Entries[N].HasTimestamp := Items[I].HasTimestamp;

    if Items[I].IsDirectory then
      Entries[N].Attributes := FILE_ATTRIBUTE_DIRECTORY
    else
      Entries[N].Attributes := 0;
    if afLocked in Items[I].Attrs then
      Entries[N].Attributes := Entries[N].Attributes or FILE_ATTRIBUTE_READONLY;
    if afHidden in Items[I].Attrs then
      Entries[N].Attributes := Entries[N].Attributes or FILE_ATTRIBUTE_HIDDEN;

    if Items[I].IsDirectory then
      AddEntriesFrom(Full);
  end;
end;

procedure TArchiveSession.BuildList;
begin
  SetLength(Entries, 0);
  AddEntriesFrom('');
end;

{ --- API: przeglądanie -------------------------------------------------------- }

function DoOpenArchive(const AFileName: string; AOpenMode: Integer;
  out AResult: Integer): TArchiveSession;
begin
  Result := nil;
  AResult := 0;
  LogLine(AFileName, Format('OpenArchive: tryb %d', [AOpenMode]));
  try
    Result := TArchiveSession.Create(AFileName, AOpenMode);
  except
    on E: EAtariFsNoFileSystem do
      { Obraz bez systemu plików - własny loader w sektorach bootu. Zamiast
        odbijać użytkownika, wpuszczamy go do środka i pokazujemy wirtualny
        plik z opisem obrazu. }
      try
        Result := TArchiveSession.CreateRaw(AFileName,
          TAtrImage.CreateFromFile(AFileName));
      except
        on E2: Exception do
          AResult := E_UNKNOWN_FORMAT;
      end;
    on E: EAtrError do
      AResult := E_BAD_ARCHIVE;
    on E: EAtariFsError do
      AResult := E_BAD_ARCHIVE;
    on E: Exception do
      AResult := E_EOPEN;
  end;
end;

function OpenArchiveW(var ArchiveData: tOpenArchiveDataW): TArcHandle; stdcall;
var
  Session: TArchiveSession;
  Res: Integer;
begin
  Session := DoOpenArchive(string(WideString(ArchiveData.ArcName)),
    ArchiveData.OpenMode, Res);
  ArchiveData.OpenResult := Res;
  if Session = nil then
    Result := 0
  else
    Result := TArcHandle(Session);
end;

function OpenArchive(var ArchiveData: tOpenArchiveData): TArcHandle; stdcall;
var
  Session: TArchiveSession;
  Res: Integer;
begin
  Session := DoOpenArchive(string(AnsiString(ArchiveData.ArcName)),
    ArchiveData.OpenMode, Res);
  ArchiveData.OpenResult := Res;
  if Session = nil then
    Result := 0
  else
    Result := TArcHandle(Session);
end;

function ReadHeaderExW(hArcData: TArcHandle; var HeaderData: tHeaderDataExW)
  : Integer; stdcall;
var
  Session: TArchiveSession;
  Entry: TWcxEntry;
begin
  Session := TArchiveSession(Pointer(hArcData));
  if Session = nil then
    Exit(E_BAD_ARCHIVE);
  if Session.Index > High(Session.Entries) then
    Exit(E_END_ARCHIVE);

  Entry := Session.Entries[Session.Index];
  FillChar(HeaderData, SizeOf(HeaderData), 0);
  CopyToBuffer(Session.FileName, @HeaderData.ArcName[0], Length(HeaderData.ArcName));
  CopyToBuffer(Entry.DisplayPath, @HeaderData.FileName[0],
    Length(HeaderData.FileName));
  HeaderData.UnpSize := Integer(Entry.Size and $FFFFFFFF);
  HeaderData.UnpSizeHigh := Integer(Entry.Size shr 32);
  HeaderData.PackSize := HeaderData.UnpSize;
  HeaderData.PackSizeHigh := HeaderData.UnpSizeHigh;
  HeaderData.FileAttr := Entry.Attributes;
  HeaderData.FileTime := ToDosFileTime(Entry.Timestamp);
  HeaderData.HostOS := 0;
  Result := 0;
end;

function ReadHeader(hArcData: TArcHandle; var HeaderData: tHeaderData)
  : Integer; stdcall;
var
  Session: TArchiveSession;
  Entry: TWcxEntry;
begin
  Session := TArchiveSession(Pointer(hArcData));
  if Session = nil then
    Exit(E_BAD_ARCHIVE);
  if Session.Index > High(Session.Entries) then
    Exit(E_END_ARCHIVE);

  Entry := Session.Entries[Session.Index];
  FillChar(HeaderData, SizeOf(HeaderData), 0);
  CopyToBufferA(Session.FileName, @HeaderData.ArcName[0],
    Length(HeaderData.ArcName));
  CopyToBufferA(Entry.DisplayPath, @HeaderData.FileName[0],
    Length(HeaderData.FileName));
  HeaderData.UnpSize := Integer(Entry.Size and $7FFFFFFF);
  HeaderData.PackSize := HeaderData.UnpSize;
  HeaderData.FileAttr := Entry.Attributes;
  HeaderData.FileTime := ToDosFileTime(Entry.Timestamp);
  Result := 0;
end;

function DoProcessFile(Session: TArchiveSession; Operation: Integer;
  const ADestination: string): Integer;
var
  Entry: TWcxEntry;
  Data: TBytes;
  Stream: TFileStream;
  Dir: string;
begin
  Result := 0;
  if Session = nil then
    Exit(E_BAD_ARCHIVE);
  if Session.Index > High(Session.Entries) then
    Exit(E_END_ARCHIVE);

  Entry := Session.Entries[Session.Index];
  { Kursor przesuwamy zawsze - także przy pominięciu pliku. }
  Inc(Session.Index);

  if (Operation = PK_SKIP) or Entry.IsDirectory then
    Exit(0);

  try
    if Session.IsRaw then
    begin
      { Wirtualny plik z opisem obrazu - nie ma go na dyskietce, generujemy
        go przy otwarciu archiwum. }
      Data := nil;
      SetLength(Data, Length(Session.RawInfo));
      if Length(Data) > 0 then
        Move(PAnsiChar(AnsiString(Session.RawInfo))^, Data[0], Length(Data));
    end
    else
      Data := Session.Fs.ReadFile(Entry.AtariPath);

    if Operation = PK_TEST then
    begin
      { Samo przeczytanie pliku jest testem: przechodzi łańcuch sektorów
        i wykryje zapętlenie albo link poza obraz. }
      if not ReportProgress(Entry.DisplayPath, Length(Data)) then
        Exit(E_EABORTED);
      Exit(0);
    end;

    if ADestination = '' then
      Exit(E_ECREATE);

    Dir := ExtractFilePath(ADestination);
    if (Dir <> '') and not DirectoryExists(Dir) then
      ForceDirectories(Dir);

    Stream := TFileStream.Create(ADestination, fmCreate);
    try
      if Length(Data) > 0 then
        Stream.WriteBuffer(Data[0], Length(Data));
    finally
      Stream.Free;
    end;

    if not ReportProgress(Entry.DisplayPath, Length(Data)) then
      Result := E_EABORTED;
  except
    on E: EAtariFsError do
      Result := E_BAD_DATA;
    on E: Exception do
      Result := E_EWRITE;
  end;
end;

function ProcessFileW(hArcData: TArcHandle; Operation: Integer;
  DestPath, DestName: PWideChar): Integer; stdcall;
var
  Destination: string;
begin
  Destination := '';
  if DestName <> nil then
    Destination := string(WideString(DestName));
  if (DestPath <> nil) and (Destination <> '') and
    (ExtractFilePath(Destination) = '') then
    Destination := IncludeTrailingPathDelimiter(string(WideString(DestPath))) +
      Destination;
  Result := DoProcessFile(TArchiveSession(Pointer(hArcData)), Operation, Destination);
end;

function ProcessFile(hArcData: TArcHandle; Operation: Integer;
  DestPath, DestName: PAnsiChar): Integer; stdcall;
var
  Destination: string;
begin
  Destination := '';
  if DestName <> nil then
    Destination := string(AnsiString(DestName));
  if (DestPath <> nil) and (Destination <> '') and
    (ExtractFilePath(Destination) = '') then
    Destination := IncludeTrailingPathDelimiter(string(AnsiString(DestPath))) +
      Destination;
  Result := DoProcessFile(TArchiveSession(Pointer(hArcData)), Operation, Destination);
end;

function CloseArchive(hArcData: TArcHandle): Integer; stdcall;
var
  Session: TArchiveSession;
begin
  Session := TArchiveSession(Pointer(hArcData));
  if Session <> nil then
    Session.Free;
  Result := 0;
end;

procedure SetChangeVolProcW(hArcData: TArcHandle; pChangeVolProc: TChangeVolProcW);
  stdcall;
begin
  { Obrazy dyskietek nie są wielotomowe - callback nas nie interesuje. }
end;

procedure SetChangeVolProc(hArcData: TArcHandle; pChangeVolProc: TChangeVolProc);
  stdcall;
begin
end;

procedure SetProcessDataProcW(hArcData: TArcHandle;
  pProcessDataProc: TProcessDataProcW); stdcall;
begin
  GProcessDataProcW := pProcessDataProc;
end;

procedure SetProcessDataProc(hArcData: TArcHandle;
  pProcessDataProc: TProcessDataProc); stdcall;
begin
  GProcessDataProc := pProcessDataProc;
end;

{ --- API: zapis --------------------------------------------------------------- }

{ Lista nazw przekazywana przez Total Commandera to ciąg napisów zakończony
  podwójnym zerem. }
function ParseListW(AList: PWideChar): TStringList;
var
  P: PWideChar;
  Item: WideString;
begin
  Result := TStringList.Create;
  if AList = nil then
    Exit;
  P := AList;
  while P^ <> #0 do
  begin
    Item := WideString(P);
    Result.Add(string(Item));
    Inc(P, Length(Item) + 1);
  end;
end;

function ParseListA(AList: PAnsiChar): TStringList;
var
  P: PAnsiChar;
  Item: AnsiString;
begin
  Result := TStringList.Create;
  if AList = nil then
    Exit;
  P := AList;
  while P^ <> #0 do
  begin
    Item := AnsiString(P);
    Result.Add(string(Item));
    Inc(P, Length(Item) + 1);
  end;
end;

{ Tworzy w obrazie wszystkie katalogi z podanej ścieżki. }
procedure EnsureDirectoryPath(AFs: TAtariFileSystem; const APath: string);
var
  Parts: TStringList;
  I: Integer;
  Current: string;
  Entry: TAtariDirEntry;
begin
  if APath = '' then
    Exit;
  Parts := TStringList.Create;
  try
    Parts.Delimiter := '/';
    Parts.StrictDelimiter := True;
    Parts.DelimitedText := NormalizePath(APath);
    Current := '';
    for I := 0 to Parts.Count - 1 do
    begin
      if Parts[I] = '' then
        Continue;
      Current := CombineAtariPath(Current, Parts[I]);
      if not AFs.FindEntry(Current, Entry) then
        AFs.CreateDirectory(Current);
    end;
  finally
    Parts.Free;
  end;
end;

{ Wspólna implementacja pakowania dla wersji ANSI i Unicode. }
{ Czy w ten obraz wolno pisać. Obrazy bez systemu plików otwieramy do
  przeglądania, ale zapis na nich to zniszczenie danych loadera. }
function CanBeWritten(const AFileName: string): Boolean;
var
  Fs: TAtariFileSystem;
begin
  Result := False;
  try
    Fs := OpenFileSystemFromFile(AFileName);
    try
      Result := True;
    finally
      Fs.Free;
    end;
  except
    on E: Exception do
      Result := False;
  end;
end;

{ Nazwa docelowa na obrazie: reguły bierze system plików, a jeśli dwa pliki
  z tej samej operacji zderzą się po skróceniu do 8.3, dokładamy licznik.
  Kolizja z plikiem już leżącym na obrazie to inna sprawa - tam nadpisanie
  jest zamierzone (F5 na istniejące archiwum). }
function UniqueTargetName(AFs: TAtariFileSystem; AUsed: TStringList;
  const ADirectory, AHostName: string): string;
var
  Base, Ext, Candidate: string;
  DotPos, Counter, Width, Slots: Integer;
  Hash: LongWord;

  { Kolizje liczymy w obrębie katalogu docelowego - dwa pliki o tej samej
    nazwie w różnych katalogach to nie kolizja. }
  function Taken(const AName: string): Boolean;
  begin
    Result := AUsed.IndexOf(CombineAtariPath(ADirectory, AName)) >= 0;
  end;

  function Claim(const AName: string): string;
  begin
    AUsed.Add(CombineAtariPath(ADirectory, AName));
    Result := AName;
  end;

begin
  Candidate := AFs.MakeValidName(AHostName);
  if not Taken(Candidate) then
    Exit(Claim(Candidate));

  DotPos := LastDelimiter('.', Candidate);
  if DotPos > 0 then
  begin
    Base := Copy(Candidate, 1, DotPos - 1);
    Ext := Copy(Candidate, DotPos, MaxInt);
  end
  else
  begin
    Base := Candidate;
    Ext := '';
  end;

  { Nazwa skrócona nosi już indeks ze skrótu nazwy źródłowej (patrz
    MakeAtariNameEx), więc tu jesteśmy tylko wtedy, gdy dwie RÓŻNE nazwy z dysku
    trafiły w to samo miejsce. Szukamy kolejnego wolnego wariantu, zaczynając od
    wyliczonego ze skrótu, i rozszerzamy indeks, gdy szesnaście miejsc się
    wyczerpie: katalog MyDOS mieści 64 wpisy, a SpartaDOS tysiące. }
  Hash := AtariNameHash(ChangeFileExt(ExtractFileName(AHostName), ''));
  for Width := 1 to 3 do
  begin
    Slots := 1;
    for Counter := 1 to Width do
      Slots := Slots * 16;
    for Counter := 0 to Slots - 1 do
    begin
      Candidate := AtariNameWithIndex(Base, Hash + LongWord(Counter), Width) + Ext;
      if not Taken(Candidate) then
        Exit(Claim(Candidate));
    end;
  end;

  { 4096 nazw zajętych przez jeden wzorzec - dalej nie próbujemy. }
  Result := '';
end;

{ Ścieżka względna z dysku hosta -> ścieżka na obrazie, z każdym członem
  przepuszczonym przez reguły nazw docelowego systemu plików.
  "Moje Gry\Level 1.dat" -> "MOJEGRY/LEVEL1.DAT" }
function MapHostPath(AFs: TAtariFileSystem; const ARelativePath: string): string;
var
  Parts: TStringList;
  I: Integer;
begin
  Result := '';
  Parts := TStringList.Create;
  try
    Parts.Delimiter := '/';
    Parts.StrictDelimiter := True;
    Parts.DelimitedText := ToAtariPath(ARelativePath);
    for I := 0 to Parts.Count - 1 do
      if Parts[I] <> '' then
        Result := CombineAtariPath(Result, AFs.MakeValidName(Parts[I]));
  finally
    Parts.Free;
  end;
end;

{ Wspólna implementacja pakowania dla wersji ANSI i Unicode. }
function DoPackFiles(const APackedFile, ASubPath, ASrcPath: string;
  AList: TStringList; AFlags: Integer): Integer;
var
  Fs: TAtariFileSystem;
  I: Integer;
  SourceName, TargetPath, TargetDir, TargetName: string;
  RelPath, ParentPath, LeafName: string;
  IsDirEntry: Boolean;
  Stream: TFileStream;
  Data: TBytes;
  Used: TStringList;
begin
  Result := 0;
  Fs := nil;

  { Obrazu nie zakładamy - patrz komentarz w GetPackerCaps. }
  if not FileExists(APackedFile) then
  begin
    LogLine(APackedFile, 'PackFiles: odmowa - obraz nie istnieje, ' +
      'tworzenie obrazów należy do atrtool');
    Exit(E_NOT_SUPPORTED);
  end;

  LogLine(APackedFile, Format('PackFiles: %d plik(ów), podkatalog "%s"',
    [AList.Count, ASubPath]));

  { Obraz bez systemu plików: nie ma katalogu ani mapy wolnych sektorów, więc
    każdy zapis nadpisałby dane loadera. Odmawiamy zamiast niszczyć obraz. }
  if not CanBeWritten(APackedFile) then
  begin
    LogLine(APackedFile, 'PackFiles: odmowa - brak systemu plików w obrazie');
    Exit(E_NOT_SUPPORTED);
  end;

  Used := TStringList.Create;
  try
    try
      Fs := OpenFileSystemFromFile(APackedFile);
      Fs.Image.FileName := APackedFile;
      { Zapis różnicowy: na dysk idą tylko zmienione sektory. Wtyczka robi wiele
        drobnych operacji, więc odkładanie całego obrazu przy każdej z nich było
        tu najdroższą rzeczą - przy obrazie 16 MB pod maszyną wirtualną liczoną
        w minutach na plik. atrtool zostaje na bezpieczniejszej drodze przez
        plik tymczasowy. }
      Fs.Image.InPlaceWrites := True;

      TargetDir := NormalizePath(ToAtariPath(ASubPath));
      if TargetDir <> '' then
        EnsureDirectoryPath(Fs, TargetDir);

      for I := 0 to AList.Count - 1 do
      begin
        SourceName := IncludeTrailingPathDelimiter(ASrcPath) + AList[I];

        { Lista od menedżera plików zawiera ścieżki względne, a nie same nazwy -
          kopiowanie katalogu z dysku daje wpisy "KATALOG\PLIK.EXT". Trzeba je
          odtworzyć na obrazie, a nie spłaszczyć do katalogu głównego. Wpisy
          katalogowe (z separatorem na końcu albo wskazujące na katalog na dysku)
          tworzymy nawet puste. }
        RelPath := MapHostPath(Fs, AList[I]);
        if RelPath = '' then
          Continue;

        IsDirEntry := DirectoryExists(ExcludeTrailingPathDelimiter(SourceName));
        if not IsDirEntry and (AList[I] <> '') then
          IsDirEntry := (AList[I][Length(AList[I])] = '\') or
            (AList[I][Length(AList[I])] = '/');

        if IsDirEntry then
        begin
          EnsureDirectoryPath(Fs, CombineAtariPath(TargetDir, RelPath));
          Continue;
        end;

        if not FileExists(SourceName) then
          Continue;

        { Katalog docelowy pliku - w razie potrzeby tworzony po drodze. }
        if not SplitPathParent(RelPath, ParentPath, LeafName) then
          Continue;
        ParentPath := CombineAtariPath(TargetDir, ParentPath);
        if ParentPath <> '' then
          EnsureDirectoryPath(Fs, ParentPath);

        TargetName := UniqueTargetName(Fs, Used, ParentPath,
          ExtractFileName(AList[I]));
        if TargetName = '' then
          Exit(E_TOO_MANY_FILES);
        { Przy skróconej nazwie po samym panelu nie da się poznać, który plik
          jest który - zwłaszcza gdy indeks pochodzi ze skrótu. }
        if not SameText(TargetName, ExtractFileName(AList[I])) then
          LogLine(APackedFile, Format('nazwa: %s -> %s',
            [ExtractFileName(AList[I]), TargetName]));
        TargetPath := CombineAtariPath(ParentPath, TargetName);

        Stream := TFileStream.Create(SourceName, fmOpenRead or fmShareDenyWrite);
        try
          Data := nil;
          SetLength(Data, Stream.Size);
          if Stream.Size > 0 then
            Stream.ReadBuffer(Data[0], Stream.Size);
        finally
          Stream.Free;
        end;

        Fs.WriteFile(TargetPath, Data, True);
        if not ReportProgress(ToDisplayPath(TargetPath), Length(Data)) then
          Exit(E_EABORTED);
      end;

      Fs.Save;
      LogLine(APackedFile, 'PackFiles: zapisano obraz');

      if (AFlags and PK_PACK_MOVE_FILES) <> 0 then
        for I := 0 to AList.Count - 1 do
          SysUtils.DeleteFile(IncludeTrailingPathDelimiter(ASrcPath) + AList[I]);
    except
      on E: EAtariFsFull do
        Result := E_NO_MEMORY;
      on E: EAtariFsError do
        Result := E_BAD_DATA;
      on E: EAtrError do
        Result := E_BAD_ARCHIVE;
      on E: Exception do
        Result := E_EWRITE;
    end;
  finally
    Used.Free;
    if Fs <> nil then
      Fs.Free;
  end;
end;

function PackFilesW(PackedFile, SubPath, SrcPath, AddList: PWideChar;
  Flags: Integer): Integer; stdcall;
var
  List: TStringList;
  Sub: string;
begin
  List := ParseListW(AddList);
  try
    Sub := '';
    if SubPath <> nil then
      Sub := string(WideString(SubPath));
    Result := DoPackFiles(string(WideString(PackedFile)), Sub,
      string(WideString(SrcPath)), List, Flags);
  finally
    List.Free;
  end;
end;

function PackFiles(PackedFile, SubPath, SrcPath, AddList: PAnsiChar;
  Flags: Integer): Integer; stdcall;
var
  List: TStringList;
  Sub: string;
begin
  List := ParseListA(AddList);
  try
    Sub := '';
    if SubPath <> nil then
      Sub := string(AnsiString(SubPath));
    Result := DoPackFiles(string(AnsiString(PackedFile)), Sub,
      string(AnsiString(SrcPath)), List, Flags);
  finally
    List.Free;
  end;
end;

{ Usuwa katalog razem z zawartością. Menedżer plików zgłasza katalog do
  usunięcia jako "KATALOG\*.*" i oczekuje, że wtyczka poradzi sobie z tym, co
  jest w środku - RemoveDirectory samo w sobie wymaga pustego katalogu. }
function DeleteTree(AFs: TAtariFileSystem; const APath: string;
  const AArchiveName: string): Boolean;
var
  Entries: TAtariDirEntries;
  I: Integer;
  Child: string;
begin
  Result := True;
  Entries := AFs.ListDirectory(APath);
  for I := 0 to High(Entries) do
  begin
    Child := CombineAtariPath(APath, Entries[I].Name);
    if Entries[I].IsDirectory then
    begin
      if not DeleteTree(AFs, Child, AArchiveName) then
        Exit(False);
    end
    else
    begin
      { Plik zablokowany trzeba najpierw odblokować - użytkownik poprosił
        o usunięcie katalogu, więc nie zostawiamy operacji w połowie. }
      if afLocked in Entries[I].Attrs then
      begin
        LogLine(AArchiveName, 'DeleteFiles: odblokowanie ' + Child);
        AFs.SetLocked(Child, False);
      end;
      AFs.DeleteFile(Child);
    end;
    if not ReportProgress(ToDisplayPath(Child), 0) then
      Exit(False);
  end;
  AFs.RemoveDirectory(APath);
end;

function DoDeleteFiles(const APackedFile: string; AList: TStringList): Integer;
var
  Fs: TAtariFileSystem;
  I: Integer;
  Name: string;
  Entry: TAtariDirEntry;
  StarPos: Integer;
begin
  Result := 0;
  Fs := nil;

  LogLine(APackedFile, Format('DeleteFiles: %d pozycji', [AList.Count]));
  if not CanBeWritten(APackedFile) then
  begin
    LogLine(APackedFile, 'DeleteFiles: odmowa - brak systemu plików w obrazie');
    Exit(E_NOT_SUPPORTED);
  end;

  try
    Fs := OpenFileSystemFromFile(APackedFile);
    Fs.Image.FileName := APackedFile;
      { Zapis różnicowy: na dysk idą tylko zmienione sektory. Wtyczka robi wiele
        drobnych operacji, więc odkładanie całego obrazu przy każdej z nich było
        tu najdroższą rzeczą - przy obrazie 16 MB pod maszyną wirtualną liczoną
        w minutach na plik. atrtool zostaje na bezpieczniejszej drodze przez
        plik tymczasowy. }
      Fs.Image.InPlaceWrites := True;

    for I := 0 to AList.Count - 1 do
    begin
      Name := NormalizePath(ToAtariPath(AList[I]));
      if Name = '' then
        Continue;

      { Katalog do usunięcia przychodzi jako "KATALOG/*.*" - obcinamy maskę. }
      StarPos := Pos('*', Name);
      if StarPos = 0 then
        StarPos := Pos('?', Name);
      if StarPos > 0 then
      begin
        Name := NormalizePath(Copy(Name, 1, LastDelimiter('/', Name) - 1));
        if Name = '' then
          Continue;
        if Fs.FindEntry(Name, Entry) and Entry.IsDirectory then
        begin
          LogLine(APackedFile, 'DeleteFiles: katalog z zawartością ' + Name);
          if not DeleteTree(Fs, Name, APackedFile) then
            Exit(E_EABORTED);
        end;
        Continue;
      end;

      { Pozycja bez maski: plik albo katalog wskazany wprost. Mogła już zniknąć
        razem z katalogiem nadrzędnym - wtedy po prostu ją pomijamy. }
      if not Fs.FindEntry(Name, Entry) then
        Continue;

      if Entry.IsDirectory then
      begin
        if not DeleteTree(Fs, Name, APackedFile) then
          Exit(E_EABORTED);
      end
      else
      begin
        if afLocked in Entry.Attrs then
        begin
          LogLine(APackedFile, 'DeleteFiles: odblokowanie ' + Name);
          Fs.SetLocked(Name, False);
        end;
        Fs.DeleteFile(Name);
      end;

      if not ReportProgress(AList[I], 0) then
        Exit(E_EABORTED);
    end;

    Fs.Save;
    LogLine(APackedFile, 'DeleteFiles: zapisano obraz');
  except
    on E: EAtariFsError do
      Result := E_BAD_DATA;
    on E: EAtrError do
      Result := E_BAD_ARCHIVE;
    on E: Exception do
      Result := E_EWRITE;
  end;
  if Fs <> nil then
    Fs.Free;
end;

function DeleteFilesW(PackedFile, DeleteList: PWideChar): Integer; stdcall;
var
  List: TStringList;
begin
  List := ParseListW(DeleteList);
  try
    Result := DoDeleteFiles(string(WideString(PackedFile)), List);
  finally
    List.Free;
  end;
end;

function DeleteFiles(PackedFile, DeleteList: PAnsiChar): Integer; stdcall;
var
  List: TStringList;
begin
  List := ParseListA(DeleteList);
  try
    Result := DoDeleteFiles(string(AnsiString(PackedFile)), List);
  finally
    List.Free;
  end;
end;

{ --- API: informacje ---------------------------------------------------------- }

function GetPackerCaps: Integer; stdcall;
begin
  { PK_CAPS_NEW musi tu być, mimo że obrazów nie tworzymy. Dokumentacja mówi, że
    do wołania PackFiles wystarczy PK_CAPS_MODIFY, ale w praktyce Total Commander
    bez PK_CAPS_NEW odmawia dodawania plików komunikatem "funkcja
    nieobsługiwana". Tworzenie nowego obrazu odrzucamy w PackFiles - wymaga
    decyzji o geometrii i systemie plików, a na to jest atrtool. }
  Result := PK_CAPS_NEW or PK_CAPS_MODIFY or PK_CAPS_MULTIPLE or
    PK_CAPS_DELETE or PK_CAPS_BY_CONTENT;
end;

function CanYouHandleThisFileCommon(const AFileName: string): Boolean;
var
  Image: TAtrImage;
begin
  { Wystarczy, że plik jest obrazem dyskietki Atari - bez systemu plików też go
    otwieramy, tylko pokazujemy wirtualny opis zamiast listy plików. Gdyby ta
    funkcja mówiła "nie", rozpoznawanie po zawartości pomijałoby takie obrazy. }
  Result := False;
  try
    Image := TAtrImage.CreateFromFile(AFileName);
    try
      Result := Image.SectorCount > 0;
    finally
      Image.Free;
    end;
  except
    { Nie obraz dyskietki - nie nasz plik. }
    on E: Exception do
      Result := False;
  end;
end;

function CanYouHandleThisFileW(FileName: PWideChar): Boolean; stdcall;
begin
  Result := CanYouHandleThisFileCommon(string(WideString(FileName)));
end;

function CanYouHandleThisFile(FileName: PAnsiChar): Boolean; stdcall;
begin
  Result := CanYouHandleThisFileCommon(string(AnsiString(FileName)));
end;

procedure PackSetDefaultParams(dps: pPackDefaultParamStruct); stdcall;
begin
  { Na razie nie mamy konfiguracji - miejsce na wczytanie ini w przyszłości. }
end;

end.
