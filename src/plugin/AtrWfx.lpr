{
  AtrWfx - wtyczka systemu plików (WFX) dla obrazów dyskietek Atari 8-bit.

  Uzupełnia wtyczkę pakującą (AtrWcx), nie zastępuje jej: WCX daje wejście
  w obraz kliknięty w panelu, WFX dodaje to, czego interfejs archiwów nie ma -
  zmianę nazwy, przenoszenie w obrębie obrazu, atrybuty, daty plików i własne
  kolumny w panelu.

  Działa w Total Commanderze (Windows) i w Double Commanderze, także natywnie
  na macOS i Linuksie.

  Budowanie:
    Windows      build/build-wfx.sh win64   (albo win32)
    macOS/Linux  build/build-wfx-native.sh  -> AtrWfx.wfx

  Cała logika siedzi w AtrWfxImpl, żeby dała się testować bez menedżera plików.
}
library AtrWfx;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

uses
  AtrWfxImpl;

{ Na macOS symbole trzeba eksportować z podkreśleniem na początku - dlsym sam
  je dokleja zgodnie z konwencją C, a FPC bez jawnej nazwy eksportuje
  "FsInitW" zamiast "_FsInitW". Bez tego biblioteka wczytuje się, ale żadna
  funkcja nie zostaje znaleziona. Pilnuje tego tests/wfx-loadcheck. }

exports
{$IFDEF DARWIN}
  FsInit name '_FsInit',
  FsInitW name '_FsInitW',
  FsFindFirst name '_FsFindFirst',
  FsFindFirstW name '_FsFindFirstW',
  FsFindNext name '_FsFindNext',
  FsFindNextW name '_FsFindNextW',
  FsFindClose name '_FsFindClose',
  FsGetFile name '_FsGetFile',
  FsGetFileW name '_FsGetFileW',
  FsPutFile name '_FsPutFile',
  FsPutFileW name '_FsPutFileW',
  FsRenMovFile name '_FsRenMovFile',
  FsRenMovFileW name '_FsRenMovFileW',
  FsDeleteFile name '_FsDeleteFile',
  FsDeleteFileW name '_FsDeleteFileW',
  FsRemoveDir name '_FsRemoveDir',
  FsRemoveDirW name '_FsRemoveDirW',
  FsMkDir name '_FsMkDir',
  FsMkDirW name '_FsMkDirW',
  FsSetAttr name '_FsSetAttr',
  FsSetAttrW name '_FsSetAttrW',
  FsSetTime name '_FsSetTime',
  FsSetTimeW name '_FsSetTimeW',
  FsExecuteFile name '_FsExecuteFile',
  FsExecuteFileW name '_FsExecuteFileW',
  FsDisconnect name '_FsDisconnect',
  FsDisconnectW name '_FsDisconnectW',
  FsGetDefRootName name '_FsGetDefRootName',
  FsSetDefaultParams name '_FsSetDefaultParams',
  FsStatusInfo name '_FsStatusInfo',
  FsStatusInfoW name '_FsStatusInfoW',
  FsContentGetSupportedField name '_FsContentGetSupportedField',
  FsContentGetValue name '_FsContentGetValue',
  FsContentGetValueW name '_FsContentGetValueW';
{$ELSE}
  FsInit,
  FsInitW,
  FsFindFirst,
  FsFindFirstW,
  FsFindNext,
  FsFindNextW,
  FsFindClose,
  FsGetFile,
  FsGetFileW,
  FsPutFile,
  FsPutFileW,
  FsRenMovFile,
  FsRenMovFileW,
  FsDeleteFile,
  FsDeleteFileW,
  FsRemoveDir,
  FsRemoveDirW,
  FsMkDir,
  FsMkDirW,
  FsSetAttr,
  FsSetAttrW,
  FsSetTime,
  FsSetTimeW,
  FsExecuteFile,
  FsExecuteFileW,
  FsDisconnect,
  FsDisconnectW,
  FsGetDefRootName,
  FsSetDefaultParams,
  FsStatusInfo,
  FsStatusInfoW,
  FsContentGetSupportedField,
  FsContentGetValue,
  FsContentGetValueW;
{$ENDIF}

begin
end.
