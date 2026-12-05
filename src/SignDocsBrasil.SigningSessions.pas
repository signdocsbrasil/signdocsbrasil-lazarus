unit SignDocsBrasil.SigningSessions;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Sessoes de assinatura (Assinatura Expressa): um signatario, um documento.

  ATENCAO: Url e ClientSecret devolvidos por CreateSession sao, juntos, a
  credencial de assinatura do signatario. Nao grave em log, nao exiba e nao
  envie a ninguem alem do proprio signatario. Com Owner preenchido, a SignDocs
  manda o convite por e-mail e voce nem precisa tocar nesses valores. }

interface

uses
  SysUtils, fpjson, SignDocsBrasil.Types, SignDocsBrasil.Json, SignDocsBrasil.Requester;

type
  { Pedido de criacao de sessao. E uma classe: crie com Create e libere com
    Free (try..finally). Os campos record (Signer, Owner, Document) podem ser
    preenchidos diretamente: Req.Signer.Name := '...'. }
  TSignDocsBrasilSigningSessionRequest = class
  public
    { Padrao: DOCUMENT_SIGNATURE. }
    Purpose: string;
    { CLICK_ONLY, CLICK_PLUS_OTP, DIGITAL_CERTIFICATE... (constantes em
      SignDocsBrasil.Types). Obrigatorio. }
    PolicyProfile: string;
    Signer: TSignDocsBrasilSigner;
    { Opcional. Preenchido, a API envia o convite por e-mail ao signatario. }
    Owner: TSignDocsBrasilOwner;
    Document: TSignDocsBrasilDocument;
    { Padrao: pt-BR. }
    Locale: string;
    ReturnUrl: string;
    CancelUrl: string;
    { 5 a 1440. 0 = padrao da API (60 minutos). }
    ExpiresInMinutes: Integer;
    { Canais do convite: 'email', 'whatsapp'. Vazio = padrao da API. }
    DeliverVia: TArray<string>;
    Metadata: TSignDocsBrasilMetadata;
    constructor Create;
    procedure AddMetadata(const AKey, AValue: string);
    { Novo TJSONObject; quem chama libera. }
    function ToJson: TJSONObject;
    function ToJsonString: string;
  end;

  TSignDocsBrasilSigningSession = record
    SessionId: string;
    TransactionId: string;
    Status: string;
    { Credencial do signatario junto com ClientSecret: nunca registre em log. }
    Url: string;
    ClientSecret: string;
    ExpiresAt: string;
    CreatedAt: string;
    { True quando a SignDocs enviou o convite por e-mail (exige Owner). }
    InviteSent: Boolean;
    WhatsappInviteSent: Boolean;
    Raw: ISignDocsBrasilJson;
    { Link completo para o signatario: Url?cs=ClientSecret. Mesmo cuidado. }
    function SigningLink: string;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilSigningSession; static;
  end;

  TSignDocsBrasilSessionStatus = record
    SessionId: string;
    TransactionId: string;
    { ACTIVE, COMPLETED, CANCELLED, EXPIRED, FAILED }
    Status: string;
    CompletedAt: string;
    EvidenceId: string;
    Raw: ISignDocsBrasilJson;
    function IsActive: Boolean;
    function IsCompleted: Boolean;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilSessionStatus; static;
  end;

  TSignDocsBrasilSessionSummary = record
    SessionId: string;
    TransactionId: string;
    Status: string;
    CreatedAt: string;
    ExpiresAt: string;
    Locale: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilSessionSummary; static;
  end;

  TSignDocsBrasilSessionList = record
    Sessions: TArray<TSignDocsBrasilSessionSummary>;
    { Vazio quando nao ha mais paginas. }
    NextCursor: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilSessionList; static;
  end;

  TSignDocsBrasilCancelSessionResult = record
    SessionId: string;
    TransactionId: string;
    Status: string;
    CancelledAt: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilCancelSessionResult; static;
  end;

  TSignDocsBrasilResendInviteResult = record
    SessionId: string;
    TransactionId: string;
    { E-mail para o qual o convite foi reenviado (vazio se nao foi por e-mail). }
    SentTo: string;
    ResentAt: string;
    WhatsappInviteSent: Boolean;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilResendInviteResult; static;
  end;

  { Recurso /v1/signing-sessions. Pertence ao TSignDocsBrasilClient: nao libere. }
  TSignDocsBrasilSigningSessions = class
  private
    FRequester: TSignDocsBrasilRequester;
  public
    constructor Create(ARequester: TSignDocsBrasilRequester);

    { Cria a sessao. Sem AIdempotencyKey, o SDK gera uma (UUID). Para poder
      repetir com seguranca depois de uma queda (sem criar outra sessao nem
      enviar outro convite), gere a chave voce mesmo, guarde-a junto do seu
      registro e reenvie a mesma chave com o mesmo pedido em ate 24 h. }
    function CreateSession(ARequest: TSignDocsBrasilSigningSessionRequest;
      const AIdempotencyKey: string = ''): TSignDocsBrasilSigningSession;

    { Consulta leve de status (polling). }
    function GetStatus(const ASessionId: string): TSignDocsBrasilSessionStatus;

    { Lista sessoes por status (ACTIVE, COMPLETED...). ALimit 1..100. }
    function List(const AStatus: string = SIGNDOCSBRASIL_SESSION_ACTIVE;
      ALimit: Integer = 20; const ACursor: string = ''): TSignDocsBrasilSessionList;

    { Cancela uma sessao ACTIVE (cancela tambem a transacao). }
    function Cancel(const ASessionId: string): TSignDocsBrasilCancelSessionResult;

    { Reenvia o convite de uma sessao ACTIVE (limite: 1 por minuto por sessao).
      ADeliverVia: vazio = canais originais; ou 'email', 'whatsapp',
      'email,whatsapp'. Sem AIdempotencyKey o SDK gera uma, por chamada. }
    function ResendInvite(const ASessionId: string; const ADeliverVia: string = '';
      const AIdempotencyKey: string = ''): TSignDocsBrasilResendInviteResult;

    { Consulta o status a cada APollIntervalMs ate a sessao sair de ACTIVE.
      Levanta ESignDocsBrasilTimeoutError se ATimeoutMs passar antes.
      Bloqueia a thread: em aplicacoes LCL, chame fora da thread principal
      ou prefira webhooks. }
    function WaitForCompletion(const ASessionId: string; APollIntervalMs: Integer = 5000;
      ATimeoutMs: Integer = 600000): TSignDocsBrasilSessionStatus;
  end;

{ Link do signatario: AUrl?cs=AClientSecret (ou &cs= se AUrl ja tem query). }
function SignDocsBrasilBuildSigningLink(const AUrl, AClientSecret: string): string;

implementation

uses
  SignDocsBrasil.Errors, SignDocsBrasil.Utils;

function SignDocsBrasilBuildSigningLink(const AUrl, AClientSecret: string): string;
var
  LSep: string;
begin
  if (AUrl = '') or (AClientSecret = '') then
    Exit('');
  if Pos('?', AUrl) > 0 then
    LSep := '&'
  else
    LSep := '?';
  Result := AUrl + LSep + 'cs=' + SignDocsBrasilUrlEncode(AClientSecret);
end;

{ TSignDocsBrasilSigningSessionRequest }

constructor TSignDocsBrasilSigningSessionRequest.Create;
begin
  inherited Create;
  Purpose := SIGNDOCSBRASIL_PURPOSE_DOCUMENT_SIGNATURE;
  Locale := 'pt-BR';
end;

procedure TSignDocsBrasilSigningSessionRequest.AddMetadata(const AKey, AValue: string);
begin
  SignDocsBrasilAddMetadata(Metadata, AKey, AValue);
end;

function TSignDocsBrasilSigningSessionRequest.ToJson: TJSONObject;
var
  LPolicy: TJSONObject;
  LMeta: TJSONObject;
begin
  Result := TJSONObject.Create;
  try
    SignDocsBrasilAddString(Result, 'purpose', Purpose);
    LPolicy := TJSONObject.Create;
    LPolicy.Add('profile', PolicyProfile);
    Result.Add('policy', LPolicy);
    Result.Add('signer', Signer.ToJson);
    if not Owner.IsEmpty then
      Result.Add('owner', Owner.ToJson);
    if not Document.IsEmpty then
      Result.Add('document', Document.ToJson);
    SignDocsBrasilAddString(Result, 'locale', Locale);
    SignDocsBrasilAddString(Result, 'returnUrl', ReturnUrl);
    SignDocsBrasilAddString(Result, 'cancelUrl', CancelUrl);
    SignDocsBrasilAddInteger(Result, 'expiresInMinutes', ExpiresInMinutes);
    SignDocsBrasilAddStringArray(Result, 'deliverVia', DeliverVia);
    LMeta := SignDocsBrasilMetadataToJson(Metadata);
    if LMeta <> nil then
      Result.Add('metadata', LMeta);
  except
    Result.Free;
    raise;
  end;
end;

function TSignDocsBrasilSigningSessionRequest.ToJsonString: string;
var
  LObj: TJSONObject;
begin
  LObj := ToJson;
  try
    Result := SignDocsBrasilJsonToString(LObj);
  finally
    LObj.Free;
  end;
end;

{ TSignDocsBrasilSigningSession }

function TSignDocsBrasilSigningSession.SigningLink: string;
begin
  Result := SignDocsBrasilBuildSigningLink(Url, ClientSecret);
end;

class function TSignDocsBrasilSigningSession.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilSigningSession;
begin
  Result := Default(TSignDocsBrasilSigningSession);
  if AJson = nil then
    Exit;
  Result.SessionId := AJson.GetString('sessionId');
  Result.TransactionId := AJson.GetString('transactionId');
  Result.Status := AJson.GetString('status');
  Result.Url := AJson.GetString('url');
  Result.ClientSecret := AJson.GetString('clientSecret');
  Result.ExpiresAt := AJson.GetString('expiresAt');
  Result.CreatedAt := AJson.GetString('createdAt');
  Result.InviteSent := AJson.GetBoolean('inviteSent');
  Result.WhatsappInviteSent := AJson.GetBoolean('whatsappInviteSent');
  Result.Raw := AJson;
end;

{ TSignDocsBrasilSessionStatus }

function TSignDocsBrasilSessionStatus.IsActive: Boolean;
begin
  Result := Status = SIGNDOCSBRASIL_SESSION_ACTIVE;
end;

function TSignDocsBrasilSessionStatus.IsCompleted: Boolean;
begin
  Result := Status = SIGNDOCSBRASIL_SESSION_COMPLETED;
end;

class function TSignDocsBrasilSessionStatus.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilSessionStatus;
begin
  Result := Default(TSignDocsBrasilSessionStatus);
  if AJson = nil then
    Exit;
  Result.SessionId := AJson.GetString('sessionId');
  Result.TransactionId := AJson.GetString('transactionId');
  Result.Status := AJson.GetString('status');
  Result.CompletedAt := AJson.GetString('completedAt');
  Result.EvidenceId := AJson.GetString('evidenceId');
  Result.Raw := AJson;
end;

{ TSignDocsBrasilSessionSummary }

class function TSignDocsBrasilSessionSummary.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilSessionSummary;
begin
  Result := Default(TSignDocsBrasilSessionSummary);
  if AJson = nil then
    Exit;
  Result.SessionId := AJson.GetString('sessionId');
  Result.TransactionId := AJson.GetString('transactionId');
  Result.Status := AJson.GetString('status');
  Result.CreatedAt := AJson.GetString('createdAt');
  Result.ExpiresAt := AJson.GetString('expiresAt');
  Result.Locale := AJson.GetString('locale');
  Result.Raw := AJson;
end;

{ TSignDocsBrasilSessionList }

class function TSignDocsBrasilSessionList.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilSessionList;
var
  LItems: TArray<ISignDocsBrasilJson>;
  I: Integer;
begin
  Result := Default(TSignDocsBrasilSessionList);
  if AJson = nil then
    Exit;
  LItems := AJson.GetObjects('sessions');
  SetLength(Result.Sessions, Length(LItems));
  for I := 0 to High(LItems) do
    Result.Sessions[I] := TSignDocsBrasilSessionSummary.FromJson(LItems[I]);
  Result.NextCursor := AJson.GetString('nextCursor');
  Result.Raw := AJson;
end;

{ TSignDocsBrasilCancelSessionResult }

class function TSignDocsBrasilCancelSessionResult.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilCancelSessionResult;
begin
  Result := Default(TSignDocsBrasilCancelSessionResult);
  if AJson = nil then
    Exit;
  Result.SessionId := AJson.GetString('sessionId');
  Result.TransactionId := AJson.GetString('transactionId');
  Result.Status := AJson.GetString('status');
  Result.CancelledAt := AJson.GetString('cancelledAt');
  Result.Raw := AJson;
end;

{ TSignDocsBrasilResendInviteResult }

class function TSignDocsBrasilResendInviteResult.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilResendInviteResult;
begin
  Result := Default(TSignDocsBrasilResendInviteResult);
  if AJson = nil then
    Exit;
  Result.SessionId := AJson.GetString('sessionId');
  Result.TransactionId := AJson.GetString('transactionId');
  Result.SentTo := AJson.GetString('to');
  Result.ResentAt := AJson.GetString('resentAt');
  Result.WhatsappInviteSent := AJson.GetBoolean('whatsappInviteSent');
  Result.Raw := AJson;
end;

{ TSignDocsBrasilSigningSessions }

constructor TSignDocsBrasilSigningSessions.Create(ARequester: TSignDocsBrasilRequester);
begin
  inherited Create;
  FRequester := ARequester;
end;

function TSignDocsBrasilSigningSessions.CreateSession(
  ARequest: TSignDocsBrasilSigningSessionRequest;
  const AIdempotencyKey: string): TSignDocsBrasilSigningSession;
var
  LKey: string;
begin
  if ARequest = nil then
    raise ESignDocsBrasilError.Create('Pedido de sessao nao informado.');
  LKey := AIdempotencyKey;
  if LKey = '' then
    LKey := SignDocsBrasilNewIdempotencyKey;
  Result := TSignDocsBrasilSigningSession.FromJson(
    FRequester.Execute('POST', '/v1/signing-sessions', ARequest.ToJsonString, LKey));
end;

function TSignDocsBrasilSigningSessions.GetStatus(
  const ASessionId: string): TSignDocsBrasilSessionStatus;
begin
  Result := TSignDocsBrasilSessionStatus.FromJson(
    FRequester.Execute('GET', '/v1/signing-sessions/' +
      SignDocsBrasilUrlEncode(ASessionId) + '/status'));
end;

function TSignDocsBrasilSigningSessions.List(const AStatus: string;
  ALimit: Integer; const ACursor: string): TSignDocsBrasilSessionList;
var
  LPath: string;
begin
  LPath := '/v1/signing-sessions?status=' + SignDocsBrasilUrlEncode(AStatus);
  if ALimit > 0 then
    LPath := LPath + '&limit=' + IntToStr(ALimit);
  if ACursor <> '' then
    LPath := LPath + '&cursor=' + SignDocsBrasilUrlEncode(ACursor);
  Result := TSignDocsBrasilSessionList.FromJson(FRequester.Execute('GET', LPath));
end;

function TSignDocsBrasilSigningSessions.Cancel(
  const ASessionId: string): TSignDocsBrasilCancelSessionResult;
begin
  Result := TSignDocsBrasilCancelSessionResult.FromJson(
    FRequester.Execute('POST', '/v1/signing-sessions/' +
      SignDocsBrasilUrlEncode(ASessionId) + '/cancel'));
end;

function TSignDocsBrasilSigningSessions.ResendInvite(const ASessionId,
  ADeliverVia, AIdempotencyKey: string): TSignDocsBrasilResendInviteResult;
var
  LKey, LBody, LPart, LRest: string;
  LChannels: TArray<string>;
  LObj: TJSONObject;
  P: Integer;
begin
  LKey := AIdempotencyKey;
  if LKey = '' then
    LKey := SignDocsBrasilNewIdempotencyKey;
  LBody := '';
  LChannels := nil;
  LRest := ADeliverVia;
  while LRest <> '' do
  begin
    P := Pos(',', LRest);
    if P = 0 then
    begin
      LPart := LRest;
      LRest := '';
    end
    else
    begin
      LPart := Copy(LRest, 1, P - 1);
      LRest := Copy(LRest, P + 1, MaxInt);
    end;
    LPart := Trim(LPart);
    if LPart <> '' then
    begin
      SetLength(LChannels, Length(LChannels) + 1);
      LChannels[High(LChannels)] := LowerCase(LPart);
    end;
  end;
  if Length(LChannels) > 0 then
  begin
    LObj := TJSONObject.Create;
    try
      SignDocsBrasilAddStringArray(LObj, 'deliverVia', LChannels);
      LBody := SignDocsBrasilJsonToString(LObj);
    finally
      LObj.Free;
    end;
  end;
  Result := TSignDocsBrasilResendInviteResult.FromJson(
    FRequester.Execute('POST', '/v1/signing-sessions/' +
      SignDocsBrasilUrlEncode(ASessionId) + '/resend-invite', LBody, LKey));
end;

function TSignDocsBrasilSigningSessions.WaitForCompletion(const ASessionId: string;
  APollIntervalMs, ATimeoutMs: Integer): TSignDocsBrasilSessionStatus;
var
  LStart: QWord;
  LWaited, LElapsed: Int64;
begin
  if APollIntervalMs <= 0 then
    APollIntervalMs := 5000;
  LStart := GetTickCount64;
  LWaited := 0;
  while True do
  begin
    Result := GetStatus(ASessionId);
    if not Result.IsActive then
      Exit;
    // Conta o maior entre o tempo de relogio e a soma das esperas (assim a
    // SleepProc falsa dos testes tambem respeita o prazo).
    LElapsed := Int64(GetTickCount64 - LStart);
    if LWaited > LElapsed then
      LElapsed := LWaited;
    if LElapsed + APollIntervalMs > ATimeoutMs then
      raise ESignDocsBrasilTimeoutError.CreateFmt(
        'A sessao %s nao foi concluida em %d ms.', [ASessionId, ATimeoutMs]);
    FRequester.SleepProc(APollIntervalMs);
    Inc(LWaited, APollIntervalMs);
  end;
end;

end.
