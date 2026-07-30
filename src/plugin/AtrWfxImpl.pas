{
  AtrWfxImpl - logika wtyczki systemu plików (WFX) dla obrazów Atari 8-bit.

  Wtyczka pakująca (WCX) pozwala wejść w obraz jak w archiwum, ale interfejs
  archiwów nie ma funkcji zmiany nazwy, przenoszenia w obrębie obrazu,
  ustawiania atrybutów ani dat. WFX ma je wszystkie - i dodatkowo własne
  kolumny w panelu, w których można pokazać atarowskie szczegóły.

  Przestrzeń nazw wtyczki wygląda tak:

    \                       lista obrazów z pliku konfiguracyjnego
    \obraz.atr\             katalog główny obrazu
    \obraz.atr\GRY\PLIK.XEX plik w obrazie

  Obrazy bierzemy z pliku konfiguracyjnego, bo WFX - w odróżnieniu od WCX - nie
  jest "przyklejony" do klikniętego pliku i musi sam wiedzieć, co pokazać.
  Ścieżkę pliku ustala ResolveConfigPath; format to jedna ścieżka na wiersz,
  plik albo katalog z obrazami, komentarze po '#'.

  Logika siedzi w unicie (a nie w samej bibliotece), żeby dała się przetestować
  bez menedżera plików - tests/wfx-harness woła te funkcje wprost.
}
unit AtrWfxImpl;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, WfxHead, Atari.Atr, Atari.FileSystem, Atari.Fs.Detect;

{ --- funkcje interfejsu WFX --- }
function FsInit(PluginNr: Integer; pProgressProc: TWfxProgressProc;
  pLogProc: TWfxLogProc; pRequestProc: TWfxRequestProc): Integer; stdcall;
function FsInitW(PluginNr: Integer; pProgressProc: TWfxProgressProcW;
  pLogProc: TWfxLogProcW; pRequestProc: TWfxRequestProcW): Integer; stdcall;

function FsFindFirst(Path: PAnsiChar; var FindData: tWin32FindData): TWfxHandle;
  stdcall;
function FsFindFirstW(Path: PWideChar; var FindData: tWin32FindDataW): TWfxHandle;
  stdcall;
function FsFindNext(Hdl: TWfxHandle; var FindData: tWin32FindData): Boolean;
  stdcall;
function FsFindNextW(Hdl: TWfxHandle; var FindData: tWin32FindDataW): Boolean;
  stdcall;
function FsFindClose(Hdl: TWfxHandle): Integer; stdcall;

function FsGetFile(RemoteName, LocalName: PAnsiChar; CopyFlags: Integer;
  RemoteInfo: pRemoteInfo): Integer; stdcall;
function FsGetFileW(RemoteName, LocalName: PWideChar; CopyFlags: Integer;
  RemoteInfo: pRemoteInfo): Integer; stdcall;
function FsPutFile(LocalName, RemoteName: PAnsiChar;
  CopyFlags: Integer): Integer; stdcall;
function FsPutFileW(LocalName, RemoteName: PWideChar;
  CopyFlags: Integer): Integer; stdcall;

function FsRenMovFile(OldName, NewName: PAnsiChar; Move, OverWrite: Boolean;
  RemoteInfo: pRemoteInfo): Integer; stdcall;
function FsRenMovFileW(OldName, NewName: PWideChar; Move, OverWrite: Boolean;
  RemoteInfo: pRemoteInfo): Integer; stdcall;

function FsDeleteFile(RemoteName: PAnsiChar): Boolean; stdcall;
function FsDeleteFileW(RemoteName: PWideChar): Boolean; stdcall;
function FsRemoveDir(RemoteName: PAnsiChar): Boolean; stdcall;
function FsRemoveDirW(RemoteName: PWideChar): Boolean; stdcall;
function FsMkDir(Path: PAnsiChar): Boolean; stdcall;
function FsMkDirW(Path: PWideChar): Boolean; stdcall;

function FsSetAttr(RemoteName: PAnsiChar; NewAttr: Integer): Boolean; stdcall;
function FsSetAttrW(RemoteName: PWideChar; NewAttr: Integer): Boolean; stdcall;
function FsSetTime(RemoteName: PAnsiChar; CreationTime, LastAccessTime,
  LastWriteTime: PWfxFileTime): Boolean; stdcall;
function FsSetTimeW(RemoteName: PWideChar; CreationTime, LastAccessTime,
  LastWriteTime: PWfxFileTime): Boolean; stdcall;

function FsExecuteFile(MainWin: TWfxHandle; RemoteName, Verb: PAnsiChar): Integer;
  stdcall;
function FsExecuteFileW(MainWin: TWfxHandle; RemoteName, Verb: PWideChar): Integer;
  stdcall;

function FsDisconnect(DisconnectRoot: PAnsiChar): Boolean; stdcall;
function FsDisconnectW(DisconnectRoot: PWideChar): Boolean; stdcall;

procedure FsGetDefRootName(DefRootName: PAnsiChar; maxlen: Integer); stdcall;
procedure FsSetDefaultParams(dps: pFsDefaultParamStruct); stdcall;

{ Menedżer plików zgłasza tu początek i koniec operacji oraz katalog, w którym
  ją rozpoczęto. To jedyne miejsce, z którego da się poznać, że kasowanie plików
  w obrazie jest sprzątaniem przed usunięciem "katalogu" z korzenia wtyczki,
  a nie decyzją użytkownika - same wywołania FsDeleteFile są w obu przypadkach
  identyczne. }
procedure FsStatusInfo(RemoteDir: PAnsiChar; InfoStartEnd,
  InfoOperation: Integer); stdcall;
procedure FsStatusInfoW(RemoteDir: PWideChar; InfoStartEnd,
  InfoOperation: Integer); stdcall;

{ --- własne kolumny w panelu --- }
function FsContentGetSupportedField(FieldIndex: Integer;
  FieldName, Units: PAnsiChar; maxlen: Integer): Integer; stdcall;
function FsContentGetValue(FileName: PAnsiChar; FieldIndex, UnitIndex: Integer;
  FieldValue: Pointer; maxlen, Flags: Integer): Integer; stdcall;
function FsContentGetValueW(FileName: PWideChar; FieldIndex, UnitIndex: Integer;
  FieldValue: Pointer; maxlen, Flags: Integer): Integer; stdcall;

{ Ścieżka pliku z listą obrazów - wyliczana raz, przydatna też testom. }
{ Ile razy obraz został naprawdę wczytany z dysku. Wystawione dla testów:
  wejście do katalogu z kolumnami musi kosztować jedno wczytanie, nie jedno na
  komórkę - a taki regres jest niewidoczny w wynikach, tylko w czasie. }
function ImageLoadCount: Int64;

function ResolveConfigPath: string;

{ Konwersje czasu udostępnione, bo korzysta z nich harness testowy. }
function DateTimeToWfxFileTime(ATimestamp: TDateTime): TWfxFileTime;
function WfxFileTimeToDateTime(const AValue: TWfxFileTime): TDateTime;

implementation

const
  { Nazwa widoczna w liście połączeń menedżera plików. }
  RootDisplayName = 'Atari ATR';

  { Lista obrazów widoczna jako plik w korzeniu wtyczki. Bez tego użytkownik nie
    ma jak się dowiedzieć, gdzie leży konfiguracja - a tak podgląda ją F3
    i edytuje F4, bez szukania po dysku. Podkreślenie na początku trzyma ten
    plik na górze listy. }
  ConfigEntryName = '_LISTA-OBRAZOW.TXT';

type
  { Wynik próby wypisania obrazu z listy. }
  TRemoveResult = (rrRemoved, rrFromDirectory, rrError);

  { Rozłożona ścieżka WFX: nazwa obrazu i ścieżka wewnątrz niego. }
  TWfxPath = record
    Valid: Boolean;
    IsRoot: Boolean;        { sam "\" - lista obrazów }
    ImageName: string;      { nazwa widoczna w panelu }
    ImageFile: string;      { pełna ścieżka na dysku hosta }
    AtariPath: string;      { ścieżka w obrazie, '' = katalog główny }
  end;

  { Stan wyliczania katalogu. Uchwyt oddawany menedżerowi to wskaźnik na to. }
  TWfxEnum = class
  public
    Entries: TAtariDirEntries;
    Names: TStringList;     { używane przy liście obrazów w korzeniu }
    Index: Integer;
    IsRootList: Boolean;
    constructor Create;
    destructor Destroy; override;
    function Count: Integer;
  end;

var
  GPluginNr: Integer = 0;
  GProgressProcW: TWfxProgressProcW = nil;
  GProgressProc: TWfxProgressProc = nil;
  GLogProcW: TWfxLogProcW = nil;
  GLogProc: TWfxLogProc = nil;
  GIniPath: string = '';

  { Bajty ostatnio otwartego obrazu. Menedżer woła wtyczkę wiele razy pod rząd -
    listowanie, potem osobno każda komórka dodatkowych kolumn, potem każdy plik
    do skopiowania - a każde z tych wywołań wczytywało obraz z dysku od nowa.
    Przy obrazie 16 MB i pięciu kolumnach wejście do katalogu z 24 plikami to
    było 120 wczytań, czyli prawie dwa gigabajty odczytu.

    Klucz to ścieżka razem z rozmiarem i czasem modyfikacji pliku, więc zmiana
    obrazu z zewnątrz (choćby przez atrtool) sama unieważnia cache. }
  { Menedżer plików czyta dodatkowe kolumny z osobnego wątku, więc dostęp do
    cache'ów musi być pod blokadą - inaczej dwa wątki mogłyby zobaczyć klucz
    z jednego obrazu i bajty z drugiego. }
  GCacheLock: TRTLCriticalSection;

  GImageLoads: Int64 = 0;
  GCachePath: string = '';
  GCacheBytes: TBytes = nil;
  GCacheSize: Int64 = -1;
  GCacheTime: TDateTime = 0;

  { Ostatnio wylistowany katalog. Kolumnom nie jest potrzebny cały obraz, tylko
    wpis katalogu - a menedżer pyta o pięć pól na każdy wiersz osobnym
    wywołaniem. Bez tego wejście do katalogu z 24 plikami wczytywało obraz
    120 razy. }
  GDirCacheImage: string = '';
  GDirCacheDir: string = '';
  GDirCacheSize: Int64 = -1;
  GDirCacheTime: TDateTime = 0;
  GDirCacheEntries: TAtariDirEntries = nil;

  { Kontekst trwającej operacji usuwania, zgłoszony przez FsStatusInfo.
    GDeleteOpRoot to katalog, w którym menedżer rozpoczął operację. }
  GDeleteOpActive: Boolean = False;
  GDeleteOpRoot: string = '';

{ --- pomocnicze: rozróżnienie "pusto" od "błąd" ------------------------------ }

{ FsFindFirst dla pustego katalogu zwraca nieprawidłowy uchwyt - tak samo jak
  przy błędzie. Total Commander rozróżnia te dwa przypadki po kodzie ostatniego
  błędu: ERROR_NO_MORE_FILES znaczy "katalog jest pusty" i panel po prostu
  pokazuje puste okno, cokolwiek innego znaczy "nie da się otworzyć" i wejście
  do katalogu jest odrzucane bez słowa. Double Commander jest tu pobłażliwy
  i sam uznaje nieprawidłowy uchwyt za pusty katalog - dlatego brak tego kodu
  było widać tylko w TC. }
{$IFDEF WINDOWS}
{ Deklaracja wprost z kernel32, bez włączania jednostki Windows. Ta jednostka
  przesłania nazwy z SysUtils, których tu używamy - GetEnvironmentVariable,
  FindClose - a także typ FILETIME, kolidujący z TWfxFileTime. Jedna funkcja
  zewnętrzna jest tańsza niż kwalifikowanie kilkunastu wywołań. }
procedure SetLastError(AErrorCode: LongWord); stdcall;
  external 'kernel32' name 'SetLastError';

const
  ErrorPathNotFound = 3;
  ErrorNoMoreFiles = 18;
{$ENDIF}

type
  { Jak skończyło się listowanie. Kod błędu ustawiamy dopiero w eksportowanej
    otoczce, bo na Windows zwalnianie pamięci przy wyjściu z funkcji nadpisuje
    kod ostatniego błędu - łańcuchy i obiekty lokalne finalizują się PO naszym
    SetLastError i menedżer widziałby zero. }
  TFindStatus = (fstOk, fstEmpty, fstError);

threadvar
  { Menedżer plików woła wtyczkę z wielu wątków, więc status nie może być
    wspólny. }
  GFindStatus: TFindStatus;

{ Ustawienie kodu błędu - wołane jako ostatnia instrukcja przed powrotem. }
procedure ApplyFindStatus;
begin
{$IFDEF WINDOWS}
  case GFindStatus of
    fstEmpty: SetLastError(ErrorNoMoreFiles);
    fstError: SetLastError(ErrorPathNotFound);
  end;
{$ENDIF}
end;

{ --- pomocnicze: log kolejności wywołań -------------------------------------- }

{ Ślad wywołań dopisywany do pliku obok listy obrazów. Włącza się przez samo
  utworzenie tego pliku - tak samo jak AtrWcx.log we wtyczce pakującej. Służy do
  sprawdzenia, co i w jakiej kolejności woła konkretny menedżer plików; bez
  pliku nie kosztuje nic poza jednym FileExists. }
function TracePath: string;
begin
  Result := ExtractFilePath(ResolveConfigPath) + 'AtrWfx.log';
end;

procedure Trace(const AText: string);
var
  F: TextFile;
begin
  if not FileExists(TracePath) then
    Exit;
  try
    AssignFile(F, TracePath);
    Append(F);
    try
      WriteLn(F, FormatDateTime('hh:nn:ss.zzz', Now), '  ', AText);
    finally
      CloseFile(F);
    end;
  except
    on E: Exception do
      { Log nie może przeszkodzić operacji. };
  end;
end;

{ --- pomocnicze: konfiguracja ------------------------------------------------ }

function ImageLoadCount: Int64;
begin
  Result := GImageLoads;
end;

function ResolveConfigPath: string;
var
  Home: string;
begin
  { 1. Zmienna środowiskowa - używana przez testy i przez tych, którzy chcą
       trzymać listę obrazów gdzie indziej. }
  Result := GetEnvironmentVariable('ATRWFX_CONFIG');
  if Result <> '' then
    Exit;

  { 2. Plik ini wskazany przez menedżera plików (FsSetDefaultParams). }
  if GIniPath <> '' then
    Exit(ChangeFileExt(GIniPath, '') + '-images.txt');

  { 3. Katalog domowy użytkownika. }
  Home := GetEnvironmentVariable('HOME');
  if Home = '' then
    Home := GetEnvironmentVariable('APPDATA');
  if Home = '' then
    Home := GetCurrentDir;
  Result := IncludeTrailingPathDelimiter(Home) + 'atrwfx-images.txt';
end;

procedure WriteConfigTemplate(const APath: string);
var
  F: TextFile;
begin
  try
    AssignFile(F, APath);
    Rewrite(F);
    try
      WriteLn(F, '# Lista obrazów dyskietek Atari widocznych we wtyczce.');
      WriteLn(F, '# Ten plik: ', APath);
      WriteLn(F, '# Możesz go edytować wprost z panelu: F4 na ', ConfigEntryName);
      WriteLn(F, '# Jedna pozycja na wiersz:');
      WriteLn(F, '#   - ścieżka do pliku .atr albo .xfd');
      WriteLn(F, '#   - albo ścieżka do katalogu - wtedy pokazane zostaną');
      WriteLn(F, '#     wszystkie obrazy z tego katalogu');
      WriteLn(F, '# Wiersze zaczynające się od # są pomijane.');
      WriteLn(F);
      WriteLn(F, '# Nie musisz wpisywać ścieżek ręcznie: skopiuj (F5) plik .atr');
      WriteLn(F, '# z drugiego panelu na korzeń wtyczki - ścieżka dopisze się');
      WriteLn(F, '# sama, a plik zostanie na swoim miejscu.');
      WriteLn(F, '# F8 na obrazie w korzeniu wypisuje go z tej listy (pliku na');
      WriteLn(F, '# dysku to nie dotyczy). Obrazu pokazywanego przez wpis');
      WriteLn(F, '# katalogowy tak nie wypiszesz - usuń wtedy wpis ręcznie.');
      WriteLn(F);
      WriteLn(F, '# Przykłady:');
      WriteLn(F, '# /Users/ja/Atari/obrazy');
      WriteLn(F, '# C:\Atari\gry.atr');
    finally
      CloseFile(F);
    end;
  except
    on E: Exception do
      { Brak prawa zapisu - wtyczka po prostu pokaże pusty korzeń. };
  end;
end;

{ Kopiowanie pliku bajt w bajt - listę obrazów przekazujemy menedżerowi jak
  każdy inny plik. }
function CopyFileContents(const ASource, ATarget: string): Boolean;
var
  Src, Dst: TFileStream;
begin
  Result := False;
  if not FileExists(ASource) then
    Exit;
  try
    Src := TFileStream.Create(ASource, fmOpenRead or fmShareDenyWrite);
    try
      Dst := TFileStream.Create(ATarget, fmCreate);
      try
        if Src.Size > 0 then
          Dst.CopyFrom(Src, Src.Size);
      finally
        Dst.Free;
      end;
    finally
      Src.Free;
    end;
    Result := True;
  except
    on E: Exception do
      Result := False;
  end;
end;

function IsImageExtension(const AFileName: string): Boolean;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(AFileName));
  Result := (Ext = '.atr') or (Ext = '.xfd');
end;

{ Dopisuje obraz do listy, jeśli jeszcze go tam nie ma. Ścieżkę zapisujemy tak,
  jak ją dostaliśmy - plik zostaje na swoim miejscu, rejestrujemy tylko odnośnik. }
function AppendImageToConfig(const AImageFile: string): Boolean;
var
  Config: TStringList;
  I: Integer;
  Line: string;
begin
  Result := False;
  Config := TStringList.Create;
  try
    try
      if FileExists(ResolveConfigPath) then
        Config.LoadFromFile(ResolveConfigPath)
      else
        WriteConfigTemplate(ResolveConfigPath);

      { Ta sama ścieżka dwa razy nic nie wnosi - powtórzone przeciągnięcie
        tego samego obrazu ma być bez skutku, a nie błędem. }
      for I := 0 to Config.Count - 1 do
      begin
        Line := Trim(Config[I]);
        if (Line <> '') and (Line[1] <> '#') and SameText(Line, AImageFile) then
          Exit(True);
      end;

      Config.Add(AImageFile);
      Config.SaveToFile(ResolveConfigPath);
      Result := True;
    except
      on E: Exception do
        Result := False;
    end;
  finally
    Config.Free;
  end;
end;

{ Lista obrazów: nazwa widoczna w panelu -> plik na dysku. }
{ Czy linia listy wskazuje dokładnie ten plik obrazu. Porównujemy też postać
  rozwiniętą, bo wpis bywa relatywny - ale tylko po to, żeby trafić w więcej
  przypadków; brak trafienia zawsze kończy się odmową, nigdy zgadywaniem. }
function LinePointsAtImage(const ALine, AImageFile: string): Boolean;
begin
  Result := False;
  { Wpis katalogowy nie jest kandydatem, choćby wyglądał podobnie. }
  if DirectoryExists(ALine) then
    Exit;
  if not IsImageExtension(ALine) then
    Exit;
  Result := SameText(ALine, AImageFile) or
    SameText(ExpandFileName(ALine), ExpandFileName(AImageFile));
end;

{ Czy obraz ma w liście własną linię, czyli czy da się go z niej wypisać.
  Rozstrzyga, jak zachować się wobec sprzątania menedżera: przy własnym wpisie
  potwierdzamy kasowania (nie ruszając plików), bo obraz zaraz zniknie z panelu;
  bez własnego wpisu odmawiamy, bo nic się nie zmieni i użytkownik ma prawo to
  zobaczyć. }
function ImageHasOwnEntry(const AImageFile: string): Boolean;
var
  Config: TStringList;
  I: Integer;
  Line: string;
begin
  Result := False;
  if not FileExists(ResolveConfigPath) then
    Exit;
  Config := TStringList.Create;
  try
    try
      Config.LoadFromFile(ResolveConfigPath);
      for I := 0 to Config.Count - 1 do
      begin
        Line := Trim(Config[I]);
        if (Line = '') or (Line[1] = '#') then
          Continue;
        if LinePointsAtImage(Line, AImageFile) then
          Exit(True);
      end;
    except
      on E: Exception do
        Result := False;
    end;
  finally
    Config.Free;
  end;
end;

{ Wypisuje obraz z listy - ale WYŁĄCZNIE wtedy, gdy ma w niej własną linię
  prowadzącą wprost do pliku. Wpis katalogowy obsługuje wiele obrazów naraz,
  więc jego usunięcie zabrałoby z panelu także wszystkie pozostałe; taki wpis
  zostaje nietknięty, a operacja się nie udaje. Plik na dysku nie jest ruszany
  w żadnym przypadku.

  Zwraca: rrRemoved - linia usunięta, rrFromDirectory - obraz pochodzi z wpisu
  katalogowego (nic nie zmieniono), rrError - listy nie dało się zapisać. }
function RemoveImageFromConfig(const AImageFile: string): TRemoveResult;
var
  Config: TStringList;
  I: Integer;
  Line: string;
  Hit: Boolean;

begin
  Result := rrFromDirectory;
  if not FileExists(ResolveConfigPath) then
    Exit;
  Config := TStringList.Create;
  try
    try
      Config.LoadFromFile(ResolveConfigPath);
      Hit := False;
      for I := Config.Count - 1 downto 0 do
      begin
        Line := Trim(Config[I]);
        if (Line = '') or (Line[1] = '#') then
          Continue;
        if LinePointsAtImage(Line, AImageFile) then
        begin
          Config.Delete(I);
          Hit := True;
        end;
      end;
      if not Hit then
        Exit(rrFromDirectory);
      Config.SaveToFile(ResolveConfigPath);
      Result := rrRemoved;
    except
      on E: Exception do
        Result := rrError;
    end;
  finally
    Config.Free;
  end;
end;

function LoadImageList: TStringList;
var
  Config: TStringList;
  I: Integer;
  Line, Name, Base: string;
  Rec: TSearchRec;
  Dir: string;
  Counter: Integer;

  procedure AddImage(const AFile: string);
  var
    Candidate: string;
    N: Integer;
  begin
    if not FileExists(AFile) then
      Exit;
    Base := ExtractFileName(AFile);
    Candidate := Base;
    N := 1;
    { Dwa obrazy o tej samej nazwie w różnych katalogach muszą się różnić
      w panelu, inaczej jeden zasłoni drugi. }
    while Result.IndexOfName(Candidate) >= 0 do
    begin
      Candidate := ChangeFileExt(Base, '') + '(' + IntToStr(N) + ')' +
        ExtractFileExt(Base);
      Inc(N);
    end;
    Result.Add(Candidate + '=' + AFile);
  end;

begin
  Result := TStringList.Create;
  Result.NameValueSeparator := '=';

  if not FileExists(ResolveConfigPath) then
  begin
    WriteConfigTemplate(ResolveConfigPath);
    Exit;
  end;

  Config := TStringList.Create;
  try
    try
      Config.LoadFromFile(ResolveConfigPath);
    except
      on E: Exception do
        Exit;
    end;

    for I := 0 to Config.Count - 1 do
    begin
      Line := Trim(Config[I]);
      if (Line = '') or (Line[1] = '#') then
        Continue;

      if DirectoryExists(Line) then
      begin
        Dir := IncludeTrailingPathDelimiter(Line);
        if FindFirst(Dir + '*', faAnyFile, Rec) = 0 then
        begin
          Counter := 0;
          repeat
            if ((Rec.Attr and faDirectory) = 0) and IsImageExtension(Rec.Name) then
            begin
              AddImage(Dir + Rec.Name);
              Inc(Counter);
            end;
          until (FindNext(Rec) <> 0) or (Counter > 10000);
          FindClose(Rec);
        end;
      end
      else
        AddImage(Line);
    end;
  finally
    Config.Free;
  end;
end;

{ --- pomocnicze: ścieżki ---------------------------------------------------- }

function WfxToAtariPath(const APath: string): string;
begin
  Result := StringReplace(APath, '\', '/', [rfReplaceAll]);
end;

{ Czy zgłoszona ścieżka to korzeń wtyczki - czyli lista obrazów. }
function IsPluginRoot(const APath: string): Boolean;
var
  Rest: string;
begin
  Rest := WfxToAtariPath(APath);
  while (Rest <> '') and (Rest[1] = '/') do
    Delete(Rest, 1, 1);
  while (Rest <> '') and (Rest[Length(Rest)] = '/') do
    Delete(Rest, Length(Rest), 1);
  Result := Rest = '';
end;

{ Trwa usuwanie rozpoczęte na liście obrazów. Wtedy kasowanie plików wewnątrz
  obrazu nie jest decyzją użytkownika, tylko sprzątaniem menedżera przed
  usunięciem pozycji, która w panelu wygląda na katalog. }
function DeletingFromImageList: Boolean;
begin
  Result := GDeleteOpActive and IsPluginRoot(GDeleteOpRoot);
end;

function AtariToWfxPath(const APath: string): string;
var
  I: Integer;
begin
  Result := APath;
  for I := 1 to Length(Result) do
    if Result[I] = '/' then
      Result[I] := '\';
end;

{ Rozkłada ścieżkę WFX na obraz i ścieżkę w obrazie. }
function ParsePath(const APath: string): TWfxPath;
var
  Rest, First: string;
  SlashPos: Integer;
  Images: TStringList;
  Idx: Integer;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.ImageName := '';
  Result.ImageFile := '';
  Result.AtariPath := '';

  Rest := WfxToAtariPath(APath);
  while (Rest <> '') and (Rest[1] = '/') do
    Delete(Rest, 1, 1);
  while (Rest <> '') and (Rest[Length(Rest)] = '/') do
    Delete(Rest, Length(Rest), 1);

  if Rest = '' then
  begin
    Result.Valid := True;
    Result.IsRoot := True;
    Exit;
  end;

  SlashPos := Pos('/', Rest);
  if SlashPos > 0 then
  begin
    First := Copy(Rest, 1, SlashPos - 1);
    Result.AtariPath := Copy(Rest, SlashPos + 1, MaxInt);
  end
  else
  begin
    First := Rest;
    Result.AtariPath := '';
  end;

  Images := LoadImageList;
  try
    Idx := Images.IndexOfName(First);
    if Idx < 0 then
      Exit;
    Result.Valid := True;
    Result.ImageName := First;
    Result.ImageFile := Images.ValueFromIndex[Idx];
  finally
    Images.Free;
  end;
end;

{ Otwiera system plików obrazu wskazanego ścieżką. Zwraca nil, gdy nie da się. }
{ Unieważnienie cache'u - po każdym zapisie, bo bajty na dysku przestały być
  tym, co mamy w pamięci. }
procedure DropImageCache;
begin
  EnterCriticalSection(GCacheLock);
  try
    GCachePath := '';
    GCacheBytes := nil;
    GCacheSize := -1;
    GCacheTime := 0;
    GDirCacheImage := '';
    GDirCacheDir := '';
    GDirCacheSize := -1;
    GDirCacheTime := 0;
    GDirCacheEntries := nil;
  finally
    LeaveCriticalSection(GCacheLock);
  end;
end;

{ Znacznik pliku obrazu - rozmiar i czas modyfikacji. Zmiana obrazu z zewnątrz
  (choćby przez atrtool) sama unieważnia cache. }
function ImageStamp(const AFileName: string; out ASize: Int64;
  out ATime: TDateTime): Boolean;
var
  Rec: TSearchRec;
begin
  Result := False;
  ASize := 0;
  ATime := 0;
  { Rozmiar i czas jednym odpytaniem systemu - stąd FindFirst, a nie dwa
    osobne wywołania. }
  if SysUtils.FindFirst(AFileName, faAnyFile, Rec) <> 0 then
    Exit;
  try
    ASize := Rec.Size;
    ATime := FileDateToDateTime(Rec.Time);
    Result := True;
  finally
    SysUtils.FindClose(Rec);
  end;
end;

{ Wpisy katalogu - z cache'u, gdy to ten sam katalog w niezmienionym obrazie. }
function CachedEntries(const AImageFile, ADirectory: string;
  out AEntries: TAtariDirEntries): Boolean;
var
  Size: Int64;
  Age: TDateTime;
begin
  Result := False;
  if not ImageStamp(AImageFile, Size, Age) then
    Exit;
  EnterCriticalSection(GCacheLock);
  try
    if SameText(GDirCacheImage, AImageFile) and
      SameText(GDirCacheDir, ADirectory) and (GDirCacheSize = Size) and
      (GDirCacheTime = Age) then
    begin
      AEntries := GDirCacheEntries;
      Result := True;
    end;
  finally
    LeaveCriticalSection(GCacheLock);
  end;
end;

procedure StoreEntries(const AImageFile, ADirectory: string;
  const AEntries: TAtariDirEntries);
var
  Size: Int64;
  Age: TDateTime;
begin
  if not ImageStamp(AImageFile, Size, Age) then
    Exit;
  EnterCriticalSection(GCacheLock);
  try
    GDirCacheImage := AImageFile;
    GDirCacheDir := ADirectory;
    GDirCacheSize := Size;
    GDirCacheTime := Age;
    GDirCacheEntries := AEntries;
  finally
    LeaveCriticalSection(GCacheLock);
  end;
end;

{ Bajty obrazu: z cache'u, gdy plik się nie zmienił, inaczej z dysku. }
function LoadImageBytes(const AFileName: string; out ABytes: TBytes): Boolean;
var
  Stream: TFileStream;
  Size: Int64;
  Age: TDateTime;
begin
  Result := False;
  if not FileExists(AFileName) then
    Exit;
  try
    Age := FileDateToDateTime(FileAge(AFileName));
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
    try
      Size := Stream.Size;
      EnterCriticalSection(GCacheLock);
      try
        if SameText(GCachePath, AFileName) and (GCacheSize = Size) and
          (GCacheTime = Age) and (Length(GCacheBytes) = Size) then
        begin
          ABytes := GCacheBytes;
          Exit(True);
        end;
      finally
        LeaveCriticalSection(GCacheLock);
      end;

      SetLength(ABytes, Size);
      if Size > 0 then
        Stream.ReadBuffer(ABytes[0], Size);
      Inc(GImageLoads);
    finally
      Stream.Free;
    end;

    EnterCriticalSection(GCacheLock);
    try
      GCachePath := AFileName;
      GCacheBytes := ABytes;
      GCacheSize := Size;
      GCacheTime := Age;
    finally
      LeaveCriticalSection(GCacheLock);
    end;
    Result := True;
  except
    on E: Exception do
    begin
      DropImageCache;
      Result := False;
    end;
  end;
end;

function OpenImage(const APath: TWfxPath; out AFs: TAtariFileSystem): Boolean;
var
  Bytes: TBytes;
  Stream: TBytesStream;
begin
  AFs := nil;
  Result := False;
  if not APath.Valid or APath.IsRoot or (APath.ImageFile = '') then
    Exit;
  try
    if not LoadImageBytes(APath.ImageFile, Bytes) then
      Exit;
    { Kopia na potrzeby tego wywołania: system plików pisze po swoich bajtach,
      a te w cache'u muszą zostać takie, jakie są na dysku. }
    Stream := TBytesStream.Create(Bytes);
    try
      AFs := OpenFileSystemFromStream(Stream, APath.ImageFile);
    finally
      Stream.Free;
    end;
    AFs.Image.FileName := APath.ImageFile;
      { Zapis różnicowy: na dysk idą tylko zmienione sektory. Wtyczka robi wiele
        drobnych operacji, więc odkładanie całego obrazu przy każdej z nich było
        tu najdroższą rzeczą - przy obrazie 16 MB pod maszyną wirtualną liczoną
        w minutach na plik. atrtool zostaje na bezpieczniejszej drodze przez
        plik tymczasowy. }
      AFs.Image.InPlaceWrites := True;
    Result := True;
  except
    on E: Exception do
    begin
      AFs := nil;
      Result := False;
    end;
  end;
end;

{ --- pomocnicze: czas i postęp ---------------------------------------------- }

{ TDateTime -> FILETIME. Bez jednostki Windows: liczymy 100-nanosekundowe
  jednostki od 1601-01-01, tak jak definiuje to FILETIME. }
function DateTimeToWfxFileTime(ATimestamp: TDateTime): TWfxFileTime;
const
  { Dni między 1601-01-01 a 1899-12-30 (zerem TDateTime). }
  DaysTo1899 = 109205;
  HundredNsPerDay = Int64(864000000000);
var
  Value: Int64;
begin
  if ATimestamp = 0 then
  begin
    Result.dwLowDateTime := 0;
    Result.dwHighDateTime := 0;
    Exit;
  end;
  Value := Round((ATimestamp + DaysTo1899) * HundredNsPerDay);
  Result.dwLowDateTime := LongWord(Value and $FFFFFFFF);
  Result.dwHighDateTime := LongWord((Value shr 32) and $FFFFFFFF);
end;

function WfxFileTimeToDateTime(const AValue: TWfxFileTime): TDateTime;
const
  DaysTo1899 = 109205;
  HundredNsPerDay = Int64(864000000000);
var
  Value: Int64;
begin
  Value := (Int64(AValue.dwHighDateTime) shl 32) or AValue.dwLowDateTime;
  if Value = 0 then
    Exit(0);
  Result := (Value / HundredNsPerDay) - DaysTo1899;
end;

{ Zgłoszenie postępu; False oznacza, że użytkownik przerwał operację. }
function ReportProgress(const ASource, ATarget: string;
  APercent: Integer): Boolean;
var
  S, T: WideString;
  SA, TA: AnsiString;
begin
  Result := True;
  if Assigned(GProgressProcW) then
  begin
    S := WideString(ASource);
    T := WideString(ATarget);
    Result := GProgressProcW(GPluginNr, PWideChar(S), PWideChar(T), APercent) = 0;
  end
  else if Assigned(GProgressProc) then
  begin
    SA := AnsiString(ASource);
    TA := AnsiString(ATarget);
    Result := GProgressProc(GPluginNr, PAnsiChar(SA), PAnsiChar(TA),
      APercent) = 0;
  end;
end;

procedure LogMessage(AMsgType: Integer; const AText: string);
var
  W: WideString;
  A: AnsiString;
begin
  if Assigned(GLogProcW) then
  begin
    W := WideString(AText);
    GLogProcW(GPluginNr, AMsgType, PWideChar(W));
  end
  else if Assigned(GLogProc) then
  begin
    A := AnsiString(AText);
    GLogProc(GPluginNr, AMsgType, PAnsiChar(A));
  end;
end;

{ --- TWfxEnum --------------------------------------------------------------- }

constructor TWfxEnum.Create;
begin
  inherited Create;
  Names := TStringList.Create;
  Index := 0;
end;

destructor TWfxEnum.Destroy;
begin
  Names.Free;
  inherited Destroy;
end;

function TWfxEnum.Count: Integer;
begin
  if IsRootList then
    Result := Names.Count
  else
    Result := Length(Entries);
end;

{ --- inicjalizacja ---------------------------------------------------------- }

function FsInitW(PluginNr: Integer; pProgressProc: TWfxProgressProcW;
  pLogProc: TWfxLogProcW; pRequestProc: TWfxRequestProcW): Integer; stdcall;
begin
  GPluginNr := PluginNr;
  GProgressProcW := pProgressProc;
  GLogProcW := pLogProc;
  Result := 0;
end;

function FsInit(PluginNr: Integer; pProgressProc: TWfxProgressProc;
  pLogProc: TWfxLogProc; pRequestProc: TWfxRequestProc): Integer; stdcall;
begin
  GPluginNr := PluginNr;
  GProgressProc := pProgressProc;
  GLogProc := pLogProc;
  Result := 0;
end;

procedure FsGetDefRootName(DefRootName: PAnsiChar; maxlen: Integer); stdcall;
var
  Name: AnsiString;
  Count: Integer;
begin
  Name := RootDisplayName;
  Count := Length(Name);
  if Count > maxlen - 1 then
    Count := maxlen - 1;
  Move(PAnsiChar(Name)^, DefRootName^, Count);
  DefRootName[Count] := #0;
end;

procedure FsSetDefaultParams(dps: pFsDefaultParamStruct); stdcall;
begin
  if dps <> nil then
    GIniPath := string(AnsiString(dps^.DefaultIniName));
end;

{ Zapamiętanie kontekstu operacji. Interesuje nas tylko usuwanie: katalog, w
  którym menedżer je rozpoczął, rozstrzyga, czy kolejne FsDeleteFile są wyborem
  użytkownika, czy sprzątaniem przed usunięciem obrazu z listy. }
procedure DoStatusInfo(const ARemoteDir: string; AStartEnd, AOperation: Integer);
begin
  Trace(Format('FsStatusInfo  dir="%s" startEnd=%d operacja=%d',
    [ARemoteDir, AStartEnd, AOperation]));
  if AOperation <> FS_STATUS_OP_DELETE then
    Exit;
  if AStartEnd = FS_STATUS_START then
  begin
    GDeleteOpActive := True;
    GDeleteOpRoot := ARemoteDir;
    if IsPluginRoot(ARemoteDir) then
      Trace('  usuwanie rozpoczęte na liście obrazów - tarcza włączona');
  end
  else
  begin
    GDeleteOpActive := False;
    GDeleteOpRoot := '';
  end;
end;

procedure FsStatusInfo(RemoteDir: PAnsiChar; InfoStartEnd,
  InfoOperation: Integer); stdcall;
begin
  DoStatusInfo(string(AnsiString(RemoteDir)), InfoStartEnd, InfoOperation);
end;

procedure FsStatusInfoW(RemoteDir: PWideChar; InfoStartEnd,
  InfoOperation: Integer); stdcall;
begin
  DoStatusInfo(string(WideString(RemoteDir)), InfoStartEnd, InfoOperation);
end;

function FsDisconnectW(DisconnectRoot: PWideChar): Boolean; stdcall;
begin
  Result := True;
end;

function FsDisconnect(DisconnectRoot: PAnsiChar): Boolean; stdcall;
begin
  Result := True;
end;

{ --- listowanie ------------------------------------------------------------- }

procedure FillFindDataW(const AEntry: TAtariDirEntry;
  var AFindData: tWin32FindDataW);
var
  Name: WideString;
  Count: Integer;
begin
  FillChar(AFindData, SizeOf(AFindData), 0);

  if AEntry.IsDirectory then
    AFindData.dwFileAttributes := FILE_ATTRIBUTE_DIRECTORY
  else
    AFindData.dwFileAttributes := FILE_ATTRIBUTE_NORMAL;
  if afLocked in AEntry.Attrs then
    AFindData.dwFileAttributes := AFindData.dwFileAttributes or
      FILE_ATTRIBUTE_READONLY;
  if afHidden in AEntry.Attrs then
    AFindData.dwFileAttributes := AFindData.dwFileAttributes or
      FILE_ATTRIBUTE_HIDDEN;

  AFindData.nFileSizeLow := LongWord(AEntry.Size and $FFFFFFFF);
  AFindData.nFileSizeHigh := LongWord(AEntry.Size shr 32);

  if AEntry.HasTimestamp then
  begin
    AFindData.ftLastWriteTime := DateTimeToWfxFileTime(AEntry.Timestamp);
    AFindData.ftCreationTime := AFindData.ftLastWriteTime;
    AFindData.ftLastAccessTime := AFindData.ftLastWriteTime;
  end;

  Name := WideString(AEntry.Name);
  Count := Length(Name);
  if Count > WfxMaxPath - 1 then
    Count := WfxMaxPath - 1;
  if Count > 0 then
    Move(PWideChar(Name)^, AFindData.cFileName[0], Count * SizeOf(WideChar));
  AFindData.cFileName[Count] := #0;
end;

procedure FillRootEntryW(const AName: string; const AFile: string;
  var AFindData: tWin32FindDataW);
var
  Name: WideString;
  Count: Integer;
  Rec: TSearchRec;
begin
  FillChar(AFindData, SizeOf(AFindData), 0);
  { Każdy obraz jest w panelu katalogiem; lista obrazów jest zwykłym plikiem. }
  if SameText(AName, ConfigEntryName) then
    AFindData.dwFileAttributes := FILE_ATTRIBUTE_NORMAL
  else
    AFindData.dwFileAttributes := FILE_ATTRIBUTE_DIRECTORY;

  if FindFirst(AFile, faAnyFile, Rec) = 0 then
  begin
    AFindData.nFileSizeLow := LongWord(Rec.Size and $FFFFFFFF);
    AFindData.nFileSizeHigh := LongWord(Rec.Size shr 32);
    AFindData.ftLastWriteTime := DateTimeToWfxFileTime(FileDateToDateTime(Rec.Time));
    AFindData.ftCreationTime := AFindData.ftLastWriteTime;
    AFindData.ftLastAccessTime := AFindData.ftLastWriteTime;
    FindClose(Rec);
  end;

  Name := WideString(AName);
  Count := Length(Name);
  if Count > WfxMaxPath - 1 then
    Count := WfxMaxPath - 1;
  if Count > 0 then
    Move(PWideChar(Name)^, AFindData.cFileName[0], Count * SizeOf(WideChar));
  AFindData.cFileName[Count] := #0;
end;

function DoFindFirstW(Path: PWideChar;
  var FindData: tWin32FindDataW): TWfxHandle;
var
  Parsed: TWfxPath;
  Enum: TWfxEnum;
  Fs: TAtariFileSystem;
  Images: TStringList;
  I: Integer;
begin
  Result := WfxInvalidHandle;
  GFindStatus := fstError;
  Parsed := ParsePath(string(WideString(Path)));
  if not Parsed.Valid then
    Exit;

  Enum := TWfxEnum.Create;
  try
    if Parsed.IsRoot then
    begin
      Enum.IsRootList := True;

      { Pierwszy wpis to zawsze lista obrazów - także gdy jest pusta, bo wtedy
        jest najbardziej potrzebna. }
      if not FileExists(ResolveConfigPath) then
        WriteConfigTemplate(ResolveConfigPath);
      Enum.Names.Add(ConfigEntryName + '=' + ResolveConfigPath);

      Images := LoadImageList;
      try
        for I := 0 to Images.Count - 1 do
          Enum.Names.Add(Images[I]);
      finally
        Images.Free;
      end;

      if Enum.Names.Count = 1 then
        LogMessage(msgtype_details,
          'Lista obrazów jest pusta - dopisz ścieżki w ' + ConfigEntryName +
          ' (F4), plik leży w ' + ResolveConfigPath);

      FillRootEntryW(Enum.Names.Names[0], Enum.Names.ValueFromIndex[0], FindData);
    end
    else
    begin
      if not OpenImage(Parsed, Fs) then
        Exit;
      try
        Enum.Entries := Fs.ListDirectory(Parsed.AtariPath);
      finally
        Fs.Free;
      end;
      if Length(Enum.Entries) = 0 then
      begin
        { Świeżo założony katalog jest pusty i musi dać się w niego wejść. }
        Enum.Free;
        GFindStatus := fstEmpty;
        Exit;
      end;
      FillFindDataW(Enum.Entries[0], FindData);
    end;

    Enum.Index := 1;
    Result := TWfxHandle(Enum);
    GFindStatus := fstOk;
  except
    on E: Exception do
    begin
      Enum.Free;
      GFindStatus := fstError;
      Result := WfxInvalidHandle;
    end;
  end;
end;

{ Otoczka bez zmiennych zarządzanych: jej zakończenie nie zwalnia pamięci, więc
  ustawiony tu kod błędu dotrwa do menedżera. }
function FsFindFirstW(Path: PWideChar; var FindData: tWin32FindDataW): TWfxHandle;
  stdcall;
begin
  Result := DoFindFirstW(Path, FindData);
  ApplyFindStatus;
end;

function FsFindNextW(Hdl: TWfxHandle; var FindData: tWin32FindDataW): Boolean;
  stdcall;
var
  Enum: TWfxEnum;
begin
  Result := False;
  Enum := TWfxEnum(Pointer(Hdl));
  if Enum = nil then
    Exit;
  if Enum.Index >= Enum.Count then
    Exit;

  if Enum.IsRootList then
    FillRootEntryW(Enum.Names.Names[Enum.Index],
      Enum.Names.ValueFromIndex[Enum.Index], FindData)
  else
    FillFindDataW(Enum.Entries[Enum.Index], FindData);

  Inc(Enum.Index);
  Result := True;
end;

function FsFindClose(Hdl: TWfxHandle): Integer; stdcall;
var
  Enum: TWfxEnum;
begin
  Enum := TWfxEnum(Pointer(Hdl));
  if Enum <> nil then
    Enum.Free;
  Result := 0;
end;

{ Wersje ANSI listowania - Double Commander i Total Commander wołają wariant
  Unicode, ale interfejs wymaga obu. }
function DoFindFirstA(Path: PAnsiChar;
  var FindData: tWin32FindData): TWfxHandle;
var
  Wide: tWin32FindDataW;
  W: WideString;
  Ansi: AnsiString;
  Count: Integer;
begin
  W := WideString(string(AnsiString(Path)));
  Result := DoFindFirstW(PWideChar(W), Wide);
  if Result = WfxInvalidHandle then
    Exit;
  Move(Wide, FindData, SizeOf(FindData) - SizeOf(FindData.cFileName) -
    SizeOf(FindData.cAlternateFileName));
  Ansi := AnsiString(string(WideString(Wide.cFileName)));
  Count := Length(Ansi);
  if Count > WfxMaxPath - 1 then
    Count := WfxMaxPath - 1;
  FillChar(FindData.cFileName, SizeOf(FindData.cFileName), 0);
  if Count > 0 then
    Move(PAnsiChar(Ansi)^, FindData.cFileName[0], Count);
end;

{ Otoczka bez zmiennych zarządzanych - patrz komentarz przy TFindStatus. }
function FsFindFirst(Path: PAnsiChar; var FindData: tWin32FindData): TWfxHandle;
  stdcall;
begin
  Result := DoFindFirstA(Path, FindData);
  ApplyFindStatus;
end;

function FsFindNext(Hdl: TWfxHandle; var FindData: tWin32FindData): Boolean;
  stdcall;
var
  Wide: tWin32FindDataW;
  Ansi: AnsiString;
  Count: Integer;
begin
  Result := FsFindNextW(Hdl, Wide);
  if not Result then
    Exit;
  Move(Wide, FindData, SizeOf(FindData) - SizeOf(FindData.cFileName) -
    SizeOf(FindData.cAlternateFileName));
  Ansi := AnsiString(string(WideString(Wide.cFileName)));
  Count := Length(Ansi);
  if Count > WfxMaxPath - 1 then
    Count := WfxMaxPath - 1;
  FillChar(FindData.cFileName, SizeOf(FindData.cFileName), 0);
  if Count > 0 then
    Move(PAnsiChar(Ansi)^, FindData.cFileName[0], Count);
end;

{ --- kopiowanie z obrazu ---------------------------------------------------- }

{ Czy ścieżka wskazuje pozycję wprost w korzeniu wtyczki (bez obrazu w środku).
  Tam trafiają obrazy przeciągane z drugiego panelu. }
function IsRootLevelTarget(const APath: string): Boolean;
var
  Rest: string;
begin
  Rest := WfxToAtariPath(APath);
  while (Rest <> '') and (Rest[1] = '/') do
    Delete(Rest, 1, 1);
  while (Rest <> '') and (Rest[Length(Rest)] = '/') do
    Delete(Rest, Length(Rest), 1);
  Result := (Rest <> '') and (Pos('/', Rest) = 0) and
    not SameText(Rest, ConfigEntryName);
end;

{ Czy ścieżka wskazuje wirtualny plik z listą obrazów w korzeniu. }
function IsConfigEntry(const APath: string): Boolean;
var
  Rest: string;
begin
  Rest := WfxToAtariPath(APath);
  while (Rest <> '') and (Rest[1] = '/') do
    Delete(Rest, 1, 1);
  Result := SameText(Rest, ConfigEntryName);
end;

function DoGetFile(const ARemote, ALocal: string; ACopyFlags: Integer): Integer;
var
  Parsed: TWfxPath;
  Fs: TAtariFileSystem;
  Data: TBytes;
  Stream: TFileStream;
  Entry: TAtariDirEntry;
begin
  { Lista obrazów: podglądana F3 i edytowana F4 jak zwykły plik tekstowy. }
  if IsConfigEntry(ARemote) then
  begin
    if FileExists(ALocal) and ((ACopyFlags and FS_COPYFLAGS_OVERWRITE) = 0) then
      Exit(FS_FILE_EXISTS);
    if not FileExists(ResolveConfigPath) then
      WriteConfigTemplate(ResolveConfigPath);
    try
      if not CopyFileContents(ResolveConfigPath, ALocal) then
        Exit(FS_FILE_WRITEERROR);
      Exit(FS_FILE_OK);
    except
      on E: Exception do
        Exit(FS_FILE_WRITEERROR);
    end;
  end;

  Parsed := ParsePath(ARemote);
  if not Parsed.Valid or Parsed.IsRoot or (Parsed.AtariPath = '') then
    Exit(FS_FILE_NOTFOUND);

  if FileExists(ALocal) and ((ACopyFlags and FS_COPYFLAGS_OVERWRITE) = 0) then
    Exit(FS_FILE_EXISTS);

  if not OpenImage(Parsed, Fs) then
    Exit(FS_FILE_NOTFOUND);
  try
    try
      if not Fs.FindEntry(Parsed.AtariPath, Entry) then
        Exit(FS_FILE_NOTFOUND);
      if Entry.IsDirectory then
        Exit(FS_FILE_NOTSUPPORTED);

      Data := Fs.ReadFile(Parsed.AtariPath);

      if not ReportProgress(ARemote, ALocal, 0) then
        Exit(FS_FILE_USERABORT);

      Stream := TFileStream.Create(ALocal, fmCreate);
      try
        if Length(Data) > 0 then
          Stream.WriteBuffer(Data[0], Length(Data));
      finally
        Stream.Free;
      end;

      { Data pliku na dysku hosta zgodna z tą w obrazie - o ile FS ją miał. }
      if Entry.HasTimestamp then
        FileSetDate(ALocal, DateTimeToFileDate(Entry.Timestamp));

      if not ReportProgress(ARemote, ALocal, 100) then
        Exit(FS_FILE_USERABORT);
      Result := FS_FILE_OK;
    except
      on E: EAtariFsNotFound do
        Result := FS_FILE_NOTFOUND;
      on E: EAtariFsError do
        Result := FS_FILE_READERROR;
      on E: Exception do
        Result := FS_FILE_WRITEERROR;
    end;
  finally
    Fs.Free;
  end;
end;

function FsGetFileW(RemoteName, LocalName: PWideChar; CopyFlags: Integer;
  RemoteInfo: pRemoteInfo): Integer; stdcall;
begin
  Result := DoGetFile(string(WideString(RemoteName)),
    string(WideString(LocalName)), CopyFlags);
end;

function FsGetFile(RemoteName, LocalName: PAnsiChar; CopyFlags: Integer;
  RemoteInfo: pRemoteInfo): Integer; stdcall;
begin
  Result := DoGetFile(string(AnsiString(RemoteName)),
    string(AnsiString(LocalName)), CopyFlags);
end;

{ --- kopiowanie do obrazu --------------------------------------------------- }

function DoPutFile(const ALocal, ARemote: string; ACopyFlags: Integer): Integer;
var
  Parsed: TWfxPath;
  Fs: TAtariFileSystem;
  Data: TBytes;
  Stream: TFileStream;
  Parent, Name, Target, Leaf: string;
  Entry: TAtariDirEntry;
  Age: TDateTime;
begin
  if not FileExists(ALocal) then
    Exit(FS_FILE_NOTFOUND);

  { Zapisana lista obrazów wraca na dysk - po odświeżeniu panelu widać nowe
    obrazy. }
  if IsConfigEntry(ARemote) then
  begin
    try
      if not CopyFileContents(ALocal, ResolveConfigPath) then
        Exit(FS_FILE_WRITEERROR);
      Exit(FS_FILE_OK);
    except
      on E: Exception do
        Exit(FS_FILE_WRITEERROR);
    end;
  end;

  { Przeciągnięcie obrazu na korzeń wtyczki dopisuje go do listy. Plik zostaje
    tam, gdzie był - rejestrujemy tylko ścieżkę, więc nie ma mowy o duplikowaniu
    kilkunastu megabajtów. }
  if IsRootLevelTarget(ARemote) then
  begin
    if not IsImageExtension(ALocal) then
    begin
      LogMessage(msgtype_importanterror,
        'Do listy obrazów można dodać tylko pliki .atr i .xfd: ' +
        ExtractFileName(ALocal));
      Exit(FS_FILE_NOTSUPPORTED);
    end;
    { Przenoszenie nie ma tu sensu: nic nie kopiujemy, więc usunięcie pliku
      źródłowego skasowałoby obraz. Lepiej odmówić niż zrobić coś innego, niż
      użytkownik poprosił. }
    if (ACopyFlags and FS_COPYFLAGS_MOVE) <> 0 then
    begin
      LogMessage(msgtype_importanterror,
        'Obraz można do listy tylko skopiować (F5), nie przenieść (F6)');
      Exit(FS_FILE_NOTSUPPORTED);
    end;
    if AppendImageToConfig(ExpandFileName(ALocal)) then
    begin
      LogMessage(msgtype_details, 'Dodano do listy obrazów: ' + ALocal);
      Exit(FS_FILE_OK);
    end;
    Exit(FS_FILE_WRITEERROR);
  end;

  Parsed := ParsePath(ARemote);
  if not Parsed.Valid or Parsed.IsRoot or (Parsed.AtariPath = '') then
    Exit(FS_FILE_NOTFOUND);

  if not OpenImage(Parsed, Fs) then
    Exit(FS_FILE_WRITEERROR);
  try
    try
      { Nazwa z hosta prawie nigdy nie jest nazwą 8.3 - reguły zna system
        plików obrazu. }
      if not SplitPathParent(Parsed.AtariPath, Parent, Name) then
        Exit(FS_FILE_WRITEERROR);
      Leaf := Fs.MakeValidName(Name);
      Target := CombineAtariPath(Parent, Leaf);

      { Nazwa 8.3 jest czystą funkcją nazwy z dysku, więc powtórne skopiowanie
        tego samego pliku trafia w ten sam plik w obrazie - pytanie o nadpisanie
        dotyczy właściwej rzeczy. Ale po samej nazwie nie zawsze widać, z czego
        powstała (indeks ze skrótu), więc mówimy to wprost w logu menedżera. }
      if not SameText(Leaf, Name) then
        LogMessage(msgtype_details, Format('nazwa: %s -> %s', [Name, Leaf]));

      if Fs.FindEntry(Target, Entry) and
        ((ACopyFlags and FS_COPYFLAGS_OVERWRITE) = 0) then
        Exit(FS_FILE_EXISTS);

      Stream := TFileStream.Create(ALocal, fmOpenRead or fmShareDenyWrite);
      try
        Data := nil;
        SetLength(Data, Stream.Size);
        if Stream.Size > 0 then
          Stream.ReadBuffer(Data[0], Stream.Size);
      finally
        Stream.Free;
      end;

      if not ReportProgress(ALocal, ARemote, 0) then
        Exit(FS_FILE_USERABORT);

      Fs.WriteFile(Target, Data, True);

      { Zachowanie daty pliku z dysku - SpartaDOS ją przechowuje, DOS 2.x nie. }
      Age := 0;
      if FileAge(ALocal) <> -1 then
        Age := FileDateToDateTime(FileAge(ALocal));
      if Age <> 0 then
        Fs.SetTimestamp(Target, Age);

      Fs.Save;
      DropImageCache;

      if (ACopyFlags and FS_COPYFLAGS_MOVE) <> 0 then
        SysUtils.DeleteFile(ALocal);

      if not ReportProgress(ALocal, ARemote, 100) then
        Exit(FS_FILE_USERABORT);
      Result := FS_FILE_OK;
    except
      on E: EAtariFsFull do
        Result := FS_FILE_WRITEERROR;
      on E: EAtariFsError do
        Result := FS_FILE_WRITEERROR;
      on E: Exception do
        Result := FS_FILE_READERROR;
    end;
  finally
    Fs.Free;
  end;
end;

function FsPutFileW(LocalName, RemoteName: PWideChar;
  CopyFlags: Integer): Integer; stdcall;
begin
  Result := DoPutFile(string(WideString(LocalName)),
    string(WideString(RemoteName)), CopyFlags);
end;

function FsPutFile(LocalName, RemoteName: PAnsiChar;
  CopyFlags: Integer): Integer; stdcall;
begin
  Result := DoPutFile(string(AnsiString(LocalName)),
    string(AnsiString(RemoteName)), CopyFlags);
end;

{ --- zmiana nazwy i przenoszenie w obrazie ---------------------------------- }

function DoRenMovFile(const AOld, ANew: string;
  AMove, AOverwrite: Boolean): Integer;
var
  OldParsed, NewParsed: TWfxPath;
  Fs: TAtariFileSystem;
  OldParent, OldName, NewParent, NewName, Target: string;
  Entry: TAtariDirEntry;
  Data: TBytes;
begin
  OldParsed := ParsePath(AOld);
  NewParsed := ParsePath(ANew);
  if not OldParsed.Valid or not NewParsed.Valid then
    Exit(FS_FILE_NOTFOUND);
  if OldParsed.IsRoot or NewParsed.IsRoot then
    Exit(FS_FILE_NOTSUPPORTED);

  { Przenoszenie między dwoma różnymi obrazami menedżer plików rozwiązuje sam,
    przez pobranie i wysłanie pliku. }
  if not SameText(OldParsed.ImageFile, NewParsed.ImageFile) then
    Exit(FS_FILE_NOTSUPPORTED);

  if not OpenImage(OldParsed, Fs) then
    Exit(FS_FILE_NOTFOUND);
  try
    try
      if not Fs.FindEntry(OldParsed.AtariPath, Entry) then
        Exit(FS_FILE_NOTFOUND);
      if Entry.IsDirectory then
        { Katalogi menedżer plików przenosi sam: tworzy nowy, przenosi
          zawartość, usuwa stary. }
        Exit(FS_FILE_NOTSUPPORTED);

      if not SplitPathParent(OldParsed.AtariPath, OldParent, OldName) then
        Exit(FS_FILE_NOTFOUND);
      if not SplitPathParent(NewParsed.AtariPath, NewParent, NewName) then
        Exit(FS_FILE_WRITEERROR);

      NewName := Fs.MakeValidName(NewName);
      Target := CombineAtariPath(NewParent, NewName);

      if Fs.FindEntry(Target, Entry) and not AOverwrite then
        Exit(FS_FILE_EXISTS);

      if NormalizePath(OldParent) = NormalizePath(NewParent) then
      begin
        { Ta sama gałąź katalogu - wystarczy podmienić nazwę we wpisie. }
        if AMove then
          Fs.Rename(OldParsed.AtariPath, Target)
        else
        begin
          Data := Fs.ReadFile(OldParsed.AtariPath);
          Fs.WriteFile(Target, Data, True);
        end;
      end
      else
      begin
        { Inny katalog: przepisujemy plik i - przy przenoszeniu - usuwamy stary.
          Rdzeń nie ma dziś przenoszenia wpisu między katalogami, a przepisanie
          danych jest poprawne i bezpieczne. }
        Data := Fs.ReadFile(OldParsed.AtariPath);
        Fs.WriteFile(Target, Data, True);
        if AMove then
          Fs.DeleteFile(OldParsed.AtariPath);
      end;

      Fs.Save;
      DropImageCache;
      Result := FS_FILE_OK;
    except
      on E: EAtariFsFull do
        Result := FS_FILE_WRITEERROR;
      on E: EAtariFsNotFound do
        Result := FS_FILE_NOTFOUND;
      on E: EAtariFsError do
        Result := FS_FILE_WRITEERROR;
      on E: Exception do
        Result := FS_FILE_WRITEERROR;
    end;
  finally
    Fs.Free;
  end;
end;

function FsRenMovFileW(OldName, NewName: PWideChar; Move, OverWrite: Boolean;
  RemoteInfo: pRemoteInfo): Integer; stdcall;
begin
  Result := DoRenMovFile(string(WideString(OldName)),
    string(WideString(NewName)), Move, OverWrite);
end;

function FsRenMovFile(OldName, NewName: PAnsiChar; Move, OverWrite: Boolean;
  RemoteInfo: pRemoteInfo): Integer; stdcall;
begin
  Result := DoRenMovFile(string(AnsiString(OldName)),
    string(AnsiString(NewName)), Move, OverWrite);
end;

{ --- usuwanie i katalogi ---------------------------------------------------- }

function DoDeleteFile(const ARemote: string): Boolean;
var
  Parsed: TWfxPath;
  Fs: TAtariFileSystem;
  Entry: TAtariDirEntry;
begin
  Result := False;
  Trace('FsDeleteFile  ' + ARemote);
  { Lista obrazów jest konfiguracją, nie plikiem do usunięcia z panelu. }
  if IsConfigEntry(ARemote) then
    Exit;
  Parsed := ParsePath(ARemote);
  if not Parsed.Valid or Parsed.IsRoot or (Parsed.AtariPath = '') then
    Exit;

  { Tarcza: usuwanie rozpoczęte na liście obrazów, a cel leży wewnątrz obrazu.
    Menedżer nie ma w API rekurencyjnego usuwania, więc przed usunięciem
    pozycji, która w panelu wygląda na katalog, kasuje jej zawartość plik po
    pliku. Bez tej odmowy F8 na obrazie czyściłby dyskietkę do zera, razem
    z DOS-em - zmierzone w Double Commanderze. Kasowanie plików, które
    użytkownik naprawdę wybrał, przychodzi z operacją rozpoczętą w obrazie
    i przechodzi tędy bez przeszkód. }
  if DeletingFromImageList then
  begin
    { Pliku nie ruszamy w żadnym wariancie. Różni się tylko odpowiedź:

      - obraz ma własny wpis -> potwierdzamy. Menedżer po tych kasowaniach
        zawoła FsRemoveDir, my wypiszemy obraz z listy i zniknie on z panelu,
        więc nikt nie zobaczy stanu, który by tej odpowiedzi przeczył. Odmowa
        dawała tu okno błędu na każdy plik osobno - przy kilkunastu plikach
        gest zamieniał się w klikanie "pomiń wszystkie";
      - obraz pochodzi z wpisu katalogowego -> odmawiamy, bo końcowe
        FsRemoveDir też odmówi i nic się nie zmieni. Wtedy komunikat jest
        uczciwą informacją, a nie hałasem. }
    Result := ImageHasOwnEntry(Parsed.ImageFile);
    if Result then
      Trace('  pominięte (obraz idzie do wypisania z listy): ' + Parsed.AtariPath)
    else
      Trace('  ODMOWA: obraz bez własnego wpisu, nic się nie zmieni');
    Exit;
  end;
  if not OpenImage(Parsed, Fs) then
    Exit;
  try
    try
      if not Fs.FindEntry(Parsed.AtariPath, Entry) then
        Exit;
      if Entry.IsDirectory then
        Exit;
      if afLocked in Entry.Attrs then
        Fs.SetLocked(Parsed.AtariPath, False);
      Fs.DeleteFile(Parsed.AtariPath);
      Fs.Save;
      DropImageCache;
      Result := True;
    except
      on E: Exception do
        Result := False;
    end;
  finally
    Fs.Free;
  end;
end;

function FsDeleteFileW(RemoteName: PWideChar): Boolean; stdcall;
begin
  Result := DoDeleteFile(string(WideString(RemoteName)));
end;

function FsDeleteFile(RemoteName: PAnsiChar): Boolean; stdcall;
begin
  Result := DoDeleteFile(string(AnsiString(RemoteName)));
end;

function DoRemoveDir(const ARemote: string): Boolean;
var
  Parsed: TWfxPath;
  Fs: TAtariFileSystem;
begin
  Result := False;
  Trace('FsRemoveDir   ' + ARemote);
  Parsed := ParsePath(ARemote);

  { Obraz w korzeniu: pozycja listy, która w panelu wygląda na katalog. Wypisać
    ją z listy wolno tylko wtedy, gdy menedżer zgłosił przez FsStatusInfo, że
    usuwanie rozpoczęto właśnie na liście - bo tylko wtedy tarcza w DoDeleteFile
    była aktywna i zawartość dyskietki jest nietknięta. Menedżer, który
    FsStatusInfo nie woła, dostaje odmowę: lepiej brak wygody niż pusty obraz. }
  if Parsed.Valid and not Parsed.IsRoot and (Parsed.AtariPath = '') then
  begin
    if not DeletingFromImageList then
    begin
      Trace('  ODMOWA: brak sygnału FsStatusInfo o usuwaniu z listy');
      LogMessage(msgtype_importanterror,
        'Ten menedżer plików nie zgłasza początku operacji usuwania, więc ' +
        'obrazu nie da się bezpiecznie wypisać z listy. Usuń wpis edytując ' +
        ConfigEntryName + ' (F4).');
      Exit;
    end;
    case RemoveImageFromConfig(Parsed.ImageFile) of
      rrRemoved:
        begin
          Trace('  wypisano z listy: ' + Parsed.ImageFile);
          LogMessage(msgtype_details,
            'Wypisano z listy obrazów (plik na dysku i jego zawartość ' +
            'nietknięte): ' + Parsed.ImageFile);
          Result := True;
        end;
      rrFromDirectory:
        begin
          Trace('  ODMOWA: obraz pochodzi z wpisu katalogowego');
          LogMessage(msgtype_importanterror,
            'Ten obraz nie ma własnego wpisu - pokazuje go wpis katalogowy, ' +
            'obsługujący także inne obrazy. Nic nie zmieniono; usuń wpis ' +
            'katalogowy ręcznie w ' + ConfigEntryName + ', jeśli tego chcesz.');
        end;
      rrError:
        LogMessage(msgtype_importanterror,
          'Nie udało się zapisać listy obrazów: ' + ResolveConfigPath);
    end;
    Exit;
  end;

  if not Parsed.Valid or Parsed.IsRoot or (Parsed.AtariPath = '') then
    Exit;

  { Podkatalog wewnątrz obrazu, ale w trakcie usuwania rozpoczętego na liście:
    menedżer schodzi w głąb drzewa, więc trafia i tutaj. Tak samo jak przy
    plikach - nie ruszamy niczego, a odpowiadamy tak, żeby nie mnożyć okien
    błędu, gdy obraz i tak zniknie z listy. }
  if DeletingFromImageList then
  begin
    Result := ImageHasOwnEntry(Parsed.ImageFile);
    if Result then
      Trace('  pominięty podkatalog (obraz idzie do wypisania): ' +
        Parsed.AtariPath)
    else
      Trace('  ODMOWA podkatalogu: obraz bez własnego wpisu');
    Exit;
  end;

  { Zwykły katalog wewnątrz obrazu. Nie usuwamy rekurencyjnie - menedżer sam
    kasuje zawartość, co użytkownik potwierdził w DC. }
  if not OpenImage(Parsed, Fs) then
    Exit;
  try
    try
      Fs.RemoveDirectory(Parsed.AtariPath);
      Fs.Save;
      DropImageCache;
      Result := True;
    except
      on E: Exception do
        Result := False;
    end;
  finally
    Fs.Free;
  end;
end;

function FsRemoveDirW(RemoteName: PWideChar): Boolean; stdcall;
begin
  Result := DoRemoveDir(string(WideString(RemoteName)));
end;

function FsRemoveDir(RemoteName: PAnsiChar): Boolean; stdcall;
begin
  Result := DoRemoveDir(string(AnsiString(RemoteName)));
end;

function DoMkDir(const APath: string): Boolean;
var
  Parsed: TWfxPath;
  Fs: TAtariFileSystem;
  Parent, Name, Target: string;
begin
  Result := False;
  Parsed := ParsePath(APath);
  if not Parsed.Valid or Parsed.IsRoot or (Parsed.AtariPath = '') then
    Exit;
  if not OpenImage(Parsed, Fs) then
    Exit;
  try
    try
      if not SplitPathParent(Parsed.AtariPath, Parent, Name) then
        Exit;
      Target := CombineAtariPath(Parent, Fs.MakeValidName(Name));
      Fs.CreateDirectory(Target);
      Fs.Save;
      DropImageCache;
      Result := True;
    except
      on E: Exception do
        Result := False;
    end;
  finally
    Fs.Free;
  end;
end;

function FsMkDirW(Path: PWideChar): Boolean; stdcall;
begin
  Result := DoMkDir(string(WideString(Path)));
end;

function FsMkDir(Path: PAnsiChar): Boolean; stdcall;
begin
  Result := DoMkDir(string(AnsiString(Path)));
end;

{ --- atrybuty i daty -------------------------------------------------------- }

function DoSetAttr(const ARemote: string; ANewAttr: Integer): Boolean;
var
  Parsed: TWfxPath;
  Fs: TAtariFileSystem;
begin
  Result := False;
  Parsed := ParsePath(ARemote);
  if not Parsed.Valid or Parsed.IsRoot or (Parsed.AtariPath = '') then
    Exit;
  if not OpenImage(Parsed, Fs) then
    Exit;
  try
    try
      { Z atrybutów Windows sensownie mapuje się tylko "tylko do odczytu" -
        na atarowską blokadę pliku. }
      Fs.SetLocked(Parsed.AtariPath,
        (ANewAttr and FILE_ATTRIBUTE_READONLY) <> 0);
      Fs.Save;
      DropImageCache;
      Result := True;
    except
      on E: Exception do
        Result := False;
    end;
  finally
    Fs.Free;
  end;
end;

function FsSetAttrW(RemoteName: PWideChar; NewAttr: Integer): Boolean; stdcall;
begin
  Result := DoSetAttr(string(WideString(RemoteName)), NewAttr);
end;

function FsSetAttr(RemoteName: PAnsiChar; NewAttr: Integer): Boolean; stdcall;
begin
  Result := DoSetAttr(string(AnsiString(RemoteName)), NewAttr);
end;

function DoSetTime(const ARemote: string; ALastWrite: PWfxFileTime): Boolean;
var
  Parsed: TWfxPath;
  Fs: TAtariFileSystem;
  Stamp: TDateTime;
begin
  Result := False;
  if ALastWrite = nil then
    Exit;
  Parsed := ParsePath(ARemote);
  if not Parsed.Valid or Parsed.IsRoot or (Parsed.AtariPath = '') then
    Exit;
  if not OpenImage(Parsed, Fs) then
    Exit;
  try
    try
      Stamp := WfxFileTimeToDateTime(ALastWrite^);
      if Stamp = 0 then
        Exit;
      { DOS 2.x nie ma pola daty - SetTimestamp zwróci wtedy False i menedżer
        plików dowie się, że tego nie zrobiliśmy. }
      Result := Fs.SetTimestamp(Parsed.AtariPath, Stamp);
      if Result then
        Fs.Save;
        DropImageCache;
    except
      on E: Exception do
        Result := False;
    end;
  finally
    Fs.Free;
  end;
end;

function FsSetTimeW(RemoteName: PWideChar; CreationTime, LastAccessTime,
  LastWriteTime: PWfxFileTime): Boolean; stdcall;
begin
  Result := DoSetTime(string(WideString(RemoteName)), LastWriteTime);
end;

function FsSetTime(RemoteName: PAnsiChar; CreationTime, LastAccessTime,
  LastWriteTime: PWfxFileTime): Boolean; stdcall;
begin
  Result := DoSetTime(string(AnsiString(RemoteName)), LastWriteTime);
end;

{ --- uruchamianie ----------------------------------------------------------- }

function DoExecuteFile(const ARemote, AVerb: string): Integer;
var
  Parsed: TWfxPath;
begin
  Parsed := ParsePath(ARemote);
  if not Parsed.Valid then
    Exit(FS_EXEC_ERROR);

  if SameText(AVerb, 'open') then
    { Menedżer plików ma pobrać plik do katalogu tymczasowego i otworzyć go
      skojarzonym programem - dokładnie to, czego oczekuje użytkownik po Enter. }
    Result := FS_EXEC_YOURSELF
  else
    Result := FS_EXEC_ERROR;
end;

function FsExecuteFileW(MainWin: TWfxHandle; RemoteName, Verb: PWideChar): Integer;
  stdcall;
begin
  Result := DoExecuteFile(string(WideString(RemoteName)),
    string(WideString(Verb)));
end;

function FsExecuteFile(MainWin: TWfxHandle; RemoteName, Verb: PAnsiChar): Integer;
  stdcall;
begin
  Result := DoExecuteFile(string(AnsiString(RemoteName)),
    string(AnsiString(Verb)));
end;

{ --- własne kolumny --------------------------------------------------------- }

const
  { Kolumny widoczne w panelu poza standardowymi. Tego właśnie nie da się
    zrobić we wtyczce pakującej. }
  FieldNames: array [0 .. 4] of string = (
    'Sektor startowy',
    'Sektorow',
    'System plikow',
    'Linki 16-bit',
    'Atrybuty Atari');
  FieldTypes: array [0 .. 4] of Integer = (
    ft_numeric_32,
    ft_numeric_32,
    ft_stringw,
    ft_boolean,
    ft_stringw);

procedure CopyToAnsi(const AText: string; ADest: PAnsiChar; AMaxLen: Integer);
var
  Ansi: AnsiString;
  Count: Integer;
begin
  { Wtyczka nie ma prawa wywalić menedżera plików, więc nie zakładamy, że bufor
    zawsze istnieje. }
  if (ADest = nil) or (AMaxLen <= 0) then
    Exit;
  Ansi := AnsiString(AText);
  Count := Length(Ansi);
  if Count > AMaxLen - 1 then
    Count := AMaxLen - 1;
  if Count > 0 then
    Move(PAnsiChar(Ansi)^, ADest^, Count);
  ADest[Count] := #0;
end;

function FsContentGetSupportedField(FieldIndex: Integer;
  FieldName, Units: PAnsiChar; maxlen: Integer): Integer; stdcall;
begin
  if (FieldIndex < Low(FieldNames)) or (FieldIndex > High(FieldNames)) then
    Exit(ft_nomorefields);
  CopyToAnsi(FieldNames[FieldIndex], FieldName, maxlen);
  CopyToAnsi('', Units, maxlen);
  Result := FieldTypes[FieldIndex];
end;

function StringField(const AText: string; AFieldValue: Pointer;
  AMaxLen: Integer): Integer;
var
  Wide: WideString;
  Count: Integer;
begin
  if AText = '' then
    Exit(ft_fieldempty);
  Wide := WideString(AText);
  Count := Length(Wide);
  if Count > (AMaxLen div SizeOf(WideChar)) - 1 then
    Count := (AMaxLen div SizeOf(WideChar)) - 1;
  if Count > 0 then
    Move(PWideChar(Wide)^, AFieldValue^, Count * SizeOf(WideChar));
  PWideChar(AFieldValue)[Count] := #0;
  Result := ft_stringw;
end;

{ Wartość kolumny z gotowego wpisu katalogu. Wydzielone, bo wpis może pochodzić
  z cache'u listingu i wtedy obraz nie jest w ogóle otwierany. }
function FieldFromEntry(const AEntry: TAtariDirEntry; AFieldIndex: Integer;
  AFieldValue: Pointer; AMaxLen: Integer): Integer;
var
  Text: string;
begin
  case AFieldIndex of
    0:
      begin
        PInteger(AFieldValue)^ := Integer(AEntry.FirstSector);
        Result := ft_numeric_32;
      end;
    1:
      begin
        PInteger(AFieldValue)^ := Integer(AEntry.SizeSectors);
        Result := ft_numeric_32;
      end;
    3:
      begin
        PInteger(AFieldValue)^ := Ord(af16BitLinks in AEntry.Attrs);
        Result := ft_boolean;
      end;
    4:
      begin
        Text := '';
        if afLocked in AEntry.Attrs then
          Text := Text + 'zablokowany ';
        if afHidden in AEntry.Attrs then
          Text := Text + 'ukryty ';
        if afArchived in AEntry.Attrs then
          Text := Text + 'archiwalny ';
        if af16BitLinks in AEntry.Attrs then
          Text := Text + '16-bit ';
        Result := StringField(Trim(Text), AFieldValue, AMaxLen);
      end;
  else
    Result := ft_nosuchfield;
  end;
end;

function GetFieldValue(const ARemote: string; AFieldIndex: Integer;
  AFieldValue: Pointer; AMaxLen: Integer): Integer;
var
  Parsed: TWfxPath;
  Fs: TAtariFileSystem;
  Entry: TAtariDirEntry;
  Entries: TAtariDirEntries;
  Dir, Leaf: string;
  I: Integer;
begin
  if (AFieldValue = nil) or (AMaxLen <= 0) then
    Exit(ft_fieldempty);
  Parsed := ParsePath(ARemote);
  if not Parsed.Valid or Parsed.IsRoot then
    Exit(ft_fieldempty);

  { Kolumnom o pliku wystarczy wpis katalogu, a menedżer pyta o każde pole
    osobnym wywołaniem - i robi to z osobnego wątku. Bez tego skrótu każde
    pytanie wczytywało cały obraz: przy 24 plikach i pięciu kolumnach 120 razy,
    czyli prawie dwa gigabajty odczytu na jedno wejście do katalogu. }
  if (AFieldIndex <> 2) and (Parsed.AtariPath <> '') and
    SplitPathParent(Parsed.AtariPath, Dir, Leaf) then
  begin
    if not CachedEntries(Parsed.ImageFile, Dir, Entries) then
    begin
      if not OpenImage(Parsed, Fs) then
        Exit(ft_fileerror);
      try
        try
          Entries := Fs.ListDirectory(Dir);
          StoreEntries(Parsed.ImageFile, Dir, Entries);
        except
          on E: Exception do
            Exit(ft_fileerror);
        end;
      finally
        Fs.Free;
      end;
    end;

    for I := 0 to High(Entries) do
      if SameText(Entries[I].Name, Leaf) then
        Exit(FieldFromEntry(Entries[I], AFieldIndex, AFieldValue, AMaxLen));
    Exit(ft_fieldempty);
  end;

  { Kolumna "system plików" ma sens także dla samego obrazu - tu obraz trzeba
    otworzyć, ale menedżer pyta o to raz na wiersz obrazu, nie na każdy plik. }
  if not OpenImage(Parsed, Fs) then
    Exit(ft_fileerror);
  try
    try
      if AFieldIndex = 2 then
        Exit(StringField(Fs.TypeName, AFieldValue, AMaxLen));

      if (Parsed.AtariPath = '') or not Fs.FindEntry(Parsed.AtariPath, Entry) then
        Exit(ft_fieldempty);
      Result := FieldFromEntry(Entry, AFieldIndex, AFieldValue, AMaxLen);
    except
      on E: Exception do
        Result := ft_fileerror;
    end;
  finally
    Fs.Free;
  end;
end;

function FsContentGetValueW(FileName: PWideChar; FieldIndex, UnitIndex: Integer;
  FieldValue: Pointer; maxlen, Flags: Integer): Integer; stdcall;
begin
  Result := GetFieldValue(string(WideString(FileName)), FieldIndex, FieldValue,
    maxlen);
end;

function FsContentGetValue(FileName: PAnsiChar; FieldIndex, UnitIndex: Integer;
  FieldValue: Pointer; maxlen, Flags: Integer): Integer; stdcall;
begin
  Result := GetFieldValue(string(AnsiString(FileName)), FieldIndex, FieldValue,
    maxlen);
end;

initialization
  InitCriticalSection(GCacheLock);

finalization
  DoneCriticalSection(GCacheLock);

end.
