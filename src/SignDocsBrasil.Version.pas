unit SignDocsBrasil.Version;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Versao do SDK e enderecos base da API.

  SIGNDOCSBRASIL_VERSION e a unica fonte da versao: o User-Agent e montado a
  partir dela, e o teste TVersionTests confere que signdocsbrasil.lpk declara o
  mesmo valor. Ao lancar uma versao, altere os dois (e o CHANGELOG). }

interface

const
  SIGNDOCSBRASIL_VERSION = '0.1.0';
  SIGNDOCSBRASIL_USER_AGENT = 'signdocs-brasil-lazarus/' + SIGNDOCSBRASIL_VERSION;

  SIGNDOCSBRASIL_BASE_URL_PRODUCTION = 'https://api.signdocs.com.br';
  SIGNDOCSBRASIL_BASE_URL_HML = 'https://api-hml.signdocs.com.br';

implementation

end.
