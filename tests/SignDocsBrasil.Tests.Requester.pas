unit SignDocsBrasil.Tests.Requester;

{$mode delphi}{$H+}
{$codepage utf8}

{ Cabecalhos (User-Agent, Authorization, X-Idempotency-Key), novas tentativas,
  401 com renovacao do token, download sem Authorization e polling, com o
  transporte falso (sem rede). }

interface

uses
  SysUtils, fpcunit, testregistry,
  SignDocsBrasil.Client, SignDocsBrasil.Http, SignDocsBrasil.Tests.Support;

type
  TRequesterTests = class(TTestCase)
  private
    FFake: TFakeTransport;
    FTransport: ISignDocsBrasilTransport;
    FClient: TSignDocsBrasilClient;
    function NewSessionRequestAndCreate(const AKey: string = ''): string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure UserAgentOnEveryRequest;
    procedure AuthorizationBearer;
    procedure TokenIsCached;
    procedure TokenRefreshedBeforeExpiry;
    procedure CreateGeneratesLowercaseUuidKey;
    procedure CreateUsesGivenKey;
    procedure EachAddSessionGetsItsOwnKey;
    procedure ReadsHaveNoIdempotencyKey;
    procedure JsonContentTypeAndPath;
    procedure GetRetriedOn503;
    procedure RetryAfterHonored;
    procedure CreateWithKeyRetriedOn429And504;
    procedure CancelWithoutKeyNotRetriedOn503;
    procedure CancelWithoutKeyRetriedOn429;
    procedure TransportErrorRetriedForGet;
    procedure TransportErrorNotRetriedForCancel;
    procedure RetriesExhausted;
    procedure Status500NotRetried;
    procedure Unauthorized401RefreshesOnce;
    procedure Unauthorized401Twice;
    procedure TokenFailureIsAuthenticationError;
    procedure TokenEndpointRetriedOn503;
    procedure DownloadHasNoAuthorization;
    procedure DownloadToFileWritesBytes;
    procedure PublicEndpointsHaveNoAuthorization;
    procedure IdsAreUrlEncoded;
    procedure ResendInviteBody;
    procedure EnvelopeCancelPaths;
    procedure TransactionCancelUsesDelete;
    procedure WebhooksListAndDelete;
    procedure WaitForCompletionPolls;
    procedure WaitForCompletionTimesOut;
    procedure Empty204Body;
    procedure DelayCalculation;
    procedure AccentedResponseNotDoubleEncoded;
  end;

implementation

uses
  fpjson, SignDocsBrasil.Errors, SignDocsBrasil.Types, SignDocsBrasil.SigningSessions,
  SignDocsBrasil.Envelopes, SignDocsBrasil.Transactions, SignDocsBrasil.Webhooks,
  SignDocsBrasil.Utils, SignDocsBrasil.Version, SignDocsBrasil.Auth;

const
  SESSION_JSON = '{"sessionId":"ss_1","transactionId":"tx_1","status":"ACTIVE",' +
    '"url":"https://sign.test/s/ss_1","clientSecret":"cs_x","inviteSent":false}';
  STATUS_ACTIVE = '{"sessionId":"ss_1","transactionId":"tx_1","status":"ACTIVE"}';
  STATUS_DONE = '{"sessionId":"ss_1","transactionId":"tx_1","status":"COMPLETED","evidenceId":"ev_1"}';

var
  FakeNow: Int64;

function FakeClock: Int64;
begin
  Result := FakeNow;
end;

function IsLowerUuid(const S: string): Boolean;
var
  I: Integer;
begin
  Result := Length(S) = 36;
  if not Result then Exit;
  for I := 1 to 36 do
    if I in [9, 14, 19, 24] then
    begin
      if S[I] <> '-' then Exit(False);
    end
    else if not (S[I] in ['0'..'9', 'a'..'f']) then
      Exit(False);
  Result := S[15] = '4';
end;

procedure TRequesterTests.SetUp;
begin
  FFake := TFakeTransport.Create;
  FTransport := FFake;
  FClient := TSignDocsBrasilClient.Create('cid', 'secret', 'https://api.test/', FTransport);
  FClient.SleepProc := FakeSleep;
  ResetSleeps;
end;

procedure TRequesterTests.TearDown;
begin
  FClient.Free;
  FTransport := nil;
end;

function TRequesterTests.NewSessionRequestAndCreate(const AKey: string): string;
var
  Req: TSignDocsBrasilSigningSessionRequest;
  S: TSignDocsBrasilSigningSession;
begin
  Req := TSignDocsBrasilSigningSessionRequest.Create;
  try
    Req.PolicyProfile := SIGNDOCSBRASIL_PROFILE_CLICK_ONLY;
    Req.Signer.Name := 'Teste';
    Req.Signer.UserExternalId := 'u1';
    Req.Document := TSignDocsBrasilDocument.FromBytes(SignDocsBrasilUtf8Bytes('%PDF-1.4'), 'a.pdf');
    S := FClient.SigningSessions.CreateSession(Req, AKey);
    Result := S.SessionId;
  finally
    Req.Free;
  end;
end;

procedure TRequesterTests.UserAgentOnEveryRequest;
var
  I: Integer;
begin
  FFake.Enqueue(200, STATUS_DONE);
  FFake.Enqueue(200, '%PDF');
  FClient.SigningSessions.GetStatus('ss_1');
  FClient.Download('https://bucket.test/file.pdf?X-Amz-Signature=abc');
  AssertEquals(3, Length(FFake.Requests)); // token + status + download
  AssertTrue(Pos('/oauth2/token', FFake.Requests[0].Url) > 0);
  for I := 0 to High(FFake.Requests) do
    AssertEquals('User-Agent no pedido ' + IntToStr(I),
      'signdocs-brasil-lazarus/' + SIGNDOCSBRASIL_VERSION, FFake.Requests[I].HeaderValue('User-Agent'));
  AssertEquals(SIGNDOCSBRASIL_USER_AGENT, FFake.Requests[2].HeaderValue('User-Agent'));
end;

procedure TRequesterTests.AuthorizationBearer;
begin
  FFake.Enqueue(200, STATUS_DONE);
  FClient.SigningSessions.GetStatus('ss_1');
  AssertEquals('Bearer tok-1', FFake.LastApiRequest.HeaderValue('Authorization'));
  AssertEquals('application/json', FFake.LastApiRequest.HeaderValue('Accept'));
end;

procedure TRequesterTests.TokenIsCached;
begin
  FFake.Enqueue(200, STATUS_ACTIVE);
  FFake.Enqueue(200, STATUS_ACTIVE);
  FFake.Enqueue(200, STATUS_ACTIVE);
  FClient.SigningSessions.GetStatus('ss_1');
  FClient.SigningSessions.GetStatus('ss_1');
  FClient.SigningSessions.GetStatus('ss_1');
  AssertEquals(1, FFake.TokenCalls);
end;

procedure TRequesterTests.TokenRefreshedBeforeExpiry;
begin
  FakeNow := 1000000;
  FClient.TokenProvider.Clock := FakeClock;
  FFake.ExpiresIn := 900;
  FFake.Enqueue(200, STATUS_ACTIVE);
  FFake.Enqueue(200, STATUS_ACTIVE);
  FFake.Enqueue(200, STATUS_ACTIVE);
  FClient.SigningSessions.GetStatus('ss_1');
  // 869 s depois: ainda vale (falta mais de 30 s).
  FakeNow := FakeNow + 869 * 1000;
  FClient.SigningSessions.GetStatus('ss_1');
  AssertEquals(1, FFake.TokenCalls);
  // 871 s: entra na janela de 30 s e renova.
  FakeNow := FakeNow + 2 * 1000;
  FClient.SigningSessions.GetStatus('ss_1');
  AssertEquals(2, FFake.TokenCalls);
  AssertEquals('Bearer tok-2', FFake.LastApiRequest.HeaderValue('Authorization'));
end;

procedure TRequesterTests.CreateGeneratesLowercaseUuidKey;
var
  K1, K2: string;
begin
  FFake.Enqueue(201, SESSION_JSON);
  FFake.Enqueue(201, SESSION_JSON);
  NewSessionRequestAndCreate;
  K1 := FFake.LastApiRequest.HeaderValue('X-Idempotency-Key');
  NewSessionRequestAndCreate;
  K2 := FFake.LastApiRequest.HeaderValue('X-Idempotency-Key');
  AssertTrue(K1, IsLowerUuid(K1));
  AssertTrue(K2, IsLowerUuid(K2));
  AssertTrue('chaves diferentes por chamada', K1 <> K2);
end;

procedure TRequesterTests.CreateUsesGivenKey;
begin
  FFake.Enqueue(201, SESSION_JSON);
  AssertEquals('ss_1', NewSessionRequestAndCreate('minha-chave-123'));
  AssertEquals('minha-chave-123', FFake.LastApiRequest.HeaderValue('X-Idempotency-Key'));
end;

procedure TRequesterTests.EachAddSessionGetsItsOwnKey;
var
  Req: TSignDocsBrasilEnvelopeSessionRequest;
  A: TArray<TSignDocsBrasilHttpRequest>;
begin
  FFake.Enqueue(201, '{"sessionId":"s1","signerIndex":1}');
  FFake.Enqueue(201, '{"sessionId":"s2","signerIndex":2}');
  Req := TSignDocsBrasilEnvelopeSessionRequest.Create;
  try
    Req.PolicyProfile := 'CLICK_ONLY';
    Req.Signer.Name := 'A';
    Req.Signer.UserExternalId := 'a';
    Req.SignerIndex := 1;
    AssertEquals('s1', FClient.Envelopes.AddSession('env_1', Req).SessionId);
    Req.SignerIndex := 2;
    AssertEquals(2, FClient.Envelopes.AddSession('env_1', Req).SignerIndex);
  finally
    Req.Free;
  end;
  A := FFake.ApiRequests;
  AssertEquals('https://api.test/v1/envelopes/env_1/sessions', A[0].Url);
  AssertTrue(A[0].HeaderValue('X-Idempotency-Key') <> A[1].HeaderValue('X-Idempotency-Key'));
end;

procedure TRequesterTests.ReadsHaveNoIdempotencyKey;
begin
  FFake.Enqueue(200, STATUS_ACTIVE);
  FFake.Enqueue(200, '{"sessionId":"ss_1","status":"CANCELLED"}');
  FClient.SigningSessions.GetStatus('ss_1');
  AssertFalse(FFake.LastApiRequest.HasHeader('X-Idempotency-Key'));
  FClient.SigningSessions.Cancel('ss_1');
  AssertFalse(FFake.LastApiRequest.HasHeader('X-Idempotency-Key'));
end;

procedure TRequesterTests.JsonContentTypeAndPath;
var
  R: TSignDocsBrasilHttpRequest;
begin
  FFake.Enqueue(201, SESSION_JSON);
  NewSessionRequestAndCreate;
  R := FFake.LastApiRequest;
  AssertEquals('POST', R.Method);
  AssertEquals('https://api.test/v1/signing-sessions', R.Url);
  AssertEquals('application/json; charset=utf-8', R.HeaderValue('Content-Type'));
  AssertTrue(Pos('"policy":{"profile":"CLICK_ONLY"}', FFake.BodyOf(R)) > 0);
end;

procedure TRequesterTests.GetRetriedOn503;
begin
  FFake.Enqueue(503, '{"type":"x","title":"Service Unavailable","status":503}');
  FFake.Enqueue(502, 'bad gateway');
  FFake.Enqueue(200, STATUS_DONE);
  AssertEquals('COMPLETED', FClient.SigningSessions.GetStatus('ss_1').Status);
  AssertEquals(3, Length(FFake.ApiRequests));
  AssertEquals(2, Length(SleepCalls));
  AssertTrue(SleepCalls[0] >= 1000);
  AssertTrue(SleepCalls[0] < 2000);
  AssertTrue(SleepCalls[1] >= 2000);
  AssertTrue(SleepCalls[1] < 3000);
end;

procedure TRequesterTests.RetryAfterHonored;
begin
  FFake.Enqueue(429, '{"type":"x","title":"Too Many Requests","status":429}', '7');
  FFake.Enqueue(200, STATUS_DONE);
  FClient.SigningSessions.GetStatus('ss_1');
  AssertEquals(1, Length(SleepCalls));
  AssertEquals(7000, SleepCalls[0]);
end;

procedure TRequesterTests.CreateWithKeyRetriedOn429And504;
var
  A: TArray<TSignDocsBrasilHttpRequest>;
begin
  FFake.Enqueue(429, '', '1');
  FFake.Enqueue(504, '');
  FFake.Enqueue(201, SESSION_JSON);
  AssertEquals('ss_1', NewSessionRequestAndCreate);
  A := FFake.ApiRequests;
  AssertEquals(3, Length(A));
  // A mesma chave em todas as tentativas.
  AssertEquals(A[0].HeaderValue('X-Idempotency-Key'), A[2].HeaderValue('X-Idempotency-Key'));
  AssertEquals(A[1].HeaderValue('X-Idempotency-Key'), A[2].HeaderValue('X-Idempotency-Key'));
end;

procedure TRequesterTests.CancelWithoutKeyRetriedOn429;
begin
  // 429 e recusado antes de qualquer gravacao: repetir e seguro mesmo sem chave.
  FFake.Enqueue(429, '{"type":"x","title":"Too Many Requests","status":429}', '1');
  FFake.Enqueue(200, '{"sessionId":"ss_1","transactionId":"tx_1","status":"CANCELLED"}');
  FClient.SigningSessions.Cancel('ss_1');
  AssertEquals(2, Length(FFake.ApiRequests));
end;

procedure TRequesterTests.CancelWithoutKeyNotRetriedOn503;
var
  Raised: Boolean;
begin
  FFake.Enqueue(503, '{"type":"x","title":"Service Unavailable","status":503}');
  Raised := False;
  try
    FClient.SigningSessions.Cancel('ss_1');
  except
    on E: ESignDocsBrasilError do
    begin
      Raised := True;
      AssertEquals(503, E.Status);
    end;
  end;
  AssertTrue(Raised);
  AssertEquals(1, Length(FFake.ApiRequests));
  AssertEquals(0, Length(SleepCalls));
end;

procedure TRequesterTests.TransportErrorRetriedForGet;
begin
  FFake.EnqueueConnectionError;
  FFake.Enqueue(200, STATUS_DONE);
  AssertEquals('COMPLETED', FClient.SigningSessions.GetStatus('ss_1').Status);
  AssertEquals(1, Length(SleepCalls));
end;

procedure TRequesterTests.TransportErrorNotRetriedForCancel;
var
  Raised: Boolean;
begin
  FFake.EnqueueConnectionError;
  Raised := False;
  try
    FClient.SigningSessions.Cancel('ss_1');
  except
    on E: ESignDocsBrasilConnectionError do
      Raised := True;
  end;
  AssertTrue(Raised);
  AssertEquals(0, Length(SleepCalls));
end;

procedure TRequesterTests.RetriesExhausted;
var
  Raised: Boolean;
  I: Integer;
begin
  FClient.MaxRetries := 2;
  for I := 1 to 3 do
    FFake.Enqueue(503, FixtureResponseBody('error-503-timestamp'), '30');
  Raised := False;
  try
    FClient.SigningSessions.GetStatus('ss_1');
  except
    on E: ESignDocsBrasilError do
    begin
      Raised := True;
      AssertEquals(503, E.Status);
      AssertEquals('TIMESTAMP_UNAVAILABLE', E.Code);
      AssertTrue(E.Retryable);
      AssertEquals(30, E.RetryAfterSeconds);
    end;
  end;
  AssertTrue(Raised);
  AssertEquals(3, Length(FFake.ApiRequests));
  AssertEquals(2, Length(SleepCalls));
  AssertEquals(30000, SleepCalls[0]);
end;

procedure TRequesterTests.Status500NotRetried;
var
  Raised: Boolean;
begin
  FFake.Enqueue(500, FixtureResponseBody('error-500'));
  Raised := False;
  try
    FClient.SigningSessions.GetStatus('ss_1');
  except
    on E: ESignDocsBrasilError do
      Raised := E.Status = 500;
  end;
  AssertTrue(Raised);
  AssertEquals(1, Length(FFake.ApiRequests));
end;

procedure TRequesterTests.Unauthorized401RefreshesOnce;
var
  A: TArray<TSignDocsBrasilHttpRequest>;
begin
  FFake.Enqueue(401, FixtureResponseBody('error-401'));
  FFake.Enqueue(200, '{"sessionId":"ss_1","status":"CANCELLED"}');
  // POST sem chave: o 401 ainda e repetido (nada foi processado).
  AssertEquals('CANCELLED', FClient.SigningSessions.Cancel('ss_1').Status);
  AssertEquals(2, FFake.TokenCalls);
  A := FFake.ApiRequests;
  AssertEquals('Bearer tok-1', A[0].HeaderValue('Authorization'));
  AssertEquals('Bearer tok-2', A[1].HeaderValue('Authorization'));
  AssertEquals(0, Length(SleepCalls));
end;

procedure TRequesterTests.Unauthorized401Twice;
var
  Raised: Boolean;
begin
  FFake.Enqueue(401, FixtureResponseBody('error-401'));
  FFake.Enqueue(401, FixtureResponseBody('error-401'));
  Raised := False;
  try
    FClient.SigningSessions.GetStatus('ss_1');
  except
    on E: ESignDocsBrasilError do
      Raised := E.IsUnauthorized;
  end;
  AssertTrue(Raised);
  AssertEquals(2, FFake.TokenCalls);
  AssertEquals(2, Length(FFake.ApiRequests));
end;

procedure TRequesterTests.TokenFailureIsAuthenticationError;
var
  Raised: Boolean;
begin
  FFake.EnqueueToken(401, '{"error":"invalid_client","error_description":"bad credentials"}');
  Raised := False;
  try
    FClient.SigningSessions.GetStatus('ss_1');
  except
    on E: ESignDocsBrasilAuthenticationError do
    begin
      Raised := True;
      AssertEquals(401, E.Status);
      AssertEquals('invalid_client', E.Title);
      AssertTrue(Pos('bad credentials', E.Detail) > 0);
    end;
  end;
  AssertTrue(Raised);
  AssertEquals(0, Length(FFake.ApiRequests));
end;

procedure TRequesterTests.TokenEndpointRetriedOn503;
begin
  FFake.EnqueueToken(503, '');
  FFake.Enqueue(200, STATUS_ACTIVE);
  FClient.SigningSessions.GetStatus('ss_1');
  AssertEquals(2, FFake.TokenCalls);
  AssertEquals(1, Length(SleepCalls));
  AssertEquals('Bearer tok-2', FFake.LastApiRequest.HeaderValue('Authorization'));
end;

procedure TRequesterTests.DownloadHasNoAuthorization;
var
  B: TBytes;
begin
  FFake.Enqueue(503, '');
  FFake.Enqueue(200, '%PDF-1.7');
  B := FClient.Download('https://bucket.test/f.pdf?sig=1');
  AssertEquals('%PDF-1.7', SignDocsBrasilUtf8String(B));
  AssertEquals(0, FFake.TokenCalls);
  AssertFalse(FFake.Requests[0].HasHeader('Authorization'));
  AssertFalse(FFake.Requests[1].HasHeader('Authorization'));
  AssertEquals('https://bucket.test/f.pdf?sig=1', FFake.Requests[1].Url);
  AssertEquals(SIGNDOCSBRASIL_USER_AGENT, FFake.Requests[1].HeaderValue('User-Agent'));
end;

procedure TRequesterTests.DownloadToFileWritesBytes;
var
  F: string;
begin
  F := GetTempFileName;
  try
    FFake.Enqueue(200, '%PDF-1.7 conteudo');
    FClient.DownloadToFile('https://bucket.test/f.pdf', F);
    AssertEquals('%PDF-1.7 conteudo', SignDocsBrasilUtf8String(SignDocsBrasilReadFileBytes(F)));
  finally
    DeleteFile(F);
  end;
end;

procedure TRequesterTests.PublicEndpointsHaveNoAuthorization;
begin
  FFake.Enqueue(200, FixtureResponseBody('health-check'));
  FFake.Enqueue(200, FixtureResponseBody('verification-verify'));
  AssertTrue(FClient.Health.Check.IsHealthy);
  AssertEquals('ev-uuid-001', FClient.Verify.Evidence('ev-uuid-001').EvidenceId);
  AssertEquals(0, FFake.TokenCalls);
  AssertEquals('https://api.test/health', FFake.Requests[0].Url);
  AssertEquals('https://api.test/v1/verify/ev-uuid-001', FFake.Requests[1].Url);
  AssertFalse(FFake.Requests[1].HasHeader('Authorization'));
  AssertEquals(SIGNDOCSBRASIL_USER_AGENT, FFake.Requests[0].HeaderValue('User-Agent'));
end;

procedure TRequesterTests.IdsAreUrlEncoded;
begin
  FFake.Enqueue(200, STATUS_ACTIVE);
  FClient.SigningSessions.GetStatus('a/b c');
  AssertEquals('https://api.test/v1/signing-sessions/a%2Fb%20c/status', FFake.LastApiRequest.Url);
  FFake.Enqueue(200, '{"sessions":[]}');
  FClient.SigningSessions.List('COMPLETED', 50, 'cur/1');
  AssertEquals('https://api.test/v1/signing-sessions?status=COMPLETED&limit=50&cursor=cur%2F1',
    FFake.LastApiRequest.Url);
end;

procedure TRequesterTests.ResendInviteBody;
var
  R: TSignDocsBrasilHttpRequest;
begin
  FFake.Enqueue(200, '{"sessionId":"ss_1","to":"a@b.c","resentAt":"2026-12-05T12:00:00Z"}');
  AssertEquals('a@b.c', FClient.SigningSessions.ResendInvite('ss_1', ' Email , whatsapp ').SentTo);
  R := FFake.LastApiRequest;
  AssertEquals('https://api.test/v1/signing-sessions/ss_1/resend-invite', R.Url);
  AssertEquals('{"deliverVia":["email","whatsapp"]}', FFake.BodyOf(R));
  AssertTrue(IsLowerUuid(R.HeaderValue('X-Idempotency-Key')));
  FFake.Enqueue(200, '{"sessionId":"ss_1"}');
  FClient.SigningSessions.ResendInvite('ss_1');
  AssertEquals('', FFake.BodyOf(FFake.LastApiRequest));
end;

procedure TRequesterTests.EnvelopeCancelPaths;
begin
  FFake.Enqueue(200, '{"envelopeId":"env_1","status":"CANCELLED","cancelledCount":2,"preservedSignedCount":0}');
  AssertEquals(2, FClient.Envelopes.Cancel('env_1').CancelledCount);
  AssertEquals('https://api.test/v1/envelopes/env_1/cancel', FFake.LastApiRequest.Url);
  AssertEquals('', FFake.BodyOf(FFake.LastApiRequest));
  FFake.Enqueue(200, '{"envelopeId":"env_1","downloadUrl":"https://bucket.test/c.pdf","expiresIn":900,"signerCount":2}');
  AssertEquals(900, FClient.Envelopes.CombinedStamp('env_1').ExpiresIn);
  AssertEquals('https://api.test/v1/envelopes/env_1/combined-stamp', FFake.LastApiRequest.Url);
  AssertEquals('POST', FFake.LastApiRequest.Method);
end;

procedure TRequesterTests.TransactionCancelUsesDelete;
begin
  FFake.Enqueue(200, FixtureResponseBody('transactions-cancel'));
  AssertEquals('CANCELLED', FClient.Transactions.Cancel('tx-uuid-001').Status);
  AssertEquals('DELETE', FFake.LastApiRequest.Method);
  AssertEquals('https://api.test/v1/transactions/tx-uuid-001', FFake.LastApiRequest.Url);
  FFake.Enqueue(200, '{"transactionId":"tx-uuid-001","documentFormat":"pdf","signedUrl":"https://b/s.pdf","expiresIn":3600}');
  AssertEquals('https://b/s.pdf', FClient.Transactions.DownloadUrls('tx-uuid-001').SignedUrl);
  AssertEquals('https://api.test/v1/transactions/tx-uuid-001/download', FFake.LastApiRequest.Url);
end;

procedure TRequesterTests.WebhooksListAndDelete;
var
  L: TArray<TSignDocsBrasilWebhook>;
begin
  FFake.Enqueue(200, '{"webhooks":[{"webhookId":"w1","url":"https://x","events":["TRANSACTION.COMPLETED"],' +
    '"status":"ACTIVE","createdAt":"a","updatedAt":"b"}],"count":1}');
  L := FClient.Webhooks.List;
  AssertEquals(1, Length(L));
  AssertEquals('TRANSACTION.COMPLETED', L[0].Events[0]);
  FFake.Enqueue(204, '');
  FClient.Webhooks.Delete('w1');
  AssertEquals('DELETE', FFake.LastApiRequest.Method);
  FFake.Enqueue(200, '{"webhookId":"w1","testDelivery":{"httpStatus":200,"success":true,"timestamp":"t"}}');
  AssertTrue(FClient.Webhooks.Test('w1').Success);
  AssertEquals('https://api.test/v1/webhooks/w1/test', FFake.LastApiRequest.Url);
end;

procedure TRequesterTests.WaitForCompletionPolls;
var
  St: TSignDocsBrasilSessionStatus;
begin
  FFake.Enqueue(200, STATUS_ACTIVE);
  FFake.Enqueue(200, STATUS_ACTIVE);
  FFake.Enqueue(200, STATUS_DONE);
  St := FClient.SigningSessions.WaitForCompletion('ss_1', 2000, 60000);
  AssertTrue(St.IsCompleted);
  AssertEquals('ev_1', St.EvidenceId);
  AssertEquals(2, Length(SleepCalls));
  AssertEquals(2000, SleepCalls[0]);
end;

procedure TRequesterTests.WaitForCompletionTimesOut;
var
  I: Integer;
  Raised: Boolean;
begin
  for I := 1 to 10 do
    FFake.Enqueue(200, STATUS_ACTIVE);
  Raised := False;
  try
    FClient.SigningSessions.WaitForCompletion('ss_1', 1000, 3500);
  except
    on E: ESignDocsBrasilTimeoutError do
      Raised := True;
  end;
  AssertTrue(Raised);
  AssertEquals(3, Length(SleepCalls));
end;

procedure TRequesterTests.Empty204Body;
begin
  FFake.Enqueue(204, '');
  FClient.Webhooks.Delete('w1');
  AssertEquals(1, Length(FFake.ApiRequests));
end;

procedure TRequesterTests.DelayCalculation;
var
  I, D: Integer;
begin
  AssertEquals(5000, TSignDocsBrasilRetry.DelayMs(0, 5));
  for I := 0 to 10 do
  begin
    D := TSignDocsBrasilRetry.DelayMs(I, 0);
    AssertTrue(D <= 30000);
    AssertTrue(D >= 1000);
  end;
  AssertEquals(60, TSignDocsBrasilRetry.ParseRetryAfter('120'));
  AssertEquals(0, TSignDocsBrasilRetry.ParseRetryAfter('Wed, 21 Oct 2015 07:28:00 GMT'));
  AssertEquals(3, TSignDocsBrasilRetry.ParseRetryAfter(' 3 '));
  AssertTrue(TSignDocsBrasilRetry.IsRetryableStatus(429));
  AssertTrue(TSignDocsBrasilRetry.IsRetryableStatus(504));
  AssertFalse(TSignDocsBrasilRetry.IsRetryableStatus(500));
  AssertFalse(TSignDocsBrasilRetry.IsRetryableStatus(409));
end;

procedure TRequesterTests.AccentedResponseNotDoubleEncoded;
var
  T: TSignDocsBrasilTransaction;
  O: TJSONObject;
begin
  // Corpo em UTF-8 vindo da API. Com a code page do programa em 1252 (console
  // no Windows) ou UTF-8 (Linux, Lazarus), o nome chega certo, sem "Ã£".
  FFake.Enqueue(200, '{"transactionId":"tx_1","status":"COMPLETED",' +
    '"signer":{"name":"João Ação","displayName":"Łukasz Żółć"}}');
  T := FClient.Transactions.Get('tx_1');
  AssertEquals('João Ação', T.SignerName);
  // O JSON bruto fica em UTF-8, inteiro, mesmo com letras fora da 1252.
  O := T.Raw.Obj.Objects['signer'];
  AssertTrue('Ł preservado no Raw', O.Strings['displayName'] = UTF8String('Łukasz Żółć'));
end;

initialization
  RegisterTest(TRequesterTests);

end.
