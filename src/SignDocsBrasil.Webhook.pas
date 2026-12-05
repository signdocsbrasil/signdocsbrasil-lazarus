unit SignDocsBrasil.Webhook;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Verificacao da assinatura das entregas de webhook.

  Cada entrega chega com os cabecalhos:
    X-SignDocs-Signature   HMAC-SHA256 em hexadecimal minusculo
    X-SignDocs-Timestamp   segundos Unix do envio
    X-SignDocs-Webhook-Id  identificador do webhook cadastrado
  A mensagem assinada e "<timestamp>.<corpo>" (UTF-8), com o segredo devolvido
  no cadastro do webhook. Tolerancia padrao: 300 segundos.

  Mesmo algoritmo dos SDKs oficiais (Python: verify_webhook_signature):
  - timestamp invalido -> False;
  - |agora - timestamp| > tolerancia -> False;
  - comparacao em tempo constante, sensivel a maiusculas.

  IMPORTANTE: verifique o corpo BRUTO, exatamente como chegou. Reformatar o
  JSON (ou decodifica-lo com outra codificacao) muda os bytes e invalida a
  assinatura. Se o seu servidor HTTP entrega bytes, use a sobrecarga TBytes. }

interface

uses
  SysUtils;

const
  SIGNDOCSBRASIL_WEBHOOK_SIGNATURE_HEADER = 'X-SignDocs-Signature';
  SIGNDOCSBRASIL_WEBHOOK_TIMESTAMP_HEADER = 'X-SignDocs-Timestamp';
  SIGNDOCSBRASIL_WEBHOOK_ID_HEADER = 'X-SignDocs-Webhook-Id';
  SIGNDOCSBRASIL_WEBHOOK_TOLERANCE_SECONDS = 300;

type
  TSignDocsBrasilWebhookVerifier = class
  public
    { True se a assinatura confere e o timestamp esta dentro da tolerancia. }
    class function Verify(const ABody, ASignatureHeader, ATimestampHeader,
      ASecret: string; AToleranceSeconds: Integer = SIGNDOCSBRASIL_WEBHOOK_TOLERANCE_SECONDS): Boolean; overload; static;
    class function Verify(const ABody: TBytes; const ASignatureHeader, ATimestampHeader,
      ASecret: string; AToleranceSeconds: Integer = SIGNDOCSBRASIL_WEBHOOK_TOLERANCE_SECONDS): Boolean; overload; static;

    { Igual a Verify, mas com o "agora" informado (segundos Unix). Para testes. }
    class function VerifyAt(const ABody: TBytes; const ASignatureHeader, ATimestampHeader,
      ASecret: string; AToleranceSeconds: Integer; ANowUnix: Int64): Boolean; static;

    { HMAC-SHA256 hexadecimal de "<timestamp>.<corpo>". }
    class function ComputeSignature(const ATimestamp: string; const ABody: TBytes;
      const ASecret: string): string; overload; static;
    class function ComputeSignature(const ATimestamp, ABody, ASecret: string): string; overload; static;

    { Interpreta o cabecalho de timestamp como o int() do Python: espacos nas
      pontas, sinal opcional e so digitos. }
    class function TryParseTimestamp(const AValue: string; out ATimestamp: Int64): Boolean; static;
  end;

implementation

uses
  SignDocsBrasil.Utils, SignDocsBrasil.Hmac;

class function TSignDocsBrasilWebhookVerifier.TryParseTimestamp(const AValue: string;
  out ATimestamp: Int64): Boolean;
var
  S: string;
  I, Start: Integer;
  Neg: Boolean;
  V: QWord;
begin
  Result := False;
  ATimestamp := 0;
  S := Trim(AValue);
  if S = '' then
    Exit;
  Neg := False;
  Start := 1;
  if S[1] in ['+', '-'] then
  begin
    Neg := S[1] = '-';
    Start := 2;
  end;
  if Start > Length(S) then
    Exit;
  V := 0;
  for I := Start to Length(S) do
  begin
    if not (S[I] in ['0'..'9']) then
      Exit;
    if V > QWord(High(Int64) div 10) then
      Exit; // estouro: nao e um timestamp plausivel
    V := V * 10 + QWord(Ord(S[I]) - Ord('0'));
  end;
  if V > QWord(High(Int64)) then
    Exit;
  if Neg then
    ATimestamp := -Int64(V)
  else
    ATimestamp := Int64(V);
  Result := True;
end;

class function TSignDocsBrasilWebhookVerifier.ComputeSignature(const ATimestamp: string;
  const ABody: TBytes; const ASecret: string): string;
var
  LPrefix, LMsg: TBytes;
begin
  LPrefix := SignDocsBrasilUtf8Bytes(ATimestamp + '.');
  SetLength(LMsg, Length(LPrefix) + Length(ABody));
  if Length(LPrefix) > 0 then
    Move(LPrefix[0], LMsg[0], Length(LPrefix));
  if Length(ABody) > 0 then
    Move(ABody[0], LMsg[Length(LPrefix)], Length(ABody));
  Result := SignDocsBrasilBytesToHex(
    SignDocsBrasilHmacSha256(SignDocsBrasilUtf8Bytes(ASecret), LMsg));
end;

class function TSignDocsBrasilWebhookVerifier.ComputeSignature(const ATimestamp, ABody,
  ASecret: string): string;
begin
  Result := ComputeSignature(ATimestamp, SignDocsBrasilUtf8Bytes(ABody), ASecret);
end;

class function TSignDocsBrasilWebhookVerifier.VerifyAt(const ABody: TBytes;
  const ASignatureHeader, ATimestampHeader, ASecret: string;
  AToleranceSeconds: Integer; ANowUnix: Int64): Boolean;
var
  LTs: Int64;
  LExpected: string;
begin
  Result := False;
  if not TryParseTimestamp(ATimestampHeader, LTs) then
    Exit;
  if Abs(ANowUnix - LTs) > AToleranceSeconds then
    Exit;
  // Como no Python, a mensagem usa o timestamp normalizado (int -> texto).
  LExpected := ComputeSignature(IntToStr(LTs), ABody, ASecret);
  Result := SignDocsBrasilConstantTimeEquals(ASignatureHeader, LExpected);
end;

class function TSignDocsBrasilWebhookVerifier.Verify(const ABody: TBytes;
  const ASignatureHeader, ATimestampHeader, ASecret: string;
  AToleranceSeconds: Integer): Boolean;
begin
  Result := VerifyAt(ABody, ASignatureHeader, ATimestampHeader, ASecret,
    AToleranceSeconds, SignDocsBrasilUnixNow);
end;

class function TSignDocsBrasilWebhookVerifier.Verify(const ABody, ASignatureHeader,
  ATimestampHeader, ASecret: string; AToleranceSeconds: Integer): Boolean;
begin
  Result := Verify(SignDocsBrasilUtf8Bytes(ABody), ASignatureHeader, ATimestampHeader,
    ASecret, AToleranceSeconds);
end;

end.
