program VerificarWebhook;

{ Mostra como verificar uma entrega de webhook. No seu servidor HTTP, leia o
  corpo BRUTO e os cabecalhos X-SignDocs-Signature e X-SignDocs-Timestamp e
  chame TSignDocsBrasilWebhookVerifier.Verify com o segredo devolvido no
  cadastro do webhook. Responda 2xx rapido e processe depois.

  Uso: VerificarWebhook arquivo-do-corpo.json assinatura timestamp segredo }

{$mode delphi}{$H+}

uses
  SysUtils, SignDocsBrasil.Utils, SignDocsBrasil.Webhook;

var
  Body: TBytes;
begin
  if ParamCount < 4 then
  begin
    WriteLn('Uso: VerificarWebhook corpo.json assinatura timestamp segredo');
    Halt(2);
  end;
  Body := SignDocsBrasilReadFileBytes(ParamStr(1));
  if TSignDocsBrasilWebhookVerifier.Verify(Body, ParamStr(2), ParamStr(3), ParamStr(4)) then
    WriteLn('Assinatura valida.')
  else
  begin
    WriteLn('Assinatura INVALIDA (ou timestamp fora da tolerancia de 300 s).');
    ExitCode := 1;
  end;
end.
