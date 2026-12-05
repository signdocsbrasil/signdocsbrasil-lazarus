program EnviarParaAssinatura;

{ Envia um PDF para um signatario. Com o remetente (owner) preenchido, a
  SignDocs manda o convite por e-mail: o programa NAO precisa (nem deve) tocar
  no link do signatario. Depois acompanha o status e baixa o PDF assinado.

  Uso:
    EnviarParaAssinatura arquivo.pdf "Nome do Signatario" email@signatario CPF \
      "Nome do Remetente" email@remetente

  Credenciais: SIGNDOCS_CLIENT_ID, SIGNDOCS_CLIENT_SECRET, SIGNDOCS_ENV=hml|prod. }

{$mode delphi}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils,
  SignDocsBrasil.Version, SignDocsBrasil.Errors, SignDocsBrasil.Types,
  SignDocsBrasil.Client, SignDocsBrasil.SigningSessions, SignDocsBrasil.Transactions;

{$I ../common.inc}

var
  Client: TSignDocsBrasilClient;
  Req: TSignDocsBrasilSigningSessionRequest;
  Session: TSignDocsBrasilSigningSession;
  Status: TSignDocsBrasilSessionStatus;
  Urls: TSignDocsBrasilDownloadUrls;
  Destino: string;
begin
  if ParamCount < 6 then
  begin
    WriteLn('Uso: EnviarParaAssinatura arquivo.pdf "Nome" email CPF "Remetente" email-remetente');
    Halt(2);
  end;
  Client := NewClientFromEnv;
  try
    try
      Req := TSignDocsBrasilSigningSessionRequest.Create;
      try
        Req.PolicyProfile := SIGNDOCSBRASIL_PROFILE_CLICK_ONLY;
        Req.Document := TSignDocsBrasilDocument.FromFile(ParamStr(1));
        Req.Signer.Name := ParamStr(2);
        Req.Signer.Email := ParamStr(3);
        Req.Signer.SetDocumentNumber(ParamStr(4));
        Req.Signer.UserExternalId := SignDocsBrasilOnlyDigits(ParamStr(4));
        Req.Owner.Name := ParamStr(5);
        Req.Owner.Email := ParamStr(6);
        Req.ExpiresInMinutes := 1440;
        Req.AddMetadata('origem', 'exemplo-lazarus');
        // Guarde a chave de idempotencia junto do seu registro se quiser poder
        // repetir o envio com seguranca depois de uma queda.
        Session := Client.SigningSessions.CreateSession(Req);
      finally
        Req.Free;
      end;

      // Url e ClientSecret (Session.SigningLink) sao a credencial do
      // signatario: nunca os grave em log nem os mostre a outra pessoa.
      WriteLn('Sessao criada: ', Session.SessionId, ' (transacao ', Session.TransactionId, ')');
      if Session.InviteSent then
        WriteLn('Convite enviado por e-mail ao signatario.')
      else
        WriteLn('Convite NAO enviado por e-mail (confira o owner e o e-mail do signatario).');

      WriteLn('Aguardando a assinatura (Ctrl+C para sair)...');
      Status := Client.SigningSessions.WaitForCompletion(Session.SessionId, 10000, 24 * 3600 * 1000);
      WriteLn('Status final: ', Status.Status);
      if Status.IsCompleted then
      begin
        Urls := Client.Transactions.DownloadUrls(Session.TransactionId);
        if Urls.SignedUrl <> '' then
        begin
          Destino := ChangeFileExt(ParamStr(1), '') + '-assinado.pdf';
          Client.DownloadToFile(Urls.SignedUrl, Destino);
          WriteLn('PDF assinado salvo em ', Destino);
        end;
      end;
    except
      on E: ESignDocsBrasilError do
      begin
        WriteLn('Erro da API: ', E.Message);
        if E.Code <> '' then
          WriteLn('Codigo: ', E.Code);
        ExitCode := 1;
      end;
    end;
  finally
    Client.Free;
  end;
end.
