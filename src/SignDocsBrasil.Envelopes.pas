unit SignDocsBrasil.Envelopes;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Envelopes: um documento, varios signatarios (paralelo ou sequencial).

  Fluxo: CreateEnvelope (documento + TotalSigners) -> AddSession uma vez por
  signatario (SignerIndex 1, 2, ...) -> acompanhar com Get ou webhooks ->
  CombinedStamp para o PDF com todas as assinaturas.

  ATENCAO: Url e ClientSecret de cada AddSession sao a credencial daquele
  signatario. Nao grave em log nem mostre a mais ninguem. }

interface

uses
  SysUtils, fpjson, SignDocsBrasil.Types, SignDocsBrasil.Json, SignDocsBrasil.Requester;

type
  { Pedido de criacao de envelope. Classe: Create / Free. }
  TSignDocsBrasilEnvelopeRequest = class
  public
    { PARALLEL (padrao) ou SEQUENTIAL. }
    SigningMode: string;
    { Quantos signatarios serao adicionados. Obrigatorio. }
    TotalSigners: Integer;
    Document: TSignDocsBrasilDocument;
    { Opcional. Preenchido, cada signatario recebe o convite por e-mail. }
    Owner: TSignDocsBrasilOwner;
    Locale: string;
    ReturnUrl: string;
    CancelUrl: string;
    { 5 a 10080. 0 = padrao da API. }
    ExpiresInMinutes: Integer;
    { True: um signatario nao ve os dados dos outros no verificador. }
    SignerConfidentiality: Boolean;
    Metadata: TSignDocsBrasilMetadata;
    constructor Create;
    procedure AddMetadata(const AKey, AValue: string);
    { Novo TJSONObject; quem chama libera. }
    function ToJson: TJSONObject;
    function ToJsonString: string;
  end;

  { Pedido de inclusao de um signatario no envelope. Classe: Create / Free. }
  TSignDocsBrasilEnvelopeSessionRequest = class
  public
    Signer: TSignDocsBrasilSigner;
    { CLICK_ONLY, CLICK_PLUS_OTP, DIGITAL_CERTIFICATE... Obrigatorio. }
    PolicyProfile: string;
    { Padrao: DOCUMENT_SIGNATURE. }
    Purpose: string;
    { 1, 2, 3... Define a ordem no modo SEQUENTIAL. Obrigatorio. }
    SignerIndex: Integer;
    ReturnUrl: string;
    CancelUrl: string;
    DeliverVia: TArray<string>;
    Metadata: TSignDocsBrasilMetadata;
    constructor Create;
    procedure AddMetadata(const AKey, AValue: string);
    function ToJson: TJSONObject;
    function ToJsonString: string;
  end;

  TSignDocsBrasilEnvelope = record
    EnvelopeId: string;
    Status: string;
    SigningMode: string;
    TotalSigners: Integer;
    DocumentHash: string;
    SignerConfidentiality: Boolean;
    CreatedAt: string;
    ExpiresAt: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilEnvelope; static;
  end;

  TSignDocsBrasilEnvelopeSession = record
    SessionId: string;
    TransactionId: string;
    SignerIndex: Integer;
    Status: string;
    { Credencial do signatario junto com ClientSecret: nunca registre em log. }
    Url: string;
    ClientSecret: string;
    ExpiresAt: string;
    InviteSent: Boolean;
    WhatsappInviteSent: Boolean;
    Raw: ISignDocsBrasilJson;
    function SigningLink: string;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilEnvelopeSession; static;
  end;

  TSignDocsBrasilEnvelopeSessionSummary = record
    SessionId: string;
    TransactionId: string;
    SignerIndex: Integer;
    SignerName: string;
    Status: string;
    CompletedAt: string;
    EvidenceId: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilEnvelopeSessionSummary; static;
  end;

  TSignDocsBrasilEnvelopeDetail = record
    EnvelopeId: string;
    { CREATED, ACTIVE, COMPLETED, CANCELLED, EXPIRED }
    Status: string;
    SigningMode: string;
    TotalSigners: Integer;
    AddedSessions: Integer;
    CompletedSessions: Integer;
    DocumentHash: string;
    Sessions: TArray<TSignDocsBrasilEnvelopeSessionSummary>;
    CombinedSignedPdfUrl: string;
    CreatedAt: string;
    UpdatedAt: string;
    ExpiresAt: string;
    Raw: ISignDocsBrasilJson;
    function IsCompleted: Boolean;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilEnvelopeDetail; static;
  end;

  TSignDocsBrasilCancelEnvelopeResult = record
    EnvelopeId: string;
    Status: string;
    CancelledCount: Integer;
    PreservedSignedCount: Integer;
    AlreadyCancelled: Boolean;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilCancelEnvelopeResult; static;
  end;

  TSignDocsBrasilCombinedStamp = record
    EnvelopeId: string;
    { URL pre-assinada do PDF com todas as assinaturas. Expira em ExpiresIn s. }
    DownloadUrl: string;
    ExpiresIn: Integer;
    SignerCount: Integer;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilCombinedStamp; static;
  end;

  { Recurso /v1/envelopes. Pertence ao TSignDocsBrasilClient: nao libere. }
  TSignDocsBrasilEnvelopes = class
  private
    FRequester: TSignDocsBrasilRequester;
  public
    constructor Create(ARequester: TSignDocsBrasilRequester);

    { Cria o envelope. Sem AIdempotencyKey, o SDK gera uma. }
    function CreateEnvelope(ARequest: TSignDocsBrasilEnvelopeRequest;
      const AIdempotencyKey: string = ''): TSignDocsBrasilEnvelope;

    { Adiciona um signatario. Se informar AIdempotencyKey, use uma chave
      DIFERENTE por signatario: a API guarda a resposta por chave + caminho, e
      todos os signatarios do envelope compartilham o caminho; repetir a chave
      devolveria a sessao (e o clientSecret) do primeiro signatario. Sem chave,
      o SDK gera uma nova a cada chamada. }
    function AddSession(const AEnvelopeId: string; ARequest: TSignDocsBrasilEnvelopeSessionRequest;
      const AIdempotencyKey: string = ''): TSignDocsBrasilEnvelopeSession;

    function Get(const AEnvelopeId: string): TSignDocsBrasilEnvelopeDetail;

    { Cancela o envelope inteiro; assinaturas ja feitas sao preservadas. }
    function Cancel(const AEnvelopeId: string; const AReason: string = ''): TSignDocsBrasilCancelEnvelopeResult;

    { Gera (ou recupera) o PDF com o carimbo combinado. Envelope COMPLETED. }
    function CombinedStamp(const AEnvelopeId: string): TSignDocsBrasilCombinedStamp;
  end;

implementation

uses
  SignDocsBrasil.Errors, SignDocsBrasil.Utils, SignDocsBrasil.SigningSessions;

{ TSignDocsBrasilEnvelopeRequest }

constructor TSignDocsBrasilEnvelopeRequest.Create;
begin
  inherited Create;
  SigningMode := SIGNDOCSBRASIL_ENVELOPE_PARALLEL;
  Locale := 'pt-BR';
end;

procedure TSignDocsBrasilEnvelopeRequest.AddMetadata(const AKey, AValue: string);
begin
  SignDocsBrasilAddMetadata(Metadata, AKey, AValue);
end;

function TSignDocsBrasilEnvelopeRequest.ToJson: TJSONObject;
var
  LMeta: TJSONObject;
begin
  Result := TJSONObject.Create;
  try
    Result.Add('signingMode', SigningMode);
    Result.Add('totalSigners', TotalSigners);
    Result.Add('document', Document.ToJson);
    if not Owner.IsEmpty then
      Result.Add('owner', Owner.ToJson);
    SignDocsBrasilAddString(Result, 'locale', Locale);
    SignDocsBrasilAddString(Result, 'returnUrl', ReturnUrl);
    SignDocsBrasilAddString(Result, 'cancelUrl', CancelUrl);
    SignDocsBrasilAddInteger(Result, 'expiresInMinutes', ExpiresInMinutes);
    if SignerConfidentiality then
      Result.Add('signerConfidentiality', True);
    LMeta := SignDocsBrasilMetadataToJson(Metadata);
    if LMeta <> nil then
      Result.Add('metadata', LMeta);
  except
    Result.Free;
    raise;
  end;
end;

function TSignDocsBrasilEnvelopeRequest.ToJsonString: string;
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

{ TSignDocsBrasilEnvelopeSessionRequest }

constructor TSignDocsBrasilEnvelopeSessionRequest.Create;
begin
  inherited Create;
  Purpose := SIGNDOCSBRASIL_PURPOSE_DOCUMENT_SIGNATURE;
end;

procedure TSignDocsBrasilEnvelopeSessionRequest.AddMetadata(const AKey, AValue: string);
begin
  SignDocsBrasilAddMetadata(Metadata, AKey, AValue);
end;

function TSignDocsBrasilEnvelopeSessionRequest.ToJson: TJSONObject;
var
  LPolicy, LMeta: TJSONObject;
begin
  Result := TJSONObject.Create;
  try
    Result.Add('signer', Signer.ToJson);
    LPolicy := TJSONObject.Create;
    LPolicy.Add('profile', PolicyProfile);
    Result.Add('policy', LPolicy);
    SignDocsBrasilAddString(Result, 'purpose', Purpose);
    Result.Add('signerIndex', SignerIndex);
    SignDocsBrasilAddString(Result, 'returnUrl', ReturnUrl);
    SignDocsBrasilAddString(Result, 'cancelUrl', CancelUrl);
    SignDocsBrasilAddStringArray(Result, 'deliverVia', DeliverVia);
    LMeta := SignDocsBrasilMetadataToJson(Metadata);
    if LMeta <> nil then
      Result.Add('metadata', LMeta);
  except
    Result.Free;
    raise;
  end;
end;

function TSignDocsBrasilEnvelopeSessionRequest.ToJsonString: string;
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

{ Records }

class function TSignDocsBrasilEnvelope.FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilEnvelope;
begin
  Result := Default(TSignDocsBrasilEnvelope);
  if AJson = nil then
    Exit;
  Result.EnvelopeId := AJson.GetString('envelopeId');
  Result.Status := AJson.GetString('status');
  Result.SigningMode := AJson.GetString('signingMode');
  Result.TotalSigners := Integer(AJson.GetInteger('totalSigners'));
  Result.DocumentHash := AJson.GetString('documentHash');
  Result.SignerConfidentiality := AJson.GetBoolean('signerConfidentiality');
  Result.CreatedAt := AJson.GetString('createdAt');
  Result.ExpiresAt := AJson.GetString('expiresAt');
  Result.Raw := AJson;
end;

function TSignDocsBrasilEnvelopeSession.SigningLink: string;
begin
  Result := SignDocsBrasilBuildSigningLink(Url, ClientSecret);
end;

class function TSignDocsBrasilEnvelopeSession.FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilEnvelopeSession;
begin
  Result := Default(TSignDocsBrasilEnvelopeSession);
  if AJson = nil then
    Exit;
  Result.SessionId := AJson.GetString('sessionId');
  Result.TransactionId := AJson.GetString('transactionId');
  Result.SignerIndex := Integer(AJson.GetInteger('signerIndex'));
  Result.Status := AJson.GetString('status');
  Result.Url := AJson.GetString('url');
  Result.ClientSecret := AJson.GetString('clientSecret');
  Result.ExpiresAt := AJson.GetString('expiresAt');
  Result.InviteSent := AJson.GetBoolean('inviteSent');
  Result.WhatsappInviteSent := AJson.GetBoolean('whatsappInviteSent');
  Result.Raw := AJson;
end;

class function TSignDocsBrasilEnvelopeSessionSummary.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilEnvelopeSessionSummary;
begin
  Result := Default(TSignDocsBrasilEnvelopeSessionSummary);
  if AJson = nil then
    Exit;
  Result.SessionId := AJson.GetString('sessionId');
  Result.TransactionId := AJson.GetString('transactionId');
  Result.SignerIndex := Integer(AJson.GetInteger('signerIndex'));
  Result.SignerName := AJson.GetString('signerName');
  Result.Status := AJson.GetString('status');
  Result.CompletedAt := AJson.GetString('completedAt');
  Result.EvidenceId := AJson.GetString('evidenceId');
  Result.Raw := AJson;
end;

function TSignDocsBrasilEnvelopeDetail.IsCompleted: Boolean;
begin
  Result := Status = 'COMPLETED';
end;

class function TSignDocsBrasilEnvelopeDetail.FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilEnvelopeDetail;
var
  LItems: TArray<ISignDocsBrasilJson>;
  I: Integer;
begin
  Result := Default(TSignDocsBrasilEnvelopeDetail);
  if AJson = nil then
    Exit;
  Result.EnvelopeId := AJson.GetString('envelopeId');
  Result.Status := AJson.GetString('status');
  Result.SigningMode := AJson.GetString('signingMode');
  Result.TotalSigners := Integer(AJson.GetInteger('totalSigners'));
  Result.AddedSessions := Integer(AJson.GetInteger('addedSessions'));
  Result.CompletedSessions := Integer(AJson.GetInteger('completedSessions'));
  Result.DocumentHash := AJson.GetString('documentHash');
  LItems := AJson.GetObjects('sessions');
  SetLength(Result.Sessions, Length(LItems));
  for I := 0 to High(LItems) do
    Result.Sessions[I] := TSignDocsBrasilEnvelopeSessionSummary.FromJson(LItems[I]);
  Result.CombinedSignedPdfUrl := AJson.GetString('combinedSignedPdfUrl');
  Result.CreatedAt := AJson.GetString('createdAt');
  Result.UpdatedAt := AJson.GetString('updatedAt');
  Result.ExpiresAt := AJson.GetString('expiresAt');
  Result.Raw := AJson;
end;

class function TSignDocsBrasilCancelEnvelopeResult.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilCancelEnvelopeResult;
begin
  Result := Default(TSignDocsBrasilCancelEnvelopeResult);
  if AJson = nil then
    Exit;
  Result.EnvelopeId := AJson.GetString('envelopeId');
  Result.Status := AJson.GetString('status');
  Result.CancelledCount := Integer(AJson.GetInteger('cancelledCount'));
  Result.PreservedSignedCount := Integer(AJson.GetInteger('preservedSignedCount'));
  Result.AlreadyCancelled := AJson.GetBoolean('alreadyCancelled');
  Result.Raw := AJson;
end;

class function TSignDocsBrasilCombinedStamp.FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilCombinedStamp;
begin
  Result := Default(TSignDocsBrasilCombinedStamp);
  if AJson = nil then
    Exit;
  Result.EnvelopeId := AJson.GetString('envelopeId');
  Result.DownloadUrl := AJson.GetString('downloadUrl');
  Result.ExpiresIn := Integer(AJson.GetInteger('expiresIn'));
  Result.SignerCount := Integer(AJson.GetInteger('signerCount'));
  Result.Raw := AJson;
end;

{ TSignDocsBrasilEnvelopes }

constructor TSignDocsBrasilEnvelopes.Create(ARequester: TSignDocsBrasilRequester);
begin
  inherited Create;
  FRequester := ARequester;
end;

function TSignDocsBrasilEnvelopes.CreateEnvelope(ARequest: TSignDocsBrasilEnvelopeRequest;
  const AIdempotencyKey: string): TSignDocsBrasilEnvelope;
var
  LKey: string;
begin
  if ARequest = nil then
    raise ESignDocsBrasilError.Create('Pedido de envelope nao informado.');
  LKey := AIdempotencyKey;
  if LKey = '' then
    LKey := SignDocsBrasilNewIdempotencyKey;
  Result := TSignDocsBrasilEnvelope.FromJson(
    FRequester.Execute('POST', '/v1/envelopes', ARequest.ToJsonString, LKey));
end;

function TSignDocsBrasilEnvelopes.AddSession(const AEnvelopeId: string;
  ARequest: TSignDocsBrasilEnvelopeSessionRequest;
  const AIdempotencyKey: string): TSignDocsBrasilEnvelopeSession;
var
  LKey: string;
begin
  if ARequest = nil then
    raise ESignDocsBrasilError.Create('Pedido de signatario nao informado.');
  LKey := AIdempotencyKey;
  if LKey = '' then
    LKey := SignDocsBrasilNewIdempotencyKey;
  Result := TSignDocsBrasilEnvelopeSession.FromJson(
    FRequester.Execute('POST', '/v1/envelopes/' + SignDocsBrasilUrlEncode(AEnvelopeId) +
      '/sessions', ARequest.ToJsonString, LKey));
end;

function TSignDocsBrasilEnvelopes.Get(const AEnvelopeId: string): TSignDocsBrasilEnvelopeDetail;
begin
  Result := TSignDocsBrasilEnvelopeDetail.FromJson(
    FRequester.Execute('GET', '/v1/envelopes/' + SignDocsBrasilUrlEncode(AEnvelopeId)));
end;

function TSignDocsBrasilEnvelopes.Cancel(const AEnvelopeId,
  AReason: string): TSignDocsBrasilCancelEnvelopeResult;
var
  LBody: string;
  LObj: TJSONObject;
begin
  LBody := '';
  if Trim(AReason) <> '' then
  begin
    LObj := TJSONObject.Create;
    try
      SignDocsBrasilAddString(LObj, 'reason', AReason);
      LBody := SignDocsBrasilJsonToString(LObj);
    finally
      LObj.Free;
    end;
  end;
  Result := TSignDocsBrasilCancelEnvelopeResult.FromJson(
    FRequester.Execute('POST', '/v1/envelopes/' + SignDocsBrasilUrlEncode(AEnvelopeId) +
      '/cancel', LBody));
end;

function TSignDocsBrasilEnvelopes.CombinedStamp(const AEnvelopeId: string): TSignDocsBrasilCombinedStamp;
begin
  Result := TSignDocsBrasilCombinedStamp.FromJson(
    FRequester.Execute('POST', '/v1/envelopes/' + SignDocsBrasilUrlEncode(AEnvelopeId) +
      '/combined-stamp'));
end;

end.
