unit SignDocsBrasil.Hmac;

{$I signdocsbrasil.inc}
{$Q-}{$R-}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  SHA-256 (FIPS 180-4) e HMAC-SHA256 (RFC 2104), em Pascal puro.

  O FPC 3.2.2 nao traz SHA-256 na FCL (o pacote fcl-hash so chegou depois), por
  isso o SDK tem a sua propria implementacao. Ela e conferida pelos testes
  contra os vetores do FIPS 180-2 e da RFC 4231. }

interface

uses
  SysUtils;

function SignDocsBrasilSha256(const AData: TBytes): TBytes;
function SignDocsBrasilHmacSha256(const AKey, AData: TBytes): TBytes;

implementation

const
  K: array[0..63] of LongWord = (
    $428a2f98, $71374491, $b5c0fbcf, $e9b5dba5, $3956c25b, $59f111f1, $923f82a4, $ab1c5ed5,
    $d807aa98, $12835b01, $243185be, $550c7dc3, $72be5d74, $80deb1fe, $9bdc06a7, $c19bf174,
    $e49b69c1, $efbe4786, $0fc19dc6, $240ca1cc, $2de92c6f, $4a7484aa, $5cb0a9dc, $76f988da,
    $983e5152, $a831c66d, $b00327c8, $bf597fc7, $c6e00bf3, $d5a79147, $06ca6351, $14292967,
    $27b70a85, $2e1b2138, $4d2c6dfc, $53380d13, $650a7354, $766a0abb, $81c2c92e, $92722c85,
    $a2bfe8a1, $a81a664b, $c24b8b70, $c76c51a3, $d192e819, $d6990624, $f40e3585, $106aa070,
    $19a4c116, $1e376c08, $2748774c, $34b0bcb5, $391c0cb3, $4ed8aa4a, $5b9cca4f, $682e6ff3,
    $748f82ee, $78a5636f, $84c87814, $8cc70208, $90befffa, $a4506ceb, $bef9a3f7, $c67178f2);

function RotR(X: LongWord; N: Byte): LongWord; inline;
begin
  Result := (X shr N) or (X shl (32 - N));
end;

function SignDocsBrasilSha256(const AData: TBytes): TBytes;
var
  H: array[0..7] of LongWord;
  W: array[0..63] of LongWord;
  Msg: TBytes;
  MsgLen, BitLen: QWord;
  PadLen, I, J, Blk: Integer;
  A, B, C, D, E, F, G, HH, S0, S1, T1, T2, Ch, Maj: LongWord;
begin
  Msg := nil;
  H[0] := $6a09e667; H[1] := $bb67ae85; H[2] := $3c6ef372; H[3] := $a54ff53a;
  H[4] := $510e527f; H[5] := $9b05688c; H[6] := $1f83d9ab; H[7] := $5be0cd19;

  MsgLen := Length(AData);
  PadLen := 64 - Integer((MsgLen + 9) mod 64);
  if PadLen = 64 then PadLen := 0;
  SetLength(Msg, MsgLen + 9 + QWord(PadLen));
  if MsgLen > 0 then
    Move(AData[0], Msg[0], MsgLen);
  FillChar(Msg[MsgLen], Length(Msg) - Integer(MsgLen), 0);
  Msg[MsgLen] := $80;
  BitLen := MsgLen * 8;
  for I := 0 to 7 do
    Msg[Length(Msg) - 1 - I] := Byte(BitLen shr (8 * I));

  for Blk := 0 to (Length(Msg) div 64) - 1 do
  begin
    for I := 0 to 15 do
    begin
      J := Blk * 64 + I * 4;
      W[I] := (LongWord(Msg[J]) shl 24) or (LongWord(Msg[J + 1]) shl 16) or
        (LongWord(Msg[J + 2]) shl 8) or LongWord(Msg[J + 3]);
    end;
    for I := 16 to 63 do
    begin
      S0 := RotR(W[I - 15], 7) xor RotR(W[I - 15], 18) xor (W[I - 15] shr 3);
      S1 := RotR(W[I - 2], 17) xor RotR(W[I - 2], 19) xor (W[I - 2] shr 10);
      W[I] := W[I - 16] + S0 + W[I - 7] + S1;
    end;
    A := H[0]; B := H[1]; C := H[2]; D := H[3];
    E := H[4]; F := H[5]; G := H[6]; HH := H[7];
    for I := 0 to 63 do
    begin
      S1 := RotR(E, 6) xor RotR(E, 11) xor RotR(E, 25);
      Ch := (E and F) xor ((not E) and G);
      T1 := HH + S1 + Ch + K[I] + W[I];
      S0 := RotR(A, 2) xor RotR(A, 13) xor RotR(A, 22);
      Maj := (A and B) xor (A and C) xor (B and C);
      T2 := S0 + Maj;
      HH := G; G := F; F := E; E := D + T1;
      D := C; C := B; B := A; A := T1 + T2;
    end;
    H[0] := H[0] + A; H[1] := H[1] + B; H[2] := H[2] + C; H[3] := H[3] + D;
    H[4] := H[4] + E; H[5] := H[5] + F; H[6] := H[6] + G; H[7] := H[7] + HH;
  end;

  Result := nil;
  SetLength(Result, 32);
  for I := 0 to 7 do
  begin
    Result[I * 4] := Byte(H[I] shr 24);
    Result[I * 4 + 1] := Byte(H[I] shr 16);
    Result[I * 4 + 2] := Byte(H[I] shr 8);
    Result[I * 4 + 3] := Byte(H[I]);
  end;
end;

function SignDocsBrasilHmacSha256(const AKey, AData: TBytes): TBytes;
const
  BlockSize = 64;
var
  Key, Inner, Outer, InnerHash: TBytes;
  I: Integer;
begin
  if Length(AKey) > BlockSize then
    Key := SignDocsBrasilSha256(AKey)
  else
    Key := Copy(AKey);
  SetLength(Key, BlockSize); // completa com zeros

  SetLength(Inner, BlockSize + Length(AData));
  for I := 0 to BlockSize - 1 do
    Inner[I] := Key[I] xor $36;
  if Length(AData) > 0 then
    Move(AData[0], Inner[BlockSize], Length(AData));
  InnerHash := SignDocsBrasilSha256(Inner);

  SetLength(Outer, BlockSize + Length(InnerHash));
  for I := 0 to BlockSize - 1 do
    Outer[I] := Key[I] xor $5c;
  Move(InnerHash[0], Outer[BlockSize], Length(InnerHash));
  Result := SignDocsBrasilSha256(Outer);
end;

end.
