{
  Atari.Fs.Detect - rozpoznawanie systemu plików na obrazie i otwieranie
  obrazu "tak, żeby dało się go czytać".

  Druga funkcja wymaga wyjaśnienia: część obrazów DD ma nagłówek ATR niespójny
  z faktycznym układem pierwszych trzech sektorów. Rozmiar pliku sugeruje wtedy
  pełnowymiarowe sektory bootu, a struktury systemu plików leżą w miejscach
  wynikających z krótkich (128 B) - albo odwrotnie. Jedyne pewne rozstrzygnięcie
  to sprawdzenie obu interpretacji i wybranie tej, w której system plików
  faktycznie się rozpoznaje.
}
unit Atari.Fs.Detect;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, Atari.Atr, Atari.FileSystem, Atari.Fs.Dos2, Atari.Fs.Sparta;

{ Klasa systemu plików rozpoznanego w obrazie albo nil. }
function DetectFileSystemClass(AImage: TAtrImage): TAtariFileSystemClass;

{ System plików dla już wczytanego obrazu (nil, gdy nierozpoznany).
  Przy AOwnsImage = True obraz zostaje zwolniony razem z systemem plików. }
function CreateFileSystem(AImage: TAtrImage;
  AOwnsImage: Boolean = False): TAtariFileSystem;

{ Otwarcie obrazu z pliku wraz z rozpoznaniem systemu plików. W razie potrzeby
  obraz jest wczytywany ponownie z inną interpretacją sektorów bootu.
  Zwrócony obiekt jest właścicielem obrazu. Rzuca wyjątek, gdy nie udało się
  rozpoznać systemu plików. }
function OpenFileSystemFromFile(const AFileName: string): TAtariFileSystem;
function OpenFileSystemFromStream(AStream: TStream;
  const AFileName: string): TAtariFileSystem;

{ Czy obraz wymagał alternatywnej interpretacji sektorów bootu - do
  poinformowania użytkownika, że nagłówek pliku jest niespójny. }
function LastOpenUsedAlternateBootMode: Boolean;

implementation

var
  GLastOpenUsedAlternate: Boolean = False;

function LastOpenUsedAlternateBootMode: Boolean;
begin
  Result := GLastOpenUsedAlternate;
end;

function DetectFileSystemClass(AImage: TAtrImage): TAtariFileSystemClass;
begin
  { Kolejność ma znaczenie: testy bardziej szczegółowe idą pierwsze.
    Kolejne systemy plików (SpartaDOS) dopisujemy tutaj. }
  if TSpartaFileSystem.Detect(AImage) then
    Result := TSpartaFileSystem
  else if TDos2FileSystem.Detect(AImage) then
    Result := TDos2FileSystem
  else
    Result := nil;
end;

function CreateFileSystem(AImage: TAtrImage; AOwnsImage: Boolean): TAtariFileSystem;
var
  FsClass: TAtariFileSystemClass;
begin
  Result := nil;
  FsClass := DetectFileSystemClass(AImage);
  if FsClass = nil then
    Exit;
  Result := FsClass.Create(AImage, AOwnsImage);
end;

{ Ta sama logika co przy otwieraniu z pliku, ale dane bierzemy z gotowego
  strumienia. Pozwala wtyczce trzymać raz wczytany obraz w pamięci i nie sięgać
  na dysk przy każdym wywołaniu. }
function OpenFileSystemFromStream(AStream: TStream;
  const AFileName: string): TAtariFileSystem;
var
  Image: TAtrImage;
  Fs: TAtariFileSystem;
  Alternate: TBootSectorMode;
begin
  GLastOpenUsedAlternate := False;

  AStream.Position := 0;
  Image := TAtrImage.CreateFromStream(AStream, AFileName, bsAuto);
  try
    Fs := CreateFileSystem(Image, True);
  except
    Image.Free;
    raise;
  end;
  if Fs <> nil then
    Exit(Fs);

  if (Image.Kind = ckAtr) and (Image.SectorSize > BootSectorSize) then
  begin
    if Image.ShortBootSectors then
      Alternate := bsFull
    else
      Alternate := bsShort;
    Image.Free;

    AStream.Position := 0;
    Image := TAtrImage.CreateFromStream(AStream, AFileName, Alternate);
    try
      Fs := CreateFileSystem(Image, True);
    except
      Image.Free;
      raise;
    end;
    if Fs <> nil then
    begin
      GLastOpenUsedAlternate := True;
      Exit(Fs);
    end;
  end;

  Image.Free;
  raise EAtariFsNoFileSystem.CreateFmt(
    'OBRAZ BEZ SYSTEMU PLIKÓW: %s', [ExtractFileName(AFileName)]);
end;

function OpenFileSystemFromFile(const AFileName: string): TAtariFileSystem;
var
  Image: TAtrImage;
  Fs: TAtariFileSystem;
  Alternate: TBootSectorMode;
begin
  GLastOpenUsedAlternate := False;

  Image := TAtrImage.CreateFromFile(AFileName, bsAuto);
  try
    Fs := CreateFileSystem(Image, True);
  except
    Image.Free;
    raise;
  end;
  if Fs <> nil then
    Exit(Fs);

  { Pierwsza interpretacja nie dała systemu plików - próbujemy przeciwnej,
    ale tylko dla obrazów DD/QD, gdzie te warianty się różnią. }
  if (Image.Kind = ckAtr) and (Image.SectorSize > BootSectorSize) then
  begin
    if Image.ShortBootSectors then
      Alternate := bsFull
    else
      Alternate := bsShort;
    Image.Free;

    Image := TAtrImage.CreateFromFile(AFileName, Alternate);
    try
      Fs := CreateFileSystem(Image, True);
    except
      Image.Free;
      raise;
    end;
    if Fs <> nil then
    begin
      GLastOpenUsedAlternate := True;
      Exit(Fs);
    end;
  end;

  Image.Free;
  { Częsty i całkowicie normalny przypadek: obraz nieplikowy - w sektorach bootu
    siedzi własny loader, który czyta dane wprost po sektorach (dema, gry,
    obrazy pod kartridże). Takiego obrazu nie da się przeglądać plikowo i nie
    jest to błąd naszego kodu. }
  raise EAtariFsNoFileSystem.CreateFmt(
    'Obraz "%s" nie zawiera rozpoznawalnego systemu plików - to najpewniej ' +
    'obraz nieplikowy z własnym loaderem w sektorach bootu ' +
    '(obsługiwane systemy: DOS 2.0S, DOS 2.5, MyDOS, SpartaDOS)',
    [ExtractFileName(AFileName)]);
end;

end.
