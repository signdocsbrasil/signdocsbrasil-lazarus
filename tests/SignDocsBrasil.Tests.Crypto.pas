unit SignDocsBrasil.Tests.Crypto;

{$mode delphi}{$H+}
{$codepage utf8}

{ SHA-256 / HMAC-SHA256 (vetores FIPS 180-2 e RFC 4231) e verificacao de
  webhook (vetores calculados com o hmac do Python). }

interface

uses
  SysUtils, fpcunit, testregistry;

type
  TCryptoTests = class(TTestCase)
  published
    procedure Sha256Empty;
    procedure Sha256Abc;
    procedure Sha256TwoBlocks;
    procedure Sha256Thousand;
    procedure HmacRfc4231Case1;
    procedure HmacRfc4231Case2;
    procedure HmacRfc4231Case6LongKey;
    procedure HmacRfc4231Case7LongKeyAndData;
  end;

  TWebhookTests = class(TTestCase)
  published
    procedure FixtureValidSignature;
    procedure FixtureExpired;
    procedure TamperedBody;
    procedure WrongSecret;
    procedure UppercaseSignatureRejected;
    procedure InvalidTimestamp;
    procedure FutureTimestampOutsideTolerance;
    procedure ToleranceBoundary;
    procedure Utf8Body;
    procedure StringAndBytesOverloadsAgree;
    procedure TimestampParsingLikePythonInt;
    procedure HeaderNames;
  end;

implementation

uses
  fpjson, SignDocsBrasil.Hmac, SignDocsBrasil.Utils, SignDocsBrasil.Webhook,
  SignDocsBrasil.Tests.Support;

function HexOf(const S: RawByteString): string;
var
  B: TBytes;
begin
  B := nil;
  SetLength(B, Length(S));
  if Length(S) > 0 then
    Move(S[1], B[0], Length(S));
  Result := SignDocsBrasilBytesToHex(SignDocsBrasilSha256(B));
end;

function Bytes(const S: RawByteString): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function Rep(B: Byte; N: Integer): TBytes;
begin
  Result := nil;
  SetLength(Result, N);
  FillChar(Result[0], N, B);
end;

function HmacHex(const AKey, AData: TBytes): string;
begin
  Result := SignDocsBrasilBytesToHex(SignDocsBrasilHmacSha256(AKey, AData));
end;

{ TCryptoTests }

procedure TCryptoTests.Sha256Empty;
begin
  AssertEquals('e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855', HexOf(''));
end;

procedure TCryptoTests.Sha256Abc;
begin
  AssertEquals('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad', HexOf('abc'));
end;

procedure TCryptoTests.Sha256TwoBlocks;
begin
  AssertEquals('248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    HexOf('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'));
end;

procedure TCryptoTests.Sha256Thousand;
begin
  AssertEquals('41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3',
    SignDocsBrasilBytesToHex(SignDocsBrasilSha256(Rep(Ord('a'), 1000))));
end;

procedure TCryptoTests.HmacRfc4231Case1;
begin
  AssertEquals('b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7',
    HmacHex(Rep($0b, 20), Bytes('Hi There')));
end;

procedure TCryptoTests.HmacRfc4231Case2;
begin
  AssertEquals('5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843',
    HmacHex(Bytes('Jefe'), Bytes('what do ya want for nothing?')));
end;

procedure TCryptoTests.HmacRfc4231Case6LongKey;
begin
  AssertEquals('60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54',
    HmacHex(Rep($aa, 131), Bytes('Test Using Larger Than Block-Size Key - Hash Key First')));
end;

procedure TCryptoTests.HmacRfc4231Case7LongKeyAndData;
begin
  AssertEquals('9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2',
    HmacHex(Rep($aa, 131), Bytes('This is a test using a larger than block-size key and a larger ' +
      'than block-size data. The key needs to be hashed before being used by the HMAC algorithm.')));
end;

{ TWebhookTests }

type
  TVector = record
    Secret, Body, Timestamp: string;
  end;

function LoadVector(const AName: string): TVector;
var
  F: TJSONObject;
begin
  F := LoadFixture(AName);
  try
    Result.Secret := F.Objects['input'].Strings['secret'];
    Result.Body := F.Objects['input'].Strings['body'];
    Result.Timestamp := F.Objects['input'].Strings['timestamp'];
  finally
    F.Free;
  end;
end;

const
  // Calculados com: hmac.new(secret, f"{ts}.{body}".encode(), sha256).hexdigest()
  PY_VALID = 'ae45ed20605d8fceede031e76360becc1418ac1198501fca863e7ca419afcc08';
  PY_EXPIRED = '6a1615a8738b4a5ab1020342a85c1b0a80b6f285fd5e46d4a6a69b88784716e7';
  PY_UTF8 = 'db1da4142980f0ac0275b176562b24c36e52aa503f52a1fef3be5cec79f78e90';
  PY_LONGKEY = 'e82b35b56bd414985f4ce0ed3ae4ef5b44b407faf805aa40544a20ee01f3cf91';

procedure TWebhookTests.FixtureValidSignature;
var
  V: TVector;
begin
  V := LoadVector('webhook-verify-valid');
  AssertEquals(PY_VALID, TSignDocsBrasilWebhookVerifier.ComputeSignature(V.Timestamp, V.Body, V.Secret));
  AssertTrue(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body), PY_VALID,
    V.Timestamp, V.Secret, 300, StrToInt64(V.Timestamp) + 10));
end;

procedure TWebhookTests.FixtureExpired;
var
  V: TVector;
begin
  V := LoadVector('webhook-verify-expired');
  AssertEquals(PY_EXPIRED, TSignDocsBrasilWebhookVerifier.ComputeSignature(V.Timestamp, V.Body, V.Secret));
  // HMAC valido, mas o timestamp tem mais de 300 s.
  AssertFalse(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body), PY_EXPIRED,
    V.Timestamp, V.Secret, 300, StrToInt64(V.Timestamp) + 301));
  // E com o relogio de verdade (2024 ficou para tras).
  AssertFalse(TSignDocsBrasilWebhookVerifier.Verify(V.Body, PY_EXPIRED, V.Timestamp, V.Secret));
end;

procedure TWebhookTests.TamperedBody;
var
  V: TVector;
begin
  V := LoadVector('webhook-verify-valid');
  AssertFalse(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body + ' '), PY_VALID,
    V.Timestamp, V.Secret, 300, StrToInt64(V.Timestamp)));
end;

procedure TWebhookTests.WrongSecret;
var
  V: TVector;
begin
  V := LoadVector('webhook-verify-valid');
  AssertFalse(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body), PY_VALID,
    V.Timestamp, V.Secret + 'x', 300, StrToInt64(V.Timestamp)));
end;

procedure TWebhookTests.UppercaseSignatureRejected;
var
  V: TVector;
begin
  V := LoadVector('webhook-verify-valid');
  AssertFalse(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body), UpperCase(PY_VALID),
    V.Timestamp, V.Secret, 300, StrToInt64(V.Timestamp)));
end;

procedure TWebhookTests.InvalidTimestamp;
var
  V: TVector;
begin
  V := LoadVector('webhook-verify-valid');
  AssertFalse(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body), PY_VALID,
    'abc', V.Secret, 300, StrToInt64(V.Timestamp)));
  AssertFalse(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body), PY_VALID,
    '', V.Secret, 300, StrToInt64(V.Timestamp)));
  AssertFalse(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body), PY_VALID,
    '1700049600.5', V.Secret, 300, StrToInt64(V.Timestamp)));
end;

procedure TWebhookTests.FutureTimestampOutsideTolerance;
var
  V: TVector;
begin
  V := LoadVector('webhook-verify-valid');
  AssertFalse(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body), PY_VALID,
    V.Timestamp, V.Secret, 300, StrToInt64(V.Timestamp) - 301));
end;

procedure TWebhookTests.ToleranceBoundary;
var
  V: TVector;
begin
  V := LoadVector('webhook-verify-valid');
  AssertTrue(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body), PY_VALID,
    V.Timestamp, V.Secret, 300, StrToInt64(V.Timestamp) + 300));
  AssertTrue(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(V.Body), PY_VALID,
    V.Timestamp, V.Secret, 300, StrToInt64(V.Timestamp) - 300));
end;

procedure TWebhookTests.Utf8Body;
const
  Body = '{"evento":"assinatura concluída","nome":"João Ação ✓"}';
begin
  AssertEquals(PY_UTF8, TSignDocsBrasilWebhookVerifier.ComputeSignature('1733400000', Body, 'whsec_acentos'));
  AssertTrue(TSignDocsBrasilWebhookVerifier.VerifyAt(SignDocsBrasilUtf8Bytes(Body), PY_UTF8,
    '1733400000', 'whsec_acentos', 300, 1733400000));
  AssertEquals(PY_LONGKEY, TSignDocsBrasilWebhookVerifier.ComputeSignature('1733400000', '{}',
    StringOfChar('k', 100)));
end;

procedure TWebhookTests.StringAndBytesOverloadsAgree;
var
  V: TVector;
begin
  V := LoadVector('webhook-verify-valid');
  AssertEquals(
    TSignDocsBrasilWebhookVerifier.ComputeSignature(V.Timestamp, V.Body, V.Secret),
    TSignDocsBrasilWebhookVerifier.ComputeSignature(V.Timestamp, SignDocsBrasilUtf8Bytes(V.Body), V.Secret));
end;

procedure TWebhookTests.TimestampParsingLikePythonInt;
var
  T: Int64;
begin
  AssertTrue(TSignDocsBrasilWebhookVerifier.TryParseTimestamp(' 1700049600 ', T));
  AssertEquals(1700049600, T);
  AssertTrue(TSignDocsBrasilWebhookVerifier.TryParseTimestamp('+42', T));
  AssertEquals(42, T);
  AssertTrue(TSignDocsBrasilWebhookVerifier.TryParseTimestamp('-5', T));
  AssertEquals(-5, T);
  AssertFalse(TSignDocsBrasilWebhookVerifier.TryParseTimestamp('1e9', T));
  AssertFalse(TSignDocsBrasilWebhookVerifier.TryParseTimestamp('-', T));
  AssertFalse(TSignDocsBrasilWebhookVerifier.TryParseTimestamp('99999999999999999999999', T));
end;

procedure TWebhookTests.HeaderNames;
begin
  AssertEquals('X-SignDocs-Signature', SIGNDOCSBRASIL_WEBHOOK_SIGNATURE_HEADER);
  AssertEquals('X-SignDocs-Timestamp', SIGNDOCSBRASIL_WEBHOOK_TIMESTAMP_HEADER);
  AssertEquals('X-SignDocs-Webhook-Id', SIGNDOCSBRASIL_WEBHOOK_ID_HEADER);
end;

initialization
  RegisterTest(TCryptoTests);
  RegisterTest(TWebhookTests);

end.
