unit SignDocsBrasil.Health;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Saude da API (GET /health). Publico, sem autenticacao. }

interface

uses
  SysUtils, SignDocsBrasil.Json, SignDocsBrasil.Requester;

type
  TSignDocsBrasilHealthStatus = record
    { healthy ou unhealthy }
    Status: string;
    Version: string;
    Timestamp: string;
    Service: string;
    Raw: ISignDocsBrasilJson;
    function IsHealthy: Boolean;
    class function FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilHealthStatus; static;
  end;

  { Recurso /health. Pertence ao TSignDocsBrasilClient: nao libere. }
  TSignDocsBrasilHealth = class
  private
    FRequester: TSignDocsBrasilRequester;
  public
    constructor Create(ARequester: TSignDocsBrasilRequester);
    function Check: TSignDocsBrasilHealthStatus;
  end;

implementation

function TSignDocsBrasilHealthStatus.IsHealthy: Boolean;
begin
  Result := SameText(Status, 'healthy');
end;

class function TSignDocsBrasilHealthStatus.FromJson(const AJson: ISignDocsBrasilJson): TSignDocsBrasilHealthStatus;
begin
  Result := Default(TSignDocsBrasilHealthStatus);
  if AJson = nil then
    Exit;
  Result.Status := AJson.GetString('status');
  Result.Version := AJson.GetString('version');
  Result.Timestamp := AJson.GetString('timestamp');
  Result.Service := AJson.GetString('service');
  Result.Raw := AJson;
end;

constructor TSignDocsBrasilHealth.Create(ARequester: TSignDocsBrasilRequester);
begin
  inherited Create;
  FRequester := ARequester;
end;

function TSignDocsBrasilHealth.Check: TSignDocsBrasilHealthStatus;
begin
  Result := TSignDocsBrasilHealthStatus.FromJson(
    FRequester.Execute('GET', '/health', '', '', True));
end;

end.
