unit SignDocsBrasil.Verify;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Verificacao.

  - Evidence: GET /v1/verify/<evidenceId>. Publico, sem autenticacao.
  - Document: POST /v1/verify/document. Autenticado (escopo
    verification:write); tarifado. Informa se um PDF ja tem assinaturas e,
    com AValidate = True, valida-as (ICP-Brasil e gov.br). Em homologacao a
    resposta e simulada (Simulated = True). }

interface

uses
  SysUtils, fpjson, SignDocsBrasil.Types, SignDocsBrasil.Json, SignDocsBrasil.Requester;

type
  TSignDocsBrasilVerification = record
    EvidenceId: string;
    Status: string;
    TransactionId: string;
    EnvelopeId: string;
    Purpose: string;
    DocumentHash: string;
    EvidenceHash: string;
    PolicyProfile: string;
    SignerDisplayName: string;
    SignerCpfCnpj: string;
    TenantName: string;
    TenantCnpj: string;
    CreatedAt: string;
    CompletedAt: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilVerification; static;
  end;

  TSignDocsBrasilDocumentVerification = record
    Signed: Boolean;
    SignatureCount: Integer;
    { VALID, VALID_GOV_BR, INVALID, INDETERMINATE; vazio sem AValidate. }
    ValidationStatus: string;
    { True quando a resposta e simulada (ambiente HML). }
    Simulated: Boolean;
    CheckedAt: string;
    Raw: ISignDocsBrasilJson;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilDocumentVerification; static;
  end;

  { Recurso /v1/verify. Pertence ao TSignDocsBrasilClient: nao libere. }
  TSignDocsBrasilVerify = class
  private
    FRequester: TSignDocsBrasilRequester;
  public
    constructor Create(ARequester: TSignDocsBrasilRequester);

    { Verifica uma evidencia pelo ID (publico, sem token). }
    function Evidence(const AEvidenceId: string): TSignDocsBrasilVerification;

    { Detecta (e opcionalmente valida) assinaturas em um PDF. ASignerCpf
      (so com AValidate) pergunta se o CPF informado esta entre os
      signatarios. ACheckRevocation = False (so com AValidate) pula a consulta
      as LCRs. Sem AIdempotencyKey, o SDK gera uma (evita cobrar duas vezes
      numa repeticao). }
    function Document(const ADocument: TSignDocsBrasilDocument; AValidate: Boolean = False;
      const ASignerCpf: string = ''; ACheckRevocation: Boolean = True;
      const AIdempotencyKey: string = ''): TSignDocsBrasilDocumentVerification;
  end;

{ Corpo JSON de POST /v1/verify/document (exposto para os testes). }
function SignDocsBrasilBuildVerifyDocumentBody(const ADocument: TSignDocsBrasilDocument;
  AValidate: Boolean; const ASignerCpf: string; ACheckRevocation: Boolean): string;

implementation

uses
  SignDocsBrasil.Utils;

class function TSignDocsBrasilVerification.FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilVerification;
var
  LPolicy, LSigner: ISignDocsBrasilJson;
begin
  Result := Default(TSignDocsBrasilVerification);
  if AJson = nil then
    Exit;
  Result.EvidenceId := AJson.GetString('evidenceId');
  Result.Status := AJson.GetString('status');
  Result.TransactionId := AJson.GetString('transactionId');
  Result.EnvelopeId := AJson.GetString('envelopeId');
  Result.Purpose := AJson.GetString('purpose');
  Result.DocumentHash := AJson.GetString('documentHash');
  Result.EvidenceHash := AJson.GetString('evidenceHash');
  LPolicy := AJson.GetObject('policy');
  if LPolicy <> nil then
    Result.PolicyProfile := LPolicy.GetString('profile');
  LSigner := AJson.GetObject('signer');
  if LSigner <> nil then
  begin
    Result.SignerDisplayName := LSigner.GetString('displayName');
    Result.SignerCpfCnpj := LSigner.GetString('cpfCnpj');
  end;
  Result.TenantName := AJson.GetString('tenantName');
  Result.TenantCnpj := AJson.GetString('tenantCnpj');
  Result.CreatedAt := AJson.GetString('createdAt');
  Result.CompletedAt := AJson.GetString('completedAt');
  Result.Raw := AJson;
end;

class function TSignDocsBrasilDocumentVerification.FromJson(
  const AJson: ISignDocsBrasilJson): TSignDocsBrasilDocumentVerification;
var
  LValidation: ISignDocsBrasilJson;
begin
  Result := Default(TSignDocsBrasilDocumentVerification);
  if AJson = nil then
    Exit;
  Result.Signed := AJson.GetBoolean('signed');
  Result.SignatureCount := Integer(AJson.GetInteger('signatureCount'));
  LValidation := AJson.GetObject('validation');
  if LValidation <> nil then
    Result.ValidationStatus := LValidation.GetString('status');
  Result.Simulated := AJson.GetBoolean('simulated');
  Result.CheckedAt := AJson.GetString('checkedAt');
  Result.Raw := AJson;
end;

function SignDocsBrasilBuildVerifyDocumentBody(const ADocument: TSignDocsBrasilDocument;
  AValidate: Boolean; const ASignerCpf: string; ACheckRevocation: Boolean): string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.Add('content', ADocument.Content);
    SignDocsBrasilAddString(LObj, 'filename', ADocument.Filename);
    if AValidate then
    begin
      LObj.Add('validate', True);
      if not ACheckRevocation then
        LObj.Add('checkRevocation', False);
      SignDocsBrasilAddString(LObj, 'signerCpf', SignDocsBrasilOnlyDigits(ASignerCpf));
    end;
    Result := SignDocsBrasilJsonToString(LObj);
  finally
    LObj.Free;
  end;
end;

constructor TSignDocsBrasilVerify.Create(ARequester: TSignDocsBrasilRequester);
begin
  inherited Create;
  FRequester := ARequester;
end;

function TSignDocsBrasilVerify.Evidence(const AEvidenceId: string): TSignDocsBrasilVerification;
begin
  Result := TSignDocsBrasilVerification.FromJson(
    FRequester.Execute('GET', '/v1/verify/' + SignDocsBrasilUrlEncode(AEvidenceId), '', '', True));
end;

function TSignDocsBrasilVerify.Document(const ADocument: TSignDocsBrasilDocument;
  AValidate: Boolean; const ASignerCpf: string; ACheckRevocation: Boolean;
  const AIdempotencyKey: string): TSignDocsBrasilDocumentVerification;
var
  LKey: string;
begin
  LKey := AIdempotencyKey;
  if LKey = '' then
    LKey := SignDocsBrasilNewIdempotencyKey;
  Result := TSignDocsBrasilDocumentVerification.FromJson(
    FRequester.Execute('POST', '/v1/verify/document',
      SignDocsBrasilBuildVerifyDocumentBody(ADocument, AValidate, ASignerCpf, ACheckRevocation),
      LKey));
end;

end.
