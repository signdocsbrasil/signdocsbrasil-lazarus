{ Trecho comum aos exemplos: le as credenciais das variaveis de ambiente.
    SIGNDOCS_CLIENT_ID, SIGNDOCS_CLIENT_SECRET
    SIGNDOCS_ENV = hml (padrao) ou prod }

function NewClientFromEnv: TSignDocsBrasilClient;
var
  LId, LSecret, LUrl: string;
begin
  LId := GetEnvironmentVariable('SIGNDOCS_CLIENT_ID');
  LSecret := GetEnvironmentVariable('SIGNDOCS_CLIENT_SECRET');
  if (LId = '') or (LSecret = '') then
  begin
    WriteLn('Defina SIGNDOCS_CLIENT_ID e SIGNDOCS_CLIENT_SECRET.');
    Halt(2);
  end;
  if SameText(GetEnvironmentVariable('SIGNDOCS_ENV'), 'prod') then
    LUrl := SIGNDOCSBRASIL_BASE_URL_PRODUCTION
  else
    LUrl := SIGNDOCSBRASIL_BASE_URL_HML;
  WriteLn('Ambiente: ', LUrl);
  Result := TSignDocsBrasilClient.Create(LId, LSecret, LUrl);
end;
