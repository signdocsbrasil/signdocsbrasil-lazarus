unit SignDocsBrasil.Tests.Errors;

{$mode delphi}{$H+}
{$codepage utf8}

{ ProblemDetail (RFC 7807) -> ESignDocsBrasilError, contra as fixtures
  compartilhadas error-*.json. }

interface

uses
  SysUtils, fpcunit, testregistry;

type
  TErrorTests = class(TTestCase)
  published
    procedure AllErrorFixtures;
    procedure TimestampUnavailableCodeAndRetryable;
    procedure NonJsonBody;
    procedure OAuth2ErrorFormat;
    procedure GatewayMessageFormat;
    procedure EmptyBody;
    procedure HelperPredicates;
    procedure RequesterRaisesParsedError;
  end;

implementation

uses
  fpjson, SignDocsBrasil.Errors, SignDocsBrasil.Json, SignDocsBrasil.Client,
  SignDocsBrasil.Http, SignDocsBrasil.Tests.Support;

const
  ErrorFixtures: array[0..9] of string = ('error-400', 'error-401', 'error-403',
    'error-404', 'error-409', 'error-422', 'error-429', 'error-500', 'error-503',
    'error-503-timestamp');

procedure TErrorTests.AllErrorFixtures;
var
  Name: string;
  F, Body: TJSONObject;
  E: ESignDocsBrasilError;
  Status: Integer;
begin
  for Name in ErrorFixtures do
  begin
    F := LoadFixture(Name);
    try
      Body := F.Objects['response'].Objects['body'];
      Status := F.Objects['response'].Integers['status'];
      E := ESignDocsBrasilError.CreateFromResponse(Status, SignDocsBrasilJsonToString(Body), 0);
      try
        AssertEquals(Name + ' status', F.Objects['expected_error'].Integers['status'], E.Status);
        AssertEquals(Name + ' type', Body.Strings['type'], E.ProblemType);
        AssertEquals(Name + ' title', Body.Strings['title'], E.Title);
        AssertEquals(Name + ' detail', Body.Get('detail', ''), E.Detail);
        if Body.Get('detail', '') <> '' then
          AssertEquals(Name + ' message', Format('HTTP %d: %s', [Status, Body.Strings['detail']]), E.Message);
      finally
        E.Free;
      end;
    finally
      F.Free;
    end;
  end;
end;

procedure TErrorTests.TimestampUnavailableCodeAndRetryable;
var
  E: ESignDocsBrasilError;
begin
  E := ESignDocsBrasilError.CreateFromResponse(503, FixtureResponseBody('error-503-timestamp'), 30);
  try
    AssertEquals('TIMESTAMP_UNAVAILABLE', E.Code);
    AssertTrue(E.Retryable);
    AssertEquals(30, E.RetryAfterSeconds);
    AssertTrue(E.IsServerError);
    AssertTrue(Pos('carimbo do tempo', E.Detail) > 0);
  finally
    E.Free;
  end;
  E := ESignDocsBrasilError.CreateFromResponse(503, FixtureResponseBody('error-503'), 0);
  try
    AssertEquals('', E.Code);
    AssertFalse(E.Retryable);
  finally
    E.Free;
  end;
end;

procedure TErrorTests.NonJsonBody;
var
  E: ESignDocsBrasilError;
begin
  E := ESignDocsBrasilError.CreateFromResponse(502, '<html>Bad Gateway</html>', 0);
  try
    AssertEquals(502, E.Status);
    AssertEquals('HTTP 502', E.Title);
    AssertEquals('https://api.signdocs.com.br/errors/502', E.ProblemType);
    AssertEquals('<html>Bad Gateway</html>', E.Detail);
  finally
    E.Free;
  end;
end;

procedure TErrorTests.OAuth2ErrorFormat;
var
  E: ESignDocsBrasilError;
begin
  E := ESignDocsBrasilError.CreateFromResponse(401,
    '{"error":"invalid_client","error_description":"Client authentication failed"}', 0);
  try
    AssertEquals('invalid_client', E.Title);
    AssertEquals('Client authentication failed', E.Detail);
  finally
    E.Free;
  end;
end;

procedure TErrorTests.GatewayMessageFormat;
var
  E: ESignDocsBrasilError;
begin
  E := ESignDocsBrasilError.CreateFromResponse(403, '{"message":"Forbidden"}', 0);
  try
    AssertEquals('Forbidden', E.Detail);
    AssertTrue(E.IsForbidden);
  finally
    E.Free;
  end;
end;

procedure TErrorTests.EmptyBody;
var
  E: ESignDocsBrasilError;
begin
  E := ESignDocsBrasilError.CreateFromResponse(404, '', 0);
  try
    AssertEquals('HTTP 404', E.Title);
    AssertEquals('', E.Detail);
    AssertEquals('HTTP 404: HTTP 404', E.Message);
  finally
    E.Free;
  end;
end;

procedure TErrorTests.HelperPredicates;
var
  E: ESignDocsBrasilError;
begin
  E := ESignDocsBrasilError.CreateFromResponse(429, FixtureResponseBody('error-429'), 5);
  try
    AssertTrue(E.IsRateLimited);
    AssertFalse(E.IsServerError);
    AssertEquals(5, E.RetryAfterSeconds);
  finally
    E.Free;
  end;
  E := ESignDocsBrasilError.CreateFromResponse(422, FixtureResponseBody('error-422'), 0);
  try
    AssertTrue(E.IsUnprocessable);
    AssertEquals('CPF must be exactly 11 digits', E.Detail);
  finally
    E.Free;
  end;
end;

procedure TErrorTests.RequesterRaisesParsedError;
var
  Fake: TFakeTransport;
  T: ISignDocsBrasilTransport;
  C: TSignDocsBrasilClient;
  Raised: Boolean;
begin
  Fake := TFakeTransport.Create;
  T := Fake;
  C := TSignDocsBrasilClient.Create('cid', 'secret', 'https://api.test', T);
  try
    C.SleepProc := FakeSleep;
    Fake.Enqueue(404, FixtureResponseBody('error-404'));
    Raised := False;
    try
      C.Transactions.Get('tx-missing');
    except
      on E: ESignDocsBrasilError do
      begin
        Raised := True;
        AssertEquals(404, E.Status);
        AssertTrue(E.IsNotFound);
        AssertFalse(E is ESignDocsBrasilConnectionError);
      end;
    end;
    AssertTrue('deveria levantar', Raised);
  finally
    C.Free;
  end;
end;

initialization
  RegisterTest(TErrorTests);

end.
