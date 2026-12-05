unit SignDocsBrasil.Transactions;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Transacoes: consulta, cancelamento, URLs de download e evidencia.

  Toda sessao de assinatura cria uma transacao (TransactionId vem na resposta
  da sessao). Depois de COMPLETED, DownloadUrls devolve URLs pre-assinadas do
  PDF assinado, da assinatura .p7s e do original; baixe-as com
  TSignDocsBrasilClient.DownloadToFile (sem cabecalho Authorization). As URLs
  expiram (ExpiresIn, em segundos): peca e baixe em seguida. }

interface

uses
  SysUtils, SignDocsBrasil.Json, SignDocsBrasil.Requester;

type
  TSignDocsBrasilDownloadUrls = record
    TransactionId: string;
    DocumentHash: string;
    { pdf ou generic }
    DocumentFormat: string;
    OriginalUrl: string;
    { PDF assinado (vazio enquanto nao houver). }
    SignedUrl: string;
    { Assinatura .p7s, para documentos genericos. }
    SignatureUrl: string;
    ExpiresIn: Integer;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilDownloadUrls; static;
  end;

  TSignDocsBrasilTransaction = record
    TransactionId: string;
    { CREATED, DOCUMENT_UPLOADED, IN_PROGRESS, COMPLETED, CANCELLED, EXPIRED, FAILED }
    Status: string;
    Purpose: string;
    PolicyProfile: string;
    UserExternalId: string;
    SignerName: string;
    SignerEmail: string;
    DocumentHash: string;
    CreatedAt: string;
    UpdatedAt: string;
    ExpiresAt: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilTransaction; static;
  end;

  TSignDocsBrasilCancelTransactionResult = record
    TransactionId: string;
    Status: string;
    CancelledAt: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilCancelTransactionResult; static;
  end;

  TSignDocsBrasilEvidence = record
    EvidenceId: string;
    TransactionId: string;
    Status: string;
    EvidenceHash: string;
    SignatureAlg: string;
    CreatedAt: string;
    CompletedAt: string;
    { URL pre-assinada do pacote de evidencias, quando houver. }
    DownloadUrl: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilEvidence; static;
  end;

  { Recurso /v1/transactions. Pertence ao TSignDocsBrasilClient: nao libere. }
  TSignDocsBrasilTransactions = class
  private
    FRequester: TSignDocsBrasilRequester;
  public
    constructor Create(ARequester: TSignDocsBrasilRequester);
    function Get(const ATransactionId: string): TSignDocsBrasilTransaction;
    { DELETE /v1/transactions/<id>. }
    function Cancel(const ATransactionId: string): TSignDocsBrasilCancelTransactionResult;
    function DownloadUrls(const ATransactionId: string): TSignDocsBrasilDownloadUrls;
    function Evidence(const ATransactionId: string): TSignDocsBrasilEvidence;
  end;

implementation

uses
  SignDocsBrasil.Utils;

class function TSignDocsBrasilDownloadUrls.FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilDownloadUrls;
begin
  Result := Default(TSignDocsBrasilDownloadUrls);
  if AJson = nil then
    Exit;
  Result.TransactionId := AJson.GetString('transactionId');
  Result.DocumentHash := AJson.GetString('documentHash');
  Result.DocumentFormat := AJson.GetString('documentFormat');
  Result.OriginalUrl := AJson.GetString('originalUrl');
  Result.SignedUrl := AJson.GetString('signedUrl');
  Result.SignatureUrl := AJson.GetString('signatureUrl');
  Result.ExpiresIn := Integer(AJson.GetInteger('expiresIn'));
  Result.Raw := AJson;
end;

class function TSignDocsBrasilTransaction.FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilTransaction;
var
  LPolicy, LSigner: ISignDocsBrasilJson;
begin
  Result := Default(TSignDocsBrasilTransaction);
  if AJson = nil then
    Exit;
  Result.TransactionId := AJson.GetString('transactionId');
  Result.Status := AJson.GetString('status');
  Result.Purpose := AJson.GetString('purpose');
  LPolicy := AJson.GetObject('policy');
  if LPolicy <> nil then
    Result.PolicyProfile := LPolicy.GetString('profile');
  Result.UserExternalId := AJson.GetString('userExternalId');
  LSigner := AJson.GetObject('signer');
  if LSigner <> nil then
  begin
    Result.SignerName := LSigner.GetString('name');
    Result.SignerEmail := LSigner.GetString('email');
    if Result.UserExternalId = '' then
      Result.UserExternalId := LSigner.GetString('userExternalId');
  end;
  Result.DocumentHash := AJson.GetString('documentHash');
  Result.CreatedAt := AJson.GetString('createdAt');
  Result.UpdatedAt := AJson.GetString('updatedAt');
  Result.ExpiresAt := AJson.GetString('expiresAt');
  Result.Raw := AJson;
end;

class function TSignDocsBrasilCancelTransactionResult.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilCancelTransactionResult;
begin
  Result := Default(TSignDocsBrasilCancelTransactionResult);
  if AJson = nil then
    Exit;
  Result.TransactionId := AJson.GetString('transactionId');
  Result.Status := AJson.GetString('status');
  Result.CancelledAt := AJson.GetString('cancelledAt');
  if Result.CancelledAt = '' then
    Result.CancelledAt := AJson.GetString('updatedAt');
  Result.Raw := AJson;
end;

class function TSignDocsBrasilEvidence.FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilEvidence;
begin
  Result := Default(TSignDocsBrasilEvidence);
  if AJson = nil then
    Exit;
  Result.EvidenceId := AJson.GetString('evidenceId');
  Result.TransactionId := AJson.GetString('transactionId');
  Result.Status := AJson.GetString('status');
  Result.EvidenceHash := AJson.GetString('evidenceHash');
  Result.SignatureAlg := AJson.GetString('signatureAlg');
  Result.CreatedAt := AJson.GetString('createdAt');
  Result.CompletedAt := AJson.GetString('completedAt');
  Result.DownloadUrl := AJson.GetString('downloadUrl');
  Result.Raw := AJson;
end;

constructor TSignDocsBrasilTransactions.Create(ARequester: TSignDocsBrasilRequester);
begin
  inherited Create;
  FRequester := ARequester;
end;

function TSignDocsBrasilTransactions.Get(const ATransactionId: string): TSignDocsBrasilTransaction;
begin
  Result := TSignDocsBrasilTransaction.FromJson(
    FRequester.Execute('GET', '/v1/transactions/' + SignDocsBrasilUrlEncode(ATransactionId)));
end;

function TSignDocsBrasilTransactions.Cancel(const ATransactionId: string): TSignDocsBrasilCancelTransactionResult;
begin
  Result := TSignDocsBrasilCancelTransactionResult.FromJson(
    FRequester.Execute('DELETE', '/v1/transactions/' + SignDocsBrasilUrlEncode(ATransactionId)));
end;

function TSignDocsBrasilTransactions.DownloadUrls(const ATransactionId: string): TSignDocsBrasilDownloadUrls;
begin
  Result := TSignDocsBrasilDownloadUrls.FromJson(
    FRequester.Execute('GET', '/v1/transactions/' + SignDocsBrasilUrlEncode(ATransactionId) +
      '/download'));
end;

function TSignDocsBrasilTransactions.Evidence(const ATransactionId: string): TSignDocsBrasilEvidence;
begin
  Result := TSignDocsBrasilEvidence.FromJson(
    FRequester.Execute('GET', '/v1/transactions/' + SignDocsBrasilUrlEncode(ATransactionId) +
      '/evidence'));
end;

end.
