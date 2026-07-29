{
  AtrWcx - wtyczka pakująca (WCX) do obrazów dyskietek Atari 8-bit
  (DOS 2.0S, DOS 2.5, MyDOS z podkatalogami, SpartaDOS/SDFS).

  Działa w Total Commanderze (Windows) oraz w Double Commanderze, także
  natywnie na macOS i Linuksie - Double Commander używa tego samego interfejsu
  wtyczek i na wszystkich platformach woła funkcje w wariancie Unicode.

  Sama biblioteka jest cienka: cała logika siedzi w AtrWcxImpl, żeby dało się
  ją testować bez Windows. Tutaj zostaje wyłącznie lista eksportów.

  Budowanie:
    Windows      build/build-wcx.sh win64   (albo win32)
    macOS/Linux  build/build-wcx-native.sh  -> AtrWcx.wcx do Double Commandera
}
library AtrWcx;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

uses
  AtrWcxImpl;

{ Na macOS symbole trzeba eksportować z podkreśleniem na początku. dlsym -
  którym menedżer plików szuka funkcji wtyczki - sam dokleja '_' zgodnie
  z konwencją C, a FPC bez jawnej nazwy eksportuje "OpenArchiveW" zamiast
  "_OpenArchiveW". Bez tego biblioteka wczytuje się, ale żadna funkcja nie
  zostaje znaleziona i wtyczka jest bezużyteczna.
  Sprawdza to tests/wcx-loadcheck. }

exports
{$IFDEF DARWIN}
  { Przeglądanie }
  OpenArchive name '_OpenArchive',
  OpenArchiveW name '_OpenArchiveW',
  ReadHeader name '_ReadHeader',
  ReadHeaderExW name '_ReadHeaderExW',
  ProcessFile name '_ProcessFile',
  ProcessFileW name '_ProcessFileW',
  CloseArchive name '_CloseArchive',
  SetChangeVolProc name '_SetChangeVolProc',
  SetChangeVolProcW name '_SetChangeVolProcW',
  SetProcessDataProc name '_SetProcessDataProc',
  SetProcessDataProcW name '_SetProcessDataProcW',
  { Zapis }
  PackFiles name '_PackFiles',
  PackFilesW name '_PackFilesW',
  DeleteFiles name '_DeleteFiles',
  DeleteFilesW name '_DeleteFilesW',
  { Informacje }
  GetPackerCaps name '_GetPackerCaps',
  CanYouHandleThisFile name '_CanYouHandleThisFile',
  CanYouHandleThisFileW name '_CanYouHandleThisFileW',
  PackSetDefaultParams name '_PackSetDefaultParams';
{$ELSE}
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
{$ENDIF}

begin
end.
