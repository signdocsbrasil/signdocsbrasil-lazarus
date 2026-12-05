program SmokeHml;

{ Teste ao vivo contra HOMOLOGACAO. So faz: token, sessao SEM owner (nenhum
  e-mail e enviado), status, cancelamento; e um envelope sem owner com dois
  signatarios, cancelado em seguida. Nunca imprime url, clientSecret nem as
  credenciais.

  SIGNDOCS_CLIENT_ID=... SIGNDOCS_CLIENT_SECRET=... ./SmokeHml }

{$mode delphi}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils,
  SignDocsBrasil.Version, SignDocsBrasil.Errors, SignDocsBrasil.Types, SignDocsBrasil.Utils,
  SignDocsBrasil.Client, SignDocsBrasil.SigningSessions, SignDocsBrasil.Envelopes;

const
  PDF_MINIMO = '%PDF-1.4'#10'1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj'#10 +
    '2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj'#10 +
    '3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]>>endobj'#10 +
    'trailer<</Root 1 0 R>>'#10'%%EOF'#10;

procedure Check(ACond: Boolean; const AMsg: string);
begin
  if not ACond then
  begin
    WriteLn('FALHOU: ', AMsg);
    Halt(1);
  end;
  WriteLn('ok: ', AMsg);
end;

var
  Client: TSignDocsBrasilClient;
  Req: TSignDocsBrasilSigningSessionRequest;
  S: TSignDocsBrasilSigningSession;
  St: TSignDocsBrasilSessionStatus;
  C: TSignDocsBrasilCancelSessionResult;
  EnvReq: TSignDocsBrasilEnvelopeRequest;
  SesReq: TSignDocsBrasilEnvelopeSessionRequest;
  Env: TSignDocsBrasilEnvelope;
  A1, A2: TSignDocsBrasilEnvelopeSession;
  D: TSignDocsBrasilEnvelopeDetail;
  EC: TSignDocsBrasilCancelEnvelopeResult;
  Doc: TSignDocsBrasilDocument;
begin
  Client := TSignDocsBrasilClient.Create(GetEnvironmentVariable('SIGNDOCS_CLIENT_ID'),
    GetEnvironmentVariable('SIGNDOCS_CLIENT_SECRET'), SIGNDOCSBRASIL_BASE_URL_HML);
  try
    try
      Check(Client.Health.Check.IsHealthy, 'health');
      Doc := TSignDocsBrasilDocument.FromBytes(SignDocsBrasilUtf8Bytes(PDF_MINIMO), 'smoke-lazarus.pdf');

      Req := TSignDocsBrasilSigningSessionRequest.Create;
      try
        Req.PolicyProfile := SIGNDOCSBRASIL_PROFILE_CLICK_ONLY;
        Req.Signer.Name := 'Teste Lazarus Ação';
        Req.Signer.Email := 'teste-lazarus@example.com';
        Req.Signer.SetDocumentNumber('529.982.247-25');
        Req.Signer.UserExternalId := 'teste-lazarus';
        Req.Document := Doc;
        Req.ExpiresInMinutes := 5;
        Req.AddMetadata('origem', 'signdocsbrasil-lazarus-smoke');
        S := Client.SigningSessions.CreateSession(Req);
      finally
        Req.Free;
      end;
      Check(S.SessionId <> '', 'sessao criada (' + S.SessionId + ')');
      Check((S.Url <> '') and (S.ClientSecret <> ''), 'url e clientSecret presentes (nao exibidos)');
      Check(not S.InviteSent, 'sem owner: nenhum convite enviado');

      St := Client.SigningSessions.GetStatus(S.SessionId);
      Check(St.IsActive, 'status ACTIVE');
      C := Client.SigningSessions.Cancel(S.SessionId);
      Check(C.Status = 'CANCELLED', 'sessao cancelada (' + C.Status + ')');
      St := Client.SigningSessions.GetStatus(S.SessionId);
      Check(St.Status = 'CANCELLED', 'status depois do cancelamento: ' + St.Status);

      EnvReq := TSignDocsBrasilEnvelopeRequest.Create;
      try
        EnvReq.TotalSigners := 2;
        EnvReq.Document := Doc;
        EnvReq.ExpiresInMinutes := 60;
        Env := Client.Envelopes.CreateEnvelope(EnvReq);
      finally
        EnvReq.Free;
      end;
      Check(Env.EnvelopeId <> '', 'envelope criado (' + Env.EnvelopeId + ')');

      SesReq := TSignDocsBrasilEnvelopeSessionRequest.Create;
      try
        SesReq.PolicyProfile := SIGNDOCSBRASIL_PROFILE_CLICK_ONLY;
        SesReq.SignerIndex := 1;
        SesReq.Signer.Name := 'Teste Lazarus Um';
        SesReq.Signer.Email := 'teste-lazarus@example.com';
        SesReq.Signer.SetDocumentNumber('529.982.247-25');
        SesReq.Signer.UserExternalId := 'teste-lazarus-1';
        A1 := Client.Envelopes.AddSession(Env.EnvelopeId, SesReq);
        SesReq.SignerIndex := 2;
        SesReq.Signer.Name := 'Teste Lazarus Dois';
        SesReq.Signer.Email := 'teste-lazarus-2@example.com';
        SesReq.Signer.SetDocumentNumber('111.444.777-35');
        SesReq.Signer.UserExternalId := 'teste-lazarus-2';
        A2 := Client.Envelopes.AddSession(Env.EnvelopeId, SesReq);
      finally
        SesReq.Free;
      end;
      Check((A1.SessionId <> '') and (A2.SessionId <> '') and (A1.SessionId <> A2.SessionId),
        'duas sessoes distintas no envelope');
      D := Client.Envelopes.Get(Env.EnvelopeId);
      Check(D.AddedSessions = 2, Format('envelope com %d sessoes, status %s', [D.AddedSessions, D.Status]));
      EC := Client.Envelopes.Cancel(Env.EnvelopeId);
      Check(EC.Status = 'CANCELLED', Format('envelope cancelado (%d sessoes)', [EC.CancelledCount]));
      WriteLn('SMOKE OK');
    except
      on E: ESignDocsBrasilError do
      begin
        WriteLn('ERRO: ', E.ClassName, ' status=', E.Status, ' code=', E.Code, ' ', E.Message);
        ExitCode := 1;
      end;
    end;
  finally
    Client.Free;
  end;
end.
