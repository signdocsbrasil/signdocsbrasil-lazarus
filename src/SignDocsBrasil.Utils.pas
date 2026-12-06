unit SignDocsBrasil.Utils;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Funcoes utilitarias sem estado (codificacao, UUID, base64, datas).

  Texto: o SDK trata os valores string como texto e os converte para UTF-8 ao
  montar o JSON e as URLs (a conversao respeita a code page da string). Em
  aplicacoes Lazarus/LCL as strings ja sao UTF-8.

  Linux/Unix: se a code page padrao do programa nao for UTF-8 (acontece com
  LANG=C, comum em servicos systemd e conteineres), a inicializacao desta unit
  chama SetMultiByteConversionCodePage(CP_UTF8). Sem isso, nomes como "Joao"
  com til viram "Jo?o" ao passar pelo JSON. Para nao mexer nisso, compile com
  -dSIGNDOCSBRASIL_NO_UTF8_DEFAULT. No Windows nada e alterado. }

interface

uses
  SysUtils;

{ O mesmo texto em UTF-8 de verdade, convertido a partir da code page que a
  string carrega. Necessario antes de entregar texto ao fpjson: no FPC 3.2.2,
  atribuir uma string 1252 a um UTF8String mantem os bytes 1252, e o GetJSON
  le os bytes como UTF-8 ("ã" vira "?"). }
function SignDocsBrasilToUtf8(const AValue: RawByteString): UTF8String;

{ Bytes UTF-8 do texto (sem BOM). }
function SignDocsBrasilUtf8Bytes(const AValue: string): TBytes;

{ Texto a partir de bytes UTF-8. }
function SignDocsBrasilUtf8String(const ABytes: TBytes): string;

{ Percent-encoding RFC 3986 sobre os bytes UTF-8 (para caminho e query). }
function SignDocsBrasilUrlEncode(const AValue: string): string;

{ Codificacao application/x-www-form-urlencoded (espaco vira '+'). }
function SignDocsBrasilFormEncode(const AValue: string): string;

{ UUID v4 aleatorio, minusculo, sem chaves. }
function SignDocsBrasilNewIdempotencyKey: string;

{ Base64 sem quebras de linha. }
function SignDocsBrasilBase64Encode(const ABytes: TBytes): string;
function SignDocsBrasilBase64Decode(const AText: string): TBytes;

{ Hexadecimal minusculo. }
function SignDocsBrasilBytesToHex(const ABytes: TBytes): string;

{ Comparacao em tempo constante (em relacao ao conteudo) de duas strings. }
function SignDocsBrasilConstantTimeEquals(const A, B: string): Boolean;

{ Segundos desde 1970-01-01 UTC. }
function SignDocsBrasilUnixNow: Int64;

{ Converte "2026-12-04T13:22:11.123Z" em TDateTime UTC. Devolve 0 para texto
  vazio ou invalido. Desvios como "-03:00" sao aplicados. }
function SignDocsBrasilIsoToDateTimeUtc(const AIso: string): TDateTime;

{ Le o arquivo inteiro. Levanta ESignDocsBrasilError se nao existir. }
function SignDocsBrasilReadFileBytes(const APath: string): TBytes;

{ Grava os bytes no arquivo (substitui). }
procedure SignDocsBrasilWriteFileBytes(const APath: string; const ABytes: TBytes);

{ Mantem so os digitos. }
function SignDocsBrasilOnlyDigits(const AValue: string): string;

implementation

uses
  Classes, DateUtils, base64, SignDocsBrasil.Errors;

function SignDocsBrasilToUtf8(const AValue: RawByteString): UTF8String;
var
  R: RawByteString;
begin
  R := AValue;
  if (R <> '') and (StringCodePage(R) <> CP_UTF8) then
    SetCodePage(R, CP_UTF8, True);
  Result := '';
  SetLength(Result, Length(R));
  if Length(R) > 0 then
    Move(R[1], Result[1], Length(R));
end;

function SignDocsBrasilUtf8Bytes(const AValue: string): TBytes;
var
  U: UTF8String;
begin
  Result := nil;
  U := SignDocsBrasilToUtf8(AValue);
  SetLength(Result, Length(U));
  if Length(U) > 0 then
    Move(U[1], Result[0], Length(U));
end;

function SignDocsBrasilUtf8String(const ABytes: TBytes): string;
var
  U: UTF8String;
begin
  SetLength(U, Length(ABytes));
  if Length(ABytes) > 0 then
    Move(ABytes[0], U[1], Length(ABytes));
  Result := string(U);
end;

function DoEncode(const AValue: string; AForm: Boolean): string;
const
  HexDigits: array[0..15] of Char = '0123456789ABCDEF';
var
  B: TBytes;
  I: Integer;
  C: Byte;
begin
  Result := '';
  B := SignDocsBrasilUtf8Bytes(AValue);
  for I := 0 to High(B) do
  begin
    C := B[I];
    if (C in [Ord('0')..Ord('9'), Ord('A')..Ord('Z'), Ord('a')..Ord('z')]) or
      (C in [Ord('-'), Ord('.'), Ord('_'), Ord('~')]) then
      Result := Result + Chr(C)
    else if AForm and (C = Ord(' ')) then
      Result := Result + '+'
    else
      Result := Result + '%' + HexDigits[C shr 4] + HexDigits[C and $F];
  end;
end;

function SignDocsBrasilUrlEncode(const AValue: string): string;
begin
  Result := DoEncode(AValue, False);
end;

function SignDocsBrasilFormEncode(const AValue: string): string;
begin
  Result := DoEncode(AValue, True);
end;

function SignDocsBrasilNewIdempotencyKey: string;
var
  G: TGUID;
  S: string;
begin
  if CreateGUID(G) <> 0 then
    raise ESignDocsBrasilError.Create('Nao foi possivel gerar um UUID.');
  // Forca versao 4 e variante RFC 4122.
  G.D3 := (G.D3 and $0FFF) or $4000;
  G.D4[0] := (G.D4[0] and $3F) or $80;
  S := GUIDToString(G);           // {XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX}
  Result := LowerCase(Copy(S, 2, Length(S) - 2));
end;

function SignDocsBrasilBase64Encode(const ABytes: TBytes): string;
var
  Raw: RawByteString;
begin
  SetLength(Raw, Length(ABytes));
  if Length(ABytes) > 0 then
    Move(ABytes[0], Raw[1], Length(ABytes));
  Result := EncodeStringBase64(Raw);
end;

function SignDocsBrasilBase64Decode(const AText: string): TBytes;
var
  Raw: RawByteString;
begin
  Result := nil;
  Raw := DecodeStringBase64(AText);
  SetLength(Result, Length(Raw));
  if Length(Raw) > 0 then
    Move(Raw[1], Result[0], Length(Raw));
end;

function SignDocsBrasilBytesToHex(const ABytes: TBytes): string;
const
  HexDigits: array[0..15] of Char = '0123456789abcdef';
var
  I: Integer;
begin
  SetLength(Result, Length(ABytes) * 2);
  for I := 0 to High(ABytes) do
  begin
    Result[I * 2 + 1] := HexDigits[ABytes[I] shr 4];
    Result[I * 2 + 2] := HexDigits[ABytes[I] and $F];
  end;
end;

function SignDocsBrasilConstantTimeEquals(const A, B: string): Boolean;
var
  I, LenA, LenB, N: Integer;
  Diff: Integer;
  CA, CB: Integer;
begin
  LenA := Length(A);
  LenB := Length(B);
  Diff := LenA xor LenB;
  if LenA > LenB then N := LenA else N := LenB;
  for I := 1 to N do
  begin
    if I <= LenA then CA := Ord(A[I]) else CA := 0;
    if I <= LenB then CB := Ord(B[I]) else CB := 0;
    Diff := Diff or (CA xor CB);
  end;
  Result := Diff = 0;
end;

function SignDocsBrasilUnixNow: Int64;
begin
  Result := DateTimeToUnix(LocalTimeToUniversal(Now));
end;

function SignDocsBrasilIsoToDateTimeUtc(const AIso: string): TDateTime;
var
  S: string;
  Y, Mo, D, H, Mi, Se, Ms, OffH, OffM, P: Integer;
  Sign: Integer;
  Frac: string;
begin
  Result := 0;
  S := Trim(AIso);
  if Length(S) < 19 then
    Exit;
  try
    Y := StrToInt(Copy(S, 1, 4));
    Mo := StrToInt(Copy(S, 6, 2));
    D := StrToInt(Copy(S, 9, 2));
    H := StrToInt(Copy(S, 12, 2));
    Mi := StrToInt(Copy(S, 15, 2));
    Se := StrToInt(Copy(S, 18, 2));
    Ms := 0;
    P := 20;
    if (P <= Length(S)) and (S[P] = '.') then
    begin
      Inc(P);
      Frac := '';
      while (P <= Length(S)) and (S[P] in ['0'..'9']) do
      begin
        Frac := Frac + S[P];
        Inc(P);
      end;
      Frac := Copy(Frac + '000', 1, 3);
      Ms := StrToInt(Frac);
    end;
    Result := EncodeDateTime(Y, Mo, D, H, Mi, Se, Ms);
    if (P <= Length(S)) and (S[P] in ['+', '-']) then
    begin
      if S[P] = '+' then Sign := 1 else Sign := -1;
      OffH := StrToIntDef(Copy(S, P + 1, 2), 0);
      OffM := StrToIntDef(Copy(S, P + 4, 2), 0);
      Result := Result - Sign * (OffH * 60 + OffM) / MinsPerDay;
    end;
  except
    Result := 0;
  end;
end;

function SignDocsBrasilReadFileBytes(const APath: string): TBytes;
var
  FS: TFileStream;
begin
  if not FileExists(APath) then
    raise ESignDocsBrasilError.CreateFmt('Arquivo nao encontrado: %s', [APath]);
  Result := nil;
  FS := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, FS.Size);
    if FS.Size > 0 then
      FS.ReadBuffer(Result[0], FS.Size);
  finally
    FS.Free;
  end;
end;

procedure SignDocsBrasilWriteFileBytes(const APath: string; const ABytes: TBytes);
var
  FS: TFileStream;
begin
  FS := TFileStream.Create(APath, fmCreate);
  try
    if Length(ABytes) > 0 then
      FS.WriteBuffer(ABytes[0], Length(ABytes));
  finally
    FS.Free;
  end;
end;

function SignDocsBrasilOnlyDigits(const AValue: string): string;
var
  C: Char;
begin
  Result := '';
  for C in AValue do
    if C in ['0'..'9'] then
      Result := Result + C;
end;

initialization
{$IF DEFINED(UNIX) AND NOT DEFINED(SIGNDOCSBRASIL_NO_UTF8_DEFAULT)}
  if DefaultSystemCodePage <> CP_UTF8 then
    SetMultiByteConversionCodePage(CP_UTF8);
{$ENDIF}

end.
