{
  Atari.Atr - obsługa kontenerów obrazów dyskietek Atari 8-bit (ATR, XFD).

  Kod celowo nie używa VCL/LCL ani niczego zależnego od platformy, żeby ta sama
  jednostka kompilowała się w Delphi (Win32/Win64) i w FPC (testy na macOS/Linux).

  Obraz trzymany jest w pamięci w postaci znormalizowanej: każdy sektor zajmuje
  dokładnie SectorSize bajtów, także sektory 1-3, które w pliku DD mają po 128 B.
  Przy zapisie odtwarzany jest wariant wejściowy (patrz ShortBootSectors), więc
  round-trip niezmodyfikowanego obrazu jest bajtowo identyczny.
}
unit Atari.Atr;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes;

const
  { Sygnatura ATR: suma kontrolna napisu "NICKATARI", w pliku jako $96 $02. }
  AtrMagic = $0296;
  AtrHeaderSize = 16;

  { Sektory bootu są fizycznie zawsze pojedynczej gęstości. }
  BootSectorCount = 3;
  BootSectorSize = 128;

  { Numer sektora w Atari jest 16-bitowy, stąd górna granica sensownego obrazu. }
  MaxAtariSectorCount = 65535;

  { Zabezpieczenie przed alokacją gigabajtów na podstawie uszkodzonego nagłówka.
    Trzybajtowy licznik paragrafów nie jest w stanie opisać więcej. }
  MaxImageDataSize = $FFFFFF * 16;

type
  EAtrError = class(Exception);

  { Rodzaj kontenera. XFD to surowe sektory bez nagłówka. }
  TAtrContainerKind = (ckAtr, ckXfd);

  { Jak interpretować pierwsze 3 sektory obrazu DD/QD.
      bsAuto  - na podstawie rozmiaru danych (patrz LoadAtr),
      bsShort - 128 B każdy (zgodnie ze specyfikacją ATR),
      bsFull  - pełny rozmiar sektora.
    Tryb jawny jest potrzebny, bo część obrazów ma niespójny nagłówek i
    o właściwym układzie rozstrzyga dopiero zawartość (patrz Atari.Fs.Detect). }
  TBootSectorMode = (bsAuto, bsShort, bsFull);

  TAtrImage = class
  private
    FKind: TAtrContainerKind;
    FSectorSize: Word;
    FSectorCount: LongWord;
    FShortBootSectors: Boolean;
    FWriteProtected: Boolean;
    FModified: Boolean;
    FTruncated: Boolean;
    FSectorsPresent: LongWord;
    FFileName: string;
    { Nagłówek zachowywany w oryginale, żeby nie gubić CRC/pól nieużywanych. }
    FHeader: array [0 .. AtrHeaderSize - 1] of Byte;
    FData: TBytes;
    { Kopia danych z chwili wczytania. Zapis różnicowy porównuje się z nią, żeby
      odłożyć na dysk tylko te sektory, które faktycznie się zmieniły. Kod
      systemów plików pisze wprost przez SectorPtr, więc znaczniki ustawiane
      przy każdym zapisie byłyby zawodne - jeden pominięty zapis to cicha utrata
      danych. Porównanie nie da się oszukać. }
    FBaseline: TBytes;
    FInPlaceWrites: Boolean;
    function FirstContiguousSector: LongWord;
    procedure UpdateHeader;
    procedure SnapshotBaseline;
    function SaveInPlace(const AFileName: string): Boolean;
    procedure InitGeometry(ASectorSize: Word; ASectorCount: LongWord;
      AShortBootSectors: Boolean);
    procedure LoadAtr(AStream: TStream; AMode: TBootSectorMode);
    procedure LoadXfd(AStream: TStream);
    procedure ReadSectorsFrom(AStream: TStream);
    function GetSectorOffset(ASector: LongWord): NativeInt;
    procedure SetWriteProtected(AValue: Boolean);
  public
    { Nowy, wyzerowany obraz o podanej geometrii. }
    constructor CreateNew(ASectorSize: Word; ASectorCount: LongWord;
      AShortBootSectors: Boolean = True);
    constructor CreateFromStream(AStream: TStream; const AFileName: string = '';
      AMode: TBootSectorMode = bsAuto);
    constructor CreateFromFile(const AFileName: string;
      AMode: TBootSectorMode = bsAuto);

    procedure SaveToStream(AStream: TStream);
    { Zapis przez plik tymczasowy + podmiana, żeby przerwany zapis nie zniszczył
      istniejącego obrazu. }
    procedure SaveToFile(const AFileName: string = '');

    { Zapis różnicowy: nadpisanie w miejscu tylko tych sektorów, które się
      zmieniły, zamiast odkładania całego obrazu przez plik tymczasowy. Dla
      obrazu 16 MB to różnica między kilkoma kilobajtami a 16 MB na każdy
      dodany plik - widoczna wszędzie, a dramatyczna, gdy obraz leży na dysku
      sieciowym albo w folderze współdzielonym maszyny wirtualnej.

      Kosztem jest atomowość: przerwany zapis zostawia obraz częściowo
      zmieniony, podczas gdy droga przez plik tymczasowy zostawia nietknięty
      oryginał. Dlatego domyślnie wyłączone - włączają to wtyczki menedżerów
      plików, gdzie operacji jest wiele i są drobne. atrtool zostaje na drodze
      bezpiecznej. }
    property InPlaceWrites: Boolean read FInPlaceWrites write FInPlaceWrites;

    { Wskaźnik na początek sektora (1-based). Najszybsza droga dla kodu FS. }
    function SectorPtr(ASector: LongWord): PByte;
    procedure ReadSector(ASector: LongWord; ABuffer: Pointer; ASize: Integer);
    procedure WriteSector(ASector: LongWord; ABuffer: Pointer; ASize: Integer);
    procedure ClearSector(ASector: LongWord);

    { Ile bajtów sektora jest realnie użyteczne. Dla sektorów bootu w obrazach
      DD/QD to 128, nie SectorSize. }
    function SectorDataSize(ASector: LongWord): Word;
    function IsValidSector(ASector: LongWord): Boolean;

    { Odczyt/zapis 16-bitowych pól little-endian wewnątrz sektora. }
    function GetSectorWord(ASector: LongWord; AOffset: Integer): Word;
    procedure SetSectorWord(ASector: LongWord; AOffset: Integer; AValue: Word);

    { Rozmiar danych bez nagłówka, tak jak liczy go nagłówek ATR. }
    function ImageDataSize: Int64;
    function FileSize: Int64;
    function Describe: string;
    { Kopia 16-bajtowego nagłówka w postaci wczytanej z pliku (dla ckXfd zera). }
    function HeaderBytes: TBytes;

    property Kind: TAtrContainerKind read FKind;
    property SectorSize: Word read FSectorSize;
    property SectorCount: LongWord read FSectorCount;
    property ShortBootSectors: Boolean read FShortBootSectors;
    property WriteProtected: Boolean read FWriteProtected write SetWriteProtected;
    property Modified: Boolean read FModified write FModified;
    { True, jeśli plik był krótszy niż zapowiadał nagłówek (brakujące sektory
      wypełniono zerami). }
    property Truncated: Boolean read FTruncated;
    { Ile sektorów było w pliku w całości. Systemy plików nie powinny alokować
      sektorów powyżej tej wartości, bo w oryginalnym pliku ich nie było. }
    property SectorsPresent: LongWord read FSectorsPresent;
    property FileName: string read FFileName write FFileName;
  end;

{ Czy podany rozmiar sektora obsługujemy. }
function IsSupportedSectorSize(ASectorSize: Word): Boolean;

{ Rozmiar danych obrazu dla geometrii - z uwzględnieniem krótkich sektorów bootu. }
function CalcImageDataSize(ASectorSize: Word; ASectorCount: LongWord;
  AShortBootSectors: Boolean): Int64;

implementation

const
  SupportedSectorSizes: array [0 .. 2] of Word = (128, 256, 512);

function IsSupportedSectorSize(ASectorSize: Word): Boolean;
var
  I: Integer;
begin
  for I := Low(SupportedSectorSizes) to High(SupportedSectorSizes) do
    if SupportedSectorSizes[I] = ASectorSize then
      Exit(True);
  Result := False;
end;

function CalcImageDataSize(ASectorSize: Word; ASectorCount: LongWord;
  AShortBootSectors: Boolean): Int64;
var
  ShortCount: LongWord;
begin
  Result := Int64(ASectorCount) * ASectorSize;
  if AShortBootSectors and (ASectorSize > BootSectorSize) then
  begin
    if ASectorCount < BootSectorCount then
      ShortCount := ASectorCount
    else
      ShortCount := BootSectorCount;
    Dec(Result, Int64(ShortCount) * (ASectorSize - BootSectorSize));
  end;
end;

{ TAtrImage }

procedure TAtrImage.InitGeometry(ASectorSize: Word; ASectorCount: LongWord;
  AShortBootSectors: Boolean);
begin
  if not IsSupportedSectorSize(ASectorSize) then
    raise EAtrError.CreateFmt('Nieobsługiwany rozmiar sektora: %d', [ASectorSize]);
  if ASectorCount = 0 then
    raise EAtrError.Create('Obraz nie zawiera żadnych sektorów');
  if Int64(ASectorCount) * ASectorSize > MaxImageDataSize then
    raise EAtrError.CreateFmt('Obraz za duży: %d sektorów po %d bajtów',
      [ASectorCount, ASectorSize]);

  FSectorSize := ASectorSize;
  FSectorCount := ASectorCount;
  FShortBootSectors := AShortBootSectors and (ASectorSize > BootSectorSize);
  FSectorsPresent := ASectorCount;   { obraz z pamięci ma wszystkie sektory }
  SetLength(FData, NativeInt(ASectorCount) * ASectorSize);
end;

constructor TAtrImage.CreateNew(ASectorSize: Word; ASectorCount: LongWord;
  AShortBootSectors: Boolean);
begin
  inherited Create;
  FKind := ckAtr;
  InitGeometry(ASectorSize, ASectorCount, AShortBootSectors);
  FillChar(FHeader[0], AtrHeaderSize, 0);
  FModified := True;
end;

constructor TAtrImage.CreateFromStream(AStream: TStream; const AFileName: string;
  AMode: TBootSectorMode);
var
  Magic: Word;
begin
  inherited Create;
  FFileName := AFileName;
  Magic := 0;

  if AStream.Size < AtrHeaderSize then
    raise EAtrError.CreateFmt('Plik za mały na obraz dyskietki (%d bajtów)',
      [AStream.Size]);

  AStream.Position := 0;
  AStream.ReadBuffer(Magic, SizeOf(Magic));
  AStream.Position := 0;

  if Magic = AtrMagic then
  begin
    FKind := ckAtr;
    LoadAtr(AStream, AMode);
  end
  else
  begin
    FKind := ckXfd;
    LoadXfd(AStream);
  end;

  { Stan odniesienia dla zapisu różnicowego - patrz SaveInPlace. }
  SnapshotBaseline;
end;

constructor TAtrImage.CreateFromFile(const AFileName: string;
  AMode: TBootSectorMode);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    CreateFromStream(Stream, AFileName, AMode);
  finally
    Stream.Free;
  end;
end;

procedure TAtrImage.LoadAtr(AStream: TStream; AMode: TBootSectorMode);
var
  DataSize: Int64;
  SecSize: Word;
  Count: LongWord;
  ShortBoot: Boolean;
  Padding: LongWord;
begin
  AStream.ReadBuffer(FHeader[0], AtrHeaderSize);

  SecSize := FHeader[4] or (FHeader[5] shl 8);
  if not IsSupportedSectorSize(SecSize) then
    raise EAtrError.CreateFmt('Nieobsługiwany rozmiar sektora w nagłówku: %d',
      [SecSize]);

  { Licznik paragrafów (16 B) rozłożony na bajty 2, 3 i 6. }
  DataSize := (Int64(FHeader[2]) shl 4) or (Int64(FHeader[3]) shl 12) or
    (Int64(FHeader[6]) shl 20);
  if DataSize = 0 then
    raise EAtrError.Create('Nagłówek ATR podaje zerowy rozmiar danych');

  Padding := BootSectorCount * (SecSize - BootSectorSize);

  if SecSize = BootSectorSize then
  begin
    { Przy 128 B nie ma różnicy między wariantami. }
    ShortBoot := False;
    Count := DataSize div SecSize;
  end
  else
  begin
    case AMode of
      bsShort: ShortBoot := True;
      bsFull: ShortBoot := False;
    else
      { Auto: specyfikacja mówi o krótkich sektorach bootu, więc wybieramy je,
        gdy rozmiar danych na to pozwala. Wariant pełnowymiarowy tylko wtedy,
        gdy tylko on jest spójny z nagłówkiem. }
      ShortBoot := (DataSize + Padding) mod SecSize = 0;
      if not ShortBoot then
        ShortBoot := DataSize mod SecSize <> 0;
    end;

    if ShortBoot then
    begin
      if (DataSize + Padding) mod SecSize <> 0 then
        { Nagłówek niespójny z układem - zaokrąglamy w górę, żeby nie zgubić
          danych, i sygnalizujemy to flagą Truncated. }
        FTruncated := True;
      Count := (DataSize + Padding + SecSize - 1) div SecSize;
    end
    else
    begin
      if DataSize mod SecSize <> 0 then
        FTruncated := True;
      Count := (DataSize + SecSize - 1) div SecSize;
    end;
  end;

  InitGeometry(SecSize, Count, ShortBoot);
  FWriteProtected := (FHeader[15] and $01) <> 0;
  ReadSectorsFrom(AStream);
end;

procedure TAtrImage.LoadXfd(AStream: TStream);
var
  Size: Int64;
  SecSize: Word;
begin
  Size := AStream.Size;

  { Rozmiar sektora nie jest nigdzie zapisany - zgadujemy z rozmiaru pliku.
    Znane geometrie mają priorytet, potem heurystyka. }
  if (Size = 720 * 128) or (Size = 1040 * 128) then
    SecSize := 128
  else if (Size mod 256 = 0) and (Size >= 720 * 256) then
    SecSize := 256
  else if Size mod 128 = 0 then
    SecSize := 128
  else if (Size > AtrHeaderSize) and ((Size - AtrHeaderSize) mod 128 = 0) then
    { Rozmiar pasuje do ATR-a, ale sygnatura $0296 jest inna - najpewniej
      uszkodzony albo zaszyfrowany nagłówek. }
    raise EAtrError.CreateFmt('Brak sygnatury ATR ($96 $02), a rozmiar (%d B) ' +
      'pasuje do obrazu ATR - nagłówek jest prawdopodobnie uszkodzony', [Size])
  else
    raise EAtrError.CreateFmt(
      'Nie rozpoznano formatu obrazu (%d bajtów, brak nagłówka ATR)', [Size]);

  FillChar(FHeader[0], AtrHeaderSize, 0);
  InitGeometry(SecSize, Size div SecSize, False);
  ReadSectorsFrom(AStream);
end;

{ Wczytanie danych obrazu. Krótkie sektory bootu idą pojedynczo, cała reszta
  jednym odczytem - obraz 16 MB to 65535 sektorów, a odczyt sektor po sektorze
  oznaczał tyle samo wywołań systemowych. Na dysku lokalnym to ułamki
  mikrosekundy każde, ale przez emulację, folder współdzielony maszyny wirtualnej
  albo skaner antywirusowy robi się z tego różnica między sekundami i godzinami. }
procedure TAtrImage.ReadSectorsFrom(AStream: TStream);
var
  Sector, First: LongWord;
  Want, Got: Integer;
  Offset: NativeInt;
  BulkBytes, BulkGot: Int64;
begin
  FSectorsPresent := 0;
  First := FirstContiguousSector;

  { Sektory o rozmiarze innym niż SectorSize - w praktyce trzy sektory bootu. }
  for Sector := 1 to First - 1 do
  begin
    Want := SectorDataSize(Sector);
    Offset := GetSectorOffset(Sector);
    Got := AStream.Read(FData[Offset], Want);
    if Got < Want then
    begin
      FTruncated := True;
      Exit;
    end;
    FSectorsPresent := Sector;
  end;

  if First > FSectorCount then
    Exit;

  BulkBytes := Int64(FSectorCount - First + 1) * FSectorSize;
  BulkGot := AStream.Read(FData[GetSectorOffset(First)], BulkBytes);
  if BulkGot < 0 then
    BulkGot := 0;

  { Plik krótszy niż zapowiada nagłówek - brakujące sektory zostają zerowe.
    Sektor przeczytany częściowo nie liczy się jako obecny, tak samo jak
    w odczycie sektor po sektorze. }
  FSectorsPresent := First - 1 + LongWord(BulkGot div FSectorSize);
  if BulkGot < BulkBytes then
    FTruncated := True;
end;

{ Pierwszy sektor, od którego układ w pamięci pokrywa się z układem w pliku.
  Krótkie sektory bootu w obrazach DD/QD zajmują w pliku 128 bajtów, a w pamięci
  SectorSize, więc dopiero za nimi da się czytać i pisać jednym ruchem. }
function TAtrImage.FirstContiguousSector: LongWord;
begin
  Result := 1;
  while (Result <= FSectorCount) and (Result <= 3) and
    (SectorDataSize(Result) <> FSectorSize) do
    Inc(Result);
end;

procedure TAtrImage.UpdateHeader;
var
  DataSize: Int64;
  Paragraphs: LongWord;
begin
  if FKind <> ckAtr then
    Exit;
  DataSize := ImageDataSize;
  Paragraphs := DataSize div 16;

  FHeader[0] := AtrMagic and $FF;
  FHeader[1] := AtrMagic shr 8;
  FHeader[2] := Paragraphs and $FF;
  FHeader[3] := (Paragraphs shr 8) and $FF;
  FHeader[4] := FSectorSize and $FF;
  FHeader[5] := (FSectorSize shr 8) and $FF;
  FHeader[6] := (Paragraphs shr 16) and $FF;
  if FWriteProtected then
    FHeader[15] := FHeader[15] or $01
  else
    FHeader[15] := FHeader[15] and not $01;
end;

{ Zapamiętanie stanu, względem którego liczymy różnice przy zapisie. }
procedure TAtrImage.SnapshotBaseline;
begin
  SetLength(FBaseline, Length(FData));
  if Length(FData) > 0 then
    Move(FData[0], FBaseline[0], Length(FData));
end;

procedure TAtrImage.SaveToStream(AStream: TStream);
var
  Sector, First: LongWord;
begin
  UpdateHeader;
  if FKind = ckAtr then
    AStream.WriteBuffer(FHeader[0], AtrHeaderSize);

  First := FirstContiguousSector;
  for Sector := 1 to First - 1 do
    AStream.WriteBuffer(FData[GetSectorOffset(Sector)], SectorDataSize(Sector));

  { Reszta jednym zapisem - patrz komentarz przy ReadSectorsFrom. }
  if First <= FSectorCount then
    AStream.WriteBuffer(FData[GetSectorOffset(First)],
      Int64(FSectorCount - First + 1) * FSectorSize);
end;

{ Nadpisanie w miejscu tylko zmienionych sektorów. Zwraca False, gdy nie da się
  tego bezpiecznie zrobić - wtedy wołający idzie drogą przez plik tymczasowy.

  Offsety w pliku nie są tym samym co offsety w pamięci: w obrazach DD/QD trzy
  sektory bootu zajmują w pliku po 128 bajtów, a w pamięci po SectorSize.
  Dlatego idziemy sektor po sektorze i liczymy pozycję w pliku tak samo, jak
  robi to SaveToStream. }
function TAtrImage.SaveInPlace(const AFileName: string): Boolean;
var
  Stream: TFileStream;
  Sector, RunStart: LongWord;
  FileOffset, RunOffset, RunBytes, Expected: Int64;

  function SectorChanged(ASector: LongWord): Boolean;
  var
    Offset: NativeInt;
  begin
    Offset := GetSectorOffset(ASector);
    Result := not CompareMem(@FData[Offset], @FBaseline[Offset],
      SectorDataSize(ASector));
  end;

  { Dwa kolejne sektory da się zapisać jednym ruchem tylko wtedy, gdy oba
    zajmują w pliku tyle samo, ile w pamięci. Krótkie sektory bootu w obrazach
    DD/QD tego nie spełniają: w pliku mają 128 bajtów, w pamięci SectorSize,
    więc ciąg przez tę granicę zapisałby dane pod złe offsety. }
  function CanExtendRun(ASector: LongWord): Boolean;
  begin
    Result := (ASector < FSectorCount) and
      (SectorDataSize(ASector) = FSectorSize) and
      (SectorDataSize(ASector + 1) = FSectorSize) and
      SectorChanged(ASector + 1);
  end;

begin
  Result := False;
  if Length(FBaseline) <> Length(FData) then
    Exit;
  if not FileExists(AFileName) then
    Exit;

  Expected := ImageDataSize;
  if FKind = ckAtr then
    Expected := Expected + AtrHeaderSize;

  UpdateHeader;
  Stream := TFileStream.Create(AFileName, fmOpenReadWrite or fmShareExclusive);
  try
    { Rozmiar musi się zgadzać co do bajtu - inaczej to nie jest ten obraz
      i zapis w miejscu mógłby go rozjechać. }
    if Stream.Size <> Expected then
      Exit(False);

    if FKind = ckAtr then
    begin
      Stream.Position := 0;
      Stream.WriteBuffer(FHeader[0], AtrHeaderSize);
      FileOffset := AtrHeaderSize;
    end
    else
      FileOffset := 0;

    Sector := 1;
    while Sector <= FSectorCount do
    begin
      if not SectorChanged(Sector) then
      begin
        FileOffset := FileOffset + SectorDataSize(Sector);
        Inc(Sector);
        Continue;
      end;

      RunStart := Sector;
      RunOffset := FileOffset;
      RunBytes := SectorDataSize(Sector);
      FileOffset := FileOffset + SectorDataSize(Sector);

      while CanExtendRun(Sector) do
      begin
        Inc(Sector);
        RunBytes := RunBytes + SectorDataSize(Sector);
        FileOffset := FileOffset + SectorDataSize(Sector);
      end;

      Stream.Position := RunOffset;
      Stream.WriteBuffer(FData[GetSectorOffset(RunStart)], RunBytes);
      Inc(Sector);
    end;
    Result := True;
  finally
    Stream.Free;
  end;
  if Result then
    SnapshotBaseline;
end;

procedure TAtrImage.SaveToFile(const AFileName: string);
var
  Target, TempName: string;
  Stream: TFileStream;
begin
  if AFileName <> '' then
    Target := AFileName
  else
    Target := FFileName;
  if Target = '' then
    raise EAtrError.Create('Nie podano nazwy pliku do zapisu');

  if FInPlaceWrites and SaveInPlace(Target) then
  begin
    FFileName := Target;
    FModified := False;
    Exit;
  end;

  TempName := Target + '.tmp';
  Stream := TFileStream.Create(TempName, fmCreate);
  try
    try
      SaveToStream(Stream);
    finally
      Stream.Free;
    end;
    if FileExists(Target) then
      DeleteFile(Target);
    if not RenameFile(TempName, Target) then
      raise EAtrError.CreateFmt('Nie udało się zapisać "%s"', [Target]);
  except
    if FileExists(TempName) then
      DeleteFile(TempName);
    raise;
  end;

  FFileName := Target;
  FModified := False;
end;

function TAtrImage.GetSectorOffset(ASector: LongWord): NativeInt;
begin
  Result := NativeInt(ASector - 1) * FSectorSize;
end;

function TAtrImage.IsValidSector(ASector: LongWord): Boolean;
begin
  Result := (ASector >= 1) and (ASector <= FSectorCount);
end;

function TAtrImage.SectorPtr(ASector: LongWord): PByte;
begin
  if not IsValidSector(ASector) then
    raise EAtrError.CreateFmt('Numer sektora %d poza zakresem 1..%d',
      [ASector, FSectorCount]);
  Result := PByte(@FData[GetSectorOffset(ASector)]);
end;

function TAtrImage.SectorDataSize(ASector: LongWord): Word;
begin
  if FShortBootSectors and (ASector <= BootSectorCount) then
    Result := BootSectorSize
  else
    Result := FSectorSize;
end;

procedure TAtrImage.ReadSector(ASector: LongWord; ABuffer: Pointer;
  ASize: Integer);
begin
  if ASize > FSectorSize then
    ASize := FSectorSize;
  Move(SectorPtr(ASector)^, ABuffer^, ASize);
end;

procedure TAtrImage.WriteSector(ASector: LongWord; ABuffer: Pointer;
  ASize: Integer);
begin
  if ASize > FSectorSize then
    ASize := FSectorSize;
  Move(ABuffer^, SectorPtr(ASector)^, ASize);
  FModified := True;
end;

procedure TAtrImage.ClearSector(ASector: LongWord);
begin
  FillChar(SectorPtr(ASector)^, FSectorSize, 0);
  FModified := True;
end;

function TAtrImage.GetSectorWord(ASector: LongWord; AOffset: Integer): Word;
var
  P: PByte;
begin
  if (AOffset < 0) or (AOffset + 1 >= FSectorSize) then
    raise EAtrError.CreateFmt('Offset %d poza sektorem', [AOffset]);
  P := SectorPtr(ASector);
  Inc(P, AOffset);
  Result := P^;
  Inc(P);
  Result := Result or (Word(P^) shl 8);
end;

procedure TAtrImage.SetSectorWord(ASector: LongWord; AOffset: Integer;
  AValue: Word);
var
  P: PByte;
begin
  if (AOffset < 0) or (AOffset + 1 >= FSectorSize) then
    raise EAtrError.CreateFmt('Offset %d poza sektorem', [AOffset]);
  P := SectorPtr(ASector);
  Inc(P, AOffset);
  P^ := AValue and $FF;
  Inc(P);
  P^ := AValue shr 8;
  FModified := True;
end;

procedure TAtrImage.SetWriteProtected(AValue: Boolean);
begin
  if FWriteProtected <> AValue then
  begin
    FWriteProtected := AValue;
    FModified := True;
  end;
end;

function TAtrImage.ImageDataSize: Int64;
begin
  Result := CalcImageDataSize(FSectorSize, FSectorCount, FShortBootSectors);
end;

function TAtrImage.FileSize: Int64;
begin
  Result := ImageDataSize;
  if FKind = ckAtr then
    Inc(Result, AtrHeaderSize);
end;

function TAtrImage.HeaderBytes: TBytes;
begin
  Result := nil;
  SetLength(Result, AtrHeaderSize);
  Move(FHeader[0], Result[0], AtrHeaderSize);
end;

function TAtrImage.Describe: string;
const
  KindNames: array [TAtrContainerKind] of string = ('ATR', 'XFD');
begin
  Result := Format('%s, %d sektorów x %d B = %d B', [KindNames[FKind],
    FSectorCount, FSectorSize, ImageDataSize]);
  if FShortBootSectors then
    Result := Result + ', krótkie sektory bootu';
  if FWriteProtected then
    Result := Result + ', tylko do odczytu';
  if FTruncated then
    Result := Result + ', OBRAZ UCIĘTY';
end;

end.
