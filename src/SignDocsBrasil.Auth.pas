unit SignDocsBrasil.Auth;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  OAuth2 client_credentials com client_secret.

  O token fica em memoria, protegido por uma TCriticalSection: varias threads
  podem pedir o token ao mesmo tempo; so uma vai ao endpoint /oauth2/token e as
  outras esperam e reaproveitam o resultado. O token e renovado 30 segundos
  antes de expirar.

  private_key_jwt (ES256) ainda nao e suportado (a FCL do FPC 3.2.2 nao tem
  ECDSA). Esta previsto para uma versao futura. }

interface

uses
  SysUtils, SyncObjs, SignDocsBrasil.Http;

const
  { Escopos pedidos por padrao. A API concede a intersecao entre os escopos
    pedidos e os autorizados para a credencial. }
  SIGNDOCSBRASIL_DEFAULT_SCOPES =
    'transactions:read transactions:write steps:write evidence:read webhooks:write verification:write';

  { Antecedencia da renovacao do token, em milissegundos. }
  SIGNDOCSBRASIL_TOKEN_REFRESH_SKEW_MS = 30000;

type
  { Relogio monotono em ms (os testes trocam). }
  TSignDocsBrasilClockFunc = function: Int64;

  TSignDocsBrasilTokenProvider = class
  private
    FClientId: string;
    FClientSecret: string;
    FTokenUrl: string;
    FScopes: string;
    FTransport: ISignDocsBrasilTransport;
    FSleepProc: TSignDocsBrasilSleepProc;
    FClock: TSignDocsBrasilClockFunc;
    FMaxRetries: Integer;
    FTimeoutMs: Integer;
    FLock: TCriticalSection;
    FToken: string;
    FExpiresAtMs: Int64;
    FFetchCount: Integer;
    function TokenIsFresh: Boolean;
    function FetchToken: string;
    procedure SetScopes(const AValue: string);
  public
    constructor Create(const AClientId, AClientSecret, ABaseUrl: string;
      const ATransport: ISignDocsBrasilTransport);
    destructor Destroy; override;

    { Devolve um token valido, buscando um novo quando necessario. Thread-safe. }
    function GetAccessToken: string;
    { Descarta o token em cache (usado apos um 401). Thread-safe. }
    procedure Invalidate;
    { Corpo application/x-www-form-urlencoded do pedido de token. }
    function BuildTokenRequestBody: string;

    property TokenUrl: string read FTokenUrl;
    property Scopes: string read FScopes write SetScopes;
    property MaxRetries: Integer read FMaxRetries write FMaxRetries;
    property TimeoutMs: Integer read FTimeoutMs write FTimeoutMs;
    property SleepProc: TSignDocsBrasilSleepProc read FSleepProc write FSleepProc;
    property Clock: TSignDocsBrasilClockFunc read FClock write FClock;
    { Quantas vezes o endpoint de token foi chamado com sucesso (diagnostico). }
    property FetchCount: Integer read FFetchCount;
  end;

{ GetTickCount64. }
function SignDocsBrasilDefaultClock: Int64;

implementation

uses
  fpjson, jsonparser, SignDocsBrasil.Errors, SignDocsBrasil.Utils, SignDocsBrasil.Version;

function SignDocsBrasilDefaultClock: Int64;
begin
  Result := Int64(GetTickCount64);
end;

constructor TSignDocsBrasilTokenProvider.Create(const AClientId, AClientSecret,
  ABaseUrl: string; const ATransport: ISignDocsBrasilTransport);
var
  LBase: string;
begin
  inherited Create;
  if Trim(AClientId) = '' then
    raise ESignDocsBrasilError.Create('ClientId nao informado.');
  if Trim(AClientSecret) = '' then
    raise ESignDocsBrasilError.Create('ClientSecret nao informado.');
  FClientId := AClientId;
  FClientSecret := AClientSecret;
  LBase := ABaseUrl;
  while (LBase <> '') and (LBase[Length(LBase)] = '/') do
    Delete(LBase, Length(LBase), 1);
  FTokenUrl := LBase + '/oauth2/token';
  FScopes := SIGNDOCSBRASIL_DEFAULT_SCOPES;
  FTransport := ATransport;
  FSleepProc := SignDocsBrasilDefaultSleep;
  FClock := SignDocsBrasilDefaultClock;
  FMaxRetries := 3;
  FTimeoutMs := 30000;
  FLock := TCriticalSection.Create;
end;

destructor TSignDocsBrasilTokenProvider.Destroy;
begin
  FLock.Free;
  FTransport := nil;
  inherited Destroy;
end;

procedure TSignDocsBrasilTokenProvider.SetScopes(const AValue: string);
begin
  FLock.Enter;
  try
    FScopes := Trim(AValue);
    FToken := '';
    FExpiresAtMs := 0;
  finally
    FLock.Leave;
  end;
end;

function TSignDocsBrasilTokenProvider.TokenIsFresh: Boolean;
begin
  Result := (FToken <> '') and (FClock() < FExpiresAtMs - SIGNDOCSBRASIL_TOKEN_REFRESH_SKEW_MS);
end;

function TSignDocsBrasilTokenProvider.GetAccessToken: string;
begin
  // Uma unica trava: quem chega durante a renovacao espera e reaproveita.
  FLock.Enter;
  try
    if not TokenIsFresh then
      FToken := FetchToken;
    Result := FToken;
  finally
    FLock.Leave;
  end;
end;

procedure TSignDocsBrasilTokenProvider.Invalidate;
begin
  FLock.Enter;
  try
    FToken := '';
    FExpiresAtMs := 0;
  finally
    FLock.Leave;
  end;
end;

function TSignDocsBrasilTokenProvider.BuildTokenRequestBody: string;
begin
  Result := 'grant_type=client_credentials' +
    '&client_id=' + SignDocsBrasilFormEncode(FClientId) +
    '&client_secret=' + SignDocsBrasilFormEncode(FClientSecret);
  if FScopes <> '' then
    Result := Result + '&scope=' + SignDocsBrasilFormEncode(FScopes);
end;

function TSignDocsBrasilTokenProvider.FetchToken: string;
var
  LReq: TSignDocsBrasilHttpRequest;
  LResp: TSignDocsBrasilHttpResponse;
  LAttempt, LRetryAfter: Integer;
  LGot: Boolean;
  LJson: TJSONData;
  LExpiresIn: Int64;
  LErr: ESignDocsBrasilError;
begin
  LReq := Default(TSignDocsBrasilHttpRequest);
  LReq.Method := 'POST';
  LReq.Url := FTokenUrl;
  LReq.TimeoutMs := FTimeoutMs;
  LReq.AddHeader('User-Agent', SIGNDOCSBRASIL_USER_AGENT);
  LReq.AddHeader('Accept', 'application/json');
  LReq.AddHeader('Content-Type', 'application/x-www-form-urlencoded');
  LReq.Body := SignDocsBrasilUtf8Bytes(BuildTokenRequestBody);

  // O pedido de token nao cria nada: pode ser repetido em falhas temporarias.
  LAttempt := 0;
  while True do
  begin
    LGot := False;
    try
      LResp := FTransport.Send(LReq);
      LGot := True;
    except
      on E: ESignDocsBrasilConnectionError do
        if LAttempt >= FMaxRetries then
          raise ESignDocsBrasilAuthenticationError.Create(
            'Falha de rede ao obter o token: ' + E.Message);
    end;
    if not LGot then
    begin
      FSleepProc(TSignDocsBrasilRetry.DelayMs(LAttempt, 0));
      Inc(LAttempt);
      Continue;
    end;
    if LResp.IsSuccess then
      Break;
    LRetryAfter := TSignDocsBrasilRetry.ParseRetryAfter(LResp.RetryAfter);
    if TSignDocsBrasilRetry.IsRetryableStatus(LResp.StatusCode) and (LAttempt < FMaxRetries) then
    begin
      FSleepProc(TSignDocsBrasilRetry.DelayMs(LAttempt, LRetryAfter));
      Inc(LAttempt);
      Continue;
    end;
    LErr := ESignDocsBrasilError.CreateFromResponse(LResp.StatusCode,
      LResp.BodyAsString, LRetryAfter);
    try
      raise ESignDocsBrasilAuthenticationError.CreateProblem(LErr.Status,
        LErr.ProblemType, LErr.Title, 'Falha ao obter o token: ' + LErr.Detail,
        LErr.Instance, LErr.Code, LErr.Retryable, LErr.RetryAfterSeconds,
        LErr.ResponseBody);
    finally
      LErr.Free;
    end;
  end;

  LJson := nil;
  try
    try
      LJson := GetJSON(LResp.BodyAsString);
    except
      LJson := nil;
    end;
    if (LJson = nil) or (LJson.JSONType <> jtObject) or
      (TJSONObject(LJson).Find('access_token') = nil) then
      raise ESignDocsBrasilAuthenticationError.Create(
        'Resposta do endpoint de token sem access_token.');
    Result := TJSONObject(LJson).Get('access_token', '');
    LExpiresIn := TJSONObject(LJson).Get('expires_in', Int64(3600));
  finally
    LJson.Free;
  end;
  if LExpiresIn <= 0 then
    LExpiresIn := 60;
  FExpiresAtMs := FClock() + LExpiresIn * 1000;
  Inc(FFetchCount);
end;

end.
