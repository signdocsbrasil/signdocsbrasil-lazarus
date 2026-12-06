unit SignDocsBrasil.Tests.Json;

{$mode delphi}{$H+}
{$codepage utf8}

{ Montagem dos corpos JSON dos pedidos e leitura das respostas (fixtures
  compartilhadas e exemplos do OpenAPI). }

interface

uses
  SysUtils, fpcunit, testregistry;

type
  TJsonBuildTests = class(TTestCase)
  published
    procedure Cp1252TextBecomesUtf8;
    procedure SigningSessionBodyMatchesVbaShape;
    procedure SigningSessionOwnerOmittedWhenEmpty;
    procedure SigningSessionCnpjSigner;
    procedure SigningSessionUtf8Bytes;
    procedure EnvelopeBody;
    procedure EnvelopeSessionBody;
    procedure WebhookBodyMatchesFixture;
    procedure TokenBodyMatchesFixture;
    procedure VerifyDocumentBody;
    procedure CompactJson;
    procedure DocumentFromBytesBase64;
  end;

  TJsonParseTests = class(TTestCase)
  published
    procedure HealthFixture;
    procedure WebhookRegistrationFixture;
    procedure TransactionGetFixture;
    procedure TransactionCancelFixture;
    procedure VerificationFixture;
    procedure EvidenceFixture;
    procedure SigningSessionResponse;
    procedure SigningLinkEncodesSecret;
    procedure SessionStatusAndList;
    procedure EnvelopeDetailWithSessions;
    procedure RawKeepsDocumentAlive;
    procedure IsoDates;
  end;

implementation

uses
  fpjson, jsonparser,
  SignDocsBrasil.Types, SignDocsBrasil.Json, SignDocsBrasil.Utils,
  SignDocsBrasil.SigningSessions, SignDocsBrasil.Envelopes, SignDocsBrasil.Transactions,
  SignDocsBrasil.Verify, SignDocsBrasil.Webhooks, SignDocsBrasil.Health,
  SignDocsBrasil.Auth, SignDocsBrasil.Http, SignDocsBrasil.Tests.Support;

function Parse(const S: string): TJSONObject;
begin
  Result := GetJSON(SignDocsBrasilToUtf8(S)) as TJSONObject;
end;

function SameJson(const A, B: string): Boolean;
var
  JA, JB: TJSONData;
begin
  JA := GetJSON(SignDocsBrasilToUtf8(A));
  JB := GetJSON(SignDocsBrasilToUtf8(B));
  try
    Result := JA.AsJSON = JB.AsJSON;
  finally
    JA.Free;
    JB.Free;
  end;
end;

function FixtureBody(const AName: string): ISignDocsBrasilJson;
begin
  Result := SignDocsBrasilParseJson(FixtureResponseBody(AName));
end;

{ TJsonBuildTests }

procedure TJsonBuildTests.SigningSessionBodyMatchesVbaShape;
var
  Req: TSignDocsBrasilSigningSessionRequest;
  Expected: string;
begin
  Req := TSignDocsBrasilSigningSessionRequest.Create;
  try
    Req.PolicyProfile := SIGNDOCSBRASIL_PROFILE_CLICK_ONLY;
    Req.Signer.Name := 'Maria Souza';
    Req.Signer.Email := 'maria@example.com';
    Req.Signer.UserExternalId := '52998224725';
    Req.Signer.SetDocumentNumber('529.982.247-25');
    Req.Owner.Name := 'Escritorio Contabil';
    Req.Owner.Email := 'contato@example.com';
    Req.Document.Content := 'JVBERi0=';
    Req.Document.Filename := 'contrato.pdf';
    Req.ExpiresInMinutes := 1440;
    Req.AddMetadata('origem', 'erp');
    Req.AddMetadata('referencia', 'NF-123');
    // Mesmo formato do cliente VBA (CriarSessao).
    Expected :=
      '{"purpose":"DOCUMENT_SIGNATURE","policy":{"profile":"CLICK_ONLY"},' +
      '"signer":{"name":"Maria Souza","email":"maria@example.com","userExternalId":"52998224725","cpf":"52998224725"},' +
      '"owner":{"name":"Escritorio Contabil","email":"contato@example.com"},' +
      '"document":{"content":"JVBERi0=","filename":"contrato.pdf"},' +
      '"locale":"pt-BR","expiresInMinutes":1440,' +
      '"metadata":{"origem":"erp","referencia":"NF-123"}}';
    AssertTrue(Req.ToJsonString, SameJson(Expected, Req.ToJsonString));
  finally
    Req.Free;
  end;
end;

procedure TJsonBuildTests.SigningSessionOwnerOmittedWhenEmpty;
var
  Req: TSignDocsBrasilSigningSessionRequest;
  J: TJSONObject;
begin
  Req := TSignDocsBrasilSigningSessionRequest.Create;
  try
    Req.PolicyProfile := 'CLICK_ONLY';
    Req.Signer.Name := 'A';
    Req.Signer.UserExternalId := 'x';
    J := Parse(Req.ToJsonString);
    try
      AssertNull(J.Find('owner'));
      AssertNull(J.Find('document'));
      AssertNull(J.Find('metadata'));
      AssertNull(J.Find('expiresInMinutes'));
      AssertNull(J.Find('deliverVia'));
      AssertEquals('pt-BR', J.Strings['locale']);
    finally
      J.Free;
    end;
  finally
    Req.Free;
  end;
end;

procedure TJsonBuildTests.SigningSessionCnpjSigner;
var
  S: TSignDocsBrasilSigner;
  J: TJSONObject;
begin
  S := Default(TSignDocsBrasilSigner);
  S.Name := 'Empresa';
  S.SetDocumentNumber('11.222.333/0001-81');
  J := S.ToJson;
  try
    AssertEquals('11222333000181', J.Strings['cnpj']);
    AssertNull(J.Find('cpf'));
  finally
    J.Free;
  end;
end;

function HasPair(const B: TBytes; X, Y: Byte): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(B) - 1 do
    if (B[I] = X) and (B[I + 1] = Y) then
      Exit(True);
end;

function HasUtf8ATilde(const B: TBytes): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(B) - 1 do
    if (B[I] = $C3) and (B[I + 1] = $A3) then
      Exit(True);
end;

procedure TJsonBuildTests.Cp1252TextBecomesUtf8;
var
  R: RawByteString;
  B: TBytes;
  J: ISignDocsBrasilJson;
begin
  // Texto como um programa Windows (code page 1252) o tem: "inválido" = ...E1...
  R := '{"detail":"CPF inv'#$E1'lido"}';
  SetCodePage(R, 1252, False);
  B := SignDocsBrasilUtf8Bytes(R);
  AssertTrue('bytes UTF-8 (C3 A1), nao Latin-1 (E1)', HasPair(B, $C3, $A1));
  J := SignDocsBrasilParseJson(R);
  AssertTrue('o parser recebe UTF-8 de verdade, nao "?"',
    J.Obj.Strings['detail'] = UTF8String('CPF inválido'));
end;

procedure TJsonBuildTests.SigningSessionUtf8Bytes;
var
  Req: TSignDocsBrasilSigningSessionRequest;
  B: TBytes;
  J: TJSONObject;
begin
  Req := TSignDocsBrasilSigningSessionRequest.Create;
  try
    Req.PolicyProfile := 'CLICK_ONLY';
    Req.Signer.Name := 'João Ação';
    Req.Signer.UserExternalId := 'c-1';
    B := SignDocsBrasilUtf8Bytes(Req.ToJsonString);
    // "ã" em UTF-8 = C3 A3: os bytes do corpo sao UTF-8, nao Latin-1 (confere
    // nos bytes; uma string ja estaria na code page do programa).
    AssertTrue(HasUtf8ATilde(B));
    J := Parse(SignDocsBrasilUtf8String(B));
    try
      AssertEquals('João Ação', J.Objects['signer'].Strings['name']);
    finally
      J.Free;
    end;
  finally
    Req.Free;
  end;
end;

procedure TJsonBuildTests.EnvelopeBody;
var
  Req: TSignDocsBrasilEnvelopeRequest;
  Expected: string;
begin
  Req := TSignDocsBrasilEnvelopeRequest.Create;
  try
    Req.SigningMode := SIGNDOCSBRASIL_ENVELOPE_SEQUENTIAL;
    Req.TotalSigners := 2;
    Req.Document.Content := 'JVBERi0=';
    Req.Document.Filename := 'contrato.pdf';
    Req.ExpiresInMinutes := 10080;
    Req.AddMetadata('origem', 'erp');
    Expected := '{"signingMode":"SEQUENTIAL","totalSigners":2,' +
      '"document":{"content":"JVBERi0=","filename":"contrato.pdf"},' +
      '"locale":"pt-BR","expiresInMinutes":10080,"metadata":{"origem":"erp"}}';
    AssertTrue(Req.ToJsonString, SameJson(Expected, Req.ToJsonString));
    Req.SignerConfidentiality := True;
    Req.Owner.Email := 'dono@example.com';
    AssertTrue(Pos('"signerConfidentiality":true', Req.ToJsonString) > 0);
    AssertTrue(Pos('"owner":{"email":"dono@example.com"}', Req.ToJsonString) > 0);
  finally
    Req.Free;
  end;
end;

procedure TJsonBuildTests.EnvelopeSessionBody;
var
  Req: TSignDocsBrasilEnvelopeSessionRequest;
  Expected: string;
begin
  Req := TSignDocsBrasilEnvelopeSessionRequest.Create;
  try
    Req.PolicyProfile := 'CLICK_PLUS_OTP';
    Req.SignerIndex := 2;
    Req.Signer.Name := 'Jose';
    Req.Signer.Email := 'jose@example.com';
    Req.Signer.UserExternalId := '52998224725';
    Req.Signer.Cpf := '52998224725';
    Req.DeliverVia := ['email'];
    Expected := '{"signer":{"name":"Jose","email":"jose@example.com","userExternalId":"52998224725","cpf":"52998224725"},' +
      '"policy":{"profile":"CLICK_PLUS_OTP"},"purpose":"DOCUMENT_SIGNATURE","signerIndex":2,"deliverVia":["email"]}';
    AssertTrue(Req.ToJsonString, SameJson(Expected, Req.ToJsonString));
  finally
    Req.Free;
  end;
end;

procedure TJsonBuildTests.WebhookBodyMatchesFixture;
var
  F: TJSONObject;
begin
  F := LoadFixture('webhooks-register');
  try
    AssertTrue(SameJson(F.Objects['expected_request'].Objects['body'].AsJSON,
      SignDocsBrasilBuildWebhookBody('https://example.com/webhooks/signdocs',
        ['TRANSACTION.COMPLETED', 'TRANSACTION.FAILED'])));
  finally
    F.Free;
  end;
end;

procedure TJsonBuildTests.TokenBodyMatchesFixture;
var
  F: TJSONObject;
  P: TSignDocsBrasilTokenProvider;
  Fake: TFakeTransport;
  T: ISignDocsBrasilTransport;
begin
  F := LoadFixture('token-client-secret');
  Fake := TFakeTransport.Create;
  T := Fake;
  P := TSignDocsBrasilTokenProvider.Create(F.Objects['input'].Strings['clientId'],
    F.Objects['input'].Strings['clientSecret'], 'https://api.test', T);
  try
    P.Scopes := 'transactions:read transactions:write';
    AssertEquals(F.Objects['expected_request'].Strings['body'], P.BuildTokenRequestBody);
    Fake.EnqueueToken(200, SignDocsBrasilJsonToString(F.Objects['response'].Objects['body']));
    AssertEquals(F.Objects['response'].Objects['body'].Strings['access_token'], P.GetAccessToken);
    AssertEquals('https://api.test/oauth2/token', Fake.Requests[0].Url);
    AssertEquals('POST', Fake.Requests[0].Method);
    AssertEquals('application/x-www-form-urlencoded', Fake.Requests[0].HeaderValue('Content-Type'));
    AssertEquals(F.Objects['expected_request'].Strings['body'], Fake.BodyOf(Fake.Requests[0]));
  finally
    P.Free;
    F.Free;
  end;
end;

procedure TJsonBuildTests.VerifyDocumentBody;
var
  D: TSignDocsBrasilDocument;
begin
  D.Content := 'JVBERi0=';
  D.Filename := 'a.pdf';
  AssertTrue(SameJson('{"content":"JVBERi0=","filename":"a.pdf"}',
    SignDocsBrasilBuildVerifyDocumentBody(D, False, '529.982.247-25', False)));
  AssertTrue(SameJson('{"content":"JVBERi0=","filename":"a.pdf","validate":true,"signerCpf":"52998224725"}',
    SignDocsBrasilBuildVerifyDocumentBody(D, True, '529.982.247-25', True)));
  AssertTrue(SameJson('{"content":"JVBERi0=","filename":"a.pdf","validate":true,"checkRevocation":false}',
    SignDocsBrasilBuildVerifyDocumentBody(D, True, '', False)));
end;

procedure TJsonBuildTests.CompactJson;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.Add('a', 'x y');
    O.Add('b', TJSONArray.Create([1, 2]));
    AssertEquals('{"a":"x y","b":[1,2]}', SignDocsBrasilJsonToString(O));
  finally
    O.Free;
  end;
end;

procedure TJsonBuildTests.DocumentFromBytesBase64;
var
  D: TSignDocsBrasilDocument;
  B: TBytes;
  I: Integer;
begin
  B := SignDocsBrasilUtf8Bytes('%PDF-1.4 teste');
  D := TSignDocsBrasilDocument.FromBytes(B, 'x.pdf');
  AssertEquals('JVBERi0xLjQgdGVzdGU=', D.Content);
  SetLength(B, 3000);
  for I := 0 to High(B) do B[I] := I mod 256;
  D := TSignDocsBrasilDocument.FromBytes(B, 'big.bin');
  AssertEquals(0, Pos(#10, D.Content));
  AssertEquals(0, Pos(#13, D.Content));
  AssertEquals(3000, Length(SignDocsBrasilBase64Decode(D.Content)));
end;

{ TJsonParseTests }

procedure TJsonParseTests.HealthFixture;
var
  H: TSignDocsBrasilHealthStatus;
begin
  H := TSignDocsBrasilHealthStatus.FromJson(FixtureBody('health-check'));
  AssertTrue(H.IsHealthy);
  AssertEquals('1.0.0', H.Version);
  AssertEquals('2024-11-15T12:00:00.000Z', H.Timestamp);
  AssertEquals('healthy', H.Raw.GetObject('services').GetObject('s3').GetString('status'));
end;

procedure TJsonParseTests.WebhookRegistrationFixture;
var
  W: TSignDocsBrasilWebhookRegistration;
begin
  W := TSignDocsBrasilWebhookRegistration.FromJson(FixtureBody('webhooks-register'));
  AssertEquals('wh-uuid-001', W.WebhookId);
  AssertEquals('whsec_generated_secret_abc123', W.Secret);
  AssertEquals(2, Length(W.Events));
  AssertEquals('TRANSACTION.FAILED', W.Events[1]);
  AssertEquals('ACTIVE', W.Status);
end;

procedure TJsonParseTests.TransactionGetFixture;
var
  T: TSignDocsBrasilTransaction;
begin
  T := TSignDocsBrasilTransaction.FromJson(FixtureBody('transactions-get'));
  AssertEquals('tx-uuid-001', T.TransactionId);
  AssertEquals('IN_PROGRESS', T.Status);
  AssertEquals('CLICK_PLUS_OTP', T.PolicyProfile);
  AssertEquals('João Silva', T.SignerName);
  AssertEquals('user-ext-001', T.UserExternalId);
  AssertEquals(2, Length(T.Raw.GetObjects('steps')));
end;

procedure TJsonParseTests.TransactionCancelFixture;
var
  C: TSignDocsBrasilCancelTransactionResult;
begin
  C := TSignDocsBrasilCancelTransactionResult.FromJson(FixtureBody('transactions-cancel'));
  AssertEquals('CANCELLED', C.Status);
  AssertEquals('2024-11-15T00:05:00.000Z', C.CancelledAt);
end;

procedure TJsonParseTests.VerificationFixture;
var
  V: TSignDocsBrasilVerification;
begin
  V := TSignDocsBrasilVerification.FromJson(FixtureBody('verification-verify'));
  AssertEquals('ev-uuid-001', V.EvidenceId);
  AssertEquals('CLICK_ONLY', V.PolicyProfile);
  AssertEquals('João Silva', V.SignerDisplayName);
  AssertEquals('12345678000100', V.TenantCnpj);
end;

procedure TJsonParseTests.EvidenceFixture;
var
  E: TSignDocsBrasilEvidence;
begin
  E := TSignDocsBrasilEvidence.FromJson(FixtureBody('evidence-get'));
  AssertEquals('ev-uuid-001', E.EvidenceId);
  AssertEquals('COMPLETED', E.Status);
  AssertEquals('contract.pdf', E.Raw.GetObject('document').GetString('filename'));
end;

procedure TJsonParseTests.SigningSessionResponse;
var
  S: TSignDocsBrasilSigningSession;
begin
  S := TSignDocsBrasilSigningSession.FromJson(SignDocsBrasilParseJson(
    '{"sessionId":"ss_1","transactionId":"tx_1","status":"ACTIVE",' +
    '"url":"https://sign.signdocs.com.br/s/ss_1","clientSecret":"cs_abc",' +
    '"expiresAt":"2026-12-05T13:00:00.000Z","createdAt":"2026-12-05T12:00:00.000Z",' +
    '"inviteSent":true,"whatsappInviteSent":false}'));
  AssertEquals('ss_1', S.SessionId);
  AssertEquals('tx_1', S.TransactionId);
  AssertTrue(S.InviteSent);
  AssertFalse(S.WhatsappInviteSent);
  AssertEquals('https://sign.signdocs.com.br/s/ss_1?cs=cs_abc', S.SigningLink);
end;

procedure TJsonParseTests.SigningLinkEncodesSecret;
begin
  AssertEquals('https://x/s?a=1&cs=a%2Bb%2Fc%3D',
    SignDocsBrasilBuildSigningLink('https://x/s?a=1', 'a+b/c='));
  AssertEquals('', SignDocsBrasilBuildSigningLink('https://x/s', ''));
end;

procedure TJsonParseTests.SessionStatusAndList;
var
  St: TSignDocsBrasilSessionStatus;
  L: TSignDocsBrasilSessionList;
begin
  St := TSignDocsBrasilSessionStatus.FromJson(SignDocsBrasilParseJson(
    '{"sessionId":"ss_1","transactionId":"tx_1","status":"COMPLETED","evidenceId":"ev_1","completedAt":"2026-12-05T12:30:00Z"}'));
  AssertTrue(St.IsCompleted);
  AssertFalse(St.IsActive);
  AssertEquals('ev_1', St.EvidenceId);
  L := TSignDocsBrasilSessionList.FromJson(SignDocsBrasilParseJson(
    '{"sessions":[{"sessionId":"a","status":"ACTIVE"},{"sessionId":"b","status":"ACTIVE"}],"nextCursor":"c2"}'));
  AssertEquals(2, Length(L.Sessions));
  AssertEquals('b', L.Sessions[1].SessionId);
  AssertEquals('c2', L.NextCursor);
end;

procedure TJsonParseTests.EnvelopeDetailWithSessions;
var
  D: TSignDocsBrasilEnvelopeDetail;
begin
  D := TSignDocsBrasilEnvelopeDetail.FromJson(SignDocsBrasilParseJson(
    '{"envelopeId":"env_1","status":"ACTIVE","signingMode":"PARALLEL","totalSigners":2,' +
    '"addedSessions":2,"completedSessions":1,"documentHash":"abc",' +
    '"sessions":[{"sessionId":"s1","signerIndex":1,"signerName":"A","status":"COMPLETED","evidenceId":"e1"},' +
    '{"sessionId":"s2","signerIndex":2,"signerName":"B","status":"ACTIVE"}]}'));
  AssertEquals(2, D.TotalSigners);
  AssertEquals(1, D.CompletedSessions);
  AssertEquals(2, Length(D.Sessions));
  AssertEquals('e1', D.Sessions[0].EvidenceId);
  AssertEquals(2, D.Sessions[1].SignerIndex);
  AssertFalse(D.IsCompleted);
end;

procedure TJsonParseTests.RawKeepsDocumentAlive;
var
  Inner: ISignDocsBrasilJson;
begin
  // A interface aninhada mantem o documento inteiro vivo depois que a raiz
  // sai de escopo (o resultado do parse nao e guardado em variavel).
  Inner := SignDocsBrasilParseJson('{"a":{"b":{"c":"ok"}}}').GetObject('a');
  AssertEquals('ok', Inner.GetObject('b').GetString('c'));
  AssertNull(Inner.GetObject('missing'));
  AssertEquals(7, SignDocsBrasilParseJson('{"n":"7"}').GetInteger('n'));
  AssertEquals('', SignDocsBrasilParseJson('{"n":null}').GetString('n'));
  AssertFalse(SignDocsBrasilParseJson('{"n":null}').Has('n'));
end;

procedure TJsonParseTests.IsoDates;
var
  D: TDateTime;
begin
  D := SignDocsBrasilIsoToDateTimeUtc('2026-12-04T13:22:11.123Z');
  AssertEquals('2026-12-04 13:22:11.123', FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', D));
  D := SignDocsBrasilIsoToDateTimeUtc('2026-12-04T10:22:11-03:00');
  AssertEquals('2026-12-04 13:22:11', FormatDateTime('yyyy-mm-dd hh:nn:ss', D));
  AssertEquals(0, SignDocsBrasilIsoToDateTimeUtc(''), 0);
end;

initialization
  RegisterTest(TJsonBuildTests);
  RegisterTest(TJsonParseTests);

end.
