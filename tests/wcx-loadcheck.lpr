{
  wcx-loadcheck - sprawdza, czy zbudowana wtyczka daje się wczytać dynamicznie
  i czy wszystkie jej funkcje są odnajdywalne.

  To nie to samo, co wcx-harness: tamten linkuje logikę wtyczki statycznie
  i sprawdza, czy robi właściwe rzeczy. Tutaj chodzi o samo wczytanie
  biblioteki tą samą drogą, którą idzie menedżer plików - LoadLibrary
  i GetProcedureAddress, czyli pod maską dlopen/dlsym.

  Ten test istnieje z konkretnego powodu: na macOS dlsym dokleja do nazwy
  symbolu podkreślenie (konwencja C), a FPC domyślnie eksportuje nazwy bez
  niego. Efekt jest podstępny - biblioteka wczytuje się bez błędu, ale żadna
  funkcja nie zostaje znaleziona i wtyczka po prostu nic nie robi.
}
program wcxloadcheck;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}
{$APPTYPE CONSOLE}

uses
  SysUtils, DynLibs, WcxHead;

const
  { Pełna lista funkcji interfejsu wtyczek pakujących, których szuka
    Total Commander i Double Commander. }
  RequiredFunctions: array [0 .. 6] of string = (
    'OpenArchiveW', 'ReadHeaderExW', 'ProcessFileW', 'CloseArchive',
    'SetProcessDataProcW', 'GetPackerCaps', 'CanYouHandleThisFileW');
  OptionalFunctions: array [0 .. 11] of string = (
    'OpenArchive', 'ReadHeader', 'ProcessFile', 'SetChangeVolProc',
    'SetChangeVolProcW', 'SetProcessDataProc', 'PackFiles', 'PackFilesW',
    'DeleteFiles', 'DeleteFilesW', 'CanYouHandleThisFile',
    'PackSetDefaultParams');

type
  TOpenArchiveW = function(var ArchiveData: tOpenArchiveDataW): TArcHandle; stdcall;
  TReadHeaderExW = function(hArcData: TArcHandle;
    var HeaderData: tHeaderDataExW): Integer; stdcall;
  TProcessFileW = function(hArcData: TArcHandle; Operation: Integer;
    DestPath, DestName: PWideChar): Integer; stdcall;
  TCloseArchive = function(hArcData: TArcHandle): Integer; stdcall;
  TCanYouHandleThisFileW = function(FileName: PWideChar): Boolean; stdcall;
  TGetPackerCaps = function: Integer; stdcall;

var
  Lib: TLibHandle;
  Failures: Integer = 0;
  LibName: string;

procedure Check(ACondition: Boolean; const AMessage: string);
begin
  if ACondition then
    WriteLn('  OK   ', AMessage)
  else
  begin
    WriteLn('  BŁĄD ', AMessage);
    Inc(Failures);
  end;
end;

{ Wczytanie zawartości obrazu przez dynamicznie pobrane wskaźniki - dowód, że
  wtyczka nie tylko się wczytuje, ale i działa tą drogą. }
procedure ExerciseArchive(const AImage: string);
var
  OpenArchiveW: TOpenArchiveW;
  ReadHeaderExW: TReadHeaderExW;
  ProcessFileW: TProcessFileW;
  CloseArchive: TCloseArchive;
  CanYouHandleThisFileW: TCanYouHandleThisFileW;
  OpenData: tOpenArchiveDataW;
  Header: tHeaderDataExW;
  Handle: TArcHandle;
  ArcName: WideString;
  Res, Count: Integer;
begin
  OpenArchiveW := TOpenArchiveW(GetProcedureAddress(Lib, 'OpenArchiveW'));
  ReadHeaderExW := TReadHeaderExW(GetProcedureAddress(Lib, 'ReadHeaderExW'));
  ProcessFileW := TProcessFileW(GetProcedureAddress(Lib, 'ProcessFileW'));
  CloseArchive := TCloseArchive(GetProcedureAddress(Lib, 'CloseArchive'));
  CanYouHandleThisFileW :=
    TCanYouHandleThisFileW(GetProcedureAddress(Lib, 'CanYouHandleThisFileW'));

  if not (Assigned(OpenArchiveW) and Assigned(ReadHeaderExW) and
    Assigned(ProcessFileW) and Assigned(CloseArchive) and
    Assigned(CanYouHandleThisFileW)) then
  begin
    Check(False, 'brak funkcji potrzebnych do przejścia po archiwum');
    Exit;
  end;

  ArcName := WideString(AImage);
  Check(CanYouHandleThisFileW(PWideChar(ArcName)),
    'CanYouHandleThisFileW rozpoznaje ' + ExtractFileName(AImage));

  FillChar(OpenData, SizeOf(OpenData), 0);
  OpenData.ArcName := PWideChar(ArcName);
  OpenData.OpenMode := PK_OM_LIST;
  Handle := OpenArchiveW(OpenData);
  Check(Handle <> 0, Format('OpenArchiveW zwróciło uchwyt (kod %d)',
    [OpenData.OpenResult]));
  if Handle = 0 then
    Exit;

  Count := 0;
  repeat
    Res := ReadHeaderExW(Handle, Header);
    if Res = E_END_ARCHIVE then
      Break;
    if Res <> 0 then
    begin
      Check(False, Format('ReadHeaderExW zwróciło %d', [Res]));
      Break;
    end;
    Inc(Count);
    ProcessFileW(Handle, PK_SKIP, nil, nil);
  until Count > 1000;
  CloseArchive(Handle);

  Check(Count > 0, Format('odczytano wpisów przez dynamiczne wskaźniki: %d',
    [Count]));
end;

var
  I: Integer;
  Address: Pointer;
  Caps: TGetPackerCaps;

begin
  if ParamCount < 1 then
  begin
    WriteLn('Użycie: wcx-loadcheck <wtyczka> [obraz.atr]');
    WriteLn;
    WriteLn('Przykład: bin/wcx-loadcheck bin/AtrWcx.wcx test-images/mydos-16m.atr');
    Halt(2);
  end;

  LibName := ParamStr(1);
  if not FileExists(LibName) then
  begin
    WriteLn('Nie ma pliku wtyczki: ', LibName);
    Halt(2);
  end;

  WriteLn('Wtyczka: ', LibName);
  Lib := LoadLibrary(LibName);
  Check(Lib <> NilHandle, 'biblioteka wczytana (LoadLibrary)');
  if Lib = NilHandle then
  begin
    WriteLn('  ', GetLoadErrorStr);
    Halt(1);
  end;

  { Funkcje wymagane - bez nich menedżer plików odrzuci wtyczkę. }
  for I := Low(RequiredFunctions) to High(RequiredFunctions) do
  begin
    Address := GetProcedureAddress(Lib, RequiredFunctions[I]);
    Check(Address <> nil, 'wymagana: ' + RequiredFunctions[I]);
  end;

  for I := Low(OptionalFunctions) to High(OptionalFunctions) do
  begin
    Address := GetProcedureAddress(Lib, OptionalFunctions[I]);
    Check(Address <> nil, 'opcjonalna: ' + OptionalFunctions[I]);
  end;

  Caps := TGetPackerCaps(GetProcedureAddress(Lib, 'GetPackerCaps'));
  if Assigned(Caps) then
    WriteLn('  GetPackerCaps = ', Caps);

  if ParamCount >= 2 then
    ExerciseArchive(ParamStr(2));

  UnloadLibrary(Lib);

  WriteLn;
  if Failures = 0 then
    WriteLn('WYNIK: wtyczka jest w pełni odnajdywalna dynamicznie')
  else
  begin
    WriteLn(Format('WYNIK: %d niepowodzeń', [Failures]));
    Halt(1);
  end;
end.
