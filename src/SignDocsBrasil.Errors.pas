unit SignDocsBrasil.Errors;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Excecoes do SDK.

  Toda falha levantada pelo SDK descende de ESignDocsBrasilError:

    ESignDocsBrasilError                 erro devolvido pela API (Status > 0),
                                         com os campos do ProblemDetail (RFC 7807)
      ESignDocsBrasilAuthenticationError falha ao obter o token OAuth2
      ESignDocsBrasilConnectionError     falha de rede (DNS, TLS, conexao, tempo)
      ESignDocsBrasilTimeoutError        WaitForCompletion esgotou o prazo

  As excecoes sao levantadas e liberadas pelo mecanismo normal (try..except);
  nao e preciso liberar nada. }

interface

uses
  SysUtils;

type
  ESignDocsBrasilError = class(Exception)
  private
    FStatus: Integer;
    FProblemType: string;
    FTitle: string;
    FDetail: string;
    FInstance: string;
    FCode: string;
    FRetryable: Boolean;
    FRetryAfterSeconds: Integer;
    FResponseBody: string;
  public
    { Monta a excecao a partir dos campos ja separados. }
    constructor CreateProblem(AStatus: Integer; const AProblemType, ATitle,
      ADetail, AInstance, ACode: string; ARetryable: Boolean;
      ARetryAfterSeconds: Integer; const AResponseBody: string);

    { Monta a excecao a partir de uma resposta HTTP de erro. Aceita o
      ProblemDetail da API (type/title/status/detail/instance/code/retryable),
      o formato OAuth2 (error/error_description), o formato do gateway
      (message) e corpos que nao sao JSON. }
    constructor CreateFromResponse(AStatus: Integer; const AResponseBody: string;
      ARetryAfterSeconds: Integer);

    function IsBadRequest: Boolean;
    function IsUnauthorized: Boolean;
    function IsForbidden: Boolean;
    function IsNotFound: Boolean;
    function IsConflict: Boolean;
    function IsUnprocessable: Boolean;
    function IsRateLimited: Boolean;
    function IsServerError: Boolean;

    { Status HTTP da resposta. 0 quando o erro nao veio da API (rede, tempo). }
    property Status: Integer read FStatus;
    { URI do tipo de erro (campo "type" do ProblemDetail). }
    property ProblemType: string read FProblemType;
    property Title: string read FTitle;
    property Detail: string read FDetail;
    property Instance: string read FInstance;
    { Codigo estavel do caso (ex.: TIMESTAMP_UNAVAILABLE, SIGNER_TURN), quando a
      API informa. Prefira-o a interpretar Detail. }
    property Code: string read FCode;
    { True quando a API afirma que reenviar a mesma requisicao e seguro. }
    property Retryable: Boolean read FRetryable;
    { Valor do cabecalho Retry-After em segundos (0 quando ausente). }
    property RetryAfterSeconds: Integer read FRetryAfterSeconds;
    { Corpo bruto da resposta de erro. }
    property ResponseBody: string read FResponseBody;
  end;

  ESignDocsBrasilAuthenticationError = class(ESignDocsBrasilError);
  ESignDocsBrasilConnectionError = class(ESignDocsBrasilError);
  ESignDocsBrasilTimeoutError = class(ESignDocsBrasilError);

implementation

uses
  fpjson, jsonparser, SignDocsBrasil.Utils;

function ReadJsonString(AObj: TJSONObject; const AName: string): string;
var
  V: TJSONData;
begin
  Result := '';
  V := AObj.Find(AName);
  if (V <> nil) and (V.JSONType = jtString) then
    Result := V.AsString;
end;

function ReadJsonBool(AObj: TJSONObject; const AName: string): Boolean;
var
  V: TJSONData;
begin
  Result := False;
  V := AObj.Find(AName);
  if (V <> nil) and (V.JSONType = jtBoolean) then
    Result := V.AsBoolean;
end;

{ ESignDocsBrasilError }

constructor ESignDocsBrasilError.CreateProblem(AStatus: Integer;
  const AProblemType, ATitle, ADetail, AInstance, ACode: string;
  ARetryable: Boolean; ARetryAfterSeconds: Integer; const AResponseBody: string);
var
  LMsg: string;
begin
  if ADetail <> '' then
    LMsg := ADetail
  else
    LMsg := ATitle;
  if AStatus > 0 then
    LMsg := Format('HTTP %d: %s', [AStatus, LMsg]);
  inherited Create(LMsg);
  FStatus := AStatus;
  FProblemType := AProblemType;
  FTitle := ATitle;
  FDetail := ADetail;
  FInstance := AInstance;
  FCode := ACode;
  FRetryable := ARetryable;
  FRetryAfterSeconds := ARetryAfterSeconds;
  FResponseBody := AResponseBody;
end;

constructor ESignDocsBrasilError.CreateFromResponse(AStatus: Integer;
  const AResponseBody: string; ARetryAfterSeconds: Integer);
var
  LValue: TJSONData;
  LObj: TJSONObject;
  LType, LTitle, LDetail, LInstance, LCode: string;
  LRetryable: Boolean;
begin
  LType := '';
  LTitle := '';
  LDetail := '';
  LInstance := '';
  LCode := '';
  LRetryable := False;

  LValue := nil;
  if Trim(AResponseBody) <> '' then
  begin
    try
      LValue := GetJSON(SignDocsBrasilToUtf8(AResponseBody));
    except
      LValue := nil;
    end;
  end;

  try
    if (LValue <> nil) and (LValue.JSONType = jtObject) then
    begin
      LObj := TJSONObject(LValue);
      LType := ReadJsonString(LObj, 'type');
      LTitle := ReadJsonString(LObj, 'title');
      LDetail := ReadJsonString(LObj, 'detail');
      LInstance := ReadJsonString(LObj, 'instance');
      LCode := ReadJsonString(LObj, 'code');
      LRetryable := ReadJsonBool(LObj, 'retryable');
      // Formato OAuth2 do endpoint de token: error / error_description
      if LTitle = '' then
        LTitle := ReadJsonString(LObj, 'error');
      if LDetail = '' then
        LDetail := ReadJsonString(LObj, 'error_description');
      // Erros do gateway trazem apenas o campo message
      if LDetail = '' then
        LDetail := ReadJsonString(LObj, 'message');
    end
    else
      LDetail := Copy(Trim(AResponseBody), 1, 500);
  finally
    LValue.Free;
  end;

  if LType = '' then
    LType := Format('https://api.signdocs.com.br/errors/%d', [AStatus]);
  if LTitle = '' then
    LTitle := Format('HTTP %d', [AStatus]);

  CreateProblem(AStatus, LType, LTitle, LDetail, LInstance, LCode, LRetryable,
    ARetryAfterSeconds, AResponseBody);
end;

function ESignDocsBrasilError.IsBadRequest: Boolean;
begin
  Result := FStatus = 400;
end;

function ESignDocsBrasilError.IsUnauthorized: Boolean;
begin
  Result := FStatus = 401;
end;

function ESignDocsBrasilError.IsForbidden: Boolean;
begin
  Result := FStatus = 403;
end;

function ESignDocsBrasilError.IsNotFound: Boolean;
begin
  Result := FStatus = 404;
end;

function ESignDocsBrasilError.IsConflict: Boolean;
begin
  Result := FStatus = 409;
end;

function ESignDocsBrasilError.IsUnprocessable: Boolean;
begin
  Result := FStatus = 422;
end;

function ESignDocsBrasilError.IsRateLimited: Boolean;
begin
  Result := FStatus = 429;
end;

function ESignDocsBrasilError.IsServerError: Boolean;
begin
  Result := FStatus >= 500;
end;

end.
