unit SignDocsBrasil.Webhooks;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Cadastro de webhooks (/v1/webhooks).

  Para VERIFICAR a assinatura de uma entrega recebida, use
  TSignDocsBrasilWebhookVerifier (unit SignDocsBrasil.Webhook). }

interface

uses
  SysUtils, fpjson, SignDocsBrasil.Json, SignDocsBrasil.Requester;

type
  TSignDocsBrasilWebhookRegistration = record
    WebhookId: string;
    Url: string;
    { Segredo HMAC das entregas. A API so o devolve AGORA: guarde-o com
      seguranca (como uma senha). }
    Secret: string;
    Events: TArray<string>;
    Status: string;
    CreatedAt: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilWebhookRegistration; static;
  end;

  TSignDocsBrasilWebhook = record
    WebhookId: string;
    Url: string;
    Events: TArray<string>;
    { ACTIVE ou DISABLED }
    Status: string;
    CreatedAt: string;
    UpdatedAt: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilWebhook; static;
  end;

  TSignDocsBrasilWebhookTestResult = record
    WebhookId: string;
    { Status HTTP devolvido pelo seu endpoint. }
    HttpStatus: Integer;
    Success: Boolean;
    Error: string;
    Timestamp: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilWebhookTestResult; static;
  end;

  { Recurso /v1/webhooks. Pertence ao TSignDocsBrasilClient: nao libere. }
  TSignDocsBrasilWebhooks = class
  private
    FRequester: TSignDocsBrasilRequester;
  public
    constructor Create(ARequester: TSignDocsBrasilRequester);

    { Cadastra um endpoint. AEvents: ['SIGNING_SESSION.COMPLETED', ...]. }
    function CreateWebhook(const AUrl: string; const AEvents: array of string): TSignDocsBrasilWebhookRegistration;
    function List: TArray<TSignDocsBrasilWebhook>;
    procedure Delete(const AWebhookId: string);
    { Envia uma entrega de teste ao endpoint cadastrado. }
    function Test(const AWebhookId: string): TSignDocsBrasilWebhookTestResult;
  end;

{ Corpo JSON do cadastro (exposto para os testes). }
function SignDocsBrasilBuildWebhookBody(const AUrl: string; const AEvents: array of string): string;

implementation

uses
  SignDocsBrasil.Utils;

function SignDocsBrasilBuildWebhookBody(const AUrl: string; const AEvents: array of string): string;
var
  LObj: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
begin
  LObj := TJSONObject.Create;
  try
    LObj.Add('url', AUrl);
    LArr := TJSONArray.Create;
    for I := Low(AEvents) to High(AEvents) do
      LArr.Add(AEvents[I]);
    LObj.Add('events', LArr);
    Result := SignDocsBrasilJsonToString(LObj);
  finally
    LObj.Free;
  end;
end;

class function TSignDocsBrasilWebhookRegistration.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilWebhookRegistration;
begin
  Result := Default(TSignDocsBrasilWebhookRegistration);
  if AJson = nil then
    Exit;
  Result.WebhookId := AJson.GetString('webhookId');
  Result.Url := AJson.GetString('url');
  Result.Secret := AJson.GetString('secret');
  Result.Events := AJson.GetStrings('events');
  Result.Status := AJson.GetString('status');
  Result.CreatedAt := AJson.GetString('createdAt');
  Result.Raw := AJson;
end;

class function TSignDocsBrasilWebhook.FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilWebhook;
begin
  Result := Default(TSignDocsBrasilWebhook);
  if AJson = nil then
    Exit;
  Result.WebhookId := AJson.GetString('webhookId');
  Result.Url := AJson.GetString('url');
  Result.Events := AJson.GetStrings('events');
  Result.Status := AJson.GetString('status');
  Result.CreatedAt := AJson.GetString('createdAt');
  Result.UpdatedAt := AJson.GetString('updatedAt');
  Result.Raw := AJson;
end;

class function TSignDocsBrasilWebhookTestResult.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilWebhookTestResult;
var
  LDelivery: ISignDocsBrasilJson;
begin
  Result := Default(TSignDocsBrasilWebhookTestResult);
  if AJson = nil then
    Exit;
  Result.WebhookId := AJson.GetString('webhookId');
  LDelivery := AJson.GetObject('testDelivery');
  if LDelivery <> nil then
  begin
    Result.HttpStatus := Integer(LDelivery.GetInteger('httpStatus'));
    Result.Success := LDelivery.GetBoolean('success');
    Result.Error := LDelivery.GetString('error');
    Result.Timestamp := LDelivery.GetString('timestamp');
  end;
  Result.Raw := AJson;
end;

constructor TSignDocsBrasilWebhooks.Create(ARequester: TSignDocsBrasilRequester);
begin
  inherited Create;
  FRequester := ARequester;
end;

function TSignDocsBrasilWebhooks.CreateWebhook(const AUrl: string;
  const AEvents: array of string): TSignDocsBrasilWebhookRegistration;
begin
  Result := TSignDocsBrasilWebhookRegistration.FromJson(
    FRequester.Execute('POST', '/v1/webhooks', SignDocsBrasilBuildWebhookBody(AUrl, AEvents)));
end;

function TSignDocsBrasilWebhooks.List: TArray<TSignDocsBrasilWebhook>;
var
  LJson: ISignDocsBrasilJson;
  LItems: TArray<ISignDocsBrasilJson>;
  I: Integer;
begin
  Result := nil;
  LJson := FRequester.Execute('GET', '/v1/webhooks');
  if LJson = nil then
    Exit;
  LItems := LJson.GetObjects('webhooks');
  SetLength(Result, Length(LItems));
  for I := 0 to High(LItems) do
    Result[I] := TSignDocsBrasilWebhook.FromJson(LItems[I]);
end;

procedure TSignDocsBrasilWebhooks.Delete(const AWebhookId: string);
begin
  FRequester.Execute('DELETE', '/v1/webhooks/' + SignDocsBrasilUrlEncode(AWebhookId));
end;

function TSignDocsBrasilWebhooks.Test(const AWebhookId: string): TSignDocsBrasilWebhookTestResult;
begin
  Result := TSignDocsBrasilWebhookTestResult.FromJson(
    FRequester.Execute('POST', '/v1/webhooks/' + SignDocsBrasilUrlEncode(AWebhookId) + '/test'));
end;

end.
