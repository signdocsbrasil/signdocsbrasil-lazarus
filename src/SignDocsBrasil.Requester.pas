unit SignDocsBrasil.Requester;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Chamada autenticada a API: token, novas tentativas, erros e JSON.

  Regras de nova tentativa:
  - Repete em falha de rede, 429 (respeitando Retry-After) e 502/503/504, com
    espera exponencial, ate MaxRetries vezes.
  - So repete leituras (GET) e escritas com X-Idempotency-Key: repetir uma
    escrita sem chave pode criar o recurso duas vezes.
  - Um 401 descarta o token em cache e repete UMA vez com um token novo (o 401
    significa que nada foi processado), qualquer que seja o metodo.
  - Todo pedido leva o User-Agent signdocs-brasil-lazarus/<versao> (o WAF da
    API recusa pedidos sem User-Agent). }

interface

uses
  SysUtils, SignDocsBrasil.Http, SignDocsBrasil.Auth, SignDocsBrasil.Json;

type
  TSignDocsBrasilRequester = class
  private
    FBaseUrl: string;
    FTransport: ISignDocsBrasilTransport;
    FAuth: TSignDocsBrasilTokenProvider;
    FMaxRetries: Integer;
    FTimeoutMs: Integer;
    FSleepProc: TSignDocsBrasilSleepProc;
    function BuildRequest(const AMethod, AUrl, ABody, AIdempotencyKey: string;
      AWithAuth: Boolean): TSignDocsBrasilHttpRequest;
  public
    { AAuth nao passa a pertencer ao requester: quem o criou o libera. }
    constructor Create(const ABaseUrl: string; const ATransport: ISignDocsBrasilTransport;
      AAuth: TSignDocsBrasilTokenProvider);
    destructor Destroy; override;

    { Executa a chamada e devolve o JSON da resposta, ou nil quando a resposta
      nao tem corpo (204). APath comeca com '/'. ABody e JSON (vazio = sem corpo).
      Levanta ESignDocsBrasilError (status HTTP de erro) ou
      ESignDocsBrasilConnectionError (rede). }
    function Execute(const AMethod, APath: string; const ABody: string = '';
      const AIdempotencyKey: string = ''; ANoAuth: Boolean = False): ISignDocsBrasilJson;

    { Baixa uma URL pre-assinada SEM o cabecalho Authorization (a URL ja carrega
      a autorizacao, e o armazenamento recusa um segundo mecanismo). }
    function Download(const AUrl: string): TBytes;

    property BaseUrl: string read FBaseUrl;
    property MaxRetries: Integer read FMaxRetries write FMaxRetries;
    property TimeoutMs: Integer read FTimeoutMs write FTimeoutMs;
    property SleepProc: TSignDocsBrasilSleepProc read FSleepProc write FSleepProc;
  end;

implementation

uses
  SignDocsBrasil.Errors, SignDocsBrasil.Utils, SignDocsBrasil.Version;

constructor TSignDocsBrasilRequester.Create(const ABaseUrl: string;
  const ATransport: ISignDocsBrasilTransport; AAuth: TSignDocsBrasilTokenProvider);
var
  LBase: string;
begin
  inherited Create;
  LBase := ABaseUrl;
  while (LBase <> '') and (LBase[Length(LBase)] = '/') do
    Delete(LBase, Length(LBase), 1);
  FBaseUrl := LBase;
  FTransport := ATransport;
  FAuth := AAuth;
  FMaxRetries := 3;
  FTimeoutMs := 60000;
  FSleepProc := SignDocsBrasilDefaultSleep;
end;

destructor TSignDocsBrasilRequester.Destroy;
begin
  FTransport := nil;
  inherited Destroy;
end;

function TSignDocsBrasilRequester.BuildRequest(const AMethod, AUrl, ABody,
  AIdempotencyKey: string; AWithAuth: Boolean): TSignDocsBrasilHttpRequest;
begin
  Result := Default(TSignDocsBrasilHttpRequest);
  Result.Method := AMethod;
  Result.Url := AUrl;
  Result.TimeoutMs := FTimeoutMs;
  Result.AddHeader('User-Agent', SIGNDOCSBRASIL_USER_AGENT);
  Result.AddHeader('Accept', 'application/json');
  if AWithAuth then
    Result.AddHeader('Authorization', 'Bearer ' + FAuth.GetAccessToken);
  if AIdempotencyKey <> '' then
    Result.AddHeader('X-Idempotency-Key', AIdempotencyKey);
  if ABody <> '' then
  begin
    Result.AddHeader('Content-Type', 'application/json; charset=utf-8');
    Result.Body := SignDocsBrasilUtf8Bytes(ABody);
  end;
end;

function TSignDocsBrasilRequester.Execute(const AMethod, APath, ABody,
  AIdempotencyKey: string; ANoAuth: Boolean): ISignDocsBrasilJson;
var
  LUrl: string;
  LCanRetry, LRefreshed, LGotResponse: Boolean;
  LAttempt, LRetryAfter: Integer;
  LReq: TSignDocsBrasilHttpRequest;
  LResp: TSignDocsBrasilHttpResponse;
  LText: UTF8String;
begin
  Result := nil;
  LUrl := FBaseUrl + APath;
  LCanRetry := SameText(AMethod, 'GET') or (AIdempotencyKey <> '');
  LRefreshed := False;
  LAttempt := 0;

  while True do
  begin
    // Montada de novo a cada tentativa para pegar o token atual.
    LReq := BuildRequest(AMethod, LUrl, ABody, AIdempotencyKey, not ANoAuth);

    LGotResponse := False;
    try
      LResp := FTransport.Send(LReq);
      LGotResponse := True;
    except
      on E: ESignDocsBrasilConnectionError do
        if (not LCanRetry) or (LAttempt >= FMaxRetries) then
          raise;
    end;

    if not LGotResponse then
    begin
      FSleepProc(TSignDocsBrasilRetry.DelayMs(LAttempt, 0));
      Inc(LAttempt);
      Continue;
    end;

    if LResp.IsSuccess then
      Break;

    if (LResp.StatusCode = 401) and (not ANoAuth) and (not LRefreshed) then
    begin
      LRefreshed := True;
      FAuth.Invalidate;
      Continue;
    end;

    LRetryAfter := TSignDocsBrasilRetry.ParseRetryAfter(LResp.RetryAfter);
    // 429 sempre pode ser repetido: a API recusa antes de gravar qualquer coisa.
    // 502/503/504 so com GET ou chave de idempotencia.
    if (LCanRetry or (LResp.StatusCode = 429)) and
      TSignDocsBrasilRetry.IsRetryableStatus(LResp.StatusCode) and
      (LAttempt < FMaxRetries) then
    begin
      FSleepProc(TSignDocsBrasilRetry.DelayMs(LAttempt, LRetryAfter));
      Inc(LAttempt);
      Continue;
    end;

    raise ESignDocsBrasilError.CreateFromResponse(LResp.StatusCode,
      LResp.BodyAsString, LRetryAfter);
  end;

  // Direto dos bytes UTF-8: o JSON nao passa pela code page do programa.
  LText := LResp.BodyAsUtf8;
  if (LResp.StatusCode = 204) or (Trim(LText) = '') then
    Result := nil
  else
    Result := SignDocsBrasilParseJson(LText);
end;

function TSignDocsBrasilRequester.Download(const AUrl: string): TBytes;
var
  LReq: TSignDocsBrasilHttpRequest;
  LResp: TSignDocsBrasilHttpResponse;
  LAttempt, LRetryAfter: Integer;
  LGotResponse: Boolean;
begin
  Result := nil;
  if Trim(AUrl) = '' then
    raise ESignDocsBrasilError.Create('URL de download vazia.');

  // Sem Authorization, de proposito.
  LReq := Default(TSignDocsBrasilHttpRequest);
  LReq.Method := 'GET';
  LReq.Url := AUrl;
  LReq.TimeoutMs := FTimeoutMs;
  LReq.AddHeader('User-Agent', SIGNDOCSBRASIL_USER_AGENT);

  LAttempt := 0;
  while True do
  begin
    LGotResponse := False;
    try
      LResp := FTransport.Send(LReq);
      LGotResponse := True;
    except
      on E: ESignDocsBrasilConnectionError do
        if LAttempt >= FMaxRetries then
          raise;
    end;

    if not LGotResponse then
    begin
      FSleepProc(TSignDocsBrasilRetry.DelayMs(LAttempt, 0));
      Inc(LAttempt);
      Continue;
    end;

    if LResp.IsSuccess then
      Break;

    LRetryAfter := TSignDocsBrasilRetry.ParseRetryAfter(LResp.RetryAfter);
    if (TSignDocsBrasilRetry.IsRetryableStatus(LResp.StatusCode) or (LResp.StatusCode = 500)) and
      (LAttempt < FMaxRetries) then
    begin
      FSleepProc(TSignDocsBrasilRetry.DelayMs(LAttempt, LRetryAfter));
      Inc(LAttempt);
      Continue;
    end;

    // 403 aqui quase sempre e URL expirada: peca URLs novas e baixe logo.
    raise ESignDocsBrasilError.CreateFromResponse(LResp.StatusCode,
      LResp.BodyAsString, LRetryAfter);
  end;

  Result := LResp.Body;
end;

end.
