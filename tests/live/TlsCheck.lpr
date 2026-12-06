program TlsCheck;

{ Confere o HTTPS de ponta a ponta sem credenciais: chama GET /health (rota
  publica) no ambiente de homologacao e mostra quais bibliotecas do OpenSSL
  foram carregadas. Serve para conferir a carga do OpenSSL no Windows (1.1 ou
  3, 32 ou 64 bits) e no Linux.

    fpc -Fu../../src -Fi../../src -FUlib TlsCheck.lpr
    ./TlsCheck            (sai com codigo 1 se falhar) }

{$mode delphi}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, openssl,
  SignDocsBrasil.Version, SignDocsBrasil.Errors, SignDocsBrasil.Client, SignDocsBrasil.Health;

var
  Client: TSignDocsBrasilClient;
  H: TSignDocsBrasilHealthStatus;
begin
  {$IFDEF WINDOWS}
  WriteLn('OpenSSL procurado: ', DLLSSLName3, ' / ', DLLUtilName2);
  {$ENDIF}
  Client := TSignDocsBrasilClient.Create('sem-credencial', 'sem-credencial', SIGNDOCSBRASIL_BASE_URL_HML);
  try
    try
      H := Client.Health.Check;
      WriteLn('GET /health: ', H.Status);
      WriteLn('OpenSSL carregado: ', BoolToStr(IsSSLloaded, True));
      if not H.IsHealthy then
      begin
        WriteLn('FALHOU: status inesperado');
        Halt(1);
      end;
      WriteLn('ok: HTTPS funcionando');
    except
      on E: Exception do
      begin
        WriteLn('FALHOU: ', E.ClassName, ': ', E.Message);
        Halt(1);
      end;
    end;
  finally
    Client.Free;
  end;
end.
