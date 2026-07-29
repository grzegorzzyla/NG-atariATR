{
  Atari.Geometry - standardowe geometrie dyskietek/partycji Atari oraz
  parsowanie rozmiarów podawanych przez użytkownika ("sd", "dd", "16M",
  "65535x256").
}
unit Atari.Geometry;

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
{$ENDIF}

interface

uses
  SysUtils, Atari.Atr;

type
  TDiskGeometry = record
    SectorSize: Word;
    SectorCount: LongWord;
    Alias: string;
    Description: string;
  end;

const
  StandardGeometries: array [0 .. 12] of TDiskGeometry = (
    (SectorSize: 128; SectorCount: 720;   Alias: 'sd';    Description: 'SD 90K'),
    (SectorSize: 128; SectorCount: 1040;  Alias: 'ed';    Description: 'ED/Medium 130K'),
    (SectorSize: 256; SectorCount: 720;   Alias: 'dd';    Description: 'DD 180K'),
    (SectorSize: 256; SectorCount: 1440;  Alias: 'qd';    Description: 'DD dwustronna 360K'),
    (SectorSize: 256; SectorCount: 2880;  Alias: 'dd720'; Description: 'DD 720K'),
    (SectorSize: 256; SectorCount: 2048;  Alias: '512k';  Description: 'HD 512K'),
    (SectorSize: 256; SectorCount: 4096;  Alias: '1m';    Description: 'HD 1M'),
    (SectorSize: 256; SectorCount: 8192;  Alias: '2m';    Description: 'HD 2M'),
    (SectorSize: 256; SectorCount: 16384; Alias: '4m';    Description: 'HD 4M'),
    (SectorSize: 256; SectorCount: 32768; Alias: '8m';    Description: 'HD 8M'),
    (SectorSize: 256; SectorCount: 65535; Alias: '16m';   Description: 'HD 16M (maksimum)'),
    (SectorSize: 512; SectorCount: 32768; Alias: '16m512'; Description: '16M, sektory 512 B'),
    (SectorSize: 512; SectorCount: 65535; Alias: '32m512'; Description: '32M, sektory 512 B')
  );

{ Rozpoznaje zapisy:
    - alias ze StandardGeometries ("sd", "dd", "8m", "16m")
    - "<sektory>x<rozmiar>" np. "65535x256"
    - "<sektory>s" np. "1040s" (sektory 128 B, o ile nie podano inaczej)
    - rozmiar w bajtach z sufiksem K/M np. "180K", "16M" - dobierany jest
      najmniejszy standard, który się mieści }
function ParseGeometry(const AText: string; out AGeometry: TDiskGeometry): Boolean;

{ Najmniejsza standardowa geometria mieszcząca podaną liczbę bajtów danych. }
function GeometryForSize(ABytes: Int64; APreferSectorSize: Word;
  out AGeometry: TDiskGeometry): Boolean;

function GeometryToString(const AGeometry: TDiskGeometry): string;
function DescribeGeometry(ASectorSize: Word; ASectorCount: LongWord): string;
function ListGeometryAliases: string;

implementation

function MakeGeometry(ASectorSize: Word; ASectorCount: LongWord): TDiskGeometry;
begin
  Result.SectorSize := ASectorSize;
  Result.SectorCount := ASectorCount;
  Result.Alias := '';
  Result.Description := DescribeGeometry(ASectorSize, ASectorCount);
end;

function DescribeGeometry(ASectorSize: Word; ASectorCount: LongWord): string;
var
  I: Integer;
  Bytes: Int64;
begin
  for I := Low(StandardGeometries) to High(StandardGeometries) do
    if (StandardGeometries[I].SectorSize = ASectorSize) and
      (StandardGeometries[I].SectorCount = ASectorCount) then
      Exit(StandardGeometries[I].Description);

  Bytes := Int64(ASectorCount) * ASectorSize;
  if Bytes >= 1024 * 1024 then
    Result := Format('%.1fM (niestandardowa)', [Bytes / (1024 * 1024)])
  else
    Result := Format('%dK (niestandardowa)', [Bytes div 1024]);
end;

function GeometryToString(const AGeometry: TDiskGeometry): string;
begin
  Result := Format('%d sektorów x %d B - %s',
    [AGeometry.SectorCount, AGeometry.SectorSize, AGeometry.Description]);
end;

function GeometryForSize(ABytes: Int64; APreferSectorSize: Word;
  out AGeometry: TDiskGeometry): Boolean;
var
  I: Integer;
begin
  for I := Low(StandardGeometries) to High(StandardGeometries) do
    if ((APreferSectorSize = 0) or
      (StandardGeometries[I].SectorSize = APreferSectorSize)) and
      (Int64(StandardGeometries[I].SectorCount) *
      StandardGeometries[I].SectorSize >= ABytes) then
    begin
      AGeometry := StandardGeometries[I];
      Exit(True);
    end;
  Result := False;
end;

function ParseGeometry(const AText: string; out AGeometry: TDiskGeometry): Boolean;
var
  S, NumPart: string;
  I, XPos: Integer;
  Count, SecSize: Int64;
  Multiplier: Int64;
  LastChar: Char;
begin
  Result := False;
  S := LowerCase(Trim(AText));
  if S = '' then
    Exit;

  for I := Low(StandardGeometries) to High(StandardGeometries) do
    if StandardGeometries[I].Alias = S then
    begin
      AGeometry := StandardGeometries[I];
      Exit(True);
    end;

  XPos := Pos('x', S);
  if XPos > 1 then
  begin
    if not TryStrToInt64(Copy(S, 1, XPos - 1), Count) then
      Exit;
    if not TryStrToInt64(Copy(S, XPos + 1, MaxInt), SecSize) then
      Exit;
    if (Count < 1) or (Count > MaxAtariSectorCount) then
      Exit;
    if not IsSupportedSectorSize(Word(SecSize)) then
      Exit;
    AGeometry := MakeGeometry(Word(SecSize), LongWord(Count));
    Exit(True);
  end;

  LastChar := S[Length(S)];
  NumPart := Copy(S, 1, Length(S) - 1);

  if LastChar = 's' then
  begin
    if not TryStrToInt64(NumPart, Count) then
      Exit;
    if (Count < 1) or (Count > MaxAtariSectorCount) then
      Exit;
    AGeometry := MakeGeometry(128, LongWord(Count));
    Exit(True);
  end;

  Multiplier := 0;
  case LastChar of
    'k': Multiplier := 1024;
    'm': Multiplier := 1024 * 1024;
  end;

  if Multiplier > 0 then
  begin
    if not TryStrToInt64(NumPart, Count) then
      Exit;
    Result := GeometryForSize(Count * Multiplier, 0, AGeometry);
    Exit;
  end;

  { Sama liczba = liczba sektorów 128 B. }
  if TryStrToInt64(S, Count) and (Count >= 1) and (Count <= MaxAtariSectorCount) then
  begin
    AGeometry := MakeGeometry(128, LongWord(Count));
    Result := True;
  end;
end;

function ListGeometryAliases: string;
var
  I: Integer;
begin
  Result := '';
  for I := Low(StandardGeometries) to High(StandardGeometries) do
    Result := Result + Format('    %-8s %s'#10,
      [StandardGeometries[I].Alias, GeometryToString(StandardGeometries[I])]);
end;

end.
