{
  WcxHead - deklaracje interfejsu wtyczek pakujących (WCX) Total Commandera.

  Odpowiednik oryginalnego wcxhead.pas dla autorów wtyczek. Struktury i stałe
  muszą być zgodne bajt w bajt z tym, czego oczekuje Total Commander, dlatego
  rekordy są spakowane, a wszystkie funkcje eksportowane jako stdcall.
}
unit WcxHead;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}
{$ALIGN OFF}
{$MINENUMSIZE 4}

interface

const
  { Tryby otwarcia archiwum. }
  PK_OM_LIST = 0;
  PK_OM_EXTRACT = 1;

  { Operacje w ProcessFile. }
  PK_SKIP = 0;
  PK_TEST = 1;
  PK_EXTRACT = 2;

  { Kody błędów zwracane wtyczce. }
  E_END_ARCHIVE = 10;
  E_NO_MEMORY = 11;
  E_BAD_DATA = 12;
  E_BAD_ARCHIVE = 13;
  E_UNKNOWN_FORMAT = 14;
  E_EOPEN = 15;
  E_ECREATE = 16;
  E_ECLOSE = 17;
  E_EREAD = 18;
  E_EWRITE = 19;
  E_SMALL_BUF = 20;
  E_EABORTED = 21;
  E_NO_FILES = 22;
  E_TOO_MANY_FILES = 23;
  E_NOT_SUPPORTED = 24;

  { Możliwości wtyczki zwracane z GetPackerCaps. }
  PK_CAPS_NEW = 1;          { tworzenie nowych archiwów }
  PK_CAPS_MODIFY = 2;       { dodawanie plików do istniejącego archiwum }
  PK_CAPS_MULTIPLE = 4;     { archiwum może zawierać wiele plików }
  PK_CAPS_DELETE = 8;       { usuwanie plików }
  PK_CAPS_OPTIONS = 16;     { wtyczka ma okno konfiguracji }
  PK_CAPS_MEMPACK = 32;
  PK_CAPS_BY_CONTENT = 64;  { rozpoznawanie formatu po zawartości }
  PK_CAPS_SEARCHTEXT = 128;
  PK_CAPS_HIDE = 256;       { nie pokazuj jako archiwum w liście plików }
  PK_CAPS_ENCRYPT = 512;

  { Flagi przekazywane do PackFiles. }
  PK_PACK_MOVE_FILES = 1;
  PK_PACK_SAVE_PATHS = 2;
  PK_PACK_ENCRYPT = 4;

  { Kody dla ProcessDataProc / ChangeVolProc. }
  PK_VOL_ASK = 0;
  PK_VOL_NOTIFY = 1;

  { Atrybuty plików w nagłówkach (zgodne z Windows). }
  FILE_ATTRIBUTE_READONLY = $00000001;
  FILE_ATTRIBUTE_HIDDEN = $00000002;
  FILE_ATTRIBUTE_SYSTEM = $00000004;
  FILE_ATTRIBUTE_DIRECTORY = $00000010;
  FILE_ATTRIBUTE_ARCHIVE = $00000020;

type
  { Uchwyt archiwum. Total Commander traktuje go jak HANDLE, czyli wartość
    wielkości wskaźnika. Nie używamy tu THandle, bo w FPC poza Windows ma on
    4 bajty i obciąłby 64-bitowy wskaźnik. }
  TArcHandle = type PtrUInt;

  { Dane przekazywane przy otwieraniu archiwum (wersja ANSI). }
  tOpenArchiveData = packed record
    ArcName: PAnsiChar;
    OpenMode: Integer;
    OpenResult: Integer;
    CmtBuf: PAnsiChar;
    CmtBufSize: Integer;
    CmtSize: Integer;
    CmtState: Integer;
  end;
  pOpenArchiveData = ^tOpenArchiveData;

  tOpenArchiveDataW = packed record
    ArcName: PWideChar;
    OpenMode: Integer;
    OpenResult: Integer;
    CmtBuf: PWideChar;
    CmtBufSize: Integer;
    CmtSize: Integer;
    CmtState: Integer;
  end;
  pOpenArchiveDataW = ^tOpenArchiveDataW;

  { Nagłówek pojedynczego wpisu (wersja ANSI, ścieżki do 259 znaków). }
  tHeaderData = packed record
    ArcName: array [0 .. 259] of AnsiChar;
    FileName: array [0 .. 259] of AnsiChar;
    Flags: Integer;
    PackSize: Integer;
    UnpSize: Integer;
    HostOS: Integer;
    FileCRC: Integer;
    FileTime: Integer;
    UnpVer: Integer;
    Method: Integer;
    FileAttr: Integer;
    CmtBuf: PAnsiChar;
    CmtBufSize: Integer;
    CmtSize: Integer;
    CmtState: Integer;
  end;
  pHeaderData = ^tHeaderData;

  { Wersja rozszerzona Unicode - z 64-bitowymi rozmiarami. }
  tHeaderDataExW = packed record
    ArcName: array [0 .. 1023] of WideChar;
    FileName: array [0 .. 1023] of WideChar;
    Flags: Integer;
    PackSize: Integer;
    PackSizeHigh: Integer;
    UnpSize: Integer;
    UnpSizeHigh: Integer;
    HostOS: Integer;
    FileCRC: Integer;
    FileTime: Integer;
    UnpVer: Integer;
    Method: Integer;
    FileAttr: Integer;
    CmtBuf: PWideChar;
    CmtBufSize: Integer;
    CmtSize: Integer;
    CmtState: Integer;
    Reserved: array [0 .. 1023] of AnsiChar;
  end;
  pHeaderDataExW = ^tHeaderDataExW;

  tPackDefaultParamStruct = packed record
    Size: Integer;
    PluginInterfaceVersionLow: Integer;
    PluginInterfaceVersionHi: Integer;
    DefaultIniName: array [0 .. 259] of AnsiChar;
  end;
  pPackDefaultParamStruct = ^tPackDefaultParamStruct;

  { Callbacki dostarczane przez Total Commandera. }
  TChangeVolProc = function(ArcName: PAnsiChar; Mode: Integer): Integer; stdcall;
  TChangeVolProcW = function(ArcName: PWideChar; Mode: Integer): Integer; stdcall;
  TProcessDataProc = function(FileName: PAnsiChar; Size: Integer): Integer; stdcall;
  TProcessDataProcW = function(FileName: PWideChar; Size: Integer): Integer; stdcall;

implementation

end.
