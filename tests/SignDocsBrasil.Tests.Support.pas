unit SignDocsBrasil.Tests.Support;

{$mode delphi}{$H+}

{ Transporte falso (sem rede), espera falsa e leitura das fixtures. }

interface

uses
  SysUtils, Classes, fpjson, jsonparser,
  SignDocsBrasil.Http;

type
  TFakeResponse = record
    Status: Integer;
    Body: string;
    RetryAfter: string;
    { True: em vez de responder, levanta ESignDocsBrasilConnectionError. }
    ConnectionError: Boolean;
  end;

  { Responde ao endpoint de token automaticamente (a menos que haja respostas
    de token enfileiradas) e as demais chamadas com a fila Responses. Grava
    todos os pedidos. }
  TFakeTransport = class(TInterfacedObject, ISignDocsBrasilTransport)
  public
    Requests: array of TSignDocsBrasilHttpRequest;
    Responses: array of TFakeResponse;
    TokenResponses: array of TFakeResponse;
    TokenCalls: Integer;
    ExpiresIn: Integer;
    constructor Create;
    procedure Enqueue(AStatus: Integer; const ABody: string; const ARetryAfter: string = '');
    procedure EnqueueConnectionError;
    procedure EnqueueToken(AStatus: Integer; const ABody: string);
    function Send(const ARequest: TSignDocsBrasilHttpRequest): TSignDocsBrasilHttpResponse;
    { Pedidos que nao foram ao endpoint de token. }
    function ApiRequests: TArray<TSignDocsBrasilHttpRequest>;
    function LastApiRequest: TSignDocsBrasilHttpRequest;
    function BodyOf(const AReq: TSignDocsBrasilHttpRequest): string;
  end;

var
  SleepCalls: array of Integer;

procedure FakeSleep(AMilliseconds: Integer);
procedure ResetSleeps;

function FixturesDir: string;
{ Le a fixture (nome sem .json). Quem chama libera. }
function LoadFixture(const AName: string): TJSONObject;
{ JSON compacto de response.body da fixture. }
function FixtureResponseBody(const AName: string): string;
function FixtureResponseStatus(const AName: string): Integer;
function RepoRoot: string;

implementation

uses
  SignDocsBrasil.Errors, SignDocsBrasil.Utils, SignDocsBrasil.Json;

procedure FakeSleep(AMilliseconds: Integer);
begin
  SetLength(SleepCalls, Length(SleepCalls) + 1);
  SleepCalls[High(SleepCalls)] := AMilliseconds;
end;

procedure ResetSleeps;
begin
  SleepCalls := nil;
end;

constructor TFakeTransport.Create;
begin
  inherited Create;
  ExpiresIn := 900;
end;

procedure TFakeTransport.Enqueue(AStatus: Integer; const ABody, ARetryAfter: string);
begin
  SetLength(Responses, Length(Responses) + 1);
  Responses[High(Responses)].Status := AStatus;
  Responses[High(Responses)].Body := ABody;
  Responses[High(Responses)].RetryAfter := ARetryAfter;
  Responses[High(Responses)].ConnectionError := False;
end;

procedure TFakeTransport.EnqueueConnectionError;
begin
  SetLength(Responses, Length(Responses) + 1);
  Responses[High(Responses)] := Default(TFakeResponse);
  Responses[High(Responses)].ConnectionError := True;
end;

procedure TFakeTransport.EnqueueToken(AStatus: Integer; const ABody: string);
begin
  SetLength(TokenResponses, Length(TokenResponses) + 1);
  TokenResponses[High(TokenResponses)].Status := AStatus;
  TokenResponses[High(TokenResponses)].Body := ABody;
end;


function TFakeTransport.Send(const ARequest: TSignDocsBrasilHttpRequest): TSignDocsBrasilHttpResponse;
var
  R: TFakeResponse;
  IsToken: Boolean;
begin
  SetLength(Requests, Length(Requests) + 1);
  Requests[High(Requests)] := ARequest;
  Result := Default(TSignDocsBrasilHttpResponse);
  IsToken := Pos('/oauth2/token', ARequest.Url) > 0;
  if IsToken then
  begin
    Inc(TokenCalls);
    if Length(TokenResponses) > 0 then
    begin
      R := TokenResponses[0];
      Delete(TokenResponses, 0, 1);
    end
    else
    begin
      R := Default(TFakeResponse);
      R.Status := 200;
      R.Body := Format('{"access_token":"tok-%d","token_type":"Bearer","expires_in":%d}',
        [TokenCalls, ExpiresIn]);
    end;
  end
  else
  begin
    if Length(Responses) = 0 then
      raise Exception.CreateFmt('Fake: nenhuma resposta enfileirada para %s %s',
        [ARequest.Method, ARequest.Url]);
    R := Responses[0];
    Delete(Responses, 0, 1);
  end;
  if R.ConnectionError then
    raise ESignDocsBrasilConnectionError.Create('Fake: conexao recusada');
  Result.StatusCode := R.Status;
  Result.Body := SignDocsBrasilUtf8Bytes(R.Body);
  Result.RetryAfter := R.RetryAfter;
  Result.ContentType := 'application/json';
end;

function TFakeTransport.ApiRequests: TArray<TSignDocsBrasilHttpRequest>;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to High(Requests) do
    if Pos('/oauth2/token', Requests[I].Url) = 0 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Requests[I];
    end;
end;

function TFakeTransport.LastApiRequest: TSignDocsBrasilHttpRequest;
var
  A: TArray<TSignDocsBrasilHttpRequest>;
begin
  A := ApiRequests;
  if Length(A) = 0 then
    raise Exception.Create('Fake: nenhum pedido a API');
  Result := A[High(A)];
end;

function TFakeTransport.BodyOf(const AReq: TSignDocsBrasilHttpRequest): string;
begin
  Result := SignDocsBrasilUtf8String(AReq.Body);
end;

function RepoRoot: string;
var
  Candidates: array[0..3] of string;
  C: string;
begin
  Candidates[0] := GetCurrentDir;
  Candidates[1] := ExpandFileName(IncludeTrailingPathDelimiter(GetCurrentDir) + '..');
  Candidates[2] := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..');
  Candidates[3] := ExpandFileName(ExtractFilePath(ParamStr(0)) + '..' + PathDelim + '..');
  for C in Candidates do
    if FileExists(IncludeTrailingPathDelimiter(C) + 'signdocsbrasil.lpk') then
      Exit(IncludeTrailingPathDelimiter(C));
  raise Exception.Create('Nao encontrei a raiz do repositorio (signdocsbrasil.lpk).');
end;

function FixturesDir: string;
begin
  Result := RepoRoot + 'tests' + PathDelim + 'fixtures' + PathDelim;
end;

function LoadFixture(const AName: string): TJSONObject;
var
  FS: TFileStream;
  U: UTF8String;
  D: TJSONData;
begin
  // As fixtures sao UTF-8. TStringList.LoadFromFile leria na code page do
  // programa (1252 num programa de console no Windows) e trocaria "a" por "Ã£".
  FS := TFileStream.Create(FixturesDir + AName + '.json', fmOpenRead or fmShareDenyWrite);
  try
    SetLength(U, FS.Size);
    if FS.Size > 0 then
      FS.ReadBuffer(U[1], FS.Size);
  finally
    FS.Free;
  end;
  D := GetJSON(U);
  Result := D as TJSONObject;
end;

function FixtureResponseBody(const AName: string): string;
var
  F: TJSONObject;
begin
  F := LoadFixture(AName);
  try
    Result := SignDocsBrasilJsonToString(F.Objects['response'].Objects['body']);
  finally
    F.Free;
  end;
end;

function FixtureResponseStatus(const AName: string): Integer;
var
  F: TJSONObject;
begin
  F := LoadFixture(AName);
  try
    Result := F.Objects['response'].Integers['status'];
  finally
    F.Free;
  end;
end;

end.
