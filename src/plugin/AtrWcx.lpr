{
  AtrWcx - wtyczka pakująca (WCX) do Total Commandera dla obrazów dyskietek
  Atari 8-bit (DOS 2.0S, DOS 2.5, MyDOS z podkatalogami, SpartaDOS/SDFS).

  Sama biblioteka jest cienka: cała logika siedzi w AtrWcxImpl, żeby dało się
  ją testować bez Windows. Tutaj zostaje wyłącznie lista eksportów wymagana
  przez Total Commandera.

  Budowanie: build/build-wcx.sh win64  (albo Lazarus/FPC na Windows)
}
library AtrWcx;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

uses
  AtrWcxImpl;

exports
  { Przeglądanie }
  OpenArchive,
  OpenArchiveW,
  ReadHeader,
  ReadHeaderExW,
  ProcessFile,
  ProcessFileW,
  CloseArchive,
  SetChangeVolProc,
  SetChangeVolProcW,
  SetProcessDataProc,
  SetProcessDataProcW,
  { Zapis }
  PackFiles,
  PackFilesW,
  DeleteFiles,
  DeleteFilesW,
  { Informacje }
  GetPackerCaps,
  CanYouHandleThisFile,
  CanYouHandleThisFileW,
  PackSetDefaultParams;

begin
end.
