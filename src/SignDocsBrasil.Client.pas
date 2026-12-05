unit SignDocsBrasil.Client;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Ponto de entrada: TSignDocsBrasilClient.

    Client := TSignDocsBrasilClient.Create(ClientId, ClientSecret,
      SIGNDOCSBRASIL_BASE_URL_HML);
    try
      ...Client.SigningSessions.CreateSession(Req)...
    finally
      Client.Free;
    end;

  Propriedade da memoria:
  - O cliente e seu: crie e libere (Free).
  - SigningSessions, Envelopes, Transactions, Verify, Webhooks e Health
    pertencem ao cliente; nunca os libere.
  - Os resultados sao records com campos string e uma interface (Raw,
    ISignDocsBrasilJson, contada por referencia): nada a liberar. Raw.Obj e um
    TJSONObject EMPRESTADO: nao o libere.
  - Os pedidos (TSignDocsBrasilSigningSessionRequest etc.) sao classes suas:
    crie e libere.

  Threads: configure o cliente (MaxRetries, TimeoutMs, Scopes) antes de usar;
  depois disso a mesma instancia pode ser usada por varias threads (o cache do
  token e protegido por TCriticalSection e cada requisicao usa seu proprio
  TFPHTTPClient). No Linux, ponha a unit cthreads como a primeira do programa.
  As chamadas sao sincronas: em LCL, chame fora da thread principal para nao
  congelar a tela. }

interface

uses
  SysUtils,
  SignDocsBrasil.Version,
  SignDocsBrasil.Http,
  SignDocsBrasil.Auth,
  SignDocsBrasil.Requester,
  SignDocsBrasil.SigningSessions,
  SignDocsBrasil.Envelopes,
  SignDocsBrasil.Transactions,
  SignDocsBrasil.Verify,
  SignDocsBrasil.Webhooks,
  SignDocsBrasil.Health;

type
  TSignDocsBrasilClient = class
  private
    FTransport: ISignDocsBrasilTransport;
    FAuth: TSignDocsBrasilTokenProvider;
    FRequester: TSignDocsBrasilRequester;
    FSigningSessions: TSignDocsBrasilSigningSessions;
    FEnvelopes: TSignDocsBrasilEnvelopes;
    FTransactions: TSignDocsBrasilTransactions;
    FVerify: TSignDocsBrasilVerify;
    FWebhooks: TSignDocsBrasilWebhooks;
    FHealth: TSignDocsBrasilHealth;
    function GetBaseUrl: string;
    function GetMaxRetries: Integer;
    procedure SetMaxRetries(AValue: Integer);
    function GetTimeoutMs: Integer;
    procedure SetTimeoutMs(AValue: Integer);
    function GetScopes: string;
    procedure SetScopes(const AValue: string);
    function GetSleepProc: TSignDocsBrasilSleepProc;
    procedure SetSleepProc(AValue: TSignDocsBrasilSleepProc);
  public
    { ABaseUrl: SIGNDOCSBRASIL_BASE_URL_PRODUCTION (padrao) ou
      SIGNDOCSBRASIL_BASE_URL_HML (homologacao). ATransport: deixe nil para
      usar o TFPHTTPClient; os testes passam um transporte falso. }
    constructor Create(const AClientId, AClientSecret: string;
      const ABaseUrl: string = SIGNDOCSBRASIL_BASE_URL_PRODUCTION;
      const ATransport: ISignDocsBrasilTransport = nil);
    destructor Destroy; override;

    { Baixa uma URL pre-assinada (SignedUrl, DownloadUrl...) SEM o cabecalho
      Authorization. }
    function Download(const AUrl: string): TBytes;
    procedure DownloadToFile(const AUrl, AFileName: string);

    { Descarta o token em cache; o proximo pedido busca outro. }
    procedure InvalidateToken;

    property SigningSessions: TSignDocsBrasilSigningSessions read FSigningSessions;
    property Envelopes: TSignDocsBrasilEnvelopes read FEnvelopes;
    property Transactions: TSignDocsBrasilTransactions read FTransactions;
    property Verify: TSignDocsBrasilVerify read FVerify;
    property Webhooks: TSignDocsBrasilWebhooks read FWebhooks;
    property Health: TSignDocsBrasilHealth read FHealth;

    property BaseUrl: string read GetBaseUrl;
    { Novas tentativas em falhas temporarias (padrao 3). }
    property MaxRetries: Integer read GetMaxRetries write SetMaxRetries;
    { Tempo limite de conexao e de leitura por requisicao, em ms (padrao 60000). }
    property TimeoutMs: Integer read GetTimeoutMs write SetTimeoutMs;
    { Escopos OAuth2 separados por espaco (padrao SIGNDOCSBRASIL_DEFAULT_SCOPES). }
    property Scopes: string read GetScopes write SetScopes;
    { Funcao de espera entre tentativas (os testes a trocam para nao esperar). }
    property SleepProc: TSignDocsBrasilSleepProc read GetSleepProc write SetSleepProc;
    { Provedor de token (avancado/diagnostico). Pertence ao cliente. }
    property TokenProvider: TSignDocsBrasilTokenProvider read FAuth;
  end;

implementation

uses
  SignDocsBrasil.Utils;

constructor TSignDocsBrasilClient.Create(const AClientId, AClientSecret, ABaseUrl: string;
  const ATransport: ISignDocsBrasilTransport);
begin
  inherited Create;
  if ATransport <> nil then
    FTransport := ATransport
  else
    FTransport := TSignDocsBrasilFPHttpTransport.Create;
  FAuth := TSignDocsBrasilTokenProvider.Create(AClientId, AClientSecret, ABaseUrl, FTransport);
  FRequester := TSignDocsBrasilRequester.Create(ABaseUrl, FTransport, FAuth);
  FSigningSessions := TSignDocsBrasilSigningSessions.Create(FRequester);
  FEnvelopes := TSignDocsBrasilEnvelopes.Create(FRequester);
  FTransactions := TSignDocsBrasilTransactions.Create(FRequester);
  FVerify := TSignDocsBrasilVerify.Create(FRequester);
  FWebhooks := TSignDocsBrasilWebhooks.Create(FRequester);
  FHealth := TSignDocsBrasilHealth.Create(FRequester);
end;

destructor TSignDocsBrasilClient.Destroy;
begin
  FHealth.Free;
  FWebhooks.Free;
  FVerify.Free;
  FTransactions.Free;
  FEnvelopes.Free;
  FSigningSessions.Free;
  FRequester.Free;
  FAuth.Free;
  FTransport := nil;
  inherited Destroy;
end;

function TSignDocsBrasilClient.Download(const AUrl: string): TBytes;
begin
  Result := FRequester.Download(AUrl);
end;

procedure TSignDocsBrasilClient.DownloadToFile(const AUrl, AFileName: string);
begin
  SignDocsBrasilWriteFileBytes(AFileName, Download(AUrl));
end;

procedure TSignDocsBrasilClient.InvalidateToken;
begin
  FAuth.Invalidate;
end;

function TSignDocsBrasilClient.GetBaseUrl: string;
begin
  Result := FRequester.BaseUrl;
end;

function TSignDocsBrasilClient.GetMaxRetries: Integer;
begin
  Result := FRequester.MaxRetries;
end;

procedure TSignDocsBrasilClient.SetMaxRetries(AValue: Integer);
begin
  if AValue < 0 then
    AValue := 0;
  FRequester.MaxRetries := AValue;
  FAuth.MaxRetries := AValue;
end;

function TSignDocsBrasilClient.GetTimeoutMs: Integer;
begin
  Result := FRequester.TimeoutMs;
end;

procedure TSignDocsBrasilClient.SetTimeoutMs(AValue: Integer);
begin
  FRequester.TimeoutMs := AValue;
  FAuth.TimeoutMs := AValue;
end;

function TSignDocsBrasilClient.GetScopes: string;
begin
  Result := FAuth.Scopes;
end;

procedure TSignDocsBrasilClient.SetScopes(const AValue: string);
begin
  FAuth.Scopes := AValue;
end;

function TSignDocsBrasilClient.GetSleepProc: TSignDocsBrasilSleepProc;
begin
  Result := FRequester.SleepProc;
end;

procedure TSignDocsBrasilClient.SetSleepProc(AValue: TSignDocsBrasilSleepProc);
begin
  FRequester.SleepProc := AValue;
  FAuth.SleepProc := AValue;
end;

end.
