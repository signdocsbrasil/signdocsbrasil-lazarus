unit SignDocsBrasil.Types;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Tipos compartilhados pelos recursos: signatario, remetente (owner), documento
  e metadados, alem das constantes de perfil, finalidade e status.

  Estes registros so tem campos string e arrays dinamicos (gerenciados pelo
  compilador): podem ser variaveis locais e nao precisam ser liberados. Os
  metodos ToJson devolvem um TJSONObject NOVO, que pertence a quem chamou
  (normalmente e adicionado a outro objeto, que passa a ser o dono). }

interface

uses
  SysUtils, fpjson;

const
  // Perfis de politica (policy.profile)
  SIGNDOCSBRASIL_PROFILE_CLICK_ONLY = 'CLICK_ONLY';
  SIGNDOCSBRASIL_PROFILE_CLICK_PLUS_OTP = 'CLICK_PLUS_OTP';
  SIGNDOCSBRASIL_PROFILE_BIOMETRIC = 'BIOMETRIC';
  SIGNDOCSBRASIL_PROFILE_BIOMETRIC_PLUS_OTP = 'BIOMETRIC_PLUS_OTP';
  SIGNDOCSBRASIL_PROFILE_DIGITAL_CERTIFICATE = 'DIGITAL_CERTIFICATE';
  SIGNDOCSBRASIL_PROFILE_BIOMETRIC_SERPRO = 'BIOMETRIC_SERPRO';
  SIGNDOCSBRASIL_PROFILE_BIOMETRIC_SERPRO_AUTO_FALLBACK = 'BIOMETRIC_SERPRO_AUTO_FALLBACK';
  SIGNDOCSBRASIL_PROFILE_BIOMETRIC_DOCUMENT_FALLBACK = 'BIOMETRIC_DOCUMENT_FALLBACK';

  // Finalidade (purpose)
  SIGNDOCSBRASIL_PURPOSE_DOCUMENT_SIGNATURE = 'DOCUMENT_SIGNATURE';
  SIGNDOCSBRASIL_PURPOSE_ACTION_AUTHENTICATION = 'ACTION_AUTHENTICATION';

  // Status de sessao de assinatura
  SIGNDOCSBRASIL_SESSION_ACTIVE = 'ACTIVE';
  SIGNDOCSBRASIL_SESSION_COMPLETED = 'COMPLETED';
  SIGNDOCSBRASIL_SESSION_CANCELLED = 'CANCELLED';
  SIGNDOCSBRASIL_SESSION_EXPIRED = 'EXPIRED';
  SIGNDOCSBRASIL_SESSION_FAILED = 'FAILED';

  // Modo de assinatura do envelope
  SIGNDOCSBRASIL_ENVELOPE_PARALLEL = 'PARALLEL';
  SIGNDOCSBRASIL_ENVELOPE_SEQUENTIAL = 'SEQUENTIAL';

  // Canais de entrega do convite (deliverVia)
  SIGNDOCSBRASIL_DELIVER_EMAIL = 'email';
  SIGNDOCSBRASIL_DELIVER_WHATSAPP = 'whatsapp';

  { Limite de tamanho do documento aceito pela API (10 MB). }
  SIGNDOCSBRASIL_MAX_DOCUMENT_BYTES = 10 * 1024 * 1024;

type
  { Signatario. Name e UserExternalId sao obrigatorios na API. }
  TSignDocsBrasilSigner = record
    Name: string;
    Email: string;
    { Identificador do signatario no SEU sistema (codigo do cliente, CPF...). }
    UserExternalId: string;
    Cpf: string;
    Cnpj: string;
    Phone: string;
    DisplayName: string;
    { email, sms, whatsapp... (canal do OTP, quando o perfil usa OTP). }
    OtpChannel: string;
    { AAAA-MM-DD; usado apenas por alguns perfis em envelopes. }
    BirthDate: string;
    { Grava so os digitos em Cpf (11) ou Cnpj (14), conforme o tamanho. }
    procedure SetDocumentNumber(const ACpfOrCnpj: string);
    function ToJson: TJSONObject;
  end;

  { Remetente (quem pede a assinatura). Quando informado, a SignDocs envia o
    convite por e-mail ao signatario (se o e-mail dele for diferente do do
    remetente) e avisa o remetente quando cada signatario concluir. }
  TSignDocsBrasilOwner = record
    Name: string;
    Email: string;
    function IsEmpty: Boolean;
    function ToJson: TJSONObject;
  end;

  { Documento em base64. Use FromFile ou FromBytes. }
  TSignDocsBrasilDocument = record
    Content: string;
    Filename: string;
    class function FromFile(const APath: string): TSignDocsBrasilDocument; static;
    class function FromBytes(const ABytes: TBytes; const AFilename: string): TSignDocsBrasilDocument; static;
    function IsEmpty: Boolean;
    function ToJson: TJSONObject;
  end;

  TSignDocsBrasilKeyValue = record
    Key: string;
    Value: string;
  end;

  TSignDocsBrasilMetadata = TArray<TSignDocsBrasilKeyValue>;

procedure SignDocsBrasilAddMetadata(var AItems: TSignDocsBrasilMetadata;
  const AKey, AValue: string);

{ Objeto JSON com os metadados, ou nil quando a lista esta vazia. }
function SignDocsBrasilMetadataToJson(const AItems: TSignDocsBrasilMetadata): TJSONObject;

{ Mantem so os digitos (reexportado de SignDocsBrasil.Utils). }
function SignDocsBrasilOnlyDigits(const AValue: string): string;

implementation

uses
  SignDocsBrasil.Errors, SignDocsBrasil.Json, SignDocsBrasil.Utils;

function SignDocsBrasilOnlyDigits(const AValue: string): string;
begin
  Result := SignDocsBrasil.Utils.SignDocsBrasilOnlyDigits(AValue);
end;

{ TSignDocsBrasilSigner }

procedure TSignDocsBrasilSigner.SetDocumentNumber(const ACpfOrCnpj: string);
var
  D: string;
begin
  D := SignDocsBrasilOnlyDigits(ACpfOrCnpj);
  if Length(D) = 14 then
  begin
    Cnpj := D;
    Cpf := '';
  end
  else
  begin
    Cpf := D;
    Cnpj := '';
  end;
end;

function TSignDocsBrasilSigner.ToJson: TJSONObject;
begin
  Result := TJSONObject.Create;
  try
    SignDocsBrasilAddString(Result, 'name', Name);
    SignDocsBrasilAddString(Result, 'email', Email);
    SignDocsBrasilAddString(Result, 'userExternalId', UserExternalId);
    SignDocsBrasilAddString(Result, 'displayName', DisplayName);
    SignDocsBrasilAddString(Result, 'cpf', Cpf);
    SignDocsBrasilAddString(Result, 'cnpj', Cnpj);
    SignDocsBrasilAddString(Result, 'phone', Phone);
    SignDocsBrasilAddString(Result, 'otpChannel', OtpChannel);
    SignDocsBrasilAddString(Result, 'birthDate', BirthDate);
  except
    Result.Free;
    raise;
  end;
end;

{ TSignDocsBrasilOwner }

function TSignDocsBrasilOwner.IsEmpty: Boolean;
begin
  Result := (Trim(Name) = '') and (Trim(Email) = '');
end;

function TSignDocsBrasilOwner.ToJson: TJSONObject;
begin
  Result := TJSONObject.Create;
  SignDocsBrasilAddString(Result, 'name', Name);
  SignDocsBrasilAddString(Result, 'email', Email);
end;

{ TSignDocsBrasilDocument }

class function TSignDocsBrasilDocument.FromFile(const APath: string): TSignDocsBrasilDocument;
begin
  Result := FromBytes(SignDocsBrasilReadFileBytes(APath), ExtractFileName(APath));
end;

class function TSignDocsBrasilDocument.FromBytes(const ABytes: TBytes;
  const AFilename: string): TSignDocsBrasilDocument;
begin
  if Length(ABytes) = 0 then
    raise ESignDocsBrasilError.Create('Documento vazio.');
  if Length(ABytes) > SIGNDOCSBRASIL_MAX_DOCUMENT_BYTES then
    raise ESignDocsBrasilError.Create('Documento maior que 10 MB (limite da API).');
  Result.Content := SignDocsBrasilBase64Encode(ABytes);
  Result.Filename := AFilename;
end;

function TSignDocsBrasilDocument.IsEmpty: Boolean;
begin
  Result := Content = '';
end;

function TSignDocsBrasilDocument.ToJson: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('content', Content);
  SignDocsBrasilAddString(Result, 'filename', Filename);
end;

procedure SignDocsBrasilAddMetadata(var AItems: TSignDocsBrasilMetadata;
  const AKey, AValue: string);
var
  I: Integer;
begin
  for I := 0 to High(AItems) do
    if AItems[I].Key = AKey then
    begin
      AItems[I].Value := AValue;
      Exit;
    end;
  SetLength(AItems, Length(AItems) + 1);
  AItems[High(AItems)].Key := AKey;
  AItems[High(AItems)].Value := AValue;
end;

function SignDocsBrasilMetadataToJson(const AItems: TSignDocsBrasilMetadata): TJSONObject;
var
  I: Integer;
begin
  Result := nil;
  if Length(AItems) = 0 then
    Exit;
  Result := TJSONObject.Create;
  for I := 0 to High(AItems) do
    Result.Add(AItems[I].Key, AItems[I].Value);
end;

end.
