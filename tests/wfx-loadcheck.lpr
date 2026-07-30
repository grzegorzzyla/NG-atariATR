{
  wfx-loadcheck - sprawdza, czy zbudowana wtyczka daje się wczytać dynamicznie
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
program wfxloadcheck;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}
{$APPTYPE CONSOLE}

uses
  SysUtils, DynLibs, WfxHead;

const
  { Bez tych funkcji menedżer plików odrzuci wtyczkę systemu plików. }
  RequiredFunctions: array [0 .. 4] of string = (
    'FsInitW', 'FsFindFirstW', 'FsFindNextW', 'FsFindClose',
    'FsGetDefRootName');
  { Reszta interfejsu - każda odpowiada za jedną operację w panelu. }
  OptionalFunctions: array [0 .. 23] of string = (
    'FsInit', 'FsFindFirst', 'FsFindNext',
    'FsGetFile', 'FsGetFileW', 'FsPutFile', 'FsPutFileW',
    'FsRenMovFile', 'FsRenMovFileW',
    'FsDeleteFile', 'FsDeleteFileW', 'FsRemoveDir', 'FsRemoveDirW',
    'FsMkDir', 'FsMkDirW', 'FsSetAttr', 'FsSetAttrW',
    'FsSetTime', 'FsSetTimeW', 'FsExecuteFileW',
    'FsStatusInfo', 'FsStatusInfoW',
    'FsContentGetSupportedField', 'FsContentGetValueW');

type
  TFsInitW = function(PluginNr: Integer; pProgressProc: TWfxProgressProcW;
    pLogProc: TWfxLogProcW; pRequestProc: TWfxRequestProcW): Integer; stdcall;
  TFsFindFirstW = function(Path: PWideChar;
    var FindData: tWin32FindDataW): TWfxHandle; stdcall;
  TFsFindClose = function(Hdl: TWfxHandle): Integer; stdcall;
  TFsGetDefRootName = procedure(DefRootName: PAnsiChar; maxlen: Integer); stdcall;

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

{ Sprawdzenie, że przez dynamicznie pobrane wskaźniki da się wykonać podstawową
  operację: pobrać nazwę połączenia i wylistować korzeń wtyczki. }
procedure ExerciseRoot;
var
  FsInitW: TFsInitW;
  FsFindFirstW: TFsFindFirstW;
  FsFindClose: TFsFindClose;
  FsGetDefRootName: TFsGetDefRootName;
  FindData: tWin32FindDataW;
  Handle: TWfxHandle;
  Root: WideString;
  Name: array [0 .. 255] of AnsiChar;
begin
  FsInitW := TFsInitW(GetProcedureAddress(Lib, 'FsInitW'));
  FsFindFirstW := TFsFindFirstW(GetProcedureAddress(Lib, 'FsFindFirstW'));
  FsFindClose := TFsFindClose(GetProcedureAddress(Lib, 'FsFindClose'));
  FsGetDefRootName :=
    TFsGetDefRootName(GetProcedureAddress(Lib, 'FsGetDefRootName'));

  if not (Assigned(FsInitW) and Assigned(FsFindFirstW) and
    Assigned(FsFindClose) and Assigned(FsGetDefRootName)) then
  begin
    Check(False, 'brak funkcji potrzebnych do listowania');
    Exit;
  end;

  FillChar(Name, SizeOf(Name), 0);
  FsGetDefRootName(@Name[0], SizeOf(Name));
  Check(Name[0] <> #0, 'nazwa połączenia: ' + string(PAnsiChar(@Name[0])));

  Check(FsInitW(1, nil, nil, nil) = 0, 'FsInitW zwróciło 0');

  Root := '\\';
  Handle := FsFindFirstW(PWideChar(Root), FindData);
  if Handle <> WfxInvalidHandle then
  begin
    Check(True, 'korzeń wylistowany, pierwszy wpis: ' +
      string(WideString(FindData.cFileName)));
    FsFindClose(Handle);
  end
  else
    { Puste połączenie nie jest błędem - lista obrazów może być jeszcze pusta. }
    Check(True, 'korzeń pusty (lista obrazów nieskonfigurowana)');
end;

var
  I: Integer;
  Address: Pointer;

begin
  if ParamCount < 1 then
  begin
    WriteLn('Użycie: wfx-loadcheck <wtyczka>');
    WriteLn;
    WriteLn('Przykład: bin/wfx-loadcheck bin/AtrWcx.wcx test-images/mydos-16m.atr');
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

  ExerciseRoot;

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
