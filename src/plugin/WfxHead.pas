{
  WfxHead - deklaracje interfejsu wtyczek systemów plików (WFX) Total Commandera,
  w wersji 2.1. Odpowiednik oryginalnego fsplugin.pas dla autorów wtyczek.

  Oryginał używa jednostki Windows, my deklarujemy potrzebne struktury sami -
  wtyczka ma się kompilować także na macOS i Linuksie dla Double Commandera.
  Układ tWin32FindDataW musi być zgodny co do bajtu z WIN32_FIND_DATAW.
}
unit WfxHead;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}
{$ALIGN OFF}
{$MINENUMSIZE 4}

interface

const
  WfxMaxPath = 260;

  { Wyniki FsGetFile / FsPutFile / FsRenMovFile. }
  FS_FILE_OK = 0;
  FS_FILE_EXISTS = 1;
  FS_FILE_NOTFOUND = 2;
  FS_FILE_READERROR = 3;
  FS_FILE_WRITEERROR = 4;
  FS_FILE_USERABORT = 5;
  FS_FILE_NOTSUPPORTED = 6;
  FS_FILE_EXISTSRESUMEALLOWED = 7;

  { Wyniki FsExecuteFile. }
  FS_EXEC_OK = 0;
  FS_EXEC_ERROR = 1;
  FS_EXEC_YOURSELF = -1;
  FS_EXEC_SYMLINK = -2;

  { Flagi kopiowania. }
  FS_COPYFLAGS_OVERWRITE = 1;
  FS_COPYFLAGS_RESUME = 2;
  FS_COPYFLAGS_MOVE = 4;
  FS_COPYFLAGS_EXISTS_SAMECASE = 8;
  FS_COPYFLAGS_EXISTS_DIFFERENTCASE = 16;

  { Rodzaje komunikatów dla tLogProc. }
  msgtype_connect = 1;
  msgtype_disconnect = 2;
  msgtype_details = 3;
  msgtype_transfercomplete = 4;
  msgtype_connectcomplete = 5;
  msgtype_importanterror = 6;
  msgtype_operationcomplete = 7;

  { FsStatusInfo. }
  FS_STATUS_START = 0;
  FS_STATUS_END = 1;

  FS_STATUS_OP_LIST = 1;
  FS_STATUS_OP_GET_SINGLE = 2;
  FS_STATUS_OP_GET_MULTI = 3;
  FS_STATUS_OP_PUT_SINGLE = 4;
  FS_STATUS_OP_PUT_MULTI = 5;
  FS_STATUS_OP_RENMOV_SINGLE = 6;
  FS_STATUS_OP_RENMOV_MULTI = 7;
  FS_STATUS_OP_DELETE = 8;
  FS_STATUS_OP_ATTRIB = 9;
  FS_STATUS_OP_MKDIR = 10;
  FS_STATUS_OP_EXEC = 11;

  { Atrybuty plików - zgodne z Windows. }
  FILE_ATTRIBUTE_READONLY = $00000001;
  FILE_ATTRIBUTE_HIDDEN = $00000002;
  FILE_ATTRIBUTE_SYSTEM = $00000004;
  FILE_ATTRIBUTE_DIRECTORY = $00000010;
  FILE_ATTRIBUTE_ARCHIVE = $00000020;
  FILE_ATTRIBUTE_NORMAL = $00000080;

  { Typy pól dla własnych kolumn w panelu. }
  ft_nomorefields = 0;
  ft_numeric_32 = 1;
  ft_numeric_64 = 2;
  ft_numeric_floating = 3;
  ft_date = 4;
  ft_time = 5;
  ft_boolean = 6;
  ft_multiplechoice = 7;
  ft_string = 8;
  ft_fulltext = 9;
  ft_datetime = 10;
  ft_stringw = 11;

  ft_nosuchfield = -1;
  ft_fileerror = -2;
  ft_fieldempty = -3;

type
  { Uchwyt wyliczania katalogu. Nie THandle, bo w FPC poza Windows ma on 4 bajty
    i obciąłby 64-bitowy wskaźnik - dokładnie ten błąd wyszedł już we wtyczce
    pakującej. }
  TWfxHandle = type PtrUInt;

  TWfxFileTime = packed record
    dwLowDateTime: LongWord;
    dwHighDateTime: LongWord;
  end;
  PWfxFileTime = ^TWfxFileTime;

  { Układ musi odpowiadać WIN32_FIND_DATAW. }
  tWin32FindDataW = packed record
    dwFileAttributes: LongWord;
    ftCreationTime: TWfxFileTime;
    ftLastAccessTime: TWfxFileTime;
    ftLastWriteTime: TWfxFileTime;
    nFileSizeHigh: LongWord;
    nFileSizeLow: LongWord;
    dwReserved0: LongWord;
    dwReserved1: LongWord;
    cFileName: array [0 .. WfxMaxPath - 1] of WideChar;
    cAlternateFileName: array [0 .. 13] of WideChar;
  end;
  pWin32FindDataW = ^tWin32FindDataW;

  tWin32FindData = packed record
    dwFileAttributes: LongWord;
    ftCreationTime: TWfxFileTime;
    ftLastAccessTime: TWfxFileTime;
    ftLastWriteTime: TWfxFileTime;
    nFileSizeHigh: LongWord;
    nFileSizeLow: LongWord;
    dwReserved0: LongWord;
    dwReserved1: LongWord;
    cFileName: array [0 .. WfxMaxPath - 1] of AnsiChar;
    cAlternateFileName: array [0 .. 13] of AnsiChar;
  end;
  pWin32FindData = ^tWin32FindData;

  tRemoteInfo = packed record
    SizeLow: LongInt;
    SizeHigh: LongInt;
    LastWriteTime: TWfxFileTime;
    Attr: LongInt;
  end;
  pRemoteInfo = ^tRemoteInfo;

  tFsDefaultParamStruct = packed record
    Size: LongInt;
    PluginInterfaceVersionLow: LongInt;
    PluginInterfaceVersionHi: LongInt;
    DefaultIniName: array [0 .. WfxMaxPath - 1] of AnsiChar;
  end;
  pFsDefaultParamStruct = ^tFsDefaultParamStruct;

  { Callbacki dostarczane przez menedżera plików. }
  TWfxProgressProc = function(PluginNr: Integer;
    SourceName, TargetName: PAnsiChar; PercentDone: Integer): Integer; stdcall;
  TWfxProgressProcW = function(PluginNr: Integer;
    SourceName, TargetName: PWideChar; PercentDone: Integer): Integer; stdcall;
  TWfxLogProc = procedure(PluginNr, MsgType: Integer;
    LogString: PAnsiChar); stdcall;
  TWfxLogProcW = procedure(PluginNr, MsgType: Integer;
    LogString: PWideChar); stdcall;
  TWfxRequestProc = function(PluginNr, RequestType: Integer;
    CustomTitle, CustomText, ReturnedText: PAnsiChar;
    maxlen: Integer): Boolean; stdcall;
  TWfxRequestProcW = function(PluginNr, RequestType: Integer;
    CustomTitle, CustomText, ReturnedText: PWideChar;
    maxlen: Integer): Boolean; stdcall;

const
  { FsFindFirst zwraca to, gdy katalog nie istnieje albo jest pusty. }
  WfxInvalidHandle = TWfxHandle(-1);

implementation

end.
