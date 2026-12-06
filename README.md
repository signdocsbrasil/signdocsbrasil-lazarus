# SignDocs Brasil - SDK para Free Pascal / Lazarus

> *English:* official Free Pascal / Lazarus (Object Pascal) SDK for the SignDocs Brasil e-signature API — FCL only, no LCL dependency, works on Windows and Linux.

SDK oficial da API de assinatura eletrônica da [SignDocs Brasil](https://signdocs.com.br)
para Free Pascal e Lazarus. Feito para software houses que mantêm ERP, PDV,
sistemas contábeis e serviços em Lazarus/FPC no Windows e no Linux.

- Só a FCL: `fphttpclient` + `opensslsockets` (TLS), `fpjson`. **Não depende da
  LCL**: serve para aplicações de console, serviços/daemons e aplicações LCL.
- FPC 3.2.2 ou mais novo, Lazarus 2.2 ou mais novo.
- Versão 0.1.0. Licença MIT.
- Testado no Linux (FPC 3.2.2: testes unitários e chamadas reais ao ambiente de
  testes). **Ainda não testado no Windows**: o código é o mesmo e não depende do
  sistema, mas a carga do OpenSSL no Windows não foi conferida. Se encontrar
  problemas, abra uma issue.

Está em preparação o SDK irmão para **Delphi** (`signdocsbrasil-delphi`, RTL do
Delphi: `System.Net.HttpClient` e `System.JSON`). Os nomes públicos são os
mesmos nos dois (units `SignDocsBrasil.*`, `TSignDocsBrasilClient`,
`ESignDocsBrasilError`, `CreateSession`, `AddSession`, `CombinedStamp`...),
então o código que usa um se adapta ao outro com pouca mudança.

## Instalação

### Lazarus

1. Baixe ou clone este repositório.
2. No Lazarus: **Pacote > Abrir arquivo de pacote (.lpk)** e escolha
   `signdocsbrasil.lpk`.
3. Clique em **Compilar** e depois em **Usar > Adicionar ao projeto**.

O pacote é só de execução (runtime): não instala componentes na IDE e não
precisa reconstruir o Lazarus. A publicação no Online Package Manager (OPM)
está planejada. (O Boss é só para Delphi.)

### Free Pascal puro (sem Lazarus)

Aponte o compilador para a pasta `src`:

```sh
fpc -Fu/caminho/signdocsbrasil-lazarus/src -Fi/caminho/signdocsbrasil-lazarus/src MeuPrograma.lpr
```

### OpenSSL (obrigatório para HTTPS)

O TLS do FPC usa as bibliotecas do OpenSSL do sistema.

- **Windows**: coloque as DLLs do OpenSSL ao lado do `.exe` (ou numa pasta do
  `PATH`), com a mesma arquitetura do programa (32 ou 64 bits). O FPC 3.2.2
  procura o OpenSSL 1.1 (`libssl-1_1-x64.dll` e `libcrypto-1_1-x64.dll`; sem o
  `-x64` em 32 bits). Se só houver o OpenSSL 3 (`libssl-3-x64.dll` e
  `libcrypto-3-x64.dll`), o SDK aponta para ele automaticamente.
- **Linux**: instale o OpenSSL (já vem na maioria das distribuições). O FPC
  3.2.2 procura `libssl.so` (link criado pelo pacote `libssl-dev` /
  `openssl-devel`) ou `libssl.so.1.1`; se só existir `libssl.so.3`, o SDK
  aponta para ele automaticamente.

Sem as bibliotecas, as chamadas falham com `ESignDocsBrasilConnectionError`.

No Linux, ponha a unit `cthreads` como a **primeira** do programa (o SDK usa
`TCriticalSection` no cache do token):

```pascal
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, SignDocsBrasil.Client;
```

## Início rápido: enviar um PDF para assinatura

Com o **remetente** (`Owner`) preenchido, a SignDocs envia o convite por e-mail
ao signatário. Seu sistema não precisa tocar no link de assinatura.

```pascal
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, SignDocsBrasil.Version, SignDocsBrasil.Errors, SignDocsBrasil.Types,
  SignDocsBrasil.Client, SignDocsBrasil.SigningSessions;

var
  Client: TSignDocsBrasilClient;
  Req: TSignDocsBrasilSigningSessionRequest;
  Session: TSignDocsBrasilSigningSession;
begin
  Client := TSignDocsBrasilClient.Create(ClientId, ClientSecret,
    SIGNDOCSBRASIL_BASE_URL_HML);   // ou SIGNDOCSBRASIL_BASE_URL_PRODUCTION
  try
    Req := TSignDocsBrasilSigningSessionRequest.Create;
    try
      Req.PolicyProfile := SIGNDOCSBRASIL_PROFILE_CLICK_ONLY;
      Req.Document := TSignDocsBrasilDocument.FromFile('C:\docs\contrato.pdf');
      Req.Signer.Name := 'Maria Souza';
      Req.Signer.Email := 'maria@cliente.com.br';
      Req.Signer.SetDocumentNumber('529.982.247-25');   // CPF ou CNPJ
      Req.Signer.UserExternalId := 'CLIENTE-1234';        // seu código
      Req.Owner.Name := 'Escritório Exemplo';
      Req.Owner.Email := 'contato@escritorio.com.br';
      Req.ExpiresInMinutes := 1440;
      Session := Client.SigningSessions.CreateSession(Req);
    finally
      Req.Free;
    end;
    WriteLn('Sessão ', Session.SessionId, ' - convite enviado: ', Session.InviteSent);

    // Acompanhe por webhook (recomendado) ou por consulta:
    WriteLn(Client.SigningSessions.GetStatus(Session.SessionId).Status);
  finally
    Client.Free;
  end;
end.
```

> **Atenção:** `Url` e `ClientSecret` devolvidos na criação da sessão (e
> `SigningLink`, que junta os dois) são, juntos, a **credencial de assinatura do
> signatário**. Nunca os grave em log, não os exiba na tela do operador e não os
> envie a ninguém além do próprio signatário. Com `Owner` preenchido, a SignDocs
> entrega o convite e você não precisa usar esses valores.

Outros recursos de sessão: `List`, `Cancel`, `ResendInvite` (limite de 1 por
minuto por sessão) e `WaitForCompletion` (consulta periódica que bloqueia a
thread; em aplicações LCL chame fora da thread principal, ou prefira webhooks).

## Envelopes: um documento, vários signatários

```pascal
EnvReq := TSignDocsBrasilEnvelopeRequest.Create;
try
  EnvReq.SigningMode := SIGNDOCSBRASIL_ENVELOPE_SEQUENTIAL;  // ou PARALLEL (padrão)
  EnvReq.TotalSigners := 2;
  EnvReq.Document := TSignDocsBrasilDocument.FromFile('contrato.pdf');
  EnvReq.Owner.Name := 'Escritório Exemplo';
  EnvReq.Owner.Email := 'contato@escritorio.com.br';
  Envelope := Client.Envelopes.CreateEnvelope(EnvReq);
finally
  EnvReq.Free;
end;

SesReq := TSignDocsBrasilEnvelopeSessionRequest.Create;
try
  SesReq.PolicyProfile := SIGNDOCSBRASIL_PROFILE_CLICK_ONLY;
  SesReq.SignerIndex := 1;
  SesReq.Signer.Name := 'Maria Souza';
  SesReq.Signer.Email := 'maria@cliente.com.br';
  SesReq.Signer.SetDocumentNumber('529.982.247-25');
  SesReq.Signer.UserExternalId := 'CLIENTE-1234';
  Client.Envelopes.AddSession(Envelope.EnvelopeId, SesReq);

  SesReq.SignerIndex := 2;
  SesReq.Signer.Name := 'José Lima';
  SesReq.Signer.Email := 'jose@cliente.com.br';
  SesReq.Signer.SetDocumentNumber('111.444.777-35');
  SesReq.Signer.UserExternalId := 'CLIENTE-5678';
  Client.Envelopes.AddSession(Envelope.EnvelopeId, SesReq);
finally
  SesReq.Free;
end;

Detail := Client.Envelopes.Get(Envelope.EnvelopeId);   // Status, CompletedSessions...
if Detail.IsCompleted then
  Stamp := Client.Envelopes.CombinedStamp(Envelope.EnvelopeId);  // PDF com todas as assinaturas
```

`Envelopes.Cancel` cancela as sessões pendentes e preserva as assinaturas já
feitas. Se você informar a chave de idempotência em `AddSession`, use uma chave
**diferente por signatário**; sem chave, o SDK gera uma nova a cada chamada.

## Baixar o documento assinado

```pascal
Urls := Client.Transactions.DownloadUrls(Session.TransactionId);
Client.DownloadToFile(Urls.SignedUrl, 'contrato-assinado.pdf');
```

As URLs são pré-assinadas e expiram em poucos minutos (`ExpiresIn`): peça e
baixe em seguida. `Download`/`DownloadToFile` não enviam o cabeçalho
`Authorization` (o armazenamento recusaria). Para envelopes, use
`CombinedStamp(...).DownloadUrl`.

Também disponíveis: `Transactions.Get`, `Transactions.Cancel`,
`Transactions.Evidence`, `Verify.Evidence` (público) e `Verify.Document`
(detecta e, com `AValidate = True`, valida assinaturas ICP-Brasil/gov.br num
PDF; tarifado; em homologação a resposta é simulada).

## Webhooks

Cadastre um endpoint e guarde o segredo (a API só o devolve no cadastro):

```pascal
Reg := Client.Webhooks.CreateWebhook('https://meu-erp.com.br/webhooks/signdocs',
  ['SIGNING_SESSION.COMPLETED', 'TRANSACTION.COMPLETED']);
GuardarComSeguranca(Reg.Secret);
```

Cada entrega chega com os cabeçalhos `X-SignDocs-Signature` (HMAC-SHA256 em
hexadecimal), `X-SignDocs-Timestamp` (segundos Unix) e `X-SignDocs-Webhook-Id`.
A mensagem assinada é `<timestamp>.<corpo>`. Verifique **o corpo bruto**,
exatamente como chegou:

```pascal
uses SignDocsBrasil.Webhook;

if not TSignDocsBrasilWebhookVerifier.Verify(CorpoBruto,
  Cabecalho('X-SignDocs-Signature'), Cabecalho('X-SignDocs-Timestamp'),
  SegredoDoWebhook) then
  ResponderHttp(401)
else
begin
  ResponderHttp(200);   // responda rápido; processe depois
  Enfileirar(CorpoBruto);
end;
```

Há uma sobrecarga que recebe `TBytes`. A tolerância padrão é de 300 segundos e
a comparação é feita em tempo constante. `Webhooks.List`, `Delete` e `Test`
completam o cadastro.

## Erros

Toda falha descende de `ESignDocsBrasilError`:

| Classe | Quando |
| --- | --- |
| `ESignDocsBrasilError` | a API respondeu com erro (`Status` > 0) |
| `ESignDocsBrasilAuthenticationError` | falha ao obter o token OAuth2 |
| `ESignDocsBrasilConnectionError` | rede, DNS, TLS, OpenSSL ausente, tempo esgotado |
| `ESignDocsBrasilTimeoutError` | `WaitForCompletion` esgotou o prazo |

Os campos vêm do ProblemDetail (RFC 7807) da API: `Status`, `Code` (código
estável, ex.: `TIMESTAMP_UNAVAILABLE`; prefira-o a interpretar o texto),
`Title`, `Detail`, `Retryable`, `RetryAfterSeconds`, `ProblemType`,
`Instance` e `ResponseBody`. Há atalhos como `IsNotFound`, `IsConflict`,
`IsRateLimited`.

```pascal
try
  Session := Client.SigningSessions.CreateSession(Req);
except
  on E: ESignDocsBrasilConnectionError do
    Log('Sem conexão: ' + E.Message);
  on E: ESignDocsBrasilError do
    Log(Format('API %d %s: %s', [E.Status, E.Code, E.Detail]));
end;
```

### Novas tentativas e idempotência

- O SDK repete sozinho em `429` (respeitando `Retry-After`), `502`, `503`,
  `504` e falhas de rede, com espera exponencial, até `MaxRetries` vezes
  (padrão 3) — mas **só** em leituras (`GET`) e escritas com
  `X-Idempotency-Key`.
- As criações (`CreateSession`, `CreateEnvelope`, `AddSession`,
  `ResendInvite`, `Verify.Document`) geram a chave (UUID v4) automaticamente.
  Para repetir com segurança depois de uma queda do seu sistema, gere a chave
  você mesmo (`SignDocsBrasilNewIdempotencyKey`), grave-a junto do registro e
  reenvie a mesma chave com o mesmo pedido em até 24 h.
- Um `401` descarta o token e repete uma única vez com um token novo.

## Autenticação

OAuth2 `client_credentials` com `client_secret`. O token fica em memória,
protegido por `TCriticalSection`, e é renovado 30 segundos antes de expirar.
Os escopos pedidos por padrão estão em `SIGNDOCSBRASIL_DEFAULT_SCOPES`
(altere com `Client.Scopes`). A autenticação `private_key_jwt` (ES256) está
planejada para uma versão futura.

## Memória, threads e texto

- O cliente é seu: crie e libere (`Free`). `SigningSessions`, `Envelopes`,
  `Transactions`, `Verify`, `Webhooks` e `Health` pertencem a ele: não os
  libere.
- Os pedidos (`TSignDocsBrasil...Request`) são classes suas: crie e libere.
- Os resultados são **records**: campos tipados mais `Raw`
  (`ISignDocsBrasilJson`, contado por referência) com a resposta inteira, para
  campos que não viraram campo tipado (`Result.Raw.GetString('campo')`). Nada a
  liberar. `Raw.Obj` devolve o `TJSONObject` **emprestado**: não chame `Free`
  nele; para guardar uma cópia, use `Raw.Obj.Clone` (e libere a cópia).
- Configure o cliente antes de usar; depois, a mesma instância pode ser usada
  por várias threads. As chamadas são síncronas.
- As strings são tratadas como texto e convertidas para UTF-8 (veja abaixo).
- Todas as requisições levam o `User-Agent`
  `signdocs-brasil-lazarus/<versão>`.

### Texto e code page no Linux (efeito global)

**Atenção:** no Linux/Unix, ao ser carregado, o SDK pode mudar a code page
padrão do **programa inteiro** para UTF-8.

- **Quando:** só se o programa iniciar com uma code page que não é UTF-8, o que
  acontece com `LANG=C` ou `LANG=POSIX`, padrão em serviços systemd, contêineres
  Docker e tarefas do cron. Com locale UTF-8 (o normal num terminal), nada muda.
  No Windows nada é alterado.
- **Por quê:** sem isso, o FPC perde os acentos ao converter o texto para o
  JSON, e "João" chega à API como "Jo?o", sem erro nenhum. O nome errado iria
  parar no documento assinado e nas evidências.
- **É o mesmo que o Lazarus já faz:** aplicações LCL carregam a unit `LazUTF8`,
  que faz esse ajuste na inicialização. Para elas, não muda nada.
- **Para desligar:** compile com `-dSIGNDOCSBRASIL_NO_UTF8_DEFAULT` (no Lazarus:
  **Opções do projeto > Opções do compilador > Personalizado**). Faça isso só se
  o seu programa trabalha de propósito com outra code page (Latin-1, por
  exemplo); nesse caso, converta para UTF-8 os textos passados ao SDK.

## Exemplos

Em `samples/` (credenciais em `SIGNDOCS_CLIENT_ID`, `SIGNDOCS_CLIENT_SECRET`;
`SIGNDOCS_ENV=prod` para produção, padrão homologação):

- `EnviarParaAssinatura`: envia um PDF com remetente (convite por e-mail),
  acompanha e baixa o PDF assinado.
- `EnvelopeDoisSignatarios`: envelope sequencial com dois signatários e PDF
  combinado.
- `VerificarWebhook`: verifica a assinatura de uma entrega.

```sh
fpc -Fusrc -Fisrc -FUlib samples/EnviarParaAssinatura/EnviarParaAssinatura.lpr
```

## Testes

Os testes (FPCUnit, console) não acessam a rede: usam um transporte falso
(`ISignDocsBrasilTransport`) e as fixtures compartilhadas pelos SDKs oficiais.

```sh
cd tests
fpc -Fu../src -Fi../src -FUlib SignDocsBrasilTests.lpr
./SignDocsBrasilTests
```

`tests/live/TlsCheck.lpr` confere o HTTPS sem credencial (chama `GET /health` e
mostra qual OpenSSL foi carregado). O CI roda os testes e o `TlsCheck` no Linux
e no Windows (32 e 64 bits, OpenSSL 3).

`tests/live/SmokeHml.lpr` é um teste ao vivo opcional contra homologação: cria
uma sessão **sem remetente** (nenhum e-mail é enviado), consulta e cancela, e
faz o mesmo com um envelope de dois signatários.

## Licença

MIT. Copyright (c) 2026 SignDocs Brasil. Veja [LICENSE](LICENSE).
