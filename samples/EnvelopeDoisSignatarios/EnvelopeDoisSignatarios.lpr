program EnvelopeDoisSignatarios;

{ Um documento, dois signatarios, em sequencia. Com o remetente (owner)
  preenchido, cada signatario recebe o convite por e-mail na sua vez. Quando
  o envelope termina, baixa o PDF com o carimbo combinado.

  Uso:
    EnvelopeDoisSignatarios arquivo.pdf "Remetente" email-remetente \
      "Signatario 1" email1 CPF1 "Signatario 2" email2 CPF2 }

{$mode delphi}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils,
  SignDocsBrasil.Version, SignDocsBrasil.Errors, SignDocsBrasil.Types,
  SignDocsBrasil.Client, SignDocsBrasil.Envelopes;

{$I ../common.inc}

var
  Client: TSignDocsBrasilClient;
  EnvReq: TSignDocsBrasilEnvelopeRequest;
  SesReq: TSignDocsBrasilEnvelopeSessionRequest;
  Envelope: TSignDocsBrasilEnvelope;
  Added: TSignDocsBrasilEnvelopeSession;
  Detail: TSignDocsBrasilEnvelopeDetail;
  Stamp: TSignDocsBrasilCombinedStamp;
  I: Integer;
begin
  if ParamCount < 9 then
  begin
    WriteLn('Uso: EnvelopeDoisSignatarios arquivo.pdf "Remetente" email "Sig1" email1 CPF1 "Sig2" email2 CPF2');
    Halt(2);
  end;
  Client := NewClientFromEnv;
  try
    try
      EnvReq := TSignDocsBrasilEnvelopeRequest.Create;
      try
        EnvReq.SigningMode := SIGNDOCSBRASIL_ENVELOPE_SEQUENTIAL;
        EnvReq.TotalSigners := 2;
        EnvReq.Document := TSignDocsBrasilDocument.FromFile(ParamStr(1));
        EnvReq.Owner.Name := ParamStr(2);
        EnvReq.Owner.Email := ParamStr(3);
        Envelope := Client.Envelopes.CreateEnvelope(EnvReq);
      finally
        EnvReq.Free;
      end;
      WriteLn('Envelope criado: ', Envelope.EnvelopeId);

      SesReq := TSignDocsBrasilEnvelopeSessionRequest.Create;
      try
        SesReq.PolicyProfile := SIGNDOCSBRASIL_PROFILE_CLICK_ONLY;
        for I := 0 to 1 do
        begin
          SesReq.SignerIndex := I + 1;
          SesReq.Signer.Name := ParamStr(4 + I * 3);
          SesReq.Signer.Email := ParamStr(5 + I * 3);
          SesReq.Signer.SetDocumentNumber(ParamStr(6 + I * 3));
          SesReq.Signer.UserExternalId := SignDocsBrasilOnlyDigits(ParamStr(6 + I * 3));
          // Sem chave informada, o SDK gera uma nova por signatario.
          Added := Client.Envelopes.AddSession(Envelope.EnvelopeId, SesReq);
          WriteLn('Signatario ', Added.SignerIndex, ': sessao ', Added.SessionId);
        end;
      finally
        SesReq.Free;
      end;

      WriteLn('Aguardando as assinaturas...');
      repeat
        Sleep(15000);
        Detail := Client.Envelopes.Get(Envelope.EnvelopeId);
        WriteLn('  ', Detail.Status, ': ', Detail.CompletedSessions, '/', Detail.TotalSigners);
      until Detail.Status <> 'ACTIVE';

      if Detail.IsCompleted then
      begin
        Stamp := Client.Envelopes.CombinedStamp(Envelope.EnvelopeId);
        Client.DownloadToFile(Stamp.DownloadUrl, ChangeFileExt(ParamStr(1), '') + '-envelope.pdf');
        WriteLn('PDF combinado salvo.');
      end;
    except
      on E: ESignDocsBrasilError do
      begin
        WriteLn('Erro da API: ', E.Message);
        ExitCode := 1;
      end;
    end;
  finally
    Client.Free;
  end;
end.
