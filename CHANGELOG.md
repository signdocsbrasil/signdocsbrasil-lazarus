# Changelog

Todas as mudanças relevantes deste SDK ficam registradas aqui. O formato segue
[Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e o projeto usa
[Versionamento Semântico](https://semver.org/lang/pt-BR/).

## [0.1.0] - não lançada

Primeira versão.

### Adicionado
- `TSignDocsBrasilClient` com autenticação OAuth2 `client_credentials`
  (`client_secret`), cache do token protegido por `TCriticalSection`,
  renovação 30 s antes de expirar e nova tentativa única após `401`.
- Transporte HTTP sobre `TFPHTTPClient` + `opensslsockets`, substituível pela
  interface `ISignDocsBrasilTransport` (testes sem rede).
- Novas tentativas com espera exponencial em `429` (respeitando `Retry-After`),
  `502`, `503`, `504` e falhas de rede, só para `GET` e escritas com
  `X-Idempotency-Key`; as criações geram a chave (UUID v4) automaticamente.
- Recursos: `SigningSessions` (CreateSession, GetStatus, List, Cancel,
  ResendInvite, WaitForCompletion), `Envelopes` (CreateEnvelope, AddSession,
  Get, Cancel, CombinedStamp), `Transactions` (Get, Cancel, DownloadUrls,
  Evidence), `Verify` (Evidence, Document), `Webhooks` (CreateWebhook, List,
  Delete, Test) e `Health` (Check).
- `Download`/`DownloadToFile` para URLs pré-assinadas, sem `Authorization`.
- `ESignDocsBrasilError` com os campos do ProblemDetail (RFC 7807): `Status`,
  `Code`, `Title`, `Detail`, `Retryable`, `RetryAfterSeconds`.
- `TSignDocsBrasilWebhookVerifier`: HMAC-SHA256 de `<timestamp>.<corpo>`
  (cabeçalhos `X-SignDocs-Signature` e `X-SignDocs-Timestamp`), tolerância de
  300 s e comparação em tempo constante. SHA-256/HMAC em Pascal puro (o FPC
  3.2.2 não traz SHA-256 na FCL).
- Pacote Lazarus `signdocsbrasil.lpk` (runtime, sem LCL), exemplos de console e
  testes FPCUnit.
